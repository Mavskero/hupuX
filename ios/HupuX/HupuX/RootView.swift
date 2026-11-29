import SwiftUI

struct RootView: View {
    @State private var router = AppRouter()
    @State private var layout: TabLayout = .compact
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var session = Session.shared

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.selectedTab) {
            Tab("首页", systemImage: "house", value: .home) { HomeView() }
            Tab("发现", systemImage: "square.grid.2x2", value: .discover) { ZoneListView() }
            Tab("评分", systemImage: "star", value: .score) { ScoreView() }
            Tab("我的", systemImage: "person", value: .profile) { ProfileView() }
                .badge(session.unreadCount)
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
        .preferredColorScheme(ThemeSettings.shared.amoled ? .dark : .light)
        .hupuStatusBar(lightContent: ThemeSettings.shared.amoled || statusOnBrand)
        .task(id: session.isLoggedIn) { await session.refreshUnreadCount() }
        .onChange(of: scenePhase) {
            if scenePhase == .active { Task { await session.refreshUnreadCount() } }
        }
        .onChange(of: router.selectedTab) {
            if router.selectedTab == .profile { Task { await session.refreshUnreadCount() } }
        }
    }

    private var statusOnBrand: Bool {
        guard !router.canPop, layout != .split else { return false }
        switch router.selectedTab {
        case .home: return true
        case .discover, .score, .search: return layout == .portrait
        case .profile: return layout == .portrait && session.isLoggedIn
        }
    }
}
