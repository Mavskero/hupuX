import SwiftUI
import UIKit

enum BackSwipe {
    static func isRightward(_ x: CGFloat, _ y: CGFloat) -> Bool {
        x > abs(y) * 1.5
    }

    static func shouldFinish(distance: CGFloat, speed: CGFloat, width: CGFloat) -> Bool {
        distance >= min(110, width * 0.25) || (distance >= 32 && speed > 750)
    }
}

/// A sheet handles its own dismissal before a gesture can reach the navigation stack behind it.
struct UnifiedBackSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDiscard = false

    let hasDraft: Bool
    var isBusy = false
    @ViewBuilder var content: (_ close: @escaping () -> Void) -> Content

    var body: some View {
        content(requestClose)
            .interactiveDismissDisabled(hasDraft || isBusy)
            .presentationSizing(.form)
            .background {
                SheetBackGesture(locked: hasDraft || isBusy, isBusy: isBusy, requestClose: requestClose)
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
            }
            .alert("放弃编辑？", isPresented: $confirmDiscard) {
                Button("继续编辑", role: .cancel) {}
                Button("放弃", role: .destructive) { dismiss() }
            }
    }

    private func requestClose() {
        guard !isBusy else { return }
        if hasDraft { confirmDiscard = true }
        else { dismiss() }
    }
}

private struct SheetBackGesture: UIViewControllerRepresentable {
    let locked: Bool
    let isBusy: Bool
    let requestClose: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.locked = locked
        controller.isBusy = isBusy
        controller.requestClose = requestClose
        controller.installWhenPresented()
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: Void) {
        controller.uninstall()
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate, UIAdaptivePresentationControllerDelegate {
        var locked = false
        var isBusy = false
        var requestClose: (() -> Void)?

        private weak var host: UIViewController?
        private weak var presentation: UIPresentationController?
        private weak var originalDelegate: (any UIAdaptivePresentationControllerDelegate)?
        private lazy var swipe = UIPanGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            installWhenPresented()
        }

        func installWhenPresented() {
            // SwiftUI installs its presentation delegate during the same layout pass.
            DispatchQueue.main.async { [weak self] in self?.install() }
        }

        private func install() {
            guard viewIfLoaded?.window != nil,
                  let host = sequence(first: self as UIViewController, next: { $0.parent }).reversed().first(where: {
                      $0.presentingViewController != nil && $0.presentationController?.presentedViewController === $0
                  }),
                  let presentation = host.presentationController else { return }
            if self.host !== host || self.presentation !== presentation {
                uninstall()
                self.host = host
                self.presentation = presentation
                swipe.delegate = self
                swipe.maximumNumberOfTouches = 1
                host.view.addGestureRecognizer(swipe)
            }
            if presentation.delegate !== self {
                originalDelegate = presentation.delegate
                presentation.delegate = self
            }
        }

        func uninstall() {
            if let presentation, presentation.delegate === self {
                presentation.delegate = originalDelegate
            }
            swipe.view?.removeGestureRecognizer(swipe)
            host = nil
            presentation = nil
            originalDelegate = nil
        }

        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
            !locked && (originalDelegate?.presentationControllerShouldDismiss?(presentationController) ?? true)
        }

        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            if locked { requestClose?() }
            originalDelegate?.presentationControllerDidAttemptToDismiss?(presentationController)
        }

        func presentationControllerWillDismiss(_ presentationController: UIPresentationController) {
            originalDelegate?.presentationControllerWillDismiss?(presentationController)
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            originalDelegate?.presentationControllerDidDismiss?(presentationController)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard !isBusy, let host, host.presentedViewController == nil,
                  let touched = touch.view, let window = touched.window,
                  EdgeBackPreferences.direction(at: touch.location(in: window), in: window) == nil
            else { return false }
            return !sequence(first: touched, next: { $0.superview }).contains { view in
                if view is any UITextInput, view.isFirstResponder { return true }
                guard let scroll = view as? UIScrollView, scroll.isScrollEnabled else { return false }
                let inset = scroll.adjustedContentInset
                let horizontalRange = scroll.contentSize.width + inset.left + inset.right - scroll.bounds.width
                return horizontalRange > 1 && scroll.contentOffset.x > -inset.left + 1
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            let velocity = swipe.velocity(in: swipe.view)
            return BackSwipe.isRightward(velocity.x, velocity.y)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            guard let scroll = other.view as? UIScrollView else { return false }
            return other === scroll.panGestureRecognizer
        }

        @objc private func handleSwipe(_ gesture: UIPanGestureRecognizer) {
            guard gesture.state == .ended, let view = gesture.view else { return }
            let delta = gesture.translation(in: view)
            let speed = gesture.velocity(in: view).x
            guard BackSwipe.isRightward(delta.x, delta.y),
                  BackSwipe.shouldFinish(distance: delta.x, speed: speed, width: view.bounds.width) else { return }
            requestClose?()
        }
    }
}
