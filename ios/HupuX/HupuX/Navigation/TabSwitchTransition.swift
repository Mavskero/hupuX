import SwiftUI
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
        let distance = shiftDistance(for: container)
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
        animateSwap(snapshot: snapshot, incoming: newView, shift: shift, reduceMotion: reduceMotion)
    }

    /// Moves `incoming` into place along the vertical axis while `snapshot` (the old page) leaves.
    /// A positive `shift` brings the new page up from below; a negative one drops it from above.
    static func animateSwap(snapshot: UIView, incoming newView: UIView, shift: CGFloat, reduceMotion: Bool) {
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

    static func shiftDistance(for view: UIView) -> CGFloat {
        min(110, max(48, view.bounds.height * 0.12))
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

/// Switching the zone in the 发现 sidebar: the list column pushes up or pulls down like the tab buttons,
/// following the order of the rows (全部专区 on top, then the pinned zones).
@MainActor
enum ZoneColumnTransition {
    private static var columns: [AppTab: WeakNavigation] = [:]
    private static weak var activeSnapshot: UIView?

    private final class WeakNavigation {
        weak var controller: UINavigationController?
        init(_ controller: UINavigationController) { self.controller = controller }
    }

    /// The list column's navigation controller, reported by its root page.
    static func register(_ navigation: UINavigationController, for tab: AppTab) {
        if columns[tab]?.controller !== navigation {
            columns[tab] = WeakNavigation(navigation)
        }
    }

    /// Runs `change` (which replaces the page in the list column) with a vertical move from row
    /// `from` to row `to` of the sidebar.
    static func perform(tab: AppTab, from: Double, to: Double, reduceMotion: Bool, change: () -> Void) {
        guard from != to,
              let navigation = columns[tab]?.controller,
              let column = navigation.view,
              column.window != nil,
              let container = column.superview,
              let snapshot = column.snapshotView(afterScreenUpdates: false)
        else {
            change()
            return
        }

        activeSnapshot?.removeFromSuperview()
        snapshot.frame = column.frame
        snapshot.isUserInteractionEnabled = false
        container.insertSubview(snapshot, aboveSubview: column)
        activeSnapshot = snapshot

        let oldTop = navigation.topViewController
        let oldCount = navigation.viewControllers.count

        // The page changes in place; the move is all in the animation below.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { change() }

        let distance = TabSwitchTransition.shiftDistance(for: column)
        animateWhenSwapped(
            navigation: navigation, oldTop: oldTop, oldCount: oldCount, snapshot: snapshot,
            shift: to > from ? distance : -distance, reduceMotion: reduceMotion, triesLeft: 60
        )
    }

    /// The old page stays on top as a snapshot until the column shows the new one (building a zone page
    /// can take a moment); only then do the two move, so the move is never spent on a blank column.
    private static func animateWhenSwapped(
        navigation: UINavigationController,
        oldTop: UIViewController?,
        oldCount: Int,
        snapshot: UIView,
        shift: CGFloat,
        reduceMotion: Bool,
        triesLeft: Int
    ) {
        guard snapshot.superview != nil else { return }
        // Going from one zone to another, SwiftUI keeps the same page controller and only swaps what it
        // shows, so there is no new controller to wait for: a few turns of the run loop are enough (a slow
        // page holds the main thread anyway, and the turns only come after it is built).
        let swapped = navigation.topViewController !== oldTop
            || navigation.viewControllers.count != oldCount
            || triesLeft <= 57
        if !swapped || navigation.transitionCoordinator != nil || navigation.topViewController?.viewIfLoaded?.window == nil {
            guard triesLeft > 0 else {
                snapshot.removeFromSuperview()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) {
                animateWhenSwapped(navigation: navigation, oldTop: oldTop, oldCount: oldCount, snapshot: snapshot,
                                   shift: shift, reduceMotion: reduceMotion, triesLeft: triesLeft - 1)
            }
            return
        }
        // One more turn so SwiftUI has laid out the new page before it shows.
        DispatchQueue.main.async {
            guard snapshot.superview != nil, let column = navigation.view else { return }
            column.layoutIfNeeded()
            snapshot.superview?.bringSubviewToFront(snapshot)
            TabSwitchTransition.animateSwap(snapshot: snapshot, incoming: column, shift: shift, reduceMotion: reduceMotion)
        }
    }
}
