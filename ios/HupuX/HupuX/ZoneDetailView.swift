//
//  ZoneDetailView.swift
//  HupuX
//
//  专区详情：
//  - NBA / CBA 球队专区：官方色战绩排名头卡 + 近期赛程入口 + 7 分区栏（专区/资讯/赛程/球员/数据/薪资/资料）
//  - 普通专区：头部信息卡 + 最新回复/最新发布
//  - 支持可配置触发距离的下拉刷新、固定到发现侧栏、关注、Duo 内屏打开帖子时再分屏。
//

import SwiftUI
import Shared

struct ZoneDetailView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.tabLayout) private var layout
    @Environment(\.isSplitDetailOpen) private var isSplitDetailOpen

    let topicId: Int32
    let name: String

    @State private var detail: ZoneDetail?
    @State private var teamEntry: TeamEntryData?
    @State private var teamLoading = false
    @State private var activeTab: TeamZoneTab = .forum

    @State private var sort: ZoneSort = .reply
    // 两种排序各自一份列表和游标，来回切换不重复加载
    @State private var lists: [ZoneSort: [Post]] = [:]
    @State private var cursors: [ZoneSort: String] = [:]
    @State private var loadingSorts: Set<ZoneSort> = []
    @State private var loadingMore = false
    @State private var showNewPost = false
    @State private var isFollowed = false
    @State private var pinnedStore = PinnedZonesStore.shared

    /// What a layout change must not lose (see `LayoutHandoff`).
    private struct Handoff {
        var detail: ZoneDetail?
        var teamEntry: TeamEntryData?
        var activeTab: TeamZoneTab
        var sort: ZoneSort
        var lists: [ZoneSort: [Post]]
        var cursors: [ZoneSort: String]
        var isFollowed: Bool
    }

    init(topicId: Int32, name: String) {
        self.topicId = topicId
        self.name = name
        if let h = LayoutHandoff.shared.restore(Handoff.self, for: "zone.\(topicId)") {
            _detail = State(initialValue: h.detail)
            _teamEntry = State(initialValue: h.teamEntry)
            _activeTab = State(initialValue: h.activeTab)
            _sort = State(initialValue: h.sort)
            _lists = State(initialValue: h.lists)
            _cursors = State(initialValue: h.cursors)
            _isFollowed = State(initialValue: h.isFollowed)
        } else {
            // 进过的专区（以及首页预加载的主队专区）直接显示上次的战绩卡、下一场比赛和帖子，后台再悄悄刷新。
            let memo = ZoneMemo.shared
            _teamEntry = State(initialValue: memo.teamEntry(topicId))
            _detail = State(initialValue: memo.detail(topicId))
            if let page = memo.freshFirstPage(topicId) {
                _lists = State(initialValue: [.reply: page.posts])
                _cursors = State(initialValue: page.cursor.map { [.reply: $0] } ?? [:])
            }
        }
    }

    private var handoffTrigger: [AnyHashable] {
        [detail != nil, teamEntry != nil, activeTab, sort, lists.mapValues(\.count), cursors, isFollowed]
    }

    private func saveHandoff() {
        LayoutHandoff.shared.save(Handoff(
            detail: detail, teamEntry: teamEntry, activeTab: activeTab, sort: sort,
            lists: lists, cursors: cursors, isFollowed: isFollowed
        ), for: "zone.\(topicId)")
    }

    private var isTeamZone: Bool {
        TeamZoneService.target(for: topicId) != nil
    }

    private var availableTabs: [TeamZoneTab] {
        var tabs: [TeamZoneTab] = [.forum, .news, .schedule, .players, .stats]
        guard let entry = teamEntry else {
            // 分区栏是固定的：球队数据还没到时先按联赛摆出来，不等加载。
            guard let target = TeamZoneService.target(for: topicId) else { return [.forum] }
            if target.league == "nba" { tabs.append(.salary) }
            tabs.append(.info)
            return tabs
        }
        if entry.salary.hasContent || entry.isNBA {
            tabs.append(.salary)
        }
        tabs.append(.info)
        return tabs
    }

    private var isPinned: Bool {
        pinnedStore.isPinned(topicId)
    }

    private var resolvedName: String {
        if let n = detail?.name, !n.isEmpty { return n }
        return name
    }

    private var resolvedLogo: String {
        if let l = detail?.logo, !l.isEmpty { return l }
        if let l = teamEntry?.header.logoLink, !l.isEmpty { return l }
        return ""
    }

    private var gridColumns: [GridItem] {
        layout.cardColumns(detailOpen: isSplitDetailOpen)
    }

    var body: some View {
        ScrollView {
            VStack {
                // 外层只有几块（页头、卡片、底部状态），不用懒加载：开合阅读区时整页滑动，懒加载会把页头当成在屏幕外、不再画出来。
                VStack(spacing: 10) {
                    if let entry = teamEntry {
                        TeamZoneHeaderBanner(entry: entry, zoneDetail: detail)
                            .splitColumnWidth(inset: 14)
                        TeamZoneTabBar(tabs: availableTabs, selected: $activeTab)
                            .splitColumnWidth(inset: 14)
                    } else if let detail {
                        headerCard(detail)
                            .splitColumnWidth(inset: 14)
                        if isTeamZone {
                            TeamZoneTabBar(tabs: availableTabs, selected: $activeTab)
                                .splitColumnWidth(inset: 14)
                        }
                        if isTeamZone && teamLoading {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("正在加载球队战绩与资料…")
                                    .font(Theme.font(12))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                    } else if isTeamZone {
                        if teamLoading {
                            ProgressView("加载球队专区…")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        }
                        TeamZoneTabBar(tabs: availableTabs, selected: $activeTab)
                            .splitColumnWidth(inset: 14)
                    }

                    tabContent
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .splitCardScrollContent()
        }
        .hupuRefreshable { await refreshAll() }
        .background(Theme.appBg)
        .overlay(alignment: .bottomTrailing) {
            if activeTab == .forum && Deps.shared.cookieStorage.isLoggedIn {
                Button { showNewPost = true } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Theme.red)
                        .clipShape(Circle())
                        .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
                }
                .padding(20)
            }
        }
        .sheet(isPresented: $showNewPost) { NewPostView(topicId: topicId) }
        .navigationTitle(resolvedName)
        .navigationBarTitleDisplayMode(.inline)
        .detailTabBarVisibility()
        .toolbar {
            // 内屏横屏时栏宽一变，系统会把返回键在顶栏和右侧悬浮栏之间挪来挪去，标题也跟着从靠左跳到居中。
            // 标题固定放在正中，随左栏变宽变窄平滑移动。
            ToolbarItem(placement: .principal) {
                Text(resolvedName)
                    .font(.headline)
                    .lineLimit(1)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { togglePin() } label: {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isPinned ? Theme.red : Theme.textSecondary)
                }
                .tint(isPinned ? Theme.red : Theme.textSecondary)
                .accessibilityLabel(isPinned ? "取消固定到发现侧栏" : "固定到发现侧栏")
            }
            .staysInTopBar()

            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await toggleFollow() } } label: {
                    Text(isFollowed ? "已关注" : "关注")
                        .font(Theme.font(13, weight: .medium))
                        .foregroundStyle(isFollowed ? Theme.textSecondary : Theme.red)
                }
            }
            .staysInTopBar()
        }
        .task(id: topicId) {
            async let postsLoad: Void = loadInitialPostsIfNeeded()
            async let teamLoad: Void = loadInitialTeamIfNeeded()
            async let followLoad: Void = loadFollowState()
            _ = await (postsLoad, teamLoad, followLoad)
        }
        .onChange(of: handoffTrigger) { saveHandoff() }
    }

    @ViewBuilder
    private var tabContent: some View {
        if activeTab != .forum && teamEntry == nil {
            ProgressView().padding(.top, 40)
        }
        switch activeTab {
        case .forum:
            forumContent
        case .news:
            if let entry = teamEntry {
                TeamNewsTabContent(items: entry.news, columns: gridColumns)
            }
        case .schedule:
            if let entry = teamEntry {
                TeamScheduleTabContent(entry: entry, columns: gridColumns)
            }
        case .players:
            if let entry = teamEntry {
                TeamPlayersTabContent(
                    players: entry.players,
                    managers: entry.managers,
                    league: entry.league.uppercased(),
                    teamName: entry.header.name
                )
            }
        case .stats:
            if let entry = teamEntry {
                TeamStatsTabContent(entry: entry)
            }
        case .salary:
            if let entry = teamEntry {
                TeamSalaryTabContent(
                    salary: entry.salary,
                    league: entry.league.uppercased(),
                    teamName: entry.header.name
                )
            }
        case .info:
            if let entry = teamEntry {
                TeamInfoTabContent(entry: entry)
            }
        }
    }

    @ViewBuilder
    private var forumContent: some View {
        sortBar
            .splitColumnWidth(inset: 14)
        SplitCardGrid(
            items: posts,
            id: { idx, post in "\(idx)-\(post.tid)" },
            route: { PostRoute(tid: $0.tid).appRoute }
        ) { idx, post in
            TabRouteLink(value: PostRoute(tid: post.tid)) {
                PostRow(post: post)
            }
            .onAppear {
                if idx >= posts.count - 3 { Task { await loadMore() } }
            }
        }
        if loadingMore {
            ProgressView().padding()
        } else if loadingSorts.contains(sort) && posts.isEmpty {
            ProgressView().padding(.top, 40)
        }
    }

    private func togglePin() {
        let saved = SavedZone(topicId: topicId, topicName: resolvedName, topicLogo: resolvedLogo)
        withAnimation(.easeInOut(duration: 0.16)) {
            pinnedStore.toggle(saved)
        }
    }

    private func toggleFollow() async {
        let zone = Zone(
            topicId: topicId,
            topicName: resolvedName,
            topicLogo: resolvedLogo,
            count: "",
            cateId: 0
        )
        try? await Deps.shared.followedZonesRepository.toggle(zone: zone)
        isFollowed = (try? await Deps.shared.followedZonesRepository.isFollowed(topicId: topicId))?.boolValue ?? isFollowed
        router.followedZonesVersion += 1
    }

    private func headerCard(_ zone: ZoneDetail) -> some View {
        let bg = Color(hexString: zone.bgColor) ?? Theme.red
        return HStack(spacing: 12) {
            ZoneLogoView(url: zone.logo, size: 52, cornerRadius: 12)

            VStack(alignment: .leading, spacing: 4) {
                if !zone.desc.isEmpty {
                    Text(zone.desc)
                        .font(Theme.font(12))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(2)
                }
                HStack(spacing: 12) {
                    Text("帖子 \(zone.allThreadNum)").font(Theme.font(11)).foregroundStyle(.white.opacity(0.8))
                    Text("成员 \(zone.followedUserNum)").font(Theme.font(11)).foregroundStyle(.white.opacity(0.8))
                }
            }
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [bg, bg.opacity(0.85)], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var posts: [Post] { lists[sort] ?? [] }

    private var sortBar: some View {
        HStack(spacing: 8) {
            sortChip("最新回复", .reply)
            sortChip("最新发布", .post)
            Spacer(minLength: 4)
            if let zd = detail, isTeamZone, !isSplitDetailOpen {
                Text("帖子 \(zd.allThreadNum) · 成员 \(zd.followedUserNum)")
                    .font(Theme.font(11))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
        }
    }

    private func sortChip(_ label: String, _ value: ZoneSort) -> some View {
        let sel = sort == value
        return Text(label)
            .font(Theme.font(13, weight: sel ? .bold : .regular))
            .foregroundStyle(sel ? .white : Theme.textSecondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(sel ? Theme.red : Theme.cardBg)
            .clipShape(Capsule())
            .onTapGesture {
                guard sort != value else { return }
                sort = value
                if lists[value] == nil && !loadingSorts.contains(value) { Task { await loadFirst(value) } }
            }
    }

    /// 下拉刷新：专区帖与球队数据并行刷新。
    private func refreshAll() async {
        if activeTab == .forum {
            async let p: Void = loadFirst(sort)
            async let t: Void = refreshTeamIfApplicable()
            _ = await (p, t)
        } else if isTeamZone {
            await loadTeamEntry(force: true)
        }
    }

    private func loadInitialPostsIfNeeded() async {
        if lists[.reply] == nil { await loadFirst(.reply) }
    }

    private func loadInitialTeamIfNeeded() async {
        guard isTeamZone else { return }
        // 没有数据时正常加载；有缓存但已过时就后台刷新，页面照常显示旧数据。
        if teamEntry == nil || !ZoneMemo.shared.isTeamEntryFresh(topicId) {
            await loadTeamEntry(force: false)
        }
    }

    private func loadFollowState() async {
        isFollowed = (try? await Deps.shared.followedZonesRepository.isFollowed(topicId: topicId))?.boolValue ?? false
    }

    private func refreshTeamIfApplicable() async {
        if isTeamZone { await loadTeamEntry(force: true) }
    }

    private func loadTeamEntry(force: Bool) async {
        teamLoading = true
        if let fetched = try? await TeamZoneService.shared.fetch(topicId: topicId, forceRefresh: force) {
            teamEntry = fetched
            ZoneMemo.shared.store(fetched, for: topicId)
            if !fetched.header.logoLink.isEmpty {
                pinnedStore.updateMetadata(topicId: topicId, name: resolvedName, logo: resolvedLogo)
            }
        }
        teamLoading = false
    }

    /// 「最新回复」顺带拿专区信息；「最新发布」走桌面版，只有帖子
    private func loadFirst(_ s: ZoneSort) async {
        loadingSorts.insert(s)
        do {
            let page = try await Deps.shared.zoneRepository.getZonePosts(topicId: topicId, cursor: nil, sort: s)
            if s == .reply {
                detail = page.zoneDetail
                pinnedStore.updateMetadata(
                    topicId: topicId,
                    name: page.zoneDetail.name,
                    logo: page.zoneDetail.logo
                )
            }
            lists[s] = page.posts.unique(by: \.tid)
            cursors[s] = page.nextCursor
            if s == .reply {
                ZoneMemo.shared.storeFirstPage(topicId, detail: page.zoneDetail, posts: lists[s] ?? [], cursor: page.nextCursor)
            }
        } catch {}
        loadingSorts.remove(s)
    }

    private func loadMore() async {
        let s = sort
        guard !loadingMore, let c = cursors[s] else { return }
        loadingMore = true
        do {
            let page = try await Deps.shared.zoneRepository.getZonePosts(topicId: topicId, cursor: c, sort: s)
            let existing = Set((lists[s] ?? []).map(\.tid))
            lists[s, default: []] += page.posts.filter { !existing.contains($0.tid) }
            cursors[s] = page.nextCursor
        } catch {}
        loadingMore = false
    }
}
