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
    @State private var tabDragOffset: CGFloat = 0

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

    private var sportsLeague: SportsLeague? {
        if let target = TeamZoneService.target(for: topicId) {
            return SportsLeague(rawValue: target.league)
        }
        return SportsLeague.forZone(topicId, name: resolvedName)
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

                    if activeTab == .forum, let league = sportsLeague {
                        ZoneLeagueLinks(league: league)
                            .splitColumnWidth(inset: 14)
                    }

                    tabContent
                        .offset(x: tabDragOffset)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .splitCardScrollContent()
        }
        .clipped()
        .hupuRefreshable { await refreshAll() }
        .background(Theme.appBg)
        .background {
            ZoneTabSwipe(tabs: availableTabs, selection: $activeTab, offset: $tabDragOffset)
        }
        .disableContentPopGesture(availableTabs.count > 1)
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

// 发现分类和球队专区共用方向判定与切页阈值。手势挂在静止的滚动区域，只有列表内容跟手移动。
struct ZoneTabSwipe<Tab: Equatable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let tabs: [Tab]
    @Binding var selection: Tab
    @Binding var offset: CGFloat

    var body: some View {
        ZoneTabSwipeInstaller(
            isEnabled: tabs.count > 1,
            onChanged: handleTabSwipeChanged,
            onEnded: handleTabSwipeEnded,
            onCancel: { withAnimation(.smooth(duration: 0.2)) { offset = 0 } }
        )
        .accessibilityHidden(true)
    }

    private func handleTabSwipeChanged(dx: CGFloat, width: CGFloat) {
        guard let idx = tabs.firstIndex(of: selection), tabs.count > 1 else { return }
        let hasNeighbor = (dx < 0 && idx < tabs.count - 1) || (dx > 0 && idx > 0)
        // 有相邻分区时近似 1:1 跟手，首尾边界处柔和橡皮筋回弹
        let damped = hasNeighbor ? dx * 0.85 : dx * 0.22
        let maxTravel = max(120, width * 0.6)
        offset = min(maxTravel, max(-maxTravel, damped))
    }

    private func handleTabSwipeEnded(dx: CGFloat, velocityX: CGFloat, width: CGFloat) {
        guard let idx = tabs.firstIndex(of: selection), tabs.count > 1 else {
            withAnimation(.smooth(duration: 0.18)) { offset = 0 }
            return
        }
        // UIPanGestureRecognizer 触发前已经走过约 8~10pt 死区，所以这里阈值放低以匹配真实拇指轻滑
        let threshold = min(44, max(24, width * 0.11))
        let goNext = (dx <= -threshold && velocityX < 200) || (dx < -8 && velocityX <= -200)
        let goPrev = (dx >= threshold && velocityX > -200) || (dx > 8 && velocityX >= 200)

        if goNext, idx < tabs.count - 1 {
            commitTabSwitch(to: tabs[idx + 1], incomingFromRight: true, width: width)
        } else if goPrev, idx > 0 {
            commitTabSwitch(to: tabs[idx - 1], incomingFromRight: false, width: width)
        } else {
            withAnimation(.smooth(duration: 0.2)) { offset = 0 }
        }
    }

    private func commitTabSwitch(to next: Tab, incomingFromRight: Bool, width: CGFloat) {
        withAnimation(.easeInOut(duration: 0.18)) {
            selection = next
        }
        if reduceMotion {
            offset = 0
            return
        }
        let slideIn = min(width * 0.28, 120)
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            offset = incomingFromRight ? slideIn : -slideIn
        }
        withAnimation(.smooth(duration: 0.22)) {
            offset = 0
        }
    }
}

// MARK: - 专区内容区左右滑动切 Tab 手势（避让边缘侧滑返回与内部横向表格）

private struct ZoneTabSwipeInstaller: UIViewRepresentable {
    let isEnabled: Bool
    let onChanged: (CGFloat, CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat, CGFloat) -> Void
    let onCancel: () -> Void

    func makeUIView(context: Context) -> HostProbeView {
        let v = HostProbeView()
        v.update(isEnabled: isEnabled, onChanged: onChanged, onEnded: onEnded, onCancel: onCancel)
        return v
    }

    func updateUIView(_ view: HostProbeView, context: Context) {
        view.update(isEnabled: isEnabled, onChanged: onChanged, onEnded: onEnded, onCancel: onCancel)
    }

    static func dismantleUIView(_ view: HostProbeView, coordinator: ()) {
        view.detach()
    }

    final class HostProbeView: UIView, UIGestureRecognizerDelegate {
        private var swipeEnabled = false
        private var onChanged: ((CGFloat, CGFloat) -> Void)?
        private var onEnded: ((CGFloat, CGFloat, CGFloat) -> Void)?
        private var onCancel: (() -> Void)?

        private weak var hostView: UIView?
        private weak var ownerVC: UIViewController?
        private weak var startTouchView: UIView?
        private lazy var pan: UIPanGestureRecognizer = {
            let p = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            p.delegate = self
            p.maximumNumberOfTouches = 1
            p.cancelsTouchesInView = true
            p.delaysTouchesBegan = false
            p.delaysTouchesEnded = false
            return p
        }()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func update(
            isEnabled: Bool,
            onChanged: @escaping (CGFloat, CGFloat) -> Void,
            onEnded: @escaping (CGFloat, CGFloat, CGFloat) -> Void,
            onCancel: @escaping () -> Void
        ) {
            self.swipeEnabled = isEnabled
            self.onChanged = onChanged
            self.onEnded = onEnded
            self.onCancel = onCancel
            pan.isEnabled = isEnabled
            attachIfNeeded()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                attachIfNeeded()
                DispatchQueue.main.async { [weak self] in self?.attachIfNeeded() }
            } else {
                detach()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if hostView == nil, window != nil {
                attachIfNeeded()
            }
        }

        private func attachIfNeeded() {
            guard window != nil else { return }
            var responder: UIResponder? = next
            var foundVC: UIViewController?
            while let current = responder {
                if let vc = current as? UIViewController,
                   let view = vc.viewIfLoaded,
                   isDescendant(of: view) {
                    foundVC = vc
                    if hostView !== view {
                        hostView?.removeGestureRecognizer(pan)
                        hostView = view
                        view.addGestureRecognizer(pan)
                    }
                    break
                }
                responder = current.next
            }
            ownerVC = foundVC
        }

        func detach() {
            hostView?.removeGestureRecognizer(pan)
            hostView = nil
            ownerVC = nil
            startTouchView = nil
        }

        @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let host = hostView else { return }
            let width = max(1, bounds.width > 1 ? bounds.width : host.bounds.width)
            let dx = gesture.translation(in: host).x
            switch gesture.state {
            case .began, .changed:
                onChanged?(dx, width)
            case .ended:
                let vx = gesture.velocity(in: host).x
                onEnded?(dx, vx, width)
            case .cancelled, .failed:
                onCancel?()
            default:
                break
            }
        }

        private var isActiveTopPage: Bool {
            guard let vc = ownerVC else { return true }
            if vc.presentedViewController != nil { return false }
            guard let nav = vc.navigationController, let top = nav.topViewController else { return true }
            var current: UIViewController? = vc
            while let c = current {
                if c === top { return true }
                current = c.parent
            }
            return false
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard swipeEnabled, window != nil, !isHidden, alpha > 0.01, isActiveTopPage else { return false }
            let local = touch.location(in: self)
            guard bounds.contains(local) else { return false }

            // 左右屏幕边缘侧滑热区完全交给 EdgeBackPan / 系统左侧边缘返回，绝不抢占。
            if let win = window {
                let pt = touch.location(in: win)
                if EdgeBackPreferences.enabled {
                    let screen = EdgeBackScreen.of(win)
                    if EdgeBackPolicy.direction(
                        x: pt.x - win.bounds.minX,
                        width: win.bounds.width,
                        left: EdgeBackPreferences.width(screen, .left),
                        right: EdgeBackPreferences.width(screen, .right),
                        sides: EdgeBackPreferences.sides
                    ) != nil {
                        return false
                    }
                } else if pt.x - win.bounds.minX <= 24 {
                    return false
                }
            }

            // 不抢分段选择器（常规赛/季后赛等）和系统跟踪控件的拖动。
            var cur = touch.view
            while let v = cur {
                if v is UISegmentedControl || v is UISlider || v is UISwitch || v is UITextInput {
                    return false
                }
                cur = v.superview
            }

            startTouchView = touch.view
            return true
        }

        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === pan else {
                return super.gestureRecognizerShouldBegin(gestureRecognizer)
            }
            guard let host = hostView else { return false }
            let t = pan.translation(in: host)
            let v = pan.velocity(in: host)
            // 必须用同一量纲（都用位移或都用速度）判断方向，切不可混用 t.x 与 v.y。
            // 约 41° 横向判定角（|dx| > |dy| * 1.15）：兼容真实拇指弧线横滑，同时不误抢竖向滑屏。
            let useTranslation = hypot(t.x, t.y) > 2
            let dx = useTranslation ? t.x : v.x
            let dy = useTranslation ? t.y : v.y
            guard abs(dx) > abs(dy) * 1.15, abs(dx) > 0.5 else { return false }

            // 内部存在真正可横向滚动的表格/标签条（如薪资表、历年球队数据、排序胶囊）时，
            // 只要该横滚区朝当前方向还能继续滚，优先让表格滚；滚到头后再滑即可切换 Tab。
            var cur = startTouchView
            while let v = cur, v !== host {
                if let scroll = v as? UIScrollView,
                   scroll.isScrollEnabled,
                   !scroll.alwaysBounceVertical,
                   scroll.contentSize.width > scroll.bounds.width + 2 {
                    let inset = scroll.adjustedContentInset
                    let minX = -inset.left
                    let maxX = max(minX, scroll.contentSize.width - scroll.bounds.width + inset.right)
                    if dx < 0, scroll.contentOffset.x < maxX - 2 { return false }
                    if dx > 0, scroll.contentOffset.x > minX + 2 { return false }
                }
                cur = v.superview
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // 系统左侧边缘返回始终优先于切 Tab。
            if let nav = ownerVC?.navigationController,
               otherGestureRecognizer === nav.interactivePopGestureRecognizer {
                return true
            }
            return false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // 竖向 ScrollView 让水平切 Tab 先判定方向：
            // 竖滑会立刻 fail 本手势（不阻挡上划 / 连续上划）；横滑时本手势胜出并阻止竖向列表抖动。
            guard let host = hostView,
                  let scroll = otherGestureRecognizer.view as? UIScrollView,
                  otherGestureRecognizer === scroll.panGestureRecognizer,
                  scroll.isDescendant(of: host),
                  (scroll.alwaysBounceVertical || scroll.contentSize.width <= scroll.bounds.width + 2) else {
                return false
            }
            return true
        }
    }
}
