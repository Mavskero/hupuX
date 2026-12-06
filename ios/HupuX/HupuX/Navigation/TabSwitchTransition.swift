import UIKit

/// The move between tabs: a vertical push that follows the tab buttons.
///
/// Choosing a tab further down the bar moves the old page up and out while the new one rises from
/// below; choosing one further up does the reverse. SwiftUI's TabView swaps tabs in one frame, so the
/// old page is kept as a snapshot over the new one while both move. The new page stays transparent for
/// its first few frames, so the brief relayout of a tab that was off screen never shows.
@MainActor
enum TabSwitchTransition {
    /// Top to bottom, as the buttons sit on the bar.
    private static let order: [AppTab] = [.home, .discover, .score, .profile, .search]

    private static weak var activeSnapshot: UIView?

    /// Switches from `old` to `new` through `select`, animating if the tab views can be found.
    static func perform(from old: AppTab, to new: AppTab, reduceMotion: Bool, select: () -> Void) {
        // When the person taps a tab button, UIKit has already put the new page in place by the time
        // SwiftUI hears about it, but nothing has been drawn yet. So the snapshot is taken of the page
        // container as it was last drawn (the old page), never of the views themselves.
        guard old != new,
              let tabs = tabBarController(),
              tabs.view.window != nil,
              let container = pageContainer(of: tabs),
              let snapshot = container.snapshotView(afterScreenUpdates: false)
        else {
            select()
            return
        }

        // A switch while the last one is still moving starts from where things are now.
        activeSnapshot?.removeFromSuperview()

        snapshot.frame = container.bounds
        snapshot.isUserInteractionEnabled = false
        container.addSubview(snapshot)
        activeSnapshot = snapshot

        select()

        let oldIndex = order.firstIndex(of: old) ?? 0
        let newIndex = order.firstIndex(of: new) ?? 0
        let distance = min(110, max(48, container.bounds.height * 0.12))
        animateWhenSwapped(tabs: tabs, newIndex: newIndex, snapshot: snapshot,
                           shift: newIndex > oldIndex ? distance : -distance,
                           reduceMotion: reduceMotion, triesLeft: 30)
    }

    /// Waits (briefly) until the new tab's page is the one in the container, then moves both pages.
    private static func animateWhenSwapped(
        tabs: UITabBarController,
        newIndex: Int,
        snapshot: UIView,
        shift: CGFloat,
        reduceMotion: Bool,
        triesLeft: Int
    ) {
        guard snapshot.superview != nil else { return }
        guard tabs.children.indices.contains(newIndex),
              tabs.selectedViewController === tabs.children[newIndex],
              let newView = tabs.children[newIndex].viewIfLoaded,
              newView.superview != nil
        else {
            if triesLeft > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) {
                    animateWhenSwapped(tabs: tabs, newIndex: newIndex, snapshot: snapshot, shift: shift,
                                       reduceMotion: reduceMotion, triesLeft: triesLeft - 1)
                }
            } else {
                snapshot.removeFromSuperview()
            }
            return
        }

        snapshot.superview?.bringSubviewToFront(snapshot)

        if reduceMotion {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
                snapshot.alpha = 0
            } completion: { _ in
                snapshot.removeFromSuperview()
            }
            return
        }

        newView.transform = CGAffineTransform(translationX: 0, y: shift)
        newView.alpha = 0

        // Shared vertical axis: the old page fades out quickly while drifting the way the content moves,
        // then the new page fades in as it rises (or drops) into place, so the two never blur together.
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            snapshot.transform = CGAffineTransform(translationX: 0, y: -shift * 0.35)
        }
        UIView.animate(withDuration: 0.11, delay: 0, options: [.curveEaseIn, .allowUserInteraction]) {
            snapshot.alpha = 0
        } completion: { _ in
            snapshot.removeFromSuperview()
        }

        UIView.animate(
            withDuration: 0.4,
            delay: 0,
            usingSpringWithDamping: 1,
            initialSpringVelocity: 0,
            options: [.allowUserInteraction]
        ) {
            newView.transform = .identity
        } completion: { _ in
            newView.transform = .identity
        }
        UIView.animate(withDuration: 0.22, delay: 0.08, options: [.curveEaseOut, .allowUserInteraction]) {
            newView.alpha = 1
        } completion: { _ in
            newView.alpha = 1
        }
    }

    /// The view that holds the tab pages (below the tab bar's own container).
    private static func pageContainer(of tabs: UITabBarController) -> UIView? {
        guard let page = tabs.selectedViewController?.viewIfLoaded else { return nil }
        return tabs.view.subviews.first { page.isDescendant(of: $0) }
    }

    private static func tabBarController() -> UITabBarController? {
        let window = EdgeBackMedia.mainWindow
            ?? UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.keyWindow }
                .first
        return find(in: window?.rootViewController)
    }

    private static func find(in controller: UIViewController?) -> UITabBarController? {
        guard let controller else { return nil }
        if let tabs = controller as? UITabBarController { return tabs }
        for child in controller.children {
            if let found = find(in: child) { return found }
        }
        return find(in: controller.presentedViewController)
    }
}
