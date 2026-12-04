import SwiftUI

enum AppTab: Hashable, CaseIterable {
    case home, discover, score, search, profile
}

@Observable
final class AppRouter {
    var selectedTab: AppTab = .home
    var sidebarExpanded = false
    var followedZonesVersion = 0
    /// Bumped by Android-style Back at the root of 首页: refresh the feed.
    var homeBackRefresh = 0
    private var paths = Dictionary(uniqueKeysWithValues: AppTab.allCases.map { ($0, NavigationPath()) })
    /// The list item whose detail is at the bottom of each tab's stack, for highlighting in the split list.
    private(set) var selection: [AppTab: AnyHashable] = [:]

    var canPop: Bool { canPop(selectedTab) }

    func canPop(_ tab: AppTab) -> Bool {
        !paths[tab, default: NavigationPath()].isEmpty
    }

    func path(for tab: AppTab) -> Binding<NavigationPath> {
        Binding {
            self.paths[tab, default: NavigationPath()]
        } set: { path in
            self.paths[tab] = path
            if path.isEmpty { self.selection[tab] = nil }
        }
    }

    func push<Route: Hashable>(_ route: Route, on tab: AppTab? = nil) {
        paths[tab ?? selectedTab, default: NavigationPath()].append(route)
    }

    func show<Route: Hashable>(_ route: Route) {
        var path = NavigationPath()
        path.append(route)
        paths[selectedTab] = path
        selection[selectedTab] = AnyHashable(route)
    }

    func pop() {
        guard canPop else { return }
        paths[selectedTab]?.removeLast()
        if paths[selectedTab]?.isEmpty ?? true { selection[selectedTab] = nil }
    }

    func popToRoot(_ tab: AppTab) {
        paths[tab] = NavigationPath()
        selection[tab] = nil
    }
}
