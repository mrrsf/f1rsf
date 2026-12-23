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
            if let window { PlayerHub.shared.window = window }
        }
    }

    /// Only watches. It never takes touches from anything else.
    final class Swipe: UIGestureRecognizer, UIGestureRecognizerDelegate {
        var action: () -> Void = {}
        private var start: CGPoint?
        /// When a finger last landed on the bottom edge, for the log.
        static var lastTouch = Date.distantPast
        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
            delegate = self
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let window = view, let point = touches.first?.location(in: window),
                  point.y > window.bounds.height - max(36, window.safeAreaInsets.bottom + 8) else { start = nil; return }
            start = point
            Self.lastTouch = Date()
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let from = start, let point = touches.first?.location(in: view) else { return }
            let up = from.y - point.y, across = abs(point.x - from.x)
            if across > 30 && across > up { start = nil }
            else if up > 12 {
                start = nil
                action()
                state = .failed   // done with this finger, even if the app leaves before it lifts
            }
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { start = nil; state = .failed }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { start = nil; state = .failed }
        override func reset() { start = nil }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

/// WebKit puts its own see-through window over the app to move a video in and out of the small window. If iOS cancels that
/// part-way, the window stays and swallows every touch while everything underneath carries on.
@MainActor enum StrayWindows {
    static func clear() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              let ours = PlayerHub.shared.window ?? scene.windows.first else { return }
        for window in scene.windows where window !== ours && !window.isHidden {
            let root = window.rootViewController.map { String(describing: type(of: $0)) } ?? "none"
            let kind = String(describing: type(of: window))
            // Plain windows with a plain controller are WebKit's. The keyboard, menus and alerts have classes of their own.
            let stray = kind == "UIWindow" && (root == "UIViewController" || root.contains("Web") || root.contains("AVPlayer"))
            AppLog.add("touch", "Window over the app: \(kind) / \(root), level \(Int(window.windowLevel.rawValue)), touches \(window.isUserInteractionEnabled ? "on" : "off")\(stray ? ", now letting touches through" : "")")
            if stray { window.isUserInteractionEnabled = false }
        }
        if !ours.isKeyWindow { ours.makeKey() }
        // A finger that was down as the app closed can leave gestures waiting for it forever.
        for gesture in (ours.gestureRecognizers ?? []) + (ours.rootViewController?.view.gestureRecognizers ?? [])
        where gesture.isEnabled && !String(describing: type(of: gesture)).contains("System") && (gesture.state == .began || gesture.state == .changed || gesture.numberOfTouches > 0) {
            AppLog.add("touch", "Freed a stuck gesture: \(type(of: gesture))")
            gesture.isEnabled = false
            gesture.isEnabled = true
        }
    }
}
