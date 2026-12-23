import SwiftUI

/// Sees a swipe up from the bottom edge. Used with `defersSystemGestures`, which hands Pit Wall that swipe before iOS acts on it.
struct SwipeAway: UIViewRepresentable {
    let enabled: Bool
    let action: () -> Void

    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ view: Anchor, context: Context) {
        view.swipe.isEnabled = enabled
        view.swipe.action = action
    }
    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.swipe.view?.removeGestureRecognizer(view.swipe) }

    final class Anchor: UIView {
        let swipe = Swipe()
        init() { super.init(frame: .zero); isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { fatalError() }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            swipe.view?.removeGestureRecognizer(swipe)
            window?.addGestureRecognizer(swipe)
        }
    }

    /// Only watches. It never takes touches from anything else.
    final class Swipe: UIGestureRecognizer, UIGestureRecognizerDelegate {
        var action: () -> Void = {}
        private var start: CGPoint?
        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
            delegate = self
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard start == nil, numberOfTouches <= 1, let window = view, let point = touches.first?.location(in: window),
                  point.y > window.bounds.height - max(20, window.safeAreaInsets.bottom) - 4 else { start = nil; return }
            start = point
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let from = start, let point = touches.first?.location(in: view) else { return }
            let up = from.y - point.y, across = abs(point.x - from.x)
            if across > 30 && across > up { start = nil }
            else if up > 28 { start = nil; action() }
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { start = nil; state = .failed }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { start = nil; state = .failed }
        override func reset() { start = nil }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
