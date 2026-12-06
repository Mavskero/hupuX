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

    /// Columns for a feed whose cards open the reading pane. In the split layout the cards have a fixed
    /// width, the same with the pane open (one column) or closed (two), so while the list column narrows
    /// or widens the cards only move to their new places and their text never re-wraps.
    /// `inset` is the feed's horizontal padding on each side. Use with a `.leading` grid alignment.
    @MainActor
    func cardColumns(detailOpen: Bool, inset: CGFloat = feedInset) -> [GridItem] {
        guard self == .split, let listWidth = SplitMetrics.shared.listWidth else {
            return feedColumns(detailOpen: detailOpen)
        }
        let width = max(100, (listWidth - 2 * inset - Self.feedSpacing) / 2)
        return Array(
            repeating: GridItem(.fixed(width), spacing: Self.feedSpacing, alignment: .top),
            count: detailOpen ? 1 : 2
        )
    }

    /// 顶栏红色背景应延伸到的安全区边缘（有左侧 AppSidebar 时不越过左缘；右侧无分栏时铺到右缘系统侧栏底下）。
    /// Opening and closing the reading pane: the sidebar, the list column and the pane move together, and the
    /// list's cards move between one and two columns (see `SplitScrollAnchor`) on the same curve.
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

/// The width of the inner-screen list column with the reading pane closed (beside the sidebar).
@MainActor @Observable
final class SplitMetrics {
    static let shared = SplitMetrics()
    var listWidth: CGFloat?
}

extension EnvironmentValues {
    @Entry var tabLayout: TabLayout = .compact
    @Entry var isSplitDetailOpen: Bool = false
    @Entry var ignoresTrailingInsetInListColumn: Bool = false
    @Entry var isInListColumn: Bool = false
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
            .environment(\.isInListColumn, true)
            // 左栏跟着阅读区一起变窄 / 变宽：顶栏标题、右上按钮和专区介绍随宽度移动；帖子卡片是固定宽度
            // （见 TabLayout.cardColumns），只是从两列移到一列的新位置（或反过来），文字不会重排。
            .frame(width: columnWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(TabLayout.splitAnimation(reduceMotion: reduceMotion)) { $0.offset(x: showsSidebar ? sidebarWidth : 0) }
            // 侧栏和阅读区浮在左栏两边，进出时不占左栏的布局，左栏的宽度不会被它们中途挤变。
            .overlay(alignment: .leading) {
                if showsSidebar {
                    AppSidebar(expanded: dockedSidebar, toggle: toggleSidebar, content: sidebar)
                        .frame(width: sidebarWidth)
                        .accessibilityHidden(layout == .portrait && router.sidebarExpanded)
                        // 打开帖子时侧栏滑走、左栏跟着平移；关闭时侧栏和左栏一起从左边滑回来。
                        .transition(.move(edge: .leading))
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
            .onChange(of: layout == .split ? max(0, proxy.size.width - sidebarWidth) : nil, initial: true) { _, width in
                SplitMetrics.shared.listWidth = width
            }
            .onChange(of: reduceMotion, initial: true) { _, value in
                SplitScrollAnchor.reduceMotion = value
            }
            .onChange(of: layout, initial: true) { _, value in
                SplitScrollAnchor.isSplitLayout = value == .split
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
    @Environment(\.isInListColumn) private var isInListColumn
    let value: Route
    /// Off for secondary entry points, such as the carousel, that repeat an item already in the list.
    var highlightsSelection = true
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button {
            router.show(value)
        } label: {
            label()
                // 打开 / 关闭阅读区时，列表靠它找到被点（或高亮）的卡片，让它留在原处（见 SplitScrollAnchor）。
                .background {
                    if highlightsSelection {
                        ListCardMarker(route: value.appRoute).accessibilityHidden(true)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { minY in
                    if highlightsSelection { SplitScrollAnchor.cardMoved(value.appRoute, toWindowY: minY) }
                }
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.red, lineWidth: 2)
                    }
                }
        }
        .buttonStyle(RouteCardButtonStyle())
        // While the reading pane opens or closes, a snapshot of this card moves in its place.
        .opacity(isHiddenForMove ? 0 : 1)
        .animation(isHiddenForMove ? nil : .easeOut(duration: 0.15), value: isHiddenForMove)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var isHiddenForMove: Bool {
        let anchor = SplitScrollAnchor.shared
        return isInListColumn && highlightsSelection && anchor.hidesListCards && !anchor.keptCards.contains(value.appRoute)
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

    }
}

private extension UIView {
    var owningViewController: UIViewController? {
        var responder: UIResponder? = self
        while let next = responder?.next {
            if let vc = next as? UIViewController { return vc }
            responder = next
        }
        return nil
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

/// Moves the list beside the reading pane to its new layout when the pane opens or closes.
///
/// Opening the pane turns the two-column list into one column (closing turns it back). SwiftUI's lazy grid
/// does not animate a change of column count: every card jumps to its new place. And the card the person
/// tapped would end up far down (or, closing near the end, past the end of the shorter list, leaving it
/// blank). So:
///
/// 1. Before the change (the router calls `paneWillToggle`), each card on screen is copied into a snapshot
///    laid over it in the scroll view, and the real cards are hidden (`isHidden`).
/// 2. Once the list has its new layout, it is scrolled so the tapped (or highlighted) card is where it was,
///    and each snapshot slides from the card's old place to its new one. The scroll itself is drawn as a
///    matching animation of the scroll view's content, so on screen the tapped card stays put, the cards
///    of the other column move diagonally into the single column (or back), and the header above them
///    slides along.
/// 3. Then the real cards come back under the snapshots and the snapshots go.
@MainActor @Observable
final class SplitScrollAnchor {
    static let shared = SplitScrollAnchor()

    /// The list column's feed cards are hidden while their snapshots move (cards elsewhere on the page,
    /// such as a match in the header, are listed in `keptCards`).
    var hidesListCards = false
    @ObservationIgnored var keptCards: Set<AppRoute> = []

    @ObservationIgnored static var reduceMotion = false
    @ObservationIgnored static var isSplitLayout = false

    private struct Moving {
        let route: AppRoute
        let view: UIView
        let oldFrame: CGRect
    }

    @ObservationIgnored private var anchorRoute: AppRoute?
    @ObservationIgnored private var anchorWindowY: CGFloat = 0
    @ObservationIgnored private weak var scrollView: UIScrollView?
    /// Holds the snapshots above the list (below its navigation bar and the reading pane). It is not the
    /// scroll view itself, which clips: a card moving into the other column passes beyond its edge while
    /// the column is still narrow.
    @ObservationIgnored private var container: UIView?
    @ObservationIgnored private var moving: [Moving] = []
    @ObservationIgnored private var moveStarted = false
    @ObservationIgnored private var opening = false
    @ObservationIgnored private var generation = 0

    static func paneWillToggle(opening: Bool, route selected: AppRoute?) {
        shared.prepare(opening: opening, selected: selected)
    }

    static func cardMoved(_ cardRoute: AppRoute, toWindowY minY: CGFloat) {
        shared.keepAnchor(cardRoute, minY: minY)
    }

    private func prepare(opening: Bool, selected: AppRoute?) {
        finish()
        guard Self.isSplitLayout else { return }
        let markers = ListCardMarker.MarkerView.onScreen()
        // Only the list column's cards (the reading pane may have cards of its own, further right).
        let listScroll = markers.min { $0.windowFrame.minX < $1.windowFrame.minX }?.verticalScrollView
        // The feed's cards all have the same width; other cards on the page (a match in the header) stay put.
        let widths = Dictionary(grouping: markers.filter { $0.verticalScrollView === listScroll }) { ($0.bounds.width * 2).rounded() }
        let cardWidth = widths.max { $0.value.count < $1.value.count }?.key
        let onPage = markers.filter { $0.verticalScrollView === listScroll }
        let inList = onPage.filter { ($0.bounds.width * 2).rounded() == cardWidth }
        // The selected card if it is on screen; otherwise (closing after scrolling it away) the top card.
        guard let scroll = listScroll,
              let anchor = inList.first(where: { $0.route == selected })
                ?? inList.min(by: { $0.windowFrame.minY < $1.windowFrame.minY }),
              let route = anchor.route,
              let nav = scroll.owningViewController?.navigationController, let host = nav.viewIfLoaded
        else { return }

        generation += 1
        self.opening = opening
        anchorRoute = route
        anchorWindowY = anchor.windowFrame.minY
        scrollView = scroll
        moveStarted = false
        let container = UIView(frame: host.bounds)
        container.isUserInteractionEnabled = false
        container.clipsToBounds = false
        if nav.navigationBar.superview === host {
            host.insertSubview(container, belowSubview: nav.navigationBar)
        } else {
            host.addSubview(container)
        }
        self.container = container
        moving = inList.compactMap { marker in
            guard let route = marker.route else { return nil }
            let frame = marker.convert(marker.bounds, to: scroll)
            guard let copy = scroll.resizableSnapshotView(from: frame, afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
            copy.frame = scroll.convert(frame, to: container)
            copy.isUserInteractionEnabled = false
            if opening && route == self.anchorRoute {
                // The tapped card is highlighted from the start, not only once the post has loaded.
                let ring = CAShapeLayer()
                ring.path = UIBezierPath(roundedRect: CGRect(origin: .zero, size: frame.size).insetBy(dx: 1, dy: 1), cornerRadius: 13).cgPath
                ring.fillColor = nil
                ring.strokeColor = UIColor(Theme.red).cgColor
                ring.lineWidth = 2
                copy.layer.addSublayer(ring)
            }
            container.addSubview(copy)
            return Moving(route: route, view: copy, oldFrame: frame)
        }
        keptCards = Set(onPage.compactMap(\.route)).subtracting(moving.map(\.route))
        hidesListCards = true

        // The new layout is drawn in the update that this change starts (building the reading pane can
        // hold that frame up for a moment); the move starts right after.
        let current = generation
        DispatchQueue.main.async { [self] in
            if generation == current { startMove() }
        }
        // Whatever happens, the real cards come back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
            if generation == current { finish() }
        }
    }

    private func startMove() {
        guard let scroll = scrollView, scroll.window != nil else { return finish() }
        moveStarted = true
        let startTime = CACurrentMediaTime()

        // Keep the anchor card where it was. In one column it is often below the part of the list that is
        // laid out (it was in the right column, and every card above it now takes a row of its own); its
        // place then follows from the cards above it, whose heights do not change.
        let oldOffset = scroll.contentOffset.y
        if let frame = newFrames(in: scroll)[anchorRoute!] {
            let windowY = scroll.convert(CGPoint(x: 0, y: frame.minY), to: nil).y
            scroll.contentOffset.y = clampedOffset(scroll, oldOffset + windowY - anchorWindowY)
            scroll.layoutIfNeeded()
            // Now that part of the list is laid out, the exact place.
            if let exact = newFrames(in: scroll, predicting: false)[anchorRoute!] {
                let windowY = scroll.convert(CGPoint(x: 0, y: exact.minY), to: nil).y
                scroll.contentOffset.y = clampedOffset(scroll, scroll.contentOffset.y + windowY - anchorWindowY)
                scroll.layoutIfNeeded()
            }
        }
        let scrolled = scroll.contentOffset.y - oldOffset
        if abs(scrolled) > 0.5 {
            animate(scroll.layer, "sublayerTransform.translation.y", from: scrolled, to: 0, start: startTime)
        }

        // Each snapshot goes to its card's new place; cards that left the screen fade where they were.
        let targets = newFrames(in: scroll)
        for item in moving {
            if let container, let frame = targets[item.route].map({ scroll.convert($0, to: container) }) {
                let from = item.view.center
                item.view.center = CGPoint(x: frame.midX, y: frame.midY)
                animate(item.view.layer, "position", from: from, to: item.view.center, start: startTime)
            } else {
                UIView.animate(withDuration: 0.18) { item.view.alpha = 0 }
            }
        }

        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + (Self.reduceMotion ? 0.22 : 0.36)) { [self] in
            if generation == current { finish() }
        }
    }

    /// Where the moving cards are in the new layout (in the scroll view's content). Cards that are not laid
    /// out yet are placed below the card before them when the list became one column.
    private func newFrames(in scroll: UIScrollView, predicting: Bool = true) -> [AppRoute: CGRect] {
        let oldFrames = Dictionary(moving.map { ($0.route, $0.oldFrame) }, uniquingKeysWith: { first, _ in first })
        var frames: [AppRoute: CGRect] = [:]
        for marker in ListCardMarker.MarkerView.all.allObjects where marker.window != nil && marker.verticalScrollView === scroll {
            guard let route = marker.route else { continue }
            let frame = marker.convert(marker.bounds, to: scroll)
            // The grid can keep a card's old cell around for a moment; the one that moved is the new one.
            if let existing = frames[route], existing != oldFrames[route], frame == oldFrames[route] { continue }
            frames[route] = frame
        }
        // While the column widens, the scroll view still has its old width for a frame and SwiftUI centres the
        // wider content in it; line the cards up by the leading column again.
        if let newLeading = frames.values.map(\.minX).min(), let oldLeading = moving.map(\.oldFrame.minX).min(),
           abs(newLeading - oldLeading) > 0.5 {
            let shift = oldLeading - newLeading
            frames = frames.mapValues { $0.offsetBy(dx: shift, dy: 0) }
        }
        guard predicting, opening else { return frames }
        let ordered = moving.sorted {
            abs($0.oldFrame.minY - $1.oldFrame.minY) > 1 ? $0.oldFrame.minY < $1.oldFrame.minY : $0.oldFrame.minX < $1.oldFrame.minX
        }
        var previous: CGRect?
        for item in ordered {
            if let known = frames[item.route] {
                previous = known
            } else if let above = previous {
                let frame = CGRect(x: above.minX, y: above.maxY + TabLayout.feedSpacing, width: item.oldFrame.width, height: item.oldFrame.height)
                frames[item.route] = frame
                previous = frame
            }
        }
        return frames
    }

    /// The list settles over a few more passes (SwiftUI may re-apply its own scroll position when the
    /// content size estimate changes); keep the anchor card in place until the move is over.
    private func keepAnchor(_ route: AppRoute, minY: CGFloat) {
        guard moveStarted, route == anchorRoute, let scroll = scrollView, scroll.window != nil else { return }
        let delta = minY - anchorWindowY
        guard abs(delta) > 0.5 else { return }
        let old = scroll.contentOffset.y
        scroll.contentOffset.y = clampedOffset(scroll, old + delta)
        container?.bounds.origin.y += scroll.contentOffset.y - old
    }

    private func finish() {
        generation += 1
        anchorRoute = nil
        moveStarted = false
        if hidesListCards { hidesListCards = false }
        moving = []
        guard let leftover = container else { return }
        container = nil
        // The real cards fade back in under the snapshots (cards that just came on screen have none);
        // the snapshots go once they are there.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            leftover.removeFromSuperview()
        }
    }

    private func clampedOffset(_ scroll: UIScrollView, _ y: CGFloat) -> CGFloat {
        let top = -scroll.adjustedContentInset.top
        let bottom = max(top, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        return min(max(y, top), bottom)
    }

    private func animate(_ layer: CALayer, _ keyPath: String, from: Any, to: Any, start: CFTimeInterval) {
        let animation: CABasicAnimation
        if Self.reduceMotion {
            animation = CABasicAnimation(keyPath: keyPath)
            animation.duration = 0.2
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        } else {
            // The same curve as TabLayout.splitAnimation (.smooth(duration: 0.34)).
            let spring = CASpringAnimation(perceptualDuration: 0.34, bounce: 0)
            spring.keyPath = keyPath
            spring.duration = spring.settlingDuration
            animation = spring
        }
        if keyPath.hasPrefix("sublayerTransform") {
            animation.isAdditive = true
        }
        animation.fromValue = from
        animation.toValue = to
        animation.fillMode = .backwards
        animation.beginTime = layer.convertTime(start, from: nil)
        layer.add(animation, forKey: "split." + keyPath)
    }
}

/// Fills a list card that can open the reading pane, so `SplitScrollAnchor` can find the card on screen.
struct ListCardMarker: UIViewRepresentable {
    let route: AppRoute

    func makeUIView(context: Context) -> MarkerView {
        let view = MarkerView()
        view.isUserInteractionEnabled = false
        view.route = route
        MarkerView.all.add(view)
        return view
    }

    func updateUIView(_ view: MarkerView, context: Context) {
        view.route = route
    }

    final class MarkerView: UIView {
        static let all = NSHashTable<MarkerView>.weakObjects()
        var route: AppRoute?

        var windowFrame: CGRect { convert(bounds, to: nil) }

        /// Markers of cards at least partly visible in their list.
        static func onScreen() -> [MarkerView] {
            all.allObjects.filter { marker in
                guard marker.window != nil, marker.route != nil, let scroll = marker.verticalScrollView else { return false }
                let visible = scroll.convert(scroll.bounds, to: nil)
                return marker.windowFrame.intersects(visible)
            }
        }

        var verticalScrollView: UIScrollView? {
            var current = superview
            while let candidate = current {
                if let scroll = candidate as? UIScrollView, scroll.contentSize.width <= scroll.bounds.width + 1 {
                    return scroll
                }
                current = candidate.superview
            }
            return nil
        }
    }
}
