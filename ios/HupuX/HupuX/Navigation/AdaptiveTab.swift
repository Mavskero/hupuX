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
        if self == .split {
            // 打开帖子后左栏正好是一列卡片宽（见 AdaptiveTab），卡片宽度不变，只是右列的卡片排进左列。
            return [GridItem(.flexible(), spacing: 10, alignment: .top)]
        }
        return [GridItem(.adaptive(minimum: 340), spacing: 10, alignment: .top)]
    }

    /// Feed lists pad their cards 14 pt from each side and keep 10 pt between the two columns.
    static let feedInset: CGFloat = 14
    static let feedSpacing: CGFloat = 10

    /// The width of a list that holds one card of a two-column list `width` wide, at the same size.
    static func singleColumnWidth(ofTwoColumn width: CGFloat) -> CGFloat {
        (width - 2 * feedInset - feedSpacing) / 2 + 2 * feedInset
    }

    var feedColumns: [GridItem] {
        feedColumns(detailOpen: false)
    }

    /// 顶栏红色背景应延伸到的安全区边缘（有左侧 AppSidebar 时不越过左缘；右侧无分栏时铺到右缘系统侧栏底下）。
    /// Opening and closing the reading pane: the sidebar, the list column and the pane move together.
    /// The cards inside the list never animate (they would fade out and back in, like a reload).
    static func splitAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.34)
    }

    func headerSafeAreaEdges(detailOpen: Bool) -> Edge.Set {
        switch self {
        case .compact:
            return [.top, .horizontal]
        case .portrait:
            return [.top, .trailing]
        case .split:
            // 打开帖子时侧栏收起，列表贴着屏幕左缘。
            return detailOpen ? [.top, .leading] : [.top, .trailing]
        }
    }
}

extension EnvironmentValues {
    @Entry var tabLayout: TabLayout = .compact
    @Entry var isSplitDetailOpen: Bool = false
    @Entry var ignoresTrailingInsetInListColumn: Bool = false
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
            // 打开帖子时侧栏收起，左栏正好留一列卡片的宽度：卡片大小不变，文字不重排，
            // 原来右列的卡片按顺序穿插进左列。
            let listWidth = TabLayout.singleColumnWidth(ofTwoColumn: proxy.size.width - sidebarWidth)

            let showsSidebar = layout != .compact && !detailOpen
            let columnWidth = detailOpen ? listWidth : max(0, proxy.size.width - (layout == .compact ? 0 : sidebarWidth))

            // 所有布局共用同一个主栏导航栈，只换它绑定的路径：内屏横屏分栏时是主栏路径（专区、话题），
            // 外屏和内屏竖屏是主栏 + 阅读栏合并的路径。这样折叠 / 展开 / 旋转时列表本身不会被重建，
            // 首页所在频道、专区和各列表的浏览位置都留在原处。
            NavigationStack(path: layout == .split ? router.primaryPath(for: tab) : router.combinedPath(for: tab)) {
                list(layout)
                    // 打开帖子时左栏不挨着屏幕右缘，但导航栈仍会把右缘悬浮标签栏那 84pt 安全区传给每一页，
                    // 列表就窄一截、卡片变窄重排。阅读区在右边，这时左栏不需要让出这块。
                    .ignoresSafeArea(.container, edges: detailOpen ? .trailing : [])
                    .contentMargins(.bottom, layout == .portrait ? 110 : 0, for: .scrollContent)
                    .toolbarVisibility(.hidden, for: .navigationBar)
                    // 布局在这个标签不在屏幕上时变化（换屏、旋转），回来时 SwiftUI 不会再次隐藏导航栏，
                    // 顶上就多出一条空白、整页下移。根页面每次出现或换布局时都再确认一次。
                    .background(RootNavigationBarHider(tab: tab, layout: layout).frame(width: 0, height: 0).accessibilityHidden(true))
                    // The portrait drawer is modal, so the floating tab bar steps aside while it is open.
                    .toolbarVisibility(layout == .portrait && router.sidebarExpanded ? .hidden : .automatic, for: .tabBar)
                    .hupuDestinations()
            }
            // 推进去的专区、话题页各自忽略右缘安全区（见 listColumnInsets）。
            .environment(\.ignoresTrailingInsetInListColumn, detailOpen)
            .frame(width: columnWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // 左栏的大小和位置一步到位：卡片宽度不变，只是两列并成一列（或拆回两列），不做逐帧缩放或淡入淡出，
            // 那样文字会一路重排、叠成一团，看起来像整栏刷新。
            .transaction(value: detailOpen) { $0.animation = nil }
            // 只有整栏的平移跟着侧栏一起动。
            .animation(TabLayout.splitAnimation(reduceMotion: reduceMotion)) { $0.offset(x: showsSidebar ? sidebarWidth : 0) }
            // 侧栏和阅读区浮在左栏两边，进出时不占左栏的布局，左栏的宽度不会被它们中途挤变。
            .overlay(alignment: .leading) {
                if showsSidebar {
                    AppSidebar(expanded: dockedSidebar, toggle: toggleSidebar, content: sidebar)
                        .frame(width: sidebarWidth)
                        .accessibilityHidden(layout == .portrait && router.sidebarExpanded)
                        // 打开帖子时侧栏滑走、左栏跟着平移；关闭时左栏连同宽度一步拆回两列，侧栏也直接回到原位，
                        // 不留一条等它滑进来的空白。
                        .transition(.asymmetric(insertion: .identity, removal: .move(edge: .leading)))
                }
            }
            .overlay(alignment: .trailing) {
                if layout == .split, let detailRoot = router.detailRoot(for: tab) {
                    // 右侧阅读区从右边缘滑入、关闭时滑出。
                    HStack(spacing: 0) {
                        Divider()
                        NavigationStack(path: router.detailSubPath(for: tab)) {
                            // 帖子页第一次构建要占主线程一会儿；先让阅读区底板滑出来，下一帧再放内容。
                            DeferredFirstFrame {
                                AppRouteView(route: detailRoot)
                                    .id(detailRoot)
                            }
                            .hupuDestinations()
                        }
                    }
                    .frame(width: max(0, proxy.size.width - listWidth))
                    .frame(maxHeight: .infinity)
                    .background(Theme.appBg)
                    .transition(.move(edge: .trailing))
                }
            }
            // 侧栏收起 / 展开、阅读区滑入 / 滑出、左栏平移一起动；左栏自己的内容不动（见上面的 transaction）。
            .animation(TabLayout.splitAnimation(reduceMotion: reduceMotion), value: detailOpen)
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
            .onChange(of: detailOpen) { _, open in
                if open { SplitTapAnchor.restoreSoon() }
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

/// A plain press look without the press animation. The system plain style fades the pressed card back in
/// with an animation that also carries the card's move when the tap opens the reading pane, so the card
/// slid and its text smeared while the list beside the pane went from two columns to one.
private struct RouteCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .transaction { $0.animation = nil }
    }
}

/// Shows `content` from the frame after it first appears, keeping the frame before it free for the
/// layout around it.
private struct DeferredFirstFrame<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @State private var ready = false

    var body: some View {
        ZStack {
            if ready {
                content()
            } else {
                Theme.appBg.ignoresSafeArea()
            }
        }
        .task {
            guard !ready else { return }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(30))
            ready = true
        }
    }
}

struct TabRouteLink<Route: AppRoutable, Label: View>: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.tabLayout) private var layout
    @Environment(\.isSplitDetailOpen) private var isSplitDetailOpen
    @State private var marker = TapAnchorMarker.Box()
    let value: Route
    /// Off for secondary entry points, such as the carousel, that repeat an item already in the list.
    var highlightsSelection = true
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button {
            if layout == .split && !isSplitDetailOpen && !value.appRoute.isPrimaryContainer {
                // 两列并成一列后，被点的卡片会往下挪很远；记下它现在的位置，排好后把列表滚回来，让它留在原处。
                SplitTapAnchor.capture(marker.view)
            }
            router.show(value)
        } label: {
            label()
                .background(TapAnchorMarker(box: marker).frame(width: 0, height: 0).accessibilityHidden(true))
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.red, lineWidth: 2)
                    }
                }
        }
        .buttonStyle(RouteCardButtonStyle())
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
    let tab: AppTab
    let layout: TabLayout

    func makeUIView(context: Context) -> HiderView { HiderView() }

    func updateUIView(_ view: HiderView, context: Context) {
        view.tab = tab
        view.enforceSoon()
    }

    final class HiderView: UIView {
        var tab: AppTab?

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
            if let tab, let nav = owningViewController?.navigationController {
                // The list column, for the vertical move when the 发现 sidebar switches zones.
                ZoneColumnTransition.register(nav, for: tab)
            }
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

/// Keeps the card the person tapped where it was when opening the reading pane turns the two-column
/// list into one column (the card would otherwise move far down, often off screen).
@MainActor
enum SplitTapAnchor {
    private static weak var marker: UIView?
    private static var windowY: CGFloat = 0

    static func capture(_ view: UIView?) {
        guard let view, view.window != nil else { return }
        marker = view
        windowY = view.convert(CGPoint.zero, to: nil).y
    }

    /// Called once the pane is open; the list settles over a few passes, so it checks again shortly after.
    static func restoreSoon() {
        guard marker != nil else { return }
        DispatchQueue.main.async { restore() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { restore() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            restore()
            marker = nil
        }
    }

    private static func restore() {
        guard let view = marker, view.window != nil, let scroll = verticalScrollView(around: view) else { return }
        let delta = view.convert(CGPoint.zero, to: nil).y - windowY
        guard abs(delta) > 1 else { return }
        let top = -scroll.adjustedContentInset.top
        let bottom = max(top, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        var offset = scroll.contentOffset
        offset.y = min(max(offset.y + delta, top), bottom)
        scroll.setContentOffset(offset, animated: false)
    }

    private static func verticalScrollView(around view: UIView) -> UIScrollView? {
        var current = view.superview
        while let candidate = current {
            if let scroll = candidate as? UIScrollView, scroll.contentSize.width <= scroll.bounds.width + 1 {
                return scroll
            }
            current = candidate.superview
        }
        return nil
    }
}

/// An empty view inside a list card, so the card can be found in the view hierarchy when it is tapped.
struct TapAnchorMarker: UIViewRepresentable {
    final class Box {
        weak var view: UIView?
    }

    let box: Box

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        box.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        box.view = view
    }
}
