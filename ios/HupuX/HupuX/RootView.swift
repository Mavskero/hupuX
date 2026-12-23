import SwiftUI

struct RootView: View {
    @State private var router = AppRouter.shared
    @State private var layout: TabLayout = .compact
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var session = Session.shared

    var body: some View {
        TabView(selection: tabSelection) {
            Tab("首页", systemImage: "house", value: .home) { HomeView() }
            Tab("发现", systemImage: "square.grid.2x2", value: .discover) { ZoneListView() }
            Tab("评分", systemImage: "star", value: .score) { ScoreView() }
            // 底栏 / 右侧栏的按钮一律不显示角标；未读消息数只在「我的」页里的消息入口显示。
            Tab("我的", systemImage: "person", value: .profile) { ProfileView() }
            Tab(value: .search, role: .search) { SearchView() } label: {
                Label("搜索", systemImage: "magnifyingglass")
            }
            .tabPlacement(.pinned)
        }
        .tabViewStyle(.tabBarOnly)
        .tabViewSearchActivation(.searchTabSelection)
        .background {
            Color.clear
                .onGeometryChange(for: TabLayout.self) { TabLayout(size: $0.size) } action: { layout = $0 }
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .background(Theme.appBg.ignoresSafeArea())
        .tint(Theme.red)
        .environment(router)
        .dynamicTypeSize(FontSettings.shared.dynamicTypeSize)
        .preferredColorScheme(ThemeSettings.shared.amoled ? .dark : .light)
        .hupuStatusBar(lightContent: ThemeSettings.shared.amoled || statusOnBrand)
        .task(id: session.isLoggedIn) { await session.refreshUnreadCount() }
        .onChange(of: scenePhase) {
            if scenePhase == .active { Task { await session.refreshUnreadCount() } }
        }
        .onChange(of: router.selectedTab) {
            if router.selectedTab == .profile { Task { await session.refreshUnreadCount() } }
        }
        .background(EdgeBackInstaller().frame(width: 0, height: 0).accessibilityHidden(true))
        .onChange(of: edgeBackState, initial: true) { updateEdgeBackRoot() }
    }

    /// Tab changes go through the vertical push between pages (see `TabSwitchTransition`).
    private var tabSelection: Binding<AppTab> {
        let router = router
        let reduceMotion = reduceMotion
        return Binding {
            router.selectedTab
        } set: { tab in
            TabSwitchTransition.perform(from: router.selectedTab, to: tab, reduceMotion: reduceMotion) {
                router.selectedTab = tab
            }
        }
    }

    /// What Android-style Back does at the root depends on these.
    private var edgeBackState: [AnyHashable] {
        [
            router.selectedTab,
            layout == .split,
            layout == .portrait && router.sidebarExpanded,
            router.hasDetail(router.selectedTab),
            router.combinedPath(for: router.selectedTab).wrappedValue
        ]
    }

    private func updateEdgeBackRoot() {
        let router = router
        WindowEdgeBack.navigationChanged()
        // The app moved somewhere (another tab, a page opened or closed): a swipe after this
        // is a new Back, never the second swipe of "再滑一次退出".
        EdgeBackRoot.disarmExit()
        EdgeBackRoot.goHome = router.selectedTab == .home ? nil : {
            router.sidebarExpanded = false
            TabSwitchTransition.perform(from: router.selectedTab, to: .home, reduceMotion: reduceMotion) {
                router.selectedTab = .home
            }
        }
        EdgeBackRoot.refreshHome = {
            router.homeBackRefresh += 1
            // After HomeView has dropped its remembered position.
            DispatchQueue.main.async { EdgeBackScroll.scrollMainListToTop() }
        }
        EdgeBackRoot.closeDrawer = layout == .portrait && router.sidebarExpanded ? {
            withAnimation(.easeInOut(duration: 0.22)) { router.sidebarExpanded = false }
        } : nil
        let tab = router.selectedTab
        EdgeBackRoot.closeDetail = layout == .split && router.hasDetail(tab) ? {
            router.closeDetail(tab)
        } : nil
    }

    /// Only inner portrait puts the status items over the red header. On the outer screen they sit in the
    /// system strip, which the tab content does not extend under, so they need the default dark style there.
    private var statusOnBrand: Bool {
        guard !router.canPop, layout == .portrait else { return false }
        switch router.selectedTab {
        case .discover, .score, .search: return true
        case .home: return false
        case .profile: return session.isLoggedIn
        }
    }
}
