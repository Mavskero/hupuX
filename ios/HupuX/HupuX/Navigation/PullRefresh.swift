//
//  PullRefresh.swift
//  HupuX
//
//  可配置触发距离的下拉刷新组件：不接管 UIScrollView.delegate，不拦截点击与边缘侧滑，
//  直接观察纵向滚动视图自身的拖动手势，按用户设置的触发距离（pt）控制松手刷新与震动反馈。
//

import Observation
import SwiftUI
import UIKit

enum PullRefreshPreferences {
    static let triggerKey = "pullRefresh.trigger"
    static let hapticsKey = "pullRefresh.haptics"
    static let defaultTrigger: Double = 70
    static let triggers: ClosedRange<Double> = 40...240

    static var trigger: Double {
        let raw = (UserDefaults.standard.object(forKey: triggerKey) as? NSNumber)?.doubleValue ?? defaultTrigger
        return clamped(raw)
    }

    static var haptics: Bool {
        UserDefaults.standard.object(forKey: hapticsKey) as? Bool ?? true
    }

    static func clamped(_ value: Double) -> Double {
        value.isFinite ? min(max(value, triggers.lowerBound), triggers.upperBound) : defaultTrigger
    }

    static func reset(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: triggerKey)
        defaults.removeObject(forKey: hapticsKey)
    }
}

extension View {
    /// 可配置触发距离的下拉刷新（在「设置 → 下拉刷新」调整触发距离与震动）。
    func hupuRefreshable(_ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        modifier(HupuPullRefreshModifier(action: action))
    }
}

private struct HupuPullRefreshModifier: ViewModifier {
    let action: @MainActor @Sendable () async -> Void

    @AppStorage(PullRefreshPreferences.triggerKey) private var trigger = PullRefreshPreferences.defaultTrigger
    @AppStorage(PullRefreshPreferences.hapticsKey) private var hapticsEnabled = true
    @State private var model = PullRefreshModel()

    func body(content: Content) -> some View {
        let threshold = PullRefreshPreferences.clamped(trigger)
        content
            .scrollBounceBehavior(.always, axes: .vertical)
            .background {
                PullRefreshMarker(
                    onChanged: { distance in
                        model.drag(distance, threshold: threshold, haptics: hapticsEnabled)
                    },
                    onReleased: { distance in
                        model.release(distance, threshold: threshold, action: action)
                    }
                )
            }
            .overlay(alignment: .top) {
                PullRefreshIndicator(model: model)
            }
            .accessibilityAction(named: "刷新") {
                model.start(action)
            }
            .onDisappear {
                model.stop()
            }
    }
}

@MainActor
@Observable
private final class PullRefreshModel {
    var progress: Double = 0
    var armed = false
    var refreshing = false

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var runToken = UUID()
    @ObservationIgnored private let feedback = UIImpactFeedbackGenerator(style: .medium)

    func drag(_ distance: Double, threshold: Double, haptics: Bool) {
        guard !refreshing else { return }
        let clamped = max(0, distance)
        let next = min(1, clamped / max(1, threshold))
        if progress == 0, next > 0, haptics {
            feedback.prepare()
        }
        let reached = clamped >= threshold
        if reached, !armed, haptics {
            feedback.impactOccurred()
        }
        if armed != reached {
            armed = reached
        }
        if next == 0 || next == 1 || abs(next - progress) > 0.015 {
            progress = next
        }
    }

    func release(_ distance: Double, threshold: Double, action: @escaping @MainActor @Sendable () async -> Void) {
        armed = false
        guard !refreshing else { return }
        if distance >= threshold {
            start(action)
        } else if progress != 0 {
            withAnimation(.easeOut(duration: 0.18)) {
                progress = 0
            }
        }
    }

    func start(_ action: @escaping @MainActor @Sendable () async -> Void) {
        guard !refreshing else { return }
        refreshing = true
        progress = 1
        let token = UUID()
        runToken = token
        task = Task { [weak self] in
            let startTime = ContinuousClock.now
            await action()
            let elapsed = ContinuousClock.now - startTime
            let minVisible: Duration = .milliseconds(350)
            if elapsed < minVisible {
                try? await Task.sleep(for: minVisible - elapsed)
            }
            guard !Task.isCancelled, let self, self.runToken == token else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                self.refreshing = false
                self.progress = 0
            }
            self.task = nil
        }
    }

    func stop() {
        runToken = UUID()
        task?.cancel()
        task = nil
        refreshing = false
        armed = false
        progress = 0
    }
}

private struct PullRefreshIndicator: View {
    let model: PullRefreshModel

    var body: some View {
        if model.refreshing || model.progress > 0.03 {
            HStack(spacing: 8) {
                ZStack {
                    if model.refreshing {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Theme.red)
                    } else {
                        Circle()
                            .stroke(Theme.textTertiary.opacity(0.25), lineWidth: 2.2)
                        Circle()
                            .trim(from: 0, to: model.progress)
                            .stroke(Theme.red, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                }
                .frame(width: 18, height: 18)

                Text(model.refreshing ? "刷新中…" : (model.armed ? "松开刷新" : "下拉刷新"))
                    .font(Theme.font(12, weight: .semibold))
                    .foregroundStyle(model.armed || model.refreshing ? Theme.red : Theme.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Theme.cardBg, in: Capsule())
            .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
            .offset(y: model.refreshing ? 12 : (48 * model.progress - 36))
            .opacity(model.refreshing ? 1 : min(1, model.progress * 1.4))
            .allowsHitTesting(false)
            .accessibilityHidden(!model.refreshing)
            .accessibilityLabel("正在刷新")
        }
    }
}

private struct PullRefreshMarker: UIViewRepresentable {
    let onChanged: (Double) -> Void
    let onReleased: (Double) -> Void

    final class TouchObserver: UIGestureRecognizer {
        weak var marker: Marker?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if let touch = touches.first {
                marker?.handleTouch(touch)
            }
            state = .failed
        }

        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    }

    final class Marker: UIView {
        var onChanged: ((Double) -> Void)?
        var onReleased: ((Double) -> Void)?

        private static let owners = NSMapTable<UIScrollView, Marker>.weakToWeakObjects()

        private let observer = TouchObserver()
        private weak var host: UIView?
        private weak var scrollView: UIScrollView?
        private var possible = false
        private var pullDistance: Double = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            observer.marker = self
            observer.cancelsTouchesInView = false
            observer.delaysTouchesBegan = false
            observer.delaysTouchesEnded = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            if window != nil {
                DispatchQueue.main.async { [weak self] in self?.mount() }
            }
        }

        func mount() {
            guard let window, host == nil else { return }
            var responder: UIResponder? = self
            while let current = responder {
                if let vc = current as? UIViewController,
                   let view = vc.viewIfLoaded,
                   isDescendant(of: view),
                   view.bounds.width > 30 {
                    host = view
                    view.addGestureRecognizer(observer)
                    return
                }
                responder = current.next
            }
            host = window
            window.addGestureRecognizer(observer)
        }

        func detach() {
            if let scroll = scrollView, Self.owners.object(forKey: scroll) === self {
                Self.owners.removeObject(forKey: scroll)
            }
            host?.removeGestureRecognizer(observer)
            host = nil
            scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(handlePan(_:)))
            scrollView = nil
            possible = false
            pullDistance = 0
        }

        func handleTouch(_ touch: UITouch) {
            guard window != nil,
                  bounds.contains(touch.location(in: self)),
                  let hit = touch.view else { return }
            attach(to: hit)
        }

        private func attach(to hit: UIView) {
            guard let host, hit.isDescendant(of: host) else { return }
            var ancestor: UIView? = self
            while let view = ancestor {
                if view.isHidden || view.alpha <= 0.01 { return }
                ancestor = view.superview
            }

            ancestor = hit
            while let view = ancestor {
                if let scroll = view as? UIScrollView,
                   scroll.isScrollEnabled,
                   !scroll.isPagingEnabled,
                   !(scroll is UITextView),
                   scroll.zoomScale <= scroll.minimumZoomScale + 0.01,
                   scroll.contentSize.width <= scroll.bounds.width + 2,
                   scroll.bounds.width >= bounds.width * 0.6,
                   scroll.bounds.height >= min(80, bounds.height * 0.4) {
                    if let prior = Self.owners.object(forKey: scroll),
                       prior !== self,
                       prior.window != nil,
                       !prior.isHidden,
                       prior.bounds.width * prior.bounds.height + 2 < bounds.width * bounds.height {
                        return
                    }
                    if scrollView !== scroll {
                        if let old = scrollView {
                            old.panGestureRecognizer.removeTarget(self, action: #selector(handlePan(_:)))
                            if Self.owners.object(forKey: old) === self {
                                Self.owners.removeObject(forKey: old)
                            }
                        }
                        scrollView = scroll
                        scroll.panGestureRecognizer.addTarget(self, action: #selector(handlePan(_:)))
                    }
                    Self.owners.setObject(self, forKey: scroll)
                    possible = scroll.contentOffset.y + scroll.adjustedContentInset.top <= 2
                    pullDistance = 0
                    return
                }
                if view === host { return }
                ancestor = view.superview
            }
        }

        @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard possible || gesture.state == .began else { return }
            guard let scroll = scrollView,
                  gesture === scroll.panGestureRecognizer,
                  Self.owners.object(forKey: scroll) === self else { return }

            let translation = gesture.translation(in: self)
            if gesture.state == .began {
                possible = scroll.contentOffset.y + scroll.adjustedContentInset.top <= 2 && translation.y >= 0
            }
            guard possible else { return }

            switch gesture.state {
            case .began, .changed, .ended:
                let atTop = scroll.contentOffset.y + scroll.adjustedContentInset.top <= 2
                let vertical = abs(translation.y) >= abs(translation.x) * 1.05
                pullDistance = (vertical && (gesture.state == .ended || atTop)) ? max(0, translation.y) : 0
                if gesture.state == .ended {
                    possible = false
                    onReleased?(pullDistance)
                } else {
                    onChanged?(pullDistance)
                }
            case .cancelled, .failed:
                possible = false
                onReleased?(0)
            default:
                break
            }
        }
    }

    func makeUIView(context: Context) -> Marker { Marker() }

    func updateUIView(_ uiView: Marker, context: Context) {
        uiView.onChanged = onChanged
        uiView.onReleased = onReleased
        uiView.mount()
    }

    static func dismantleUIView(_ uiView: Marker, coordinator: ()) {
        uiView.detach()
        uiView.onChanged = nil
        uiView.onReleased = nil
    }
}
