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

    var feedColumns: [GridItem] {
        if self == .portrait {
            return Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 2)
        }
        return [GridItem(.adaptive(minimum: 340), spacing: 10, alignment: .top)]
    }
}

extension EnvironmentValues {
    @Entry var tabLayout: TabLayout = .compact
    @Entry var revealTabList: (() -> Void)? = nil
}

/// Keeps the same detail stack mounted across the three layouts.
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
            let listWidth = min(340, max(220, (proxy.size.width - sidebarWidth) * 0.37))

            HStack(spacing: 0) {
                if layout != .compact {
                    AppSidebar(expanded: dockedSidebar, toggle: toggleSidebar, content: sidebar)
                        .frame(width: sidebarWidth)
                        .accessibilityHidden(layout == .portrait && router.sidebarExpanded)
                }
                if layout == .split {
                    list(layout)
                        .frame(width: listWidth)
                    Divider()
                }

                NavigationStack(path: router.path(for: tab)) {
                    Group {
                        if layout == .split {
                            ContentUnavailableView(prompt, systemImage: symbol)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            list(layout)
                                .contentMargins(
                                    .bottom,
                                    layout == .portrait ? 110 : 0,
                                    for: .scrollContent
                                )
                        }
                    }
                    .toolbarVisibility(.hidden, for: .navigationBar)
                    // The portrait drawer is modal, so the floating tab bar steps aside while it is open.
                    .toolbarVisibility(layout == .portrait && router.sidebarExpanded ? .hidden : .automatic, for: .tabBar)
                    .hupuDestinations()
                }
            }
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
            .environment(\.tabLayout, layout)
        }
        .background {
            Color.clear
                .onGeometryChange(for: TabLayout.self) { TabLayout(size: $0.size) } action: { measuredLayout = $0 }
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .background(Theme.appBg.ignoresSafeArea())
    }

    private func revealList() {
        if router.canPop(tab) { router.popToRoot(tab) }
        if router.sidebarExpanded { toggleSidebar() }
    }

    private func toggleSidebar() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            router.sidebarExpanded.toggle()
        }
    }
}

struct TabRouteLink<Route: Hashable, Label: View>: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.tabLayout) private var layout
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

    /// Only the split layout shows the list and the detail side by side.
    private var isSelected: Bool {
        highlightsSelection && layout == .split && router.selection[router.selectedTab] == AnyHashable(value)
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
    var title: String
    var expanded: Bool
    // Command rows leave this nil. Section rows reveal the list when selected.
    var selected: Bool? = nil
    var count: Int? = nil
    var color: Color? = nil
    var action: () -> Void
    var iconView: Icon

    init(
        title: String,
        expanded: Bool,
        selected: Bool? = nil,
        count: Int? = nil,
        color: Color? = nil,
        action: @escaping () -> Void,
        @ViewBuilder iconView: () -> Icon
    ) {
        self.title = title
        self.expanded = expanded
        self.selected = selected
        self.count = count
        self.color = color
        self.action = action
        self.iconView = iconView()
    }

    var body: some View {
        Button {
            action()
            if selected != nil { revealTabList?() }
        } label: {
            if expanded {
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
                    Text(title).font(.caption2).lineLimit(1)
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
                .frame(width: 24, height: 21)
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
        count: Int? = nil,
        color: Color? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            title: title,
            expanded: expanded,
            selected: selected,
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
