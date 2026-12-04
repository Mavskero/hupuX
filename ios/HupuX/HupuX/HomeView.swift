//
//  HomeView.swift
//  HupuX
//
//  首页：红色渐变顶栏 + 推荐/热榜/关注 tab。
//  推荐流默认接入虎扑官方移动端推荐机制（buffer/hotList），也支持用户自定义推荐涉及的专区；
//  下拉刷新支持自定义触发距离，顶部「今日比分」横条支持点击反查赛程进入完整比赛详情页。
//

import SwiftUI
import Shared

struct HomeView: View {
    @Environment(AppRouter.self) private var router
    @State private var recommendZones = HomeRecommendZonesStore.shared
    @State private var showRecommendZonePicker = false

    @State private var posts: [Post] = []
    @State private var customZoneCursors: [Int32: String] = [:]
    @State private var loading = false
    @State private var loadingMore = false
    @State private var hasMoreRecommend = true
    @State private var recommendNotice: String?
    @State private var errorText: String?

    @State private var hotItems: [HotItem] = []
    @State private var hotLoading = false

    @State private var followedPosts: [Post] = []
    @State private var followedLoading = false
    @State private var followedLoaded = false

    @State private var selectedFeed: Feed = .recommended
    @State private var followedZones: [FollowedZoneEntity] = []
    @State private var recommendPosition: String?
    @State private var followedPosition: String?
    @State private var hotPosition: Int64?

    @State private var homeMatches: [HomeMatch] = []
    @State private var lastMatchFetch: Date?
    @State private var matchFetching = false
    @State private var resolvingMatchKey: String?
    @Environment(\.scenePhase) private var scenePhase

    private let feedInset: CGFloat = 14
    private var bannerPosts: [Post] { Array(posts.filter { !$0.images.isEmpty }.prefix(5)) }

    private enum Feed: CaseIterable {
        case recommended, hot, followed

        var title: String {
            switch self {
            case .recommended: "推荐"
            case .hot: "热榜"
            case .followed: "关注"
            }
        }

        var icon: String {
            switch self {
            case .recommended: "sparkles"
            case .hot: "flame"
            case .followed: "star"
            }
        }
    }

    var body: some View {
        AdaptiveTab(tab: .home, prompt: "选择一篇帖子", symbol: "doc.text") { layout in
            let detailOpen = layout == .split && router.hasDetail(.home)
            VStack(spacing: 0) {
                header(layout: layout, detailOpen: detailOpen)
                content(columns: layout.feedColumns(detailOpen: detailOpen))
            }
            .background(Theme.appBg)
        } sidebar: { expanded in
            ForEach(Feed.allCases, id: \.self) { feed in
                SidebarRow(title: feed.title, icon: feed.icon, expanded: expanded, selected: selectedFeed == feed) {
                    select(feed)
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
        .sheet(isPresented: $showRecommendZonePicker) {
            ZonePickerSheet(mode: .homeRecommend)
        }
        .task { if posts.isEmpty { await loadInitialRecommend() } }
        .task { await refreshHomeMatches() }
        .task(id: router.followedZonesVersion) {
            await refreshFollowedZones()
            followedLoaded = false
            if selectedFeed == .followed { await loadFollowed() }
        }
        .onChange(of: recommendZones.signature) {
            posts = []
            customZoneCursors = [:]
            recommendPosition = nil
            hasMoreRecommend = true
            Task { await loadInitialRecommend() }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active { Task { await refreshHomeMatches() } }
        }
        .onChange(of: router.homeBackRefresh) {
            Task { await refreshSelectedFeed() }
        }
    }

    /// Android-style Back at the root of 首页 (the list is already scrolled to the top).
    private func refreshSelectedFeed() async {
        // The list is scrolled to the top outside SwiftUI: drop the remembered
        // post, or SwiftUI scrolls back to it as soon as the layout changes.
        clearFeedPosition()
        switch selectedFeed {
        case .recommended:
            await refreshRecommend()
            await refreshHomeMatches(force: true)
        case .hot: await loadHot()
        case .followed: await loadFollowed()
        }
        // New posts go in above the remembered position, which keeps the old
        // post in view: go to the top again once they are in.
        try? await Task.sleep(for: .milliseconds(150))
        clearFeedPosition()
        EdgeBackScroll.scrollMainListToTop()
    }

    private func clearFeedPosition() {
        switch selectedFeed {
        case .recommended: recommendPosition = nil
        case .hot: hotPosition = nil
        case .followed: followedPosition = nil
        }
    }

    private func select(_ feed: Feed) {
        selectedFeed = feed
        if feed == .hot && hotItems.isEmpty && !hotLoading {
            Task { await loadHot() }
        }
        if feed == .followed && !followedLoaded && !followedLoading {
            Task { await loadFollowed() }
        }
    }

    // MARK: 顶栏

    private func header(layout: TabLayout, detailOpen: Bool) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                // The official 虎扑 JR wordmark, white on the red header.
                Image("HupuWordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 34)
                    .accessibilityLabel("虎扑")
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if selectedFeed == .recommended {
                    Button {
                        showRecommendZonePicker = true
                    } label: {
                        Image(systemName: recommendZones.isCustom
                              ? "line.3.horizontal.decrease.circle.fill"
                              : "line.3.horizontal.decrease.circle")
                            .font(.system(size: 19, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("选择推荐专区")
                }
                if selectedFeed == .recommended && !posts.isEmpty {
                    Button {
                        Task { await refreshRecommend() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 17, weight: .semibold))
                            .rotationEffect(.degrees(loading ? 360 : 0))
                            .animation(loading ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default, value: loading)
                    }
                    .buttonStyle(.plain)
                    .disabled(loading)
                    .accessibilityLabel("换一批推荐")
                }
                if layout == .compact {
                    Button { ThemeSettings.shared.toggle() } label: {
                        Image(systemName: ThemeSettings.shared.amoled ? "sun.max" : "moon.fill")
                            .font(.system(size: 20))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("主题")
                    TabRouteLink(value: SettingsRoute()) {
                        Image(systemName: "gearshape").font(.system(size: 20))
                    }
                    .accessibilityLabel("设置")
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)

            if layout == .compact {
                HStack(spacing: 12) {
                    ForEach(Feed.allCases, id: \.self) { pill($0) }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: Theme.headerColors, startPoint: .top, endPoint: .bottom),
            ignoresSafeAreaEdges: layout.headerSafeAreaEdges(detailOpen: detailOpen)
        )
    }

    private func pill(_ feed: Feed) -> some View {
        let selected = selectedFeed == feed
        return Button { select(feed) } label: {
            Text(feed.title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(selected ? Color(hex: 0x45495B) : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background {
                    Capsule().fill(
                        LinearGradient(colors: selected ? Theme.pillSelectedColors : Theme.pillUnselectedColors,
                                       startPoint: .top, endPoint: .bottom)
                    )
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func content(columns: [GridItem]) -> some View {
        switch selectedFeed {
        case .recommended: recommendFeed(columns: columns)
        case .hot: hotFeed(columns: columns)
        case .followed: followedFeed(columns: columns)
        }
    }

    private var recommendZoneBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                Button {
                    showRecommendZonePicker = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                        Text(recommendZones.isCustom
                             ? "推荐专区 (\(recommendZones.zones.count))"
                             : "推荐范围：全站")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(recommendZones.isCustom ? .white : Theme.textSecondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(recommendZones.isCustom ? Theme.red : Theme.cardBg, in: Capsule())
                }
                .buttonStyle(.plain)

                if recommendZones.isCustom {
                    ForEach(recommendZones.zones) { zone in
                        Button {
                            router.show(ZoneRoute(topicId: zone.topicId, name: zone.topicName), on: .home)
                        } label: {
                            HStack(spacing: 5) {
                                ZoneLogoView(url: zone.topicLogo, size: 16, cornerRadius: 4)
                                Text(zone.topicName)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.cardBg, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        recommendZones.resetToAll()
                    } label: {
                        Text("恢复全站")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.cardBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, feedInset)
            .padding(.top, 10)
        }
        .frame(height: 44)
        .padding(.horizontal, -feedInset)
    }

    @ViewBuilder private func recommendFeed(columns: [GridItem]) -> some View {
        if loading && posts.isEmpty {
            VStack(spacing: 0) {
                recommendZoneBar
                    .padding(.horizontal, feedInset)
                ProgressView("加载推荐中…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if let errorText, posts.isEmpty {
            VStack(spacing: 12) {
                Text("加载失败").font(.headline).foregroundStyle(Theme.textPrimary)
                Text(errorText).font(.caption).foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                Button("重试") { Task { await loadInitialRecommend() } }.foregroundStyle(Theme.red)
            }
            .padding().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                if let notice = recommendNotice {
                    Text(notice)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.red)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Theme.red.opacity(0.1), in: Capsule())
                        .padding(.top, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                recommendZoneBar
                if !homeMatches.isEmpty {
                    // The horizontal score strip supplies its own card insets.
                    TodayScoreStrip(
                        matches: homeMatches,
                        resolvingKey: resolvingMatchKey,
                        onSelect: { match in
                            Task { await openHomeMatch(match) }
                        }
                    )
                    .padding(.horizontal, -feedInset)
                    .padding(.top, 10)
                }
                HomeBanner(posts: bannerPosts)
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(Array(posts.enumerated()), id: \.element.tid) { idx, post in
                        TabRouteLink(value: PostRoute(tid: post.tid)) {
                            PostRow(post: post)
                        }
                        .id(post.tid)
                        .onAppear {
                            if hasMoreRecommend && idx >= posts.count - 4 {
                                Task { await loadMoreRecommend() }
                            }
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.top, 10)

                // 上拉无限推荐底部状态
                if loadingMore {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("正在为你推荐更多内容…")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                } else if hasMoreRecommend {
                    Button {
                        Task { await loadMoreRecommend() }
                    } label: {
                        Text("加载更多推荐")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(Theme.cardBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                } else {
                    Text("暂时没有更多推荐了，下拉换一批")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
            }
            // Include the inset in the scroll view's coordinates when restoring a post.
            .contentMargins(.horizontal, feedInset, for: .scrollContent)
            .scrollPosition(id: $recommendPosition)
            .hupuRefreshable {
                await refreshRecommend()
                await refreshHomeMatches(force: true)
            }
        }
    }

    /// 今日比分是锦上添花：失败静默留空，也不记时间，下次回前台还能立刻重试。2 分钟内不重复拉（同安卓）
    private func refreshHomeMatches(force: Bool = false) async {
        guard !matchFetching else { return }
        if !force, let last = lastMatchFetch, Date().timeIntervalSince(last) < 120 { return }
        matchFetching = true
        if let list = try? await Deps.shared.matchScraper.fetchHomeMatches(limit: 30) {
            homeMatches = list
            lastMatchFetch = Date()
        }
        matchFetching = false
    }

    /// 点击首页「今日比分」卡片：反查赛程 matchId 打开完整比赛详情页（查不到则进入比分预览兜底页）。
    private func openHomeMatch(_ homeMatch: HomeMatch) async {
        let key = TodayScoreStrip.matchKey(homeMatch)
        guard resolvingMatchKey == nil else { return }
        resolvingMatchKey = key
        defer { resolvingMatchKey = nil }
        if let resolved = try? await Deps.shared.matchScraper.resolveHomeMatch(homeMatch: homeMatch) {
            router.show(ScoreRoute.match(MatchRoutePayload(match: resolved)))
        } else {
            router.show(ScoreRoute.match(MatchRoutePayload(fallbackHomeMatch: homeMatch)))
        }
    }

    @ViewBuilder private func followedFeed(columns: [GridItem]) -> some View {
        if followedLoading && followedPosts.isEmpty {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if followedLoaded && followedPosts.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "star").font(.system(size: 40)).foregroundStyle(Theme.textTertiary)
                Text("还没有关注的专区").foregroundStyle(Theme.textSecondary)
                Text("进入专区后点右上角「关注」即可").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(followedPosts, id: \.tid) { post in
                        TabRouteLink(value: PostRoute(tid: post.tid)) { PostRow(post: post) }
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, 10)
            }
            .contentMargins(.horizontal, feedInset, for: .scrollContent)
            .scrollPosition(id: $followedPosition)
            .hupuRefreshable { await loadFollowed() }
        }
    }

    @ViewBuilder private func hotFeed(columns: [GridItem]) -> some View {
        if hotLoading && hotItems.isEmpty {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(hotItems, id: \.tagId) { item in
                        TabRouteLink(value: TopicRoute(tagId: item.tagId, name: item.tagName)) {
                            hotRow(item)
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, 10)
            }
            .contentMargins(.horizontal, feedInset, for: .scrollContent)
            .scrollPosition(id: $hotPosition)
            .hupuRefreshable { await loadHot() }
        }
    }

    private func hotRow(_ item: HotItem) -> some View {
        HStack(spacing: 14) {
            Text("\(item.rank)")
                .font(.system(size: 18, weight: .heavy))
                .foregroundStyle(item.rank <= 3 ? Theme.red : Theme.textTertiary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.tagName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                if item.heat > 0 {
                    Text("🔥 \(formatHeat(item.heat))")
                        .font(.system(size: 12))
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
        .padding(.horizontal, 14).padding(.vertical, 14)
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

    // MARK: 推荐流加载（全站官方推荐 / 自定义多专区混排）

    private func loadInitialRecommend() async {
        guard !loading else { return }
        loading = true
        errorText = nil
        if recommendZones.isCustom {
            let result = await fetchCustomZoneRecommend(reset: true)
            posts = result.posts
            hasMoreRecommend = result.hasMore
            if posts.isEmpty { errorText = "所选专区暂时没有可加载的帖子" }
        } else {
            do {
                let batch = try await Deps.shared.homeRepository.getMobileRecommend(
                    clientId: Deps.shared.cookieStorage.mobileClientId,
                    cookie: Deps.shared.cookieStorage.effectiveCookie,
                    batches: 3,
                    allowFallback: true
                )
                posts = batch.posts.unique(by: \.tid)
                hasMoreRecommend = batch.hasMore
            } catch {
                errorText = error.localizedDescription
            }
        }
        loading = false
    }

    /// 下拉刷新 / 点顶栏刷新
    private func refreshRecommend() async {
        guard !loading else { return }
        loading = true
        errorText = nil
        if recommendZones.isCustom {
            let result = await fetchCustomZoneRecommend(reset: true)
            let existing = Set(posts.map(\.tid))
            let fresh = result.posts.filter { !existing.contains($0.tid) }
            if !fresh.isEmpty {
                posts = fresh + posts
                showRecommendNotice("为你推荐 \(fresh.count) 条新内容")
            } else if !result.posts.isEmpty {
                posts = result.posts
                showRecommendNotice("已刷新所选专区推荐")
            } else if posts.isEmpty {
                errorText = "所选专区暂时没有可加载的帖子"
            }
            hasMoreRecommend = result.hasMore
        } else {
            do {
                let batch = try await Deps.shared.homeRepository.getMobileRecommend(
                    clientId: Deps.shared.cookieStorage.mobileClientId,
                    cookie: Deps.shared.cookieStorage.effectiveCookie,
                    batches: 2,
                    allowFallback: posts.isEmpty
                )
                let existing = Set(posts.map(\.tid))
                let fresh = batch.posts.unique(by: \.tid).filter { !existing.contains($0.tid) }
                if !fresh.isEmpty {
                    posts = fresh + posts
                    showRecommendNotice("为你推荐 \(fresh.count) 条新内容")
                } else if posts.isEmpty {
                    posts = batch.posts.unique(by: \.tid)
                    if !batch.notice.isEmpty { showRecommendNotice(batch.notice) }
                } else {
                    showRecommendNotice(batch.notice.isEmpty ? "已是最新推荐" : batch.notice)
                }
                hasMoreRecommend = batch.hasMore
            } catch {
                if posts.isEmpty { errorText = error.localizedDescription }
            }
        }
        loading = false
    }

    /// 上拉无限加载更多推荐
    private func loadMoreRecommend() async {
        guard !loading && !loadingMore && hasMoreRecommend else { return }
        loadingMore = true
        if recommendZones.isCustom {
            let result = await fetchCustomZoneRecommend(reset: false)
            let existing = Set(posts.map(\.tid))
            let fresh = result.posts.filter { !existing.contains($0.tid) }
            if !fresh.isEmpty {
                posts += fresh
            }
            hasMoreRecommend = result.hasMore && !fresh.isEmpty
        } else if let batch = try? await Deps.shared.homeRepository.getMobileRecommend(
            clientId: Deps.shared.cookieStorage.mobileClientId,
            cookie: Deps.shared.cookieStorage.effectiveCookie,
            batches: 2,
            allowFallback: false
        ) {
            let existing = Set(posts.map(\.tid))
            let fresh = batch.posts.unique(by: \.tid).filter { !existing.contains($0.tid) }
            if !fresh.isEmpty {
                posts += fresh
            }
            hasMoreRecommend = batch.hasMore && !fresh.isEmpty
        }
        loadingMore = false
    }

    /// 并发拉取用户自选的推荐专区帖子，按专区交错混排，并融入全站推荐流中命中自选专区的图文/亮评热帖。
    private func fetchCustomZoneRecommend(reset: Bool) async -> (posts: [Post], hasMore: Bool) {
        let selected = recommendZones.zones
        guard !selected.isEmpty else { return ([], false) }
        if reset { customZoneCursors = [:] }

        let targetZones: [SavedZone] = reset
            ? selected
            : selected.filter { customZoneCursors[$0.topicId] != nil }
        guard !targetZones.isEmpty else { return ([], false) }

        let selectedIds = Set(selected.map(\.topicId))
        let selectedNames = Set(selected.map(\.topicName))

        // 首次/刷新时顺带拉 1 批官方推荐，过滤出属于自选专区的带图/带亮评热帖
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

        // 轮询交错合并，避免某个大水区完全淹没其它自选专区
        let orderedBuckets = (0..<targetZones.count).map { fetchedByIndex[$0] ?? [] }
        let maxLen = orderedBuckets.map(\.count).max() ?? 0
        var interleaved: [Post] = []
        interleaved.append(contentsOf: await mobileMatched)
        for i in 0..<maxLen {
            for bucket in orderedBuckets where i < bucket.count {
                interleaved.append(bucket[i])
            }
        }
        let deduped = interleaved.unique(by: \.tid)
        return (deduped, !nextCursors.isEmpty)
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

    private func loadHot() async {
        hotLoading = true
        do {
            hotItems = try await Deps.shared.homeRepository.getHotItems().unique(by: \.tagId)
        } catch {}
        hotLoading = false
    }

    private func refreshFollowedZones() async {
        if let zones = try? await Deps.shared.followedZonesRepository.getAllOnce(), !Task.isCancelled {
            followedZones = zones
        }
    }

    private func loadFollowed() async {
        followedLoading = true
        defer { followedLoading = false }
        await refreshFollowedZones()
        var pool: [Post] = []
        for z in followedZones {
            guard !Task.isCancelled else { return }
            if let page = try? await Deps.shared.zoneRepository.getZonePosts(topicId: z.topicId, cursor: nil) {
                let saved = SavedZone(followed: z)
                pool += page.posts.map { Self.tagPost($0, zone: saved) }
            }
        }
        guard !Task.isCancelled else { return }
        followedPosts = pool.unique(by: \.tid)
        followedLoaded = true
    }
}

private struct HomeBanner: View {
    @Environment(\.tabLayout) private var layout
    @Environment(\.isSplitDetailOpen) private var isSplitDetailOpen
    let posts: [Post]

    var body: some View {
        if !posts.isEmpty {
            // Portrait or unsplit inner landscape spans the two-column grid, so use a wider ratio.
            let wide = layout == .portrait || (layout == .split && !isSplitDetailOpen)
            Color.clear
                .aspectRatio(wide ? 2.4 : 16.0 / 9.0, contentMode: .fit)
                .frame(maxWidth: wide ? .infinity : 500)
                .overlay {
                    TabView {
                        ForEach(posts, id: \.tid) { post in
                            TabRouteLink(value: PostRoute(tid: post.tid), highlightsSelection: false) {
                                page(post)
                            }
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .automatic))
                }
                .clipShape(.rect(cornerRadius: 16))
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
        }
    }

    private func page(_ post: Post) -> some View {
        Theme.placeholder
            .overlay {
                AsyncImage(url: URL(string: post.images.first ?? "")) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    if !post.label.isEmpty {
                        Text(post.label)
                            .font(.system(size: 10))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.red, in: .rect(cornerRadius: 3))
                    }
                    Text(post.title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.bottom, 28)
            }
            .clipped()
    }
}
