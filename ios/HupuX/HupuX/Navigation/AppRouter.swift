import SwiftUI

enum AppTab: Hashable, CaseIterable {
    case home, discover, score, search, profile
}

@Observable
final class AppRouter {
    /// One router for the app's life: if the system rebuilds the window (moving between the
    /// iPhone Duo's screens), the open tab, pages and posts are still where they were.
    static let shared = AppRouter()

    var selectedTab: AppTab = .home
    var sidebarExpanded = false
    var followedZonesVersion = 0
    /// Bumped by Android-style Back at the root of 首页: refresh the feed.
    var homeBackRefresh = 0

    /// 主栏导航栈（存放专区、话题等列表容器）：内屏未打开帖子时占满全宽，不提前分屏。
    private var primaryStacks = Dictionary(uniqueKeysWithValues: AppTab.allCases.map { ($0, [AppRoute]()) })
    /// 右侧阅读栏导航栈（存放帖子、比赛详情、设置等）：保留已打开帖子历史，右侧侧滑可逐篇回退。
    private var detailStorage = Dictionary(uniqueKeysWithValues: AppTab.allCases.map { ($0, [AppRoute]()) })

    /// Every change goes through here so the list beside the reading pane knows which card to keep in place
    /// when the pane opens or closes (see `SplitCardGrid`).
    private var detailStacks: [AppTab: [AppRoute]] {
        get { detailStorage }
        set {
            if let tab = AppTab.allCases.first(where: { (detailStorage[$0] ?? []).isEmpty != (newValue[$0] ?? []).isEmpty }) {
                let opening = !(newValue[tab] ?? []).isEmpty
                // Closing widens the list column at once (see AdaptiveTab); its bar fades to the new layout.
                if !opening { ListColumnBarCrossfade.run(tab: tab) }
                SplitPaneToggle.selection = Self.listSelection(in: opening ? newValue[tab] ?? [] : detailStorage[tab] ?? [])
            }
            detailStorage = newValue
        }
    }

    var canPop: Bool { canPop(selectedTab) }

    func canPop(_ tab: AppTab) -> Bool {
        !(primaryStacks[tab] ?? []).isEmpty || !(detailStacks[tab] ?? []).isEmpty
    }

    func hasDetail(_ tab: AppTab) -> Bool {
        !(detailStacks[tab] ?? []).isEmpty
    }

    func detailRoot(for tab: AppTab) -> AppRoute? {
        detailStacks[tab]?.first
    }

    /// 左侧列表高亮用的当前详情路由。
    func selectedDetailRoute(for tab: AppTab) -> AppRoute? {
        Self.listSelection(in: detailStacks[tab] ?? [])
    }

    private static func listSelection(in stack: [AppRoute]) -> AppRoute? {
        stack.last(where: \.isListSelectableDetail) ?? stack.last
    }

    /// 发现/专区页当前位于哪个具体专区（nil 表示位于「全部专区」列表根部）。
    func currentPrimaryZoneId(for tab: AppTab) -> Int32? {
        guard let last = primaryStacks[tab]?.last, case .zone(let zone) = last else { return nil }
        return zone.topicId
    }

    /// 内屏分栏：左侧主栏的 NavigationStack 绑定（专区/话题）。
    func primaryPath(for tab: AppTab) -> Binding<[AppRoute]> {
        Binding {
            self.primaryStacks[tab] ?? []
        } set: { newValue in
            let oldCount = self.primaryStacks[tab]?.count ?? 0
            self.primaryStacks[tab] = newValue
            // 若在主栏退回上一级（例如退出专区回到全部专区），同步关闭右侧阅读栏。
            if newValue.count < oldCount {
                self.detailStacks[tab] = []
            }
        }
    }

    /// 内屏分栏：右侧阅读栏除根页面外的子栈绑定（用于支持右侧侧滑回到上一篇打开的帖子/楼中楼）。
    func detailSubPath(for tab: AppTab) -> Binding<[AppRoute]> {
        Binding {
            let stack = self.detailStacks[tab] ?? []
            return stack.count > 1 ? Array(stack.dropFirst()) : []
        } set: { newSub in
            guard let root = self.detailStacks[tab]?.first else {
                self.detailStacks[tab] = newSub
                return
            }
            self.detailStacks[tab] = [root] + newSub
        }
    }

    /// 外屏 / 内屏竖屏单栏：将主栏与阅读栏合并为单一 NavigationStack，旋转与折叠无缝衔接。
    func combinedPath(for tab: AppTab) -> Binding<[AppRoute]> {
        Binding {
            (self.primaryStacks[tab] ?? []) + (self.detailStacks[tab] ?? [])
        } set: { newValue in
            let primary = Array(newValue.prefix(while: \.isPrimaryContainer))
            let detail = Array(newValue.dropFirst(primary.count))
            self.primaryStacks[tab] = primary
            self.detailStacks[tab] = detail
        }
    }

    /// 从列表/卡片点击打开目标：
    /// - 容器页（专区、话题）：进入主栏（不展开右侧分栏），并收起旧阅读栏；
    /// - 详情页（帖子、比赛、设置等）：压入右侧阅读栏历史栈，支持右侧侧滑回到上一篇帖子。
    func show<Route: AppRoutable>(_ route: Route, on tab: AppTab? = nil) {
        let targetTab = tab ?? selectedTab
        let appRoute = route.appRoute
        if appRoute.isPrimaryContainer {
            detailStacks[targetTab] = []
            primaryStacks[targetTab] = [appRoute]
            return
        }
        var stack = detailStacks[targetTab] ?? []
        // 从列表切新帖子时，先去掉上一篇帖子内部未关掉的楼中楼子层，保证右滑直接回到上一篇帖子。
        if case .post = appRoute {
            while let last = stack.last, case .subReplies = last {
                stack.removeLast()
            }
        }
        if stack.last == appRoute {
            detailStacks[targetTab] = stack
            return
        }
        stack.append(appRoute)
        detailStacks[targetTab] = stack
    }

    /// 页面内部继续深入跳转（如帖子内打开楼中楼、他人主页、球员评分条目等）。
    func push<Route: AppRoutable>(_ route: Route, on tab: AppTab? = nil) {
        let targetTab = tab ?? selectedTab
        let appRoute = route.appRoute
        if appRoute.isPrimaryContainer, (detailStacks[targetTab] ?? []).isEmpty {
            if primaryStacks[targetTab]?.last != appRoute {
                primaryStacks[targetTab, default: []].append(appRoute)
            }
        } else {
            if detailStacks[targetTab]?.last != appRoute {
                detailStacks[targetTab, default: []].append(appRoute)
            }
        }
    }

    /// 关闭右侧帖子阅读区（清空详情历史栈，保留左侧主栏所在页面/专区）。
    func closeDetail(_ tab: AppTab) {
        detailStacks[tab] = []
    }

    func pop(_ tab: AppTab? = nil) {
        let targetTab = tab ?? selectedTab
        if !(detailStacks[targetTab] ?? []).isEmpty {
            detailStacks[targetTab]?.removeLast()
        } else if !(primaryStacks[targetTab] ?? []).isEmpty {
            primaryStacks[targetTab]?.removeLast()
        }
    }

    func popToRoot(_ tab: AppTab) {
        detailStacks[tab] = []
        primaryStacks[tab] = []
    }
}
