//
//  HomeView.swift
//  HupuX
//
//  虎扑官方移动 App 风格首页：
//  - 默认停留在 NBA 频道，顶部频道顺序对齐原版 App（热榜 / 推荐 / NBA / 国际足球 / 英雄联盟 / CBA / ... + ≡ 频道管理）
//  - 已去掉旧版「推荐/热榜/关注」顶栏与「推荐范围：全站」切换栏
//  - 支持页面左右滑动切换相邻频道 Tab，且与安卓式边缘侧滑返回完全不冲突
//  - 各频道比分严格按联赛隔离、一行一场排列，去掉小游戏与 AI工坊 / NBA游戏 按钮
//  - 各分区推荐流直连虎扑官方移动端算法接口，支持下拉刷新与无限上拉加载
//

import Combine
import Observation
import SwiftUI
import Shared

// MARK: - 首页多频道缓存状态

@MainActor
@Observable
final class HomeChannelStore {
    /// Keep the current feed in place through a window rebuild or a trip to a post.
    static let shared = HomeChannelStore()

    var selectedChannel: HomeChannel = .nba {
        didSet {
            guard oldValue != selectedChannel else { return }
            scrollAnchors[oldValue] = nil
            if oldValue == .hot { hotAnchor = nil }
            // Clearing an item ID alone leaves the offset in a mounted ScrollView.
            // Reset only the old page, keeping the horizontal pager and data alive.
            scrollGeneration[oldValue, default: 0] += 1
        }
    }

    private(set) var scrollGeneration: [HomeChannel: Int] = [:]
    private(set) var scrollAnchors: [HomeChannel: String] = [:]
    private(set) var hotAnchor: Int64?

    /// Channels being refreshed: their lists go to the top, so new items show instead of
    /// being held above the remembered item.
    private(set) var refreshingToTop: Set<HomeChannel> = []

    func anchorBinding(_ channel: HomeChannel) -> Binding<String?> {
        Binding {
            self.scrollAnchors[channel]
        } set: { value in
            guard self.selectedChannel == channel, !self.refreshingToTop.contains(channel) else { return }
            self.scrollAnchors[channel] = value
        }
    }

    var hotAnchorBinding: Binding<Int64?> {
        Binding {
            self.hotAnchor
        } set: { value in
            guard self.selectedChannel == .hot, !self.refreshingToTop.contains(.hot) else { return }
            self.hotAnchor = value
        }
    }

    /// Runs a refresh of `channel` with its list let go to the top.
    func refreshToTop(_ channel: HomeChannel, _ work: () async -> Void) async {
        refreshingToTop.insert(channel)
        scrollAnchors[channel] = nil
        if channel == .hot { hotAnchor = nil }
        await work()
        try? await Task.sleep(for: .milliseconds(300))
        refreshingToTop.remove(channel)
    }

    struct NewsFeedState {
        var items: [HomeNewsItem] = []
        var preCount: Int = 0
        var loading = false
        var loadedOnce = false
        var loadingMore = false
        var hasMore = true
        var errorText: String?
    }

    struct PostFeedState {
        var posts: [Post] = []
        var cursor: String?
        var loading = false
        var loadedOnce = false
        var loadingMore = false
        var hasMore = true
        var errorText: String?
    }

    // 分频道官方算法资讯流（NBA / 国际足球 / 英雄联盟 / CBA / 中国足球 / 王者荣耀 / 无畏契约 / 绝地求生 / 数码 / 游戏 等）
    var newsFeeds: [HomeChannel: NewsFeedState] = [:]
    // 分频道隔离赛程（绝不跨联赛混放）
    var matchBundles: [HomeChannel: HomeChannelMatchBundle] = [:]
    private var matchFetchTimes: [HomeChannel: Date] = [:]
    private var matchFetching: Set<HomeChannel> = []

    // 推荐频道（buffer/hotList 或用户自定义多专区）
    var recommendPosts: [Post] = []
    var recommendLoading = false
    var recommendLoadingMore = false
    var recommendHasMore = true
    var recommendNotice: String?
    var recommendError: String?
    private var customZoneCursors: [Int32: String] = [:]

    // 热榜频道
    var hotItems: [HotItem] = []
    var hotLoading = false
    var hotError: String?

    // 步行街 / AI工坊 等社区流
    var postFeeds: [HomeChannel: PostFeedState] = [:]

    func ensureLoaded(_ channel: HomeChannel) async {
        switch channel {
        case .hot:
            if hotItems.isEmpty && !hotLoading {
                await loadHot()
            }
        case .recommend:
            if recommendPosts.isEmpty && !recommendLoading {
                await loadInitialRecommend()
            }
        case .gambia, .ai:
            let st = postFeeds[channel] ?? PostFeedState()
            if st.posts.isEmpty && !st.loading {
                await loadPostChannel(channel, reset: true)
            }
        default:
            async let newsTask: Void = ensureNewsLoaded(channel)
            async let matchTask: Void = refreshMatchesIfNeeded(channel, force: false)
            _ = await (newsTask, matchTask)
        }
    }

    func refresh(_ channel: HomeChannel) async {
        switch channel {
        case .hot:
            await loadHot()
        case .recommend:
            await refreshRecommend()
        case .gambia, .ai:
            await loadPostChannel(channel, reset: true)
        default:
            async let newsTask: Void = loadNewsChannel(channel, reset: true)
            async let matchTask: Void = refreshMatchesIfNeeded(channel, force: true)
            _ = await (newsTask, matchTask)
        }
    }

    // MARK: 频道算法资讯流

    private func ensureNewsLoaded(_ channel: HomeChannel) async {
        let st = newsFeeds[channel] ?? NewsFeedState()
        if st.items.isEmpty && !st.loading {
            await loadNewsChannel(channel, reset: true)
        }
    }

    func loadNewsChannel(_ channel: HomeChannel, reset: Bool) async {
        guard let tagCode = channel.newsTagCode else { return }
        var st = newsFeeds[channel] ?? NewsFeedState()
        if reset {
            guard !st.loading else { return }
            st.loading = true
            st.errorText = nil
            newsFeeds[channel] = st
        } else {
            guard !st.loading && !st.loadingMore && st.hasMore else { return }
            st.loadingMore = true
            newsFeeds[channel] = st
        }

        let offset = reset ? 0 : st.preCount
        do {
            let page = try await HomeFeedService.shared.fetchNewsChannel(
                tagCode: tagCode,
                preCount: offset,
                pageSize: 20
            )
            var updated = newsFeeds[channel] ?? st
            if reset {
                updated.items = page.items
                updated.preCount = page.rawCount
            } else {
                let existing = Set(updated.items.map(\.tid))
                let fresh = page.items.filter { !existing.contains($0.tid) }
                updated.items.append(contentsOf: fresh)
                updated.preCount += max(page.rawCount, 20)
                if fresh.isEmpty && page.rawCount == 0 {
                    updated.hasMore = false
                }
            }
            updated.hasMore = page.hasMore
            updated.loading = false
            updated.loadedOnce = true
            updated.loadingMore = false
            newsFeeds[channel] = updated
        } catch {
            var updated = newsFeeds[channel] ?? st
            if updated.items.isEmpty {
                updated.errorText = error.localizedDescription
            }
            updated.loading = false
            updated.loadedOnce = true
            updated.loadingMore = false
            newsFeeds[channel] = updated
        }
    }

    // MARK: 分频道隔离赛程

    /// 日期变了：已取的比分都算过期，各频道下次显示时重取。
    func expireMatchBundles() {
        matchFetchTimes.removeAll()
    }

    func refreshMatchesIfNeeded(_ channel: HomeChannel, force: Bool) async {
        guard channel.hasLeagueMatches else { return }
        guard !matchFetching.contains(channel) else { return }
        // 过了 0 点就重新取（换成当天的比赛），不受 2 分钟间隔限制。
        if !force, let last = matchFetchTimes[channel], Date().timeIntervalSince(last) < 120,
           Calendar.current.isDateInToday(last) {
            return
        }
        matchFetching.insert(channel)
        let favName: String? = {
            if channel == .nba { return FavoriteTeamStore.shared.nbaTeam?.shortName }
            if channel == .cba { return FavoriteTeamStore.shared.cbaTeam?.shortName }
            return nil
        }()
        let bundle = await HomeFeedService.shared.fetchChannelMatches(for: channel, favoriteTeamName: favName)
        matchBundles[channel] = bundle
        if !bundle.featured.isEmpty {
            matchFetchTimes[channel] = Date()
        }
        matchFetching.remove(channel)
    }

    // MARK: 社区频道（步行街 / AI工坊）

    func loadPostChannel(_ channel: HomeChannel, reset: Bool) async {
        var st = postFeeds[channel] ?? PostFeedState()
        if reset {
            guard !st.loading else { return }
            st.loading = true
            st.errorText = nil
            postFeeds[channel] = st
        } else {
            guard !st.loading && !st.loadingMore && st.hasMore else { return }
            st.loadingMore = true
            postFeeds[channel] = st
        }

        do {
            if channel == .gambia {
                let res = try await HomeFeedService.shared.fetchWalkingStreet(cursor: reset ? nil : st.cursor)
                var updated = postFeeds[channel] ?? st
                if reset {
                    updated.posts = res.posts
                } else {
                    let existing = Set(updated.posts.map(\.tid))
                    updated.posts.append(contentsOf: res.posts.filter { !existing.contains($0.tid) })
                }
                updated.cursor = res.nextCursor
                updated.hasMore = res.hasMore
                updated.loading = false
                updated.loadedOnce = true
                updated.loadingMore = false
                postFeeds[channel] = updated
            } else if channel == .ai {
                let page = try await Deps.shared.zoneRepository.getZonePosts(
                    topicId: 871,
                    cursor: reset ? nil : st.cursor,
                    sort: .reply
                )
                var updated = postFeeds[channel] ?? st
                if reset {
                    updated.posts = page.posts.unique(by: \.tid)
                } else {
                    let existing = Set(updated.posts.map(\.tid))
                    updated.posts.append(contentsOf: page.posts.filter { !existing.contains($0.tid) })
                }
                updated.cursor = page.nextCursor
                updated.hasMore = page.nextCursor != nil
                updated.loading = false
                updated.loadedOnce = true
                updated.loadingMore = false
                postFeeds[channel] = updated
            }
        } catch {
            var updated = postFeeds[channel] ?? st
            if updated.posts.isEmpty {
                updated.errorText = error.localizedDescription
            }
            updated.loading = false
            updated.loadedOnce = true
            updated.loadingMore = false
            postFeeds[channel] = updated
        }
    }

    // MARK: 热榜

    func loadHot() async {
        guard !hotLoading else { return }
        hotLoading = true
        hotError = nil
        do {
            hotItems = try await Deps.shared.homeRepository.getHotItems().unique(by: \.tagId)
        } catch {
            if hotItems.isEmpty {
                hotError = error.localizedDescription
            }
        }
        hotLoading = false
    }

    // MARK: 推荐（官方移动端推荐算法 buffer/hotList + 可选自定义推荐专区）

    func resetRecommendForZoneChange() {
        recommendPosts = []
        customZoneCursors = [:]
        recommendHasMore = true
        recommendError = nil
    }

    func loadInitialRecommend() async {
        guard !recommendLoading else { return }
        recommendLoading = true
        recommendError = nil
        let recStore = HomeRecommendZonesStore.shared
        if recStore.isCustom {
            let result = await fetchCustomZoneRecommend(reset: true)
            recommendPosts = result.posts
            recommendHasMore = result.hasMore
            if recommendPosts.isEmpty {
                recommendError = "所选专区暂时没有可加载的帖子"
            }
        } else {
            do {
                let batch = try await Deps.shared.homeRepository.getMobileRecommend(
                    clientId: Deps.shared.cookieStorage.mobileClientId,
                    cookie: Deps.shared.cookieStorage.effectiveCookie,
                    batches: 3,
                    allowFallback: true
                )
                recommendPosts = batch.posts.unique(by: \.tid)
                recommendHasMore = batch.hasMore
            } catch {
                recommendError = error.localizedDescription
            }
        }
        recommendLoading = false
    }

    func refreshRecommend() async {
        guard !recommendLoading else { return }
        recommendLoading = true
        recommendError = nil
        let recStore = HomeRecommendZonesStore.shared
        if recStore.isCustom {
            let result = await fetchCustomZoneRecommend(reset: true)
            let existing = Set(recommendPosts.map(\.tid))
            let fresh = result.posts.filter { !existing.contains($0.tid) }
            if !fresh.isEmpty {
                recommendPosts = fresh + recommendPosts
                showRecommendNotice("为你推荐 \(fresh.count) 条新内容")
            } else if !result.posts.isEmpty {
                recommendPosts = result.posts
                showRecommendNotice("已刷新所选专区推荐")
            } else if recommendPosts.isEmpty {
                recommendError = "所选专区暂时没有可加载的帖子"
            }
            recommendHasMore = result.hasMore
        } else {
            do {
                let batch = try await Deps.shared.homeRepository.getMobileRecommend(
                    clientId: Deps.shared.cookieStorage.mobileClientId,
                    cookie: Deps.shared.cookieStorage.effectiveCookie,
                    batches: 2,
                    allowFallback: recommendPosts.isEmpty
                )
                let existing = Set(recommendPosts.map(\.tid))
                let fresh = batch.posts.unique(by: \.tid).filter { !existing.contains($0.tid) }
                if !fresh.isEmpty {
                    recommendPosts = fresh + recommendPosts
                    showRecommendNotice("为你推荐 \(fresh.count) 条新内容")
                } else if recommendPosts.isEmpty {
                    recommendPosts = batch.posts.unique(by: \.tid)
                    if !batch.notice.isEmpty { showRecommendNotice(batch.notice) }
                } else {
                    showRecommendNotice(batch.notice.isEmpty ? "已是最新推荐" : batch.notice)
                }
                recommendHasMore = batch.hasMore
            } catch {
                if recommendPosts.isEmpty {
                    recommendError = error.localizedDescription
                }
            }
        }
        recommendLoading = false
    }

    func loadMoreRecommend() async {
        guard !recommendLoading && !recommendLoadingMore && recommendHasMore else { return }
        recommendLoadingMore = true
        let recStore = HomeRecommendZonesStore.shared
        if recStore.isCustom {
            let result = await fetchCustomZoneRecommend(reset: false)
            let existing = Set(recommendPosts.map(\.tid))
            let fresh = result.posts.filter { !existing.contains($0.tid) }
            if !fresh.isEmpty { recommendPosts += fresh }
            recommendHasMore = result.hasMore && !fresh.isEmpty
        } else if let batch = try? await Deps.shared.homeRepository.getMobileRecommend(
            clientId: Deps.shared.cookieStorage.mobileClientId,
            cookie: Deps.shared.cookieStorage.effectiveCookie,
            batches: 2,
            allowFallback: false
        ) {
            let existing = Set(recommendPosts.map(\.tid))
            let fresh = batch.posts.unique(by: \.tid).filter { !existing.contains($0.tid) }
            if !fresh.isEmpty { recommendPosts += fresh }
            recommendHasMore = batch.hasMore && !fresh.isEmpty
        }
        recommendLoadingMore = false
    }

    private func fetchCustomZoneRecommend(reset: Bool) async -> (posts: [Post], hasMore: Bool) {
        let selected = HomeRecommendZonesStore.shared.zones
        guard !selected.isEmpty else { return ([], false) }
        if reset { customZoneCursors = [:] }

        let targetZones: [SavedZone] = reset
            ? selected
            : selected.filter { customZoneCursors[$0.topicId] != nil }
        guard !targetZones.isEmpty else { return ([], false) }

        let selectedIds = Set(selected.map(\.topicId))
        let selectedNames = Set(selected.map(\.topicName))

        async let mobileMatched: [Post] = {
            guard reset else { return [] }
            guard let batch = try? await Deps.shared.homeRepository.getMobileRecommend(
                clientId: Deps.shared.cookieStorage.mobileClientId,
                cookie: Deps.shared.cookieStorage.effectiveCookie,
                batches: 1,
                allowFallback: false
            ) else { return [] }
            return batch.posts.filter { p in
                selectedIds.contains(p.topicId)
                    || (!p.label.isEmpty && selectedNames.contains(p.label))
            }
        }()

        let cursorsSnapshot = customZoneCursors
        var fetchedByIndex: [Int: [Post]] = [:]
        var nextCursors = customZoneCursors

        await withTaskGroup(of: (Int, SavedZone, [Post], String?).self) { group in
            for (idx, zone) in targetZones.enumerated() {
                let cursor = reset ? nil : cursorsSnapshot[zone.topicId]
                group.addTask {
                    guard let page = try? await Deps.shared.zoneRepository.getZonePosts(
                        topicId: zone.topicId,
                        cursor: cursor,
                        sort: .reply
                    ) else {
                        return (idx, zone, [], nil)
                    }
                    let tagged = page.posts.map { Self.tagPost($0, zone: zone) }
                    return (idx, zone, tagged, page.nextCursor)
                }
            }
            for await (idx, zone, list, nextCursor) in group {
                fetchedByIndex[idx] = list
                if let nextCursor, !nextCursor.isEmpty {
                    nextCursors[zone.topicId] = nextCursor
                } else {
                    nextCursors.removeValue(forKey: zone.topicId)
                }
            }
        }
        customZoneCursors = nextCursors

        let orderedBuckets = (0..<targetZones.count).map { fetchedByIndex[$0] ?? [] }
        let maxLen = orderedBuckets.map(\.count).max() ?? 0
        var interleaved: [Post] = []
        interleaved.append(contentsOf: await mobileMatched)
        for i in 0..<maxLen {
            for bucket in orderedBuckets where i < bucket.count {
                interleaved.append(bucket[i])
            }
        }
        return (interleaved.unique(by: \.tid), !nextCursors.isEmpty)
    }

    private nonisolated static func tagPost(_ post: Post, zone: SavedZone) -> Post {
        if !post.label.isEmpty && post.topicId != 0 { return post }
        return Post(
            tid: post.tid,
            title: post.title,
            url: post.url,
            label: post.label.isEmpty ? zone.topicName : post.label,
            lights: post.lights,
            replies: post.replies,
            type: post.type,
            images: post.images,
            isNews: post.isNews,
            username: post.username,
            recommendNum: post.recommendNum,
            time: post.time,
            isVideo: post.isVideo,
            isVote: post.isVote,
            hotReplyAuthor: post.hotReplyAuthor,
            hotReplyContent: post.hotReplyContent,
            hotReplyLights: post.hotReplyLights,
            videoDuration: post.videoDuration,
            topicId: post.topicId == 0 ? zone.topicId : post.topicId,
            visits: post.visits
        )
    }

    private func showRecommendNotice(_ text: String) {
        withAnimation(.easeInOut(duration: 0.2)) { recommendNotice = text }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            withAnimation(.easeInOut(duration: 0.2)) {
                if recommendNotice == text { recommendNotice = nil }
            }
        }
    }
}

// MARK: - 首页主视图

struct HomeView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    @State private var channelPrefs = HomeChannelPreferences.shared
    @State private var recommendZones = HomeRecommendZonesStore.shared
    @State private var favoriteTeams = FavoriteTeamStore.shared
    @State private var store = HomeChannelStore.shared

    /// 默认落在 NBA 频道，对齐虎扑原版移动 App；当前频道存在 store 里，换屏 / 重建窗口都不会变。
    @State private var selectedChannel: HomeChannel = HomeChannelStore.shared.selectedChannel
    @State private var followedZones: [FollowedZoneEntity] = []
    @State private var showChannelManager = false
    @State private var showRecommendZonePicker = false
    @State private var favoritePickerLeague: String?
    @State private var compactSideInsets = EdgeInsets()

    private var visibleChannels: [HomeChannel] {
        channelPrefs.visibleChannels
    }

    var body: some View {
        AdaptiveTab(tab: .home, prompt: "选择一篇帖子", symbol: "doc.text") { layout in
            let detailOpen = layout == .split && router.hasDetail(.home)
            // 内屏一直用卡片样式；打开帖子时只是从两列变成一列，卡片本身不换样式、不变宽。
            let isWideUnsplit = layout != .compact
            let columns = layout.cardColumns(detailOpen: detailOpen)

            VStack(spacing: 0) {
                if layout == .compact {
                    // 外屏：红色品牌顶栏（官方「虎扑 JR」字标），铺到状态栏下面。
                    HomeBrandBar()
                }
                HomeChannelBar(
                    channels: visibleChannels,
                    selected: $selectedChannel,
                    onOpenManager: { showChannelManager = true }
                )
                .background(
                    Theme.cardBg,
                    ignoresSafeAreaEdges: layout.headerSafeAreaEdges(detailOpen: detailOpen)
                )
                .splitColumnWidth()

                // 左右滑动切换相邻频道：边缘区域由窗口级 EdgeBackPan 优先接管，绝不与侧滑返回冲突。
                // 用按频道 id 定位的分页 ScrollView（不用分页 TabView）：屏幕宽度变化时停在原频道，
                // 不会按偏移量重新算页码跳到别的频道。
                // 外屏：频道内容铺满整块屏幕，底部从浮动 tab 栏下面滚过去，不再留一条空白；
                // 分页器与每页同宽，翻页对齐。
                GeometryReader { _ in
                    let sideInsets = (leading: compactSideInsets.leading, trailing: compactSideInsets.trailing)
                    ChannelPager(channels: visibleChannels, selection: $selectedChannel) { channel in
                        HomeChannelPage(
                            channel: channel,
                            columns: columns,
                            isWideUnsplit: isWideUnsplit,
                            store: store,
                            onOpenSchedule: { router.show($0, on: .home) },
                            onOpenStats: { router.show($0, on: .home) },
                            onOpenZone: { topicId, name in
                                router.show(ZoneRoute(topicId: topicId, name: name), on: .home)
                            },
                            onPickFavoriteTeam: { league in
                                favoritePickerLeague = league
                            }
                        )
                        .contentMargins(.bottom, layout == .portrait ? 110 : 0, for: .scrollContent)
                        // 外屏左右安全区（状态栏 / tab 栏那条）：内容留边，空出的地方是白底，不再露出一条灰色空白。
                        .contentMargins(.leading, layout == .compact ? sideInsets.leading : 0, for: .scrollContent)
                        .contentMargins(.trailing, layout == .compact ? sideInsets.trailing : 0, for: .scrollContent)
                        .background(layout == .compact ? Theme.cardBg : Theme.appBg, ignoresSafeAreaEdges: .all)
                    }
                }
                .ignoresSafeArea(.container, edges: layout == .compact ? [.horizontal, .bottom] : [])
                .background {
                    // The side safe areas the content still keeps clear of (read before ignoring them).
                    Color.clear.onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: {
                        compactSideInsets = $0
                    }
                }
            }
            .background(Theme.appBg)
        } sidebar: { expanded in
            ForEach(visibleChannels) { ch in
                SidebarRow(
                    title: ch.title,
                    icon: ch.sidebarIcon,
                    expanded: expanded,
                    selected: selectedChannel == ch
                ) {
                    selectedChannel = ch
                }
            }
            if !followedZones.isEmpty {
                Divider().overlay(.white.opacity(0.3)).padding(.vertical, 5)
                ForEach(followedZones, id: \.topicId) { zone in
                    SidebarRow(title: zone.topicName, expanded: expanded, resetsStack: false) {
                        router.show(ZoneRoute(topicId: zone.topicId, name: zone.topicName), on: .home)
                    } iconView: {
                        SidebarZoneLogo(url: zone.topicLogo, fallbackName: zone.topicName, size: 24)
                    }
                }
            }
            Divider().overlay(.white.opacity(0.3)).padding(.vertical, 5)
            SidebarRow(title: "主题", icon: ThemeSettings.shared.amoled ? "sun.max" : "moon", expanded: expanded) {
                ThemeSettings.shared.toggle()
            }
            SidebarRow(title: "设置", icon: "gearshape", expanded: expanded) {
                router.show(SettingsRoute())
            }
        }
        .sheet(isPresented: $showChannelManager) {
            HomeChannelManagerSheet(
                selectedChannel: $selectedChannel,
                onOpenRecommendZones: { showRecommendZonePicker = true },
                onOpenSettings: { router.show(SettingsRoute()) }
            )
        }
        .sheet(isPresented: $showRecommendZonePicker) {
            ZonePickerSheet(mode: .homeRecommend)
        }
        .sheet(item: favoriteLeagueBinding) { item in
            FavoriteTeamPickerSheet(league: item.league) { chosen in
                if chosen.league == "nba" {
                    Task { await store.refreshMatchesIfNeeded(.nba, force: true) }
                } else if chosen.league == "cba" {
                    Task { await store.refreshMatchesIfNeeded(.cba, force: true) }
                }
            }
        }
        .task(id: selectedChannel) {
            await store.ensureLoaded(selectedChannel)
        }
        .task(id: router.followedZonesVersion) {
            await refreshFollowedZones()
        }
        .onChange(of: visibleChannels) { _, list in
            if !list.contains(selectedChannel) {
                selectedChannel = list.contains(.nba) ? .nba : (list.first ?? .nba)
            }
        }
        .onChange(of: recommendZones.signature) {
            store.resetRecommendForZoneChange()
            if selectedChannel == .recommend {
                Task { await store.loadInitialRecommend() }
            }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active && selectedChannel.hasLeagueMatches {
                Task { await store.refreshMatchesIfNeeded(selectedChannel, force: false) }
            }
        }
        // 0 点（日期变了）换成当天的比赛：当前频道马上重取，其他频道下次打开时重取。
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            store.expireMatchBundles()
            if selectedChannel.hasLeagueMatches {
                Task { await store.refreshMatchesIfNeeded(selectedChannel, force: true) }
            }
        }
        .onChange(of: selectedChannel) { _, channel in
            store.selectedChannel = channel
        }
        .onChange(of: router.homeBackRefresh) {
            let channel = selectedChannel
            Task {
                await store.refreshToTop(channel) {
                    await store.refresh(channel)
                    try? await Task.sleep(for: .milliseconds(150))
                    EdgeBackScroll.scrollMainListToTop()
                }
            }
        }
    }

    private struct FavoriteLeagueSheetItem: Identifiable {
        let league: String
        var id: String { league }
    }

    private var favoriteLeagueBinding: Binding<FavoriteLeagueSheetItem?> {
        Binding(
            get: { favoritePickerLeague.map(FavoriteLeagueSheetItem.init(league:)) },
            set: { favoritePickerLeague = $0?.league }
        )
    }

    private func refreshFollowedZones() async {
        if let zones = try? await Deps.shared.followedZonesRepository.getAllOnce(), !Task.isCancelled {
            followedZones = zones
        }
    }
}

// MARK: - 单个频道页面内容

private struct HomeChannelPage: View {
    @Environment(\.tabLayout) private var layout
    @Environment(\.isSplitDetailOpen) private var isSplitDetailOpen
    let channel: HomeChannel
    let columns: [GridItem]
    let isWideUnsplit: Bool
    let store: HomeChannelStore
    let onOpenSchedule: (HomeScheduleRoute) -> Void
    let onOpenStats: (LeagueStatsRoute) -> Void
    let onOpenZone: (Int32, String) -> Void
    let onPickFavoriteTeam: (String) -> Void

    private let feedInset: CGFloat = 14

    var body: some View {
        Group {
            switch channel {
            case .hot:
                hotPage
            case .recommend:
                recommendPage
            case .gambia, .ai:
                postChannelPage
            default:
                newsChannelPage
            }
        }
        .id(store.scrollGeneration[channel, default: 0])
        // 外屏的资讯是一行行白底列表，侧边安全区也用白底接上，看起来是一整块。
        .background(layout == .compact ? Theme.cardBg : Theme.appBg, ignoresSafeAreaEdges: .all)
    }

    // MARK: 官方移动端算法资讯频道（NBA / 国际足球 / 英雄联盟 / CBA / ...）

    @ViewBuilder
    private var newsChannelPage: some View {
        let state = store.newsFeeds[channel] ?? HomeChannelStore.NewsFeedState()
        let matchBundle = store.matchBundles[channel] ?? .empty
        let hasShortcuts = channel.sportsLeague != nil

        if (state.loading || !state.loadedOnce) && state.items.isEmpty && matchBundle.featured.isEmpty && !hasShortcuts {
            ProgressView("加载\(channel.title)中…")
                .font(Theme.font(13))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = state.errorText, state.items.isEmpty && matchBundle.featured.isEmpty && !hasShortcuts {
            VStack(spacing: 12) {
                Text("加载失败")
                    .font(Theme.font(16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(err)
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await store.refresh(channel) }
                }
                .font(Theme.font(14, weight: .semibold))
                .foregroundStyle(Theme.red)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack {
                    // 外层只有几块（页头、卡片、底部状态），不用懒加载：开合阅读区时整页滑动，懒加载会把页头当成在屏幕外、不再画出来。
                    VStack(spacing: 0) {
                        // 顶部专属联赛比分（一行一场）+ 快捷入口（赛程 / 主队 / 数据）
                        if !matchBundle.featured.isEmpty || hasShortcuts {
                            VStack(spacing: 0) {
                                if !matchBundle.featured.isEmpty {
                                    HomeMatchCardSection(
                                        channel: channel,
                                        bundle: matchBundle,
                                        onOpenSchedule: onOpenSchedule
                                    )
                                }
                                if hasShortcuts {
                                    if !matchBundle.featured.isEmpty {
                                        Divider().opacity(0.35).padding(.horizontal, 16)
                                    }
                                    HomeShortcutRow(
                                        channel: channel,
                                        onOpenSchedule: onOpenSchedule,
                                        onOpenStats: onOpenStats,
                                        onOpenZone: onOpenZone,
                                        onPickFavoriteTeam: onPickFavoriteTeam
                                    )
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: isWideUnsplit ? 14 : 0, style: .continuous))
                            // 打开 / 关闭帖子时比分卡和快捷入口随阅读区一起收窄 / 放宽。
                            .splitColumnWidth(inset: isWideUnsplit ? feedInset : 0)
                            .padding(.horizontal, isWideUnsplit ? feedInset : 0)
                            .padding(.top, isWideUnsplit ? 10 : 0)

                            Color.clear.frame(height: isWideUnsplit ? 10 : 8)
                        }

                        // 资讯流
                        if state.loading && state.items.isEmpty {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 36)
                        } else if state.items.isEmpty, state.errorText != nil {
                            Button("资讯加载失败，点击重试") { Task { await store.refresh(channel) } }
                                .foregroundStyle(Theme.red).padding()
                        } else if isWideUnsplit {
                            SplitCardGrid(
                                items: state.items,
                                id: { _, item in item.id },
                                route: { PostRoute(tid: $0.tid).appRoute },
                                scrollTo: store.scrollAnchors[channel]
                            ) { idx, item in
                                TabRouteLink(value: PostRoute(tid: item.tid)) {
                                    HomeNewsRow(item: item, cardStyle: true)
                                }
                                .onAppear {
                                    if state.hasMore && idx >= state.items.count - 4 {
                                        Task { await store.loadNewsChannel(channel, reset: false) }
                                    }
                                }
                            }
                            .padding(.horizontal, feedInset)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(state.items.enumerated()), id: \.element.id) { idx, item in
                                    if idx > 0 {
                                        Divider()
                                            .opacity(0.4)
                                            .padding(.horizontal, 16)
                                            .background(Theme.cardBg)
                                    }
                                    TabRouteLink(value: PostRoute(tid: item.tid)) {
                                        HomeNewsRow(item: item, cardStyle: false)
                                    }
                                    .onAppear {
                                        if state.hasMore && idx >= state.items.count - 4 {
                                            Task { await store.loadNewsChannel(channel, reset: false) }
                                        }
                                    }
                                }
                            }
                            .scrollTargetLayout()
                            .background(Theme.cardBg)
                        }

                        // 底部翻页状态
                        if state.loadingMore {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("加载更多内容…")
                                    .font(Theme.font(12))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                        } else if !state.items.isEmpty && !state.hasMore {
                            Text("已经到底啦，下拉刷新看最新")
                                .font(Theme.font(12))
                                .foregroundStyle(Theme.textTertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        }
                    }
                    .padding(.bottom, 12)
                }
                .splitCardScrollContent()
            }
            .scrollPosition(id: store.anchorBinding(channel))
            .hupuRefreshable {
                await store.refreshToTop(channel) { await store.refresh(channel) }
            }
        }
    }

    // MARK: 推荐频道（buffer/hotList 官方移动端推荐算法）

    @ViewBuilder
    private var recommendPage: some View {
        if store.recommendLoading && store.recommendPosts.isEmpty {
            ProgressView("加载推荐中…")
                .font(Theme.font(13))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = store.recommendError, store.recommendPosts.isEmpty {
            VStack(spacing: 12) {
                Text("加载失败")
                    .font(Theme.font(16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(err)
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await store.loadInitialRecommend() }
                }
                .font(Theme.font(14, weight: .semibold))
                .foregroundStyle(Theme.red)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack {
                    if let notice = store.recommendNotice {
                        Text(notice)
                            .font(Theme.font(12, weight: .semibold))
                            .foregroundStyle(Theme.red)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(Theme.red.opacity(0.1), in: Capsule())
                            .padding(.top, 10)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    SplitCardGrid(
                        items: store.recommendPosts,
                        id: { _, post in post.tid },
                        route: { PostRoute(tid: $0.tid).appRoute },
                        scrollTo: store.scrollAnchors[channel]
                    ) { idx, post in
                        TabRouteLink(value: PostRoute(tid: post.tid)) {
                            PostRow(post: post)
                        }
                        .onAppear {
                            if store.recommendHasMore && idx >= store.recommendPosts.count - 4 {
                                Task { await store.loadMoreRecommend() }
                            }
                        }
                    }
                    .padding(.horizontal, feedInset)
                    .padding(.top, 10)

                    if store.recommendLoadingMore {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在为你推荐更多内容…")
                                .font(Theme.font(12))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    } else if store.recommendHasMore && !store.recommendPosts.isEmpty {
                        Button {
                            Task { await store.loadMoreRecommend() }
                        } label: {
                            Text("加载更多推荐")
                                .font(Theme.font(13, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 8)
                                .background(Theme.cardBg, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    } else if !store.recommendPosts.isEmpty {
                        Text("暂时没有更多推荐了，下拉换一批")
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                    }
                }
                .splitCardScrollContent()
            }
            .scrollPosition(id: store.anchorBinding(channel))
            .hupuRefreshable {
                await store.refreshToTop(channel) { await store.refreshRecommend() }
            }
        }
    }

    // MARK: 热榜频道

    @ViewBuilder
    private var hotPage: some View {
        if store.hotLoading && store.hotItems.isEmpty {
            ProgressView("加载热榜中…")
                .font(Theme.font(13))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = store.hotError, store.hotItems.isEmpty {
            VStack(spacing: 12) {
                Text("加载失败")
                    .font(Theme.font(16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(err)
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textSecondary)
                Button("重试") { Task { await store.loadHot() } }
                    .foregroundStyle(Theme.red)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack {
                    SplitCardGrid(
                        items: store.hotItems,
                        id: { _, item in item.tagId },
                        spacing: 8,
                        route: { TopicRoute(tagId: $0.tagId, name: $0.tagName).appRoute },
                        scrollTo: store.hotAnchor
                    ) { _, item in
                        TabRouteLink(value: TopicRoute(tagId: item.tagId, name: item.tagName)) {
                            hotRow(item)
                        }
                    }
                    .padding(.horizontal, feedInset)
                    .padding(.vertical, 10)
                }
                .splitCardScrollContent()
            }
            .scrollPosition(id: store.hotAnchorBinding)
            .hupuRefreshable { await store.refreshToTop(.hot) { await store.loadHot() } }
        }
    }

    private func hotRow(_ item: HotItem) -> some View {
        HStack(spacing: 14) {
            Text("\(item.rank)")
                .font(Theme.font(18, weight: .heavy).monospacedDigit())
                .foregroundStyle(item.rank <= 3 ? Theme.red : Theme.textTertiary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.tagName)
                    .font(Theme.font(15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                if item.heat > 0 {
                    Text("🔥 \(formatHeat(item.heat))")
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            Spacer()
            if !item.icon.isEmpty {
                AsyncImage(url: URL(string: item.icon)) { phase in
                    if case .success(let img) = phase { img.resizable().scaledToFill() }
                    else { Theme.placeholder }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func formatHeat(_ heat: Int64) -> String {
        if heat >= 10000 {
            return String(format: "%.1f万", Double(heat) / 10000)
        }
        return "\(heat)"
    }

    // MARK: 社区频道（步行街 / AI工坊）

    @ViewBuilder
    private var postChannelPage: some View {
        let state = store.postFeeds[channel] ?? HomeChannelStore.PostFeedState()
        if (state.loading || !state.loadedOnce) && state.posts.isEmpty {
            ProgressView("加载\(channel.title)中…")
                .font(Theme.font(13))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = state.errorText, state.posts.isEmpty {
            VStack(spacing: 12) {
                Text("加载失败")
                    .font(Theme.font(16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(err)
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textSecondary)
                Button("重试") { Task { await store.loadPostChannel(channel, reset: true) } }
                    .foregroundStyle(Theme.red)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack {
                    SplitCardGrid(
                        items: state.posts,
                        id: { _, post in post.tid },
                        route: { PostRoute(tid: $0.tid).appRoute },
                        scrollTo: store.scrollAnchors[channel]
                    ) { idx, post in
                        TabRouteLink(value: PostRoute(tid: post.tid)) {
                            PostRow(post: post)
                        }
                        .onAppear {
                            if state.hasMore && idx >= state.posts.count - 4 {
                                Task { await store.loadPostChannel(channel, reset: false) }
                            }
                        }
                    }
                    .padding(.horizontal, feedInset)
                    .padding(.vertical, 10)

                    if state.loadingMore {
                        ProgressView().padding()
                    }
                }
                .splitCardScrollContent()
            }
            .scrollPosition(id: store.anchorBinding(channel))
            .hupuRefreshable {
                await store.refreshToTop(channel) { await store.loadPostChannel(channel, reset: true) }
            }
        }
    }
}


// MARK: - 频道分页器

/// Pages through the home channels sideways. Unlike a paged `TabView`, it holds its place by
/// channel id, so a change of width (folding, unfolding, rotating) keeps the channel on show.
private struct ChannelPager<Page: View>: View {
    let channels: [HomeChannel]
    @Binding var selection: HomeChannel
    @ViewBuilder var page: (HomeChannel) -> Page
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position: HomeChannel?
    /// Set while the pager re-centres itself after a change of width.
    @State private var resizedAt = Date.distantPast

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(channels) { channel in
                        page(channel)
                            .containerRelativeFrame([.horizontal, .vertical])
                            .id(channel)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $position)
            .contentMargins(0, for: .scrollContent)
            .onAppear { position = selection }
            // 宽度一变（打开 / 关闭帖子、换屏、旋转），每页跟着变宽变窄，但滚动偏移还停在旧宽度算出的位置，
            // 就会露出半个相邻频道。宽度变化后立刻对齐回当前频道。
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in
                resizedAt = Date()
                let realign = {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        proxy.scrollTo(selection, anchor: .leading)
                    }
                }
                realign()
                // 宽度一次变到位时（打开 / 关闭帖子），这一刻各页还是旧宽度，按旧位置对齐会差一截；
                // 等它们按新宽度排好后再对齐一次。
                DispatchQueue.main.async { realign() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { realign() }
            }
            .onChange(of: position) { _, value in
                guard let value, value != selection else { return }
                // 对齐过程中滚动位置短暂指向别的频道，不能当成用户翻页。
                if Date().timeIntervalSince(resizedAt) < 0.6 {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { proxy.scrollTo(selection, anchor: .leading) }
                    return
                }
                selection = value
            }
            .onChange(of: selection) { _, value in
                guard position != value else { return }
                // Only a neighbouring channel slides in. Further away, sliding would build every channel on
                // the way (each a whole feed) during the animation; go straight there instead.
                let from = position.flatMap { channels.firstIndex(of: $0) }
                let to = channels.firstIndex(of: value)
                let adjacent = from != nil && to != nil && abs(from! - to!) <= 1
                if adjacent && !reduceMotion {
                    withAnimation(.smooth(duration: 0.3)) { position = value }
                } else {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { position = value }
                }
            }
        }
        // The pages sit side by side; the scroll view reaches under the floating tab bar at the trailing
        // edge, where the next channel's page would show. Cut the pages off at the pager's sides.
        .mask {
            Rectangle().padding(.vertical, -2000)
        }
    }
}


// MARK: - 外屏品牌顶栏

/// The red bar with the official 虎扑 JR wordmark that tops the home page on the outer screen.
private struct HomeBrandBar: View {
    var body: some View {
        HStack {
            Image("HupuWordmark")
                .resizable()
                .scaledToFit()
                .frame(height: 30)
                .accessibilityLabel("虎扑")
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: Theme.headerColors, startPoint: .top, endPoint: .bottom),
            ignoresSafeAreaEdges: [.top, .horizontal]
        )
    }
}
