import SwiftUI

/// These tabs replace the contents of one vertical scroll view. Keep the header
/// and its horizontal tab bar alive, and move only the vertical list.
private struct TabScrollPosition<Selection: Equatable>: ViewModifier {
    let selection: Selection
    @State private var position = ScrollPosition()

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onChange(of: selection) {
                var change = Transaction()
                change.disablesAnimations = true
                withTransaction(change) { position.scrollTo(edge: .top) }
            }
    }
}

extension View {
    func scrollToTopOnTabChange(_ selection: some Equatable) -> some View {
        modifier(TabScrollPosition(selection: selection))
    }

    /// 点按与横滑共用 selection。只有切到另一个标签才回顶，取消和边界回弹不重置列表。
    func swipeableTabs<Tab: Equatable>(_ tabs: [Tab], selection: Binding<Tab>, offset: Binding<CGFloat>) -> some View {
        scrollToTopOnTabChange(selection.wrappedValue)
            .clipped()
            .background {
                ZoneTabSwipe(tabs: tabs, selection: selection, offset: offset)
            }
            .disableContentPopGesture(tabs.count > 1)
    }
}
