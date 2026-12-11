import SwiftUI

/// The cards of a list whose items open the reading pane.
///
/// On the inner screen the list has two columns of cards; opening the pane turns it into one column of
/// cards of the same size (closing turns it back). SwiftUI's lazy grid cannot animate that: every card jumps
/// to its new place, and the grid's estimated heights and the scroll view's own position keeping move the
/// list about while it settles. So in the split layout this view places the cards itself:
///
/// - Each card's place follows from the heights of the cards before it (measured once and remembered, the
///   cards keep their width in both layouts), for one column or two, so both layouts are known at once.
/// - Only the cards near the visible part of the list are built, like a lazy grid.
/// - When the pane opens or closes, the cards that will be on screen in the new layout are first built at
///   their old places; then every card moves to its new place on the pane's curve, while the list scrolls
///   so that the tapped (or highlighted) card stays where it is. The scroll is drawn as a matching
///   animation of the scroll view's content, so the header above the cards slides along.
///
/// Elsewhere (outer screen, portrait) it is a plain lazy grid.
struct SplitCardGrid<Item, ID: Hashable, Card: View>: View {
    @Environment(\.tabLayout) private var layout
    @Environment(\.isSplitDetailOpen) private var detailOpen

    let items: [Item]
    let id: (Int, Item) -> ID
    var spacing: CGFloat = TabLayout.feedSpacing
    /// The list's horizontal padding on each side (the grid itself is padded by the caller).
    var inset: CGFloat = TabLayout.feedInset
    /// The route each card opens, to find the tapped card.
    var route: (Item) -> AppRoute? = { _ in nil }
    /// Items that take a whole row (section headers).
    var spansRow: (Item) -> Bool = { _ in false }
    /// An item to bring to the top of the list when it is set (and the list's remembered position when the
    /// list is built again), for lists that keep it with `scrollPosition(id:)`.
    var scrollTo: ID? = nil
    @ViewBuilder var card: (Int, Item) -> Card

    var body: some View {
        if !FeedLayoutSettings.shared.isSingleColumn, layout == .split, let listWidth = SplitMetrics.shared.listWidth {
            SplitCardCanvas(
                items: items,
                id: id,
                spacing: spacing,
                cardWidth: max(100, ((listWidth - 2 * inset - TabLayout.feedSpacing) / 2).rounded(.down)),
                targetColumns: detailOpen ? 1 : 2,
                route: route,
                spansRow: spansRow,
                scrollTo: scrollTo,
                card: card
            )
        } else {
            let columns = layout.cardColumns(detailOpen: detailOpen, inset: inset)
            let entries = items.indices.map { SplitCardEntry(id: id($0, items[$0]), index: $0) }
            if items.contains(where: spansRow) {
                // Sections: each header on its own row, then a grid of its cards.
                LazyVStack(alignment: .leading, spacing: spacing) {
                    ForEach(sections(entries)) { section in
                        if let header = section.header {
                            card(header.index, items[header.index]).id(header.id)
                        } else {
                            LazyVGrid(columns: columns, alignment: .leading, spacing: spacing) {
                                ForEach(section.cards) { entry in card(entry.index, items[entry.index]) }
                            }
                        }
                    }
                }
                .scrollTargetLayout()
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: spacing) {
                    ForEach(entries) { entry in card(entry.index, items[entry.index]) }
                }
                .scrollTargetLayout()
            }
        }
    }

    private struct Section: Identifiable {
        let id: Int
        var header: SplitCardEntry<ID>?
        var cards: [SplitCardEntry<ID>] = []
    }

    private func sections(_ entries: [SplitCardEntry<ID>]) -> [Section] {
        var result: [Section] = []
        for entry in entries {
            if spansRow(items[entry.index]) {
                result.append(Section(id: entry.index, header: entry))
            } else if let last = result.last, last.header == nil {
                result[result.count - 1].cards.append(entry)
            } else {
                result.append(Section(id: entry.index, cards: [entry]))
            }
        }
        return result
    }
}

struct SplitCardEntry<ID: Hashable>: Identifiable {
    let id: ID
    let index: Int
}

/// The list's selection when the reading pane last opened or closed: the card that stays in place.
@MainActor
enum SplitPaneToggle {
    static var selection: AppRoute?
}

private struct SplitCardCanvas<Item, ID: Hashable, Card: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(SplitScrollShift.self) private var scrollShift: SplitScrollShift?
    @State private var model = SplitCardModel()

    let items: [Item]
    let id: (Int, Item) -> ID
    let spacing: CGFloat
    let cardWidth: CGFloat
    let targetColumns: Int
    let route: (Item) -> AppRoute?
    let spansRow: (Item) -> Bool
    let scrollTo: ID?
    let card: (Int, Item) -> Card

    var body: some View {
        let _ = model.heightsVersion
        let ids = items.indices.map { id($0, items[$0]) }
        let columns = model.columns ?? targetColumns
        let placed = arrange(ids: ids, columns: columns)
        let shown = shownEntries(ids: ids, frames: placed.frames)

        CardPlacement(size: CGSize(width: fullWidth(columns), height: max(placed.height, model.transition?.minHeight ?? 0))) {
            ForEach(shown) { entry in
                card(entry.index, items[entry.index])
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        model.setHeight(height, for: entry.id, width: placed.frames[entry.index].width, spansRow: spansRow(items[entry.index]))
                    }
                    .layoutValue(key: CardFrame.self, value: placed.frames[entry.index])
            }
        }
        .scrollTargetLayout()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ScrollProbe(model: model).accessibilityHidden(true)
        }
        // Lists whose scroll content has no `splitCardScrollContent()` slide only the cards.
        .offset(y: model.ownShift.offset)
        .onGeometryChange(for: CGRect.self) { $0.bounds(of: .scrollView) ?? .zero } action: { rect in
            // While the cards move, the cards to build are already fixed (see `toggle`); building more
            // mid-move would cost frames. The place is kept for when the move ends.
            model.latestViewport = rect
            if model.transition == nil { model.noteViewport(rect) }
        }
        // Cards above the top one on screen were placed by an estimate until they were measured; keep the
        // cards on screen where they are when that changes their places.
        .onChange(of: model.viewport) { rememberTopCard() }
        .onChange(of: model.heightsVersion) { keepTopCard() }
        .onChange(of: model.transition == nil) { rememberTopCard() }
        // The cards stay in the columns they have until the move to the new ones starts.
        .onAppear { if model.columns == nil { model.columns = targetColumns } }
        .onChange(of: targetColumns) { old, new in
            toggle(from: model.columns ?? old, to: new)
        }
        .onChange(of: scrollTo, initial: true) { _, target in
            guard let target else { return }
            DispatchQueue.main.async { reveal(target) }
        }
    }

    // MARK: Layout

    private func fullWidth(_ columns: Int) -> CGFloat {
        CGFloat(columns) * cardWidth + CGFloat(columns - 1) * spacing
    }

    private func arrange(ids: [ID], columns: Int) -> (frames: [CGRect], height: CGFloat) {
        let full = fullWidth(columns)
        var frames: [CGRect] = []
        frames.reserveCapacity(ids.count)
        var y: CGFloat = 0
        var column = 0
        var rowHeight: CGFloat = 0
        func endRow() {
            if column > 0 { y += rowHeight + spacing }
            column = 0
            rowHeight = 0
        }
        for (index, itemID) in ids.enumerated() {
            if spansRow(items[index]) {
                endRow()
                let height = model.height(for: itemID, width: full, spansRow: true)
                frames.append(CGRect(x: 0, y: y, width: full, height: height))
                y += height + spacing
            } else {
                let height = model.height(for: itemID, width: cardWidth, spansRow: false)
                frames.append(CGRect(x: CGFloat(column) * (cardWidth + spacing), y: y, width: cardWidth, height: height))
                rowHeight = max(rowHeight, height)
                column += 1
                if column == columns { endRow() }
            }
        }
        endRow()
        return (frames, max(0, y - spacing))
    }

    private func shownEntries(ids: [ID], frames: [CGRect]) -> [SplitCardEntry<ID>] {
        let viewport = model.viewport
        let top = viewport.minY - 500
        let bottom = viewport.maxY + 900
        let extra = model.transition?.extra ?? []
        return frames.indices.compactMap { index in
            let frame = frames[index]
            guard (frame.maxY >= top && frame.minY <= bottom) || extra.contains(index) else { return nil }
            return SplitCardEntry(id: ids[index], index: index)
        }
    }

    // MARK: Opening and closing the reading pane

    private func toggle(from old: Int, to new: Int) {
        model.finishTransition()
        // Lists that are not on screen (the channels beside the one shown) just take the new columns.
        guard old != new, let probe = model.probe, let scroll = probe.scrollView, let window = scroll.window,
              scroll.convert(scroll.bounds, to: nil).insetBy(dx: 40, dy: 40).intersects(window.bounds)
        else {
            model.columns = new
            return
        }
        let ids = items.indices.map { id($0, items[$0]) }
        let before = arrange(ids: ids, columns: old)
        let after = arrange(ids: ids, columns: new)
        let visible = probe.convert(scroll.bounds, from: scroll)
        guard let anchor = anchorIndex(frames: before.frames, visible: visible, adjustedTop: scroll.adjustedContentInset.top) else {
            model.columns = new
            return
        }
        let shift = clampedShift(scroll, anchor: anchor, before: before, after: after, extraHeight: 0)
        let target = visible.offsetBy(dx: 0, dy: shift)

        // First build the cards that will be on screen in the new layout, still at their old places.
        var extra = Set<Int>()
        for index in ids.indices {
            if before.frames[index].intersects(visible.insetBy(dx: -2000, dy: -120))
                || after.frames[index].intersects(target.insetBy(dx: -2000, dy: -200)) {
                extra.insert(index)
            }
        }
        let generation = model.begin(extra: extra, minHeight: max(before.height, after.height))

        // Then, once they are laid out (and measured), move everything.
        DispatchQueue.main.async {
            guard model.generation == generation, let scroll = model.probe?.scrollView, scroll.window != nil else {
                model.finishTransition()
                model.columns = new
                return
            }
            let ids = items.indices.map { id($0, items[$0]) }
            let before = arrange(ids: ids, columns: old)
            let after = arrange(ids: ids, columns: new)
            let floor = model.transition?.minHeight ?? before.height
            let shift = clampedShift(scroll, anchor: anchor, before: before, after: after, extraHeight: floor - before.height)
            model.transition?.minHeight = max(before.height, after.height)

            // The list scrolls to where it ends up right away (so the navigation bar takes its final look
            // now, not when the cards land), with the whole scroll content (the header above the cards too)
            // put back where it was by a slide...
            let slide = scrollShift ?? model.ownShift
            model.activeSlide = slide
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { slide.offset = shift }
            scroll.contentOffset.y += shift

            // ...which then goes to nothing while the cards move to their new places, in one animation, so
            // the two stay in step even if building the reading pane holds up a frame.
            DispatchQueue.main.async {
                guard model.generation == generation else { return }
                withAnimation(TabLayout.splitAnimation(reduceMotion: reduceMotion), completionCriteria: .logicallyComplete) {
                    model.columns = new
                    slide.offset = 0
                } completion: {
                    if model.generation == generation { model.finishTransition() }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if model.generation == generation { model.finishTransition() }
            }
        }
    }

    /// The selected card if it is on screen; otherwise the top card on screen.
    private func anchorIndex(frames: [CGRect], visible: CGRect, adjustedTop: CGFloat) -> Int? {
        let area = CGRect(x: visible.minX - 2000, y: visible.minY + adjustedTop, width: visible.width + 4000, height: visible.height - adjustedTop)
        if let selected = SplitPaneToggle.selection,
           let index = items.indices.first(where: { route(items[$0]) == selected }),
           frames[index].intersection(area).height > min(40, frames[index].height / 2) {
            return index
        }
        return frames.indices.first { index in
            !spansRow(items[index]) && frames[index].midY > area.minY
        }
    }

    /// How far the list scrolls to keep the anchor card in place, within what the new layout can scroll.
    private func clampedShift(
        _ scroll: UIScrollView, anchor: Int,
        before: (frames: [CGRect], height: CGFloat), after: (frames: [CGRect], height: CGFloat),
        extraHeight: CGFloat
    ) -> CGFloat {
        let wanted = after.frames[anchor].minY - before.frames[anchor].minY
        let contentHeight = scroll.contentSize.height - extraHeight + (after.height - before.height)
        let top = -scroll.adjustedContentInset.top
        let bottom = max(top, contentHeight - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        let offset = scroll.contentOffset.y
        return min(max(offset + wanted, top), bottom) - offset
    }

    // MARK: Keeping the list still

    private func rememberTopCard() {
        let ids = items.indices.map { id($0, items[$0]) }
        let frames = arrange(ids: ids, columns: model.columns ?? targetColumns).frames
        let top = model.viewport.minY
        guard let index = frames.indices.first(where: { frames[$0].maxY > top }) else {
            model.topCard = nil
            return
        }
        model.topCard = (AnyHashable(ids[index]), frames[index].minY, model.columns ?? targetColumns)
    }

    private func keepTopCard() {
        guard model.transition == nil, let top = model.topCard, top.columns == (model.columns ?? targetColumns),
              let scroll = model.probe?.scrollView
        else {
            return rememberTopCard()
        }
        let ids = items.indices.map { id($0, items[$0]) }
        guard let index = ids.firstIndex(where: { AnyHashable($0) == top.id }) else { return rememberTopCard() }
        let minY = arrange(ids: ids, columns: model.columns ?? targetColumns).frames[index].minY
        let moved = minY - top.minY
        model.topCard = (top.id, minY, top.columns)
        // Only cards above the visible part moved it; scroll along so nothing on screen jumps.
        if abs(moved) > 0.5, scroll.contentOffset.y > -scroll.adjustedContentInset.top + 1 {
            scroll.contentOffset.y += moved
        }
    }

    // MARK: Scrolling to an item

    /// Scrolls `target` to the top of the list if it is not on screen. `settling` passes follow it, putting it
    /// back at the top once the cards around it are measured (the scroll was based on estimates).
    private func reveal(_ target: ID, attempts: Int = 10, settling: Int = 0) {
        guard let index = items.indices.first(where: { id($0, items[$0]) == target }) else { return }
        // A list that was just built may not be in its scroll view yet.
        guard model.transition == nil, let probe = model.probe, let scroll = probe.scrollView, scroll.window != nil,
              scroll.contentSize.height > 0
        else {
            if attempts > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    reveal(target, attempts: attempts - 1, settling: settling)
                }
            }
            return
        }
        let placed = arrange(ids: items.indices.map { id($0, items[$0]) }, columns: model.columns ?? targetColumns)
        let frame = placed.frames[index]
        let visible = probe.convert(scroll.bounds, from: scroll)
        let visibleTop = visible.minY + scroll.adjustedContentInset.top
        if settling > 0 {
            guard !scroll.isTracking, !scroll.isDecelerating, abs(frame.minY - visibleTop) > 1 else { return }
        } else {
            // On screen or close to it: nothing to do (this is also the list reporting where it was scrolled to).
            guard frame.maxY < visible.minY - 80 || frame.minY > visible.maxY + 80 else { return }
        }
        let top = -scroll.adjustedContentInset.top
        let bottom = max(top, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        scroll.contentOffset.y = min(max(scroll.contentOffset.y + frame.minY - visibleTop, top), bottom)
        if settling < 3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                reveal(target, attempts: 0, settling: settling + 1)
            }
        }
    }
}

@MainActor @Observable
private final class SplitCardModel {
    /// The number of columns the cards are placed in; nil until the pane first opens or closes.
    var columns: Int?
    /// The visible part of the list, in the grid's coordinates (updated in steps as the list scrolls).
    var viewport = CGRect(x: 0, y: 0, width: 0, height: 900)
    var heightsVersion = 0
    var transition: Transition?

    struct Transition {
        /// Cards built while the cards move, besides those near the visible part of the list.
        var extra: Set<Int>
        /// The grid keeps at least this height until the move is over, so the scroll position stays valid.
        var minHeight: CGFloat
    }

    @ObservationIgnored weak var probe: ScrollProbe.ProbeView?
    /// Where the list is now, also while the cards move (`viewport` stays put then).
    @ObservationIgnored var latestViewport: CGRect?
    /// Slides the cards when the scroll content around them cannot slide (see `SplitScrollShift`).
    let ownShift = SplitScrollShift()
    /// The slide of the current move, taken back if the move is cut short.
    @ObservationIgnored var activeSlide: SplitScrollShift?
    @ObservationIgnored private(set) var generation = 0
    /// Measured heights so far, for the cards not measured yet (headers and cards apart).
    @ObservationIgnored private var measured: [Bool: (total: CGFloat, count: CGFloat)] = [:]
    /// The top card on screen and where it was, to keep it there when cards above it change height.
    @ObservationIgnored var topCard: (id: AnyHashable, minY: CGFloat, columns: Int)?

    private struct HeightKey: Hashable {
        let id: AnyHashable
        let width: Int
    }

    /// Card heights for each width, kept across lists being rebuilt so a list comes back laid out as it was.
    private static var heights: [HeightKey: CGFloat] = [:]

    func height(for id: some Hashable, width: CGFloat, spansRow: Bool) -> CGFloat {
        if let height = Self.heights[HeightKey(id: AnyHashable(id), width: Int(width.rounded()))] { return height }
        if let sum = measured[spansRow], sum.count > 0 { return (sum.total / sum.count).rounded() }
        return spansRow ? 30 : 110
    }

    func setHeight(_ height: CGFloat, for id: some Hashable, width: CGFloat, spansRow: Bool) {
        guard height > 0 else { return }
        let key = HeightKey(id: AnyHashable(id), width: Int(width.rounded()))
        let old = Self.heights[key]
        guard old == nil || abs(old! - height) > 0.5 else { return }
        if old == nil {
            let sum = measured[spansRow] ?? (0, 0)
            measured[spansRow] = (sum.total + height, sum.count + 1)
        }
        Self.heights[key] = height
        if Self.heights.count > 20_000 { Self.heights.removeAll(keepingCapacity: true) }
        heightsVersion += 1
    }

    func noteViewport(_ rect: CGRect, force: Bool = false) {
        guard rect.height > 0 else { return }
        if abs(rect.minY - viewport.minY) > (force ? 1 : 60) || abs(rect.height - viewport.height) > 1 {
            viewport = rect
        }
    }

    func begin(extra: Set<Int>, minHeight: CGFloat) -> Int {
        generation += 1
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            transition = Transition(extra: extra, minHeight: minHeight)
        }
        return generation
    }

    func finishTransition() {
        generation += 1
        if let slide = activeSlide {
            activeSlide = nil
            if slide.offset != 0 { slide.offset = 0 }
        }
        if transition != nil {
            transition = nil
            // The list scrolled during the move (to keep its anchor card in place) and may not scroll again;
            // build the cards where it is now, not where it was before the move.
            if let latestViewport { noteViewport(latestViewport, force: true) }
        }
    }
}

/// Slides a list's scroll content while its cards move between one and two columns (see `SplitCardGrid`).
@MainActor @Observable
final class SplitScrollShift {
    var offset: CGFloat = 0
}

extension View {
    /// Put on the content of a scroll view that holds a `SplitCardGrid`, so the content above and below
    /// the cards (a header, a footer) slides with them when the reading pane opens or closes.
    func splitCardScrollContent() -> some View {
        modifier(SplitScrollContent())
    }
}

private struct SplitScrollContent: ViewModifier {
    @State private var shift = SplitScrollShift()

    func body(content: Content) -> some View {
        content
            .offset(y: shift.offset)
            .environment(shift)
    }
}

/// Finds the scroll view around the grid (the grid's own coordinates are this view's).
private struct ScrollProbe: UIViewRepresentable {
    let model: SplitCardModel

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        model.probe = view
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        model.probe = view
    }

    final class ProbeView: UIView {
        var scrollView: UIScrollView? {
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

private struct CardFrame: LayoutValueKey {
    static let defaultValue = CGRect.zero
}

/// Puts each card at its `CardFrame`, its width fixed and its height its own.
private struct CardPlacement: Layout {
    let size: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // Never wider than offered: the list beside the reading pane can be handed the floating tab bar's
        // inset as well, and a wider grid would make its stack (and the cards) shift off centre. The cards
        // are placed from the leading edge either way.
        CGSize(width: proposal.width.map { min($0, size.width) } ?? size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let frame = subview[CardFrame.self]
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: nil)
            )
        }
    }
}

extension View {
    /// For what sits in the list column around its cards (a title bar, a page header): the column itself
    /// changes width in one step (see `AdaptiveTab`), so this takes the column's new width on the reading
    /// pane's curve instead, keeping its place against the leading edge. `inset` is the padding the
    /// content already has on each side.
    func splitColumnWidth(inset: CGFloat = 0) -> some View {
        modifier(SplitColumnWidth(inset: inset))
    }
}

private struct SplitColumnWidth: ViewModifier {
    @Environment(\.tabLayout) private var layout
    @Environment(\.isSplitDetailOpen) private var detailOpen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let inset: CGFloat

    func body(content: Content) -> some View {
        if layout == .split, let wide = SplitMetrics.shared.listWidth {
            let column = detailOpen ? TabLayout.singleColumnWidth(ofTwoColumn: wide) : wide
            // A most width, not a fixed one: the column may offer less (it can be handed the floating tab
            // bar's inset even where it does not reach it), and a wider fixed width would push it off centre.
            content
                .frame(maxWidth: max(0, column - 2 * inset), alignment: .leading)
                .animation(TabLayout.splitAnimation(reduceMotion: reduceMotion), value: detailOpen)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            content
        }
    }
}
