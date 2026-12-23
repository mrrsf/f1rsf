import SwiftUI

/// One or two fingers moving and resizing a floating window together, as in Photos.
/// SwiftUI's own drag is cancelled when a second finger lands, which made the window jump back to its corner.
struct MoveAndPinch: UIViewRepresentable {
    var enabled = true
    /// Whether a touch at this point in the window may move it.
    var accepts: (CGPoint) -> Bool = { _ in true }
    let began: () -> Void
    let moved: (CGSize) -> Void
    let pinched: (CGFloat, CGPoint) -> Void
    /// The speed when let go, or zero after a pinch.
    let ended: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.backgroundColor = .clear
        view.coordinator = context.coordinator
        context.coordinator.view = view
        return view
    }
    func updateUIView(_ view: Probe, context: Context) { context.coordinator.parent = self }
    static func dismantleUIView(_ view: Probe, coordinator: Coordinator) { coordinator.detach() }

    /// Invisible to touches, so taps still reach the map and buttons. The recognisers sit on the window.
    final class Probe: UIView {
        weak var coordinator: Coordinator?
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.attach(to: window)
        }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: MoveAndPinch
        weak var view: UIView?
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
        private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(stretched))
        private var active = Set<ObjectIdentifier>()
        private var didPinch = false
        private var speed = CGPoint.zero

        init(_ parent: MoveAndPinch) { self.parent = parent }

        func attach(to window: UIWindow?) {
            detach()
            guard let window else { return }
            pan.maximumNumberOfTouches = 2
            for gesture in [pan, pinch] as [UIGestureRecognizer] {
                gesture.delegate = self
                window.addGestureRecognizer(gesture)
            }
        }
        func detach() {
            for gesture in [pan, pinch] as [UIGestureRecognizer] { gesture.view?.removeGestureRecognizer(gesture) }
            active = []
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard parent.enabled, let view, view.window?.rootViewController?.presentedViewController == nil else { return false }
            // Once it's being moved, a second finger may land just outside a small window.
            let point = touch.location(in: view)
            if !active.isEmpty { return view.bounds.insetBy(dx: -80, dy: -80).contains(point) }
            return view.bounds.contains(point) && parent.accepts(point)
        }
        func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
            (a === pan && b === pinch) || (a === pinch && b === pan)
        }

        private func start(_ gesture: UIGestureRecognizer) {
            if active.isEmpty { didPinch = false; speed = .zero; parent.began() }
            active.insert(ObjectIdentifier(gesture))
        }
        private func finish(_ gesture: UIGestureRecognizer) {
            guard active.remove(ObjectIdentifier(gesture)) != nil, active.isEmpty else { return }
            parent.ended(didPinch ? .zero : speed)
        }

        @objc private func panned() {
            switch pan.state {
            case .began, .changed:
                if pan.state == .began { start(pan) }
                let move = pan.translation(in: pan.view)
                pan.setTranslation(.zero, in: pan.view)
                parent.moved(CGSize(width: move.x, height: move.y))
            case .ended, .cancelled, .failed:
                speed = pan.state == .ended ? pan.velocity(in: pan.view) : .zero
                finish(pan)
            default: break
            }
        }
        @objc private func stretched() {
            switch pinch.state {
            case .began, .changed:
                if pinch.state == .began { start(pinch) }
                didPinch = true
                if pinch.numberOfTouches >= 2, let view { parent.pinched(pinch.scale, pinch.location(in: view)) }
                pinch.scale = 1
            case .ended, .cancelled, .failed: finish(pinch)
            default: break
            }
        }
    }
}
