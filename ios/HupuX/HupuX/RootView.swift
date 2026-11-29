import SwiftUI

struct RootView: View {
    @State private var router = AppRouter()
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
        }
        .background(Theme.appBg.ignoresSafeArea())
        .tint(Theme.red)
        .environment(router)
        .preferredColorScheme(ThemeSettings.shared.amoled ? .dark : .light)
        .task(id: session.isLoggedIn) { await session.refreshUnreadCount() }
        .onChange(of: scenePhase) {
            if scenePhase == .active { Task { await session.refreshUnreadCount() } }
        }
        .onChange(of: router.selectedTab) {
            if router.selectedTab == .profile { Task { await session.refreshUnreadCount() } }
        }
    }
}
