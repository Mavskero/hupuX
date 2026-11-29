import SwiftUI

enum AppTab: Hashable, CaseIterable {
    case home, discover, score, search, profile
}

@Observable
final class AppRouter {
    var selectedTab: AppTab = .home
    var sidebarExpanded = false
    var followedZonesVersion = 0
    private var paths = Dictionary(uniqueKeysWithValues: AppTab.allCases.map { ($0, NavigationPath()) })

    var canPop: Bool { canPop(selectedTab) }

    func canPop(_ tab: AppTab) -> Bool {
        !paths[tab, default: NavigationPath()].isEmpty
    }

    func path(for tab: AppTab) -> Binding<NavigationPath> {
        Binding {
            self.paths[tab, default: NavigationPath()]
        } set: { path in
            self.paths[tab] = path
        }
    }

    func push<Route: Hashable>(_ route: Route, on tab: AppTab? = nil) {
        paths[tab ?? selectedTab, default: NavigationPath()].append(route)
    }

    func show<Route: Hashable>(_ route: Route) {
        var path = NavigationPath()
        path.append(route)
        paths[selectedTab] = path
    }

    func pop() {
        guard canPop else { return }
        paths[selectedTab]?.removeLast()
    }

    func popToRoot(_ tab: AppTab) {
        paths[tab] = NavigationPath()
    }
}
