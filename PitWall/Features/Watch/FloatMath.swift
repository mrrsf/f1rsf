import Foundation

/// Where a floating window goes while it's dragged, pinched and let go.
enum FloatMath {
    /// Grow or shrink around the point between the fingers, so what's under them stays under them.
    /// `point` is measured from the window's own top-left corner.
    static func pinch(_ window: CGRect, by factor: CGFloat, at point: CGPoint, widths: ClosedRange<CGFloat>, ratio: CGFloat) -> CGRect {
        guard window.width > 0, factor > 0 else { return window }
        let width = min(widths.upperBound, max(widths.lowerBound, window.width * factor)), real = width / window.width
        return CGRect(x: window.minX + point.x * (1 - real), y: window.minY + point.y * (1 - real), width: width, height: width * ratio)
    }

    static func clamp(_ window: CGRect, in bounds: CGRect) -> CGRect {
        CGRect(x: max(bounds.minX, min(bounds.maxX - window.width, window.minX)),
               y: max(bounds.minY, min(bounds.maxY - window.height, window.minY)), width: window.width, height: window.height)
    }

    enum Rest: Equatable { case here(CGRect), offLeft(CGRect), offRight(CGRect) }

    /// Let go gently and it stays put. Flick it and it glides to the corner it was thrown at, or off the side.
    static func settle(_ window: CGRect, velocity: CGPoint, in bounds: CGRect) -> Rest {
        let flicked = hypot(velocity.x, velocity.y) > 700
        let reach: CGFloat = flicked ? 0.2 : 0
        let x = window.midX + velocity.x * reach, y = window.midY + velocity.y * reach
        let resting = clamp(window, in: bounds)
        if x > bounds.maxX { return .offRight(resting) }
        if x < bounds.minX { return .offLeft(resting) }
        guard flicked else { return .here(resting) }
        return .here(CGRect(x: x > bounds.midX ? bounds.maxX - window.width : bounds.minX,
                            y: y > bounds.midY ? bounds.maxY - window.height : bounds.minY, width: window.width, height: window.height))
    }
}
