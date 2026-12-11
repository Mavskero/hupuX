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

    @MainActor
    func feedColumns(detailOpen: Bool = false) -> [GridItem] {
        if FeedLayoutSettings.shared.isSingleColumn {
            return [GridItem(.flexible(), spacing: 10, alignment: .top)]
        }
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

    @MainActor
    var feedColumns: [GridItem] {
        feedColumns(detailOpen: false)
    }

    /// Columns for a feed whose cards open the reading pane. In the split layout the cards have a fixed
    /// width, the same with the pane open (one column) or closed (two), so while the list column narrows
    /// or widens the cards only move to their new places and their text never re-wraps.
    /// `inset` is the feed's horizontal padding on each side. Use with a `.leading` grid alignment.
    @MainActor
    func cardColumns(detailOpen: Bool, inset: CGFloat = feedInset) -> [GridItem] {
        if FeedLayoutSettings.shared.isSingleColumn {
            return [GridItem(.flexible(), spacing: Self.feedSpacing, alignment: .top)]
        }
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
    /// list's cards move between one and two columns (see `SplitCardGrid`) on the same curve.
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
    /// Set once the reading pane has finished sliding in: only then does the list column narrow.
    @State private var columnNarrowed = false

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
            // 左栏的宽度不做动画：逐帧改宽度会让导航栈和整页列表每一帧都重新排版，开合时严重掉帧。
            // 打开帖子时左栏先保持原宽（卡片在里面移到一列，阅读区从右边盖过来），阅读区到位后再一次收窄；
            // 关闭时一开始就放宽，放宽的部分在阅读区底下，随它滑走露出来。
            let narrow = detailOpen && columnNarrowed
            let columnWidth = narrow ? listWidth : max(0, proxy.size.width - (layout == .compact ? 0 : sidebarWidth))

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
            // 帖子卡片是固定宽度（见 TabLayout.cardColumns），只是从两列移到一列的新位置（或反过来），文字不会重排。
            .frame(width: columnWidth)
            .transaction(value: columnWidth) { $0.animation = nil }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(TabLayout.splitAnimation(reduceMotion: reduceMotion)) { $0.offset(x: showsSidebar ? sidebarWidth : 0) }
            // 侧栏和阅读区浮在左栏两边，进出时不占左栏的布局，左栏的宽度不会被它们中途挤变。
            .overlay(alignment: .leading) {
                if layout != .compact {
                    // 打开帖子时侧栏滑走、左栏跟着平移；关闭时侧栏和左栏一起从左边滑回来。
                    // 侧栏一直留着（只是移到屏幕外），关闭帖子时不用在动画开头重新构建一遍。
                    AppSidebar(expanded: dockedSidebar, toggle: toggleSidebar, content: sidebar)
                        .frame(width: sidebarWidth)
                        .offset(x: showsSidebar ? 0 : -sidebarWidth - 1)
                        .allowsHitTesting(showsSidebar)
                        .accessibilityHidden(!showsSidebar || (layout == .portrait && router.sidebarExpanded))
                }
            }
            .overlay(alignment: .trailing) {
                if layout == .split, let detailRoot = router.detailRoot(for: tab) {
                    // 右侧阅读区从右边缘滑入、关闭时滑出。
                    HStack(spacing: 0) {
                        Divider()
                        NavigationStack(path: router.detailSubPath(for: tab)) {
                            // 帖子页第一次构建要占主线程一会儿（网页视图），会把列表卡片的移动卡在半路；
                            // 先让阅读区底板滑进来、卡片排好，再放内容。
                            DeferredFirstFrame(delay: reduceMotion ? 0.22 : 0.4) {
                                AppRouteView(route: detailRoot)
                                    .id(detailRoot)
                            }
                            .hupuDestinations()
                        }
                        // 阅读区滑出时会移到右缘悬浮标签栏底下，系统随之逐帧加大右侧安全区，帖子每一帧都重新排版
                        // （文字一路换行，也很耗时）。这里不跟系统的右缘安全区走，固定按停稳时的位置给内容留边。
                        .safeAreaPadding(.trailing, proxy.safeAreaInsets.trailing)
                        .ignoresSafeArea(.container, edges: .trailing)
                    }
                    .frame(width: max(0, proxy.size.width - listWidth) + proxy.safeAreaInsets.trailing)
                    .frame(maxHeight: .infinity)
                    .background(Theme.appBg)
                    .offset(x: proxy.safeAreaInsets.trailing)
                    // 只滑动画面，不逐帧移动导航栈本身（那样它每一帧都要重新排版）。
                    .transition(.modifier(
                        active: RenderSlide(x: max(0, proxy.size.width - listWidth) + proxy.safeAreaInsets.trailing),
                        identity: RenderSlide(x: 0)
                    ))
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
            .onChange(of: layout) { old, new in
                if old == .compact || new == .compact { router.sidebarExpanded = false }
            }
            .onChange(of: detailOpen, initial: true) { _, open in
                guard open else {
                    columnNarrowed = false
                    return
                }
                guard !columnNarrowed else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.25 : 0.45)) {
                    guard layout == .split && router.hasDetail(tab) else { return }
                    // 收窄时顶栏标题、按钮换到新位置；旧顶栏淡出，不是一下跳过去。
                    ListColumnBarCrossfade.run(tab: tab, width: listWidth)
                    columnNarrowed = true
                }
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
/// with its own animation, which also took over the card's move to its new place when the tap opens the
/// reading pane. The card must move on the pane's curve (see `SplitCardGrid`), so only the press itself
/// is kept out of animations.
private struct RouteCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(nil, value: configuration.isPressed)
    }
}

/// Shows `content` a moment after it first appears, keeping the frames before it free for the
/// animations around it.
private struct DeferredFirstFrame<Content: View>: View {
    var delay: Double = 0.03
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
            try? await Task.sleep(for: .seconds(delay))
            ready = true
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
        ListColumnBarCrossfade.columns.setObject(view, forKey: "\(tab)" as NSString)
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

/// Fades the list column's navigation bar from how it looked to how it looks after the column changes
/// width in one step (see `AdaptiveTab`): its title and buttons move to their new places without jumping.
@MainActor
enum ListColumnBarCrossfade {
    static let columns = NSMapTable<NSString, UIView>.strongToWeakObjects()

    /// Call just before the column changes width. `width` limits the faded part to the column's visible
    /// width (the rest is under the reading pane); by default the bar's own width.
    static func run(tab: AppTab, width: CGFloat? = nil) {
        guard let view = columns.object(forKey: "\(tab)" as NSString), let window = view.window,
              let nav = view.owningViewController?.navigationController, !nav.isNavigationBarHidden
        else { return }
        let bar = nav.navigationBar
        var band = bar.convert(bar.bounds, to: window)
        band.size.height = band.maxY
        band.origin.y = 0
        if let width { band.size.width = min(band.width, width) }
        guard band.width > 0, band.height > 0,
              let snapshot = window.resizableSnapshotView(from: band, afterScreenUpdates: false, withCapInsets: .zero)
        else { return }
        snapshot.frame = band
        snapshot.isUserInteractionEnabled = false
        window.addSubview(snapshot)
        UIView.animate(withDuration: 0.22, delay: 0.03, options: [.curveEaseOut]) {
            snapshot.alpha = 0
        } completion: { _ in
            snapshot.removeFromSuperview()
        }
    }
}

/// Slides a view as drawn, leaving its frame (and anything UIKit lays out inside it) where it is.
private struct RenderSlide: ViewModifier, Animatable {
    var x: CGFloat

    nonisolated var animatableData: CGFloat {
        get { x }
        set { x = newValue }
    }

    func body(content: Content) -> some View {
        content.visualEffect { [x] effect, _ in effect.offset(x: x) }
    }
}
