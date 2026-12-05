import Foundation

/// Carries a page's state across the rebuild that a layout change causes.
///
/// Folding or unfolding the iPhone Duo (and rotating the inner screen) moves pages between
/// the split layout's two columns and the single stack of the other layouts, so SwiftUI
/// tears those pages down and builds them again. A page keeps its state here as it changes
/// and reads it back when it is rebuilt, so the post, its comments, sort order and scroll
/// position (or a zone's tab and list) stay where they were.
///
/// SwiftUI builds the new page before the old one disappears, so pages save as their
/// state changes rather than when they go away. Only a page built right after a layout
/// change restores anything: a page opened again later starts fresh.
@MainActor
final class LayoutHandoff {
    static let shared = LayoutHandoff()

    /// How long after a layout change a rebuilt page still takes the saved state.
    private let window: TimeInterval = 1.5

    private(set) var layoutChangedAt: Date = .distantPast
    private var entries: [String: (savedAt: Date, value: Any)] = [:]

    /// Called by the tab container when the layout is about to change.
    func noteLayoutChange() {
        layoutChangedAt = Date()
    }

    var isRebuilding: Bool {
        Date().timeIntervalSince(layoutChangedAt) < window
    }

    func save(_ value: Any, for key: String) {
        let now = Date()
        entries[key] = (now, value)
        if entries.count > 64 {
            let cutoff = now.addingTimeInterval(-1800)
            entries = entries.filter { $0.value.savedAt > cutoff }
        }
    }

    /// The state the page last saved, if it is being rebuilt by a layout change.
    func restore<Value>(_ type: Value.Type, for key: String) -> Value? {
        guard isRebuilding, let entry = entries[key] else { return nil }
        return entry.value as? Value
    }
}
