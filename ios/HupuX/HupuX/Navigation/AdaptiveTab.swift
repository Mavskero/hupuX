import SwiftUI

nonisolated enum TabLayout: Equatable, Sendable {
    case compact, portrait, split

    init(size: CGSize) {
        if size.width < 620 {
            self = .compact
        } else if size.width >= 740 && size.width > size.height {
            self = .split
        } else {
            self = .portrait
        }
    }

    func feedColumns(detailOpen: Bool = false) -> [GridItem] {
        if self == .portrait || (self == .split && !detailOpen) {
            return Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 2)
        }
        return [GridItem(.adaptive(minimum: 340), spacing: 10, alignment: .top)]
    }

    var feedColumns: [GridItem] {
        feedColumns(detailOpen: false)
    }

    /// 顶栏红色背景应延伸到的安全区边缘（有左侧 AppSidebar 时不越过左缘；右侧无分栏时铺到右缘系统侧栏底下）。
    func headerSafeAreaEdges(detailOpen: Bool) -> Edge.Set {
        switch self {
        case .compact:
            return [.top, .horizontal]
        case .portrait:
            return [.top, .trailing]
        case .split:
            return detailOpen ? .top : [.top, .trailing]
        }
    }
}

extension EnvironmentValues {
    @Entry var tabLayout: TabLayout = .compact
    @Entry var isSplitDetailOpen: Bool = false
    @Entry var revealTabList: (() -> Void)? = nil
    @Entry var closeSidebarDrawer: (() -> Void)? = nil
}

/// Keeps the same primary & detail stacks mounted cleanly across compact / portrait / split layouts.
/// In inner-screen landscape (`.split`), the right reading pane stays collapsed until a post/detail
/// is actually opened, letting the list (or entered zone) use the full width beside the sidebar.
struct AdaptiveTab<ListContent: View, SidebarContent: View>: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var measuredLayout: TabLayout?

    let tab: AppTab
    let prompt: LocalizedStringKey
    let symbol: String
    @ViewBuilder var list: (TabLayout) -> ListContent
    @ViewBuilder var sidebar: (Bool) -> SidebarContent

    var body: some View {
        GeometryReader { proxy in
            let layout = measuredLayout ?? TabLayout(size: proxy.size)
            let dockedSidebar = layout == .split && router.sidebarExpanded
            let sidebarWidth: CGFloat = dockedSidebar ? 204 : 68
            let detailOpen = layout == .split && router.hasDetail(tab)
            let listWidth = min(360, max(250, (proxy.size.width - sidebarWidth) * 0.38))

            HStack(spacing: 0) {
                if layout != .compact {
                    AppSidebar(expanded: dockedSidebar, toggle: toggleSidebar, content: sidebar)
                        .frame(width: sidebarWidth)
                        .accessibilityHidden(layout == .portrait && router.sidebarExpanded)
                }

                // 所有布局共用同一个主栏导航栈，只换它绑定的路径：内屏横屏分栏时是主栏路径（专区、话题），
                // 外屏和内屏竖屏是主栏 + 阅读栏合并的路径。这样折叠 / 展开 / 旋转时列表本身不会被重建，
                // 首页所在频道、专区和各列表的浏览位置都留在原处。
                NavigationStack(path: layout == .split ? router.primaryPath(for: tab) : router.combinedPath(for: tab)) {
                    list(layout)
                        .contentMargins(.bottom, layout == .portrait ? 110 : 0, for: .scrollContent)
                        .toolbarVisibility(.hidden, for: .navigationBar)
                        // 布局在这个标签不在屏幕上时变化（换屏、旋转），回来时 SwiftUI 不会再次隐藏导航栏，
                        // 顶上就多出一条空白、整页下移。根页面每次出现或换布局时都再确认一次。
                        .background(RootNavigationBarHider(layout: layout).frame(width: 0, height: 0).accessibilityHidden(true))
                        // The portrait drawer is modal, so the floating tab bar steps aside while it is open.
                        .toolbarVisibility(layout == .portrait && router.sidebarExpanded ? .hidden : .automatic, for: .tabBar)
                        .hupuDestinations()
                }
                .frame(width: detailOpen ? listWidth : nil)
                .frame(maxWidth: detailOpen ? listWidth : .infinity)
                // 左栏直接到位，不随分栏边界逐帧缩放（那样文字会一路换行、缩小）；到位那一下用短暂淡入盖住重排。
                .animation(nil, value: detailOpen)
                .keyframeAnimator(initialValue: 1.0, trigger: detailOpen) { content, opacity in
                    content.opacity(reduceMotion ? 1 : opacity)
                } keyframes: { _ in
                    LinearKeyframe(0.55, duration: 0.01)
                    CubicKeyframe(1.0, duration: 0.3)
                }

                if layout == .split, let detailRoot = router.detailRoot(for: tab) {
                    // 右侧阅读区从右边缘滑入、关闭时滑出；左栏的宽度变化不参与动画。
                    HStack(spacing: 0) {
                        Divider()
                        NavigationStack(path: router.detailSubPath(for: tab)) {
                            AppRouteView(route: detailRoot)
                                .id(detailRoot)
                                .hupuDestinations()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .background(Theme.appBg)
                    .transition(.move(edge: .trailing))
                    .zIndex(1)
                }
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.34), value: detailOpen)
            .overlay(alignment: .leading) {
                if layout == .portrait && router.sidebarExpanded {
                    ZStack(alignment: .leading) {
                        Button(action: toggleSidebar) {
                            Rectangle().fill(.black.opacity(0.32))
                                .ignoresSafeArea(.container)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭侧栏遮罩")

                        AppSidebar(expanded: true, toggle: toggleSidebar, content: sidebar)
                            .frame(width: 204)
                            .shadow(color: .black.opacity(0.22), radius: 16, x: 6)
                            .transition(.move(edge: .leading))
                    }
                }
            }
            .onChange(of: layout) { old, new in
                if old == .compact || new == .compact { router.sidebarExpanded = false }
            }
            .environment(\.revealTabList, layout == .portrait ? revealList : nil)
            .environment(\.closeSidebarDrawer, layout == .portrait ? closeDrawer : nil)
            .environment(\.tabLayout, layout)
            .environment(\.isSplitDetailOpen, detailOpen)
        }
        .background {
            Color.clear
                .onGeometryChange(for: TabLayout.self) { TabLayout(size: $0.size) } action: { newLayout in
                    if let measuredLayout, measuredLayout != newLayout {
                        LayoutHandoff.shared.noteLayoutChange()
                    }
                    // 换布局时页面在两种导航结构之间搬家，不做转场动画，直接到位。
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { measuredLayout = newLayout }
                }
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .background(Theme.appBg.ignoresSafeArea())
    }

    private func revealList() {
        if router.canPop(tab) { router.popToRoot(tab) }
        closeDrawer()
    }

    private func closeDrawer() {
        if router.sidebarExpanded { toggleSidebar() }
    }

    private func toggleSidebar() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            router.sidebarExpanded.toggle()
        }
    }
}

struct TabRouteLink<Route: AppRoutable, Label: View>: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.tabLayout) private var layout
    @Environment(\.isSplitDetailOpen) private var isSplitDetailOpen
    let value: Route
    /// Off for secondary entry points, such as the carousel, that repeat an item already in the list.
    var highlightsSelection = true
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button {
            router.show(value)
        } label: {
            label()
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.red, lineWidth: 2)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Only the split layout with an open detail pane shows the list and the detail side by side.
    private var isSelected: Bool {
        highlightsSelection
            && layout == .split
            && isSplitDetailOpen
            && router.selectedDetailRoute(for: router.selectedTab) == value.appRoute
    }
}

private struct AppSidebar<Content: View>: View {
    let expanded: Bool
    let toggle: () -> Void
    @ViewBuilder var content: (Bool) -> Content

    var body: some View {
        VStack(spacing: 8) {
            Button(action: toggle) {
                Image(systemName: "sidebar.left")
                    .font(.title3)
                    .frame(minWidth: 44, minHeight: 44)
                    .padding(.leading, expanded ? 8 : 0)
                    .frame(maxWidth: .infinity, alignment: expanded ? .leading : .center)
                    .contentShape(.rect)
            }
            .accessibilityLabel(expanded ? "收起侧栏" : "展开侧栏")

            ScrollView {
                VStack(spacing: 5) {
                    content(expanded)
                }
                .padding(.horizontal, 5)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebarColor, ignoresSafeAreaEdges: [.top, .bottom, .leading])
    }
}

struct SidebarRow<Icon: View>: View {
    @Environment(\.revealTabList) private var revealTabList
    @Environment(\.closeSidebarDrawer) private var closeSidebarDrawer
    var title: String
    var expanded: Bool
    // Command rows leave this nil. Section rows reveal the list when selected.
    var selected: Bool? = nil
    /// 竖屏模式下点击时是否重置当前 Tab 导航栈；导航到具体专区的固定项应设为 false，只收起抽屉。
    var resetsStack: Bool = true
    /// 仅展示图标/Logo，隐藏文字标题（用于发现侧栏已固定专区）。
    var iconOnly: Bool = false
    var count: Int? = nil
    var color: Color? = nil
    var action: () -> Void
    var iconView: Icon

    init(
        title: String,
        expanded: Bool,
        selected: Bool? = nil,
        resetsStack: Bool = true,
        iconOnly: Bool = false,
        count: Int? = nil,
        color: Color? = nil,
        action: @escaping () -> Void,
        @ViewBuilder iconView: () -> Icon
    ) {
        self.title = title
        self.expanded = expanded
        self.selected = selected
        self.resetsStack = resetsStack
        self.iconOnly = iconOnly
        self.count = count
        self.color = color
        self.action = action
        self.iconView = iconView()
    }

    var body: some View {
        Button {
            action()
            if selected != nil {
                if resetsStack {
                    revealTabList?()
                } else {
                    closeSidebarDrawer?()
                }
            } else {
                closeSidebarDrawer?()
            }
        } label: {
            if iconOnly {
                HStack(spacing: 0) {
                    if expanded {
                        iconView
                            .padding(.leading, 10)
                        Spacer(minLength: 0)
                    } else {
                        iconView
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(selection)
                .contentShape(.rect)
            } else if expanded {
                HStack(spacing: 10) {
                    rowIcon
                    Text(title).font(.subheadline).lineLimit(1)
                    Spacer(minLength: 0)
                    if let count {
                        Text(count.formatted()).font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(selection)
                .contentShape(.rect)
            } else {
                VStack(spacing: 3) {
                    rowIcon
                    Text(title)
                        .font(.system(size: 10.5))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(selection)
                .contentShape(.rect)
            }
        }
        .accessibilityLabel(title)
        .accessibilityValue(count.map { $0.formatted() } ?? "")
        .accessibilityAddTraits(selected == true ? .isSelected : [])
    }

    private var selection: some View {
        RoundedRectangle(cornerRadius: 10).fill(.white.opacity(selected == true ? 0.2 : 0))
    }

    private var rowIcon: some View {
        ZStack(alignment: .topTrailing) {
            iconView
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 24, height: 24)
                .background {
                    if let color {
                        RoundedRectangle(cornerRadius: 5).fill(color)
                    }
                }
            if !expanded, let count, count > 0 {
                Circle()
                    .fill(.white)
                    .frame(width: 6, height: 6)
                    .offset(x: 2, y: -2)
            }
        }
    }
}

extension SidebarRow where Icon == Image {
    init(
        title: String,
        icon: String,
        expanded: Bool,
        selected: Bool? = nil,
        resetsStack: Bool = true,
        count: Int? = nil,
        color: Color? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            title: title,
            expanded: expanded,
            selected: selected,
            resetsStack: resetsStack,
            count: count,
            color: color,
            action: action
        ) {
            Image(systemName: icon)
        }
    }
}

extension View {
    func readableDetail() -> some View {
        frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    func hupuStatusBar(lightContent: Bool) -> some View {
        if #available(iOS 27.0, *) {
            toolbarColorScheme(lightContent ? .dark : .light, for: .statusBar)
        } else {
            self
        }
    }

    func detailTabBarVisibility() -> some View {
        modifier(DetailTabBarVisibility())
    }
}

private struct DetailTabBarVisibility: ViewModifier {
    @Environment(\.tabLayout) private var layout

    func body(content: Content) -> some View {
        content.toolbarVisibility(visibility, for: .tabBar)
    }

    private var visibility: Visibility {
        if #available(iOS 27.1, *), layout != .portrait { return .automatic }
        return .hidden
    }
}

extension ToolbarContent {
    @ToolbarContentBuilder
    func staysInTopBar() -> some ToolbarContent {
        if #available(iOS 27.1, *) {
            axisBehavior(.horizontalOnly)
        } else {
            self
        }
    }
}

extension Sequence {
    func unique<Key: Hashable>(by key: (Element) -> Key) -> [Element] {
        var seen: Set<Key> = []
        return filter { seen.insert(key($0)).inserted }
    }
}

/// Keeps the navigation bar hidden on a tab's root list.
///
/// `.toolbarVisibility(.hidden, for: .navigationBar)` is only pushed to UIKit when SwiftUI updates the
/// stack. If the layout changes while the tab is off screen (fold, unfold, rotation), the bar comes back
/// when the tab is shown again and the whole page sits one bar lower under a blank strip. This view sits
/// in the root page and hides the bar again whenever that page is on screen at the top of its stack.
private struct RootNavigationBarHider: UIViewRepresentable {
    let layout: TabLayout

    func makeUIView(context: Context) -> HiderView { HiderView() }

    func updateUIView(_ view: HiderView, context: Context) {
        view.enforceSoon()
    }

    final class HiderView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            enforceSoon()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            enforce()
        }

        func enforceSoon() {
            enforce()
            DispatchQueue.main.async { [weak self] in self?.enforce() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.enforce() }
        }

        private func enforce() {
            guard window != nil,
                  let page = owningViewController,
                  let nav = page.navigationController,
                  !nav.isNavigationBarHidden,
                  nav.transitionCoordinator == nil,
                  let root = nav.viewControllers.first,
                  nav.topViewController === root,
                  page === root || page.isDescendant(of: root)
            else { return }
            nav.setNavigationBarHidden(true, animated: false)
        }

        private var owningViewController: UIViewController? {
            var responder: UIResponder? = self
            while let next = responder?.next {
                if let vc = next as? UIViewController { return vc }
                responder = next
            }
            return nil
        }
    }
}

private extension UIViewController {
    func isDescendant(of ancestor: UIViewController) -> Bool {
        var current = parent
        while let vc = current {
            if vc === ancestor { return true }
            current = vc.parent
        }
        return false
    }
}
