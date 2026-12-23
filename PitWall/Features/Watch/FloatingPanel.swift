import SwiftUI

/// A small window over the video: put it anywhere, pinch to resize around your fingers, flick it to a corner,
/// or throw it off the side to tuck it away.
struct FloatingPanel<Content: View, Options: View>: View {
    let area: CGRect
    /// The player's buttons are showing, so keep clear of them.
    let controls: Bool
    /// Off when the whole player is shrunk or in full screen.
    let movable: Bool
    /// A scrolling list needs its own drags, so then only the top edge moves the window.
    let dragAnywhere: Bool
    @ViewBuilder var content: Content
    @ViewBuilder var options: Options

    // The middle of the window as a share of the video, so it survives folding and rotating.
    @AppStorage("pitwall.map.x") private var x = 0.85
    @AppStorage("pitwall.map.y") private var y = 0.25
    @AppStorage("pitwall.map.scale") private var scale = 0.29
    @AppStorage("pitwall.map.tucked") private var tucked = false
    @AppStorage("pitwall.map.shade") private var shade = 0.5
    @State private var held: CGRect?

    static var ratio: CGFloat { 0.82 }
    private var widths: ClosedRange<CGFloat> { 140...max(141, min(area.width * 0.75, (area.height - 8) / Self.ratio)) }
    private var bounds: CGRect { area.insetBy(dx: 6, dy: 4) }

    private var resting: CGRect {
        let width = min(widths.upperBound, max(widths.lowerBound, area.width * scale)), height = width * Self.ratio
        let window = CGRect(x: area.minX + area.width * x - width / 2, y: area.minY + area.height * y - height / 2, width: width, height: height)
        var free = bounds
        if controls {
            // Step out of the way of the buttons if there's room.
            let top = area.minY + 50, bottom = area.maxY - 92
            if bottom - top >= height { free = CGRect(x: bounds.minX, y: top, width: bounds.width, height: bottom - top) }
            else if window.minY < top { free = CGRect(x: bounds.minX, y: min(top, bounds.maxY - height), width: bounds.width, height: height) }
        }
        return FloatMath.clamp(window, in: free)
    }

    var body: some View {
        let window = held ?? resting
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            if tucked {
                tab
            } else {
                content
                    .frame(width: window.width, height: window.height)
                    .background(Color.black.opacity(shade))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(alignment: .top) {
                        Capsule().fill(.white.opacity(0.45)).frame(width: 34, height: 4).padding(.top, 6).allowsHitTesting(false)
                    }
                    .background(mover)
                    .overlay(alignment: .topTrailing) { menu }
                    .offset(x: window.minX, y: window.minY)
                    .animation(held == nil ? .snappy : nil, value: controls)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: tucked)
        // A swipe out of the app can cut a drag short, which left the window wherever the finger was, even off the screen.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in held = nil }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            held = nil
            AppLog.add("map", "Back: \(tucked ? "tucked away" : "at \(Int(resting.minX)),\(Int(resting.minY)) size \(Int(resting.width))") in \(Int(area.width))x\(Int(area.height))")
        }
    }

    private var mover: some View {
        MoveAndPinch(enabled: movable,
                     accepts: { point in
                         let width = (held ?? resting).width
                         if point.x > width - 42 && point.y < 42 { return false }
                         return dragAnywhere || point.y < 28
                     },
                     began: { held = resting },
                     moved: { step in held = held?.offsetBy(dx: step.width, dy: step.height) },
                     pinched: { factor, point in
                         held = held.map { FloatMath.pinch($0, by: factor, at: point, widths: widths, ratio: Self.ratio) }
                     },
                     ended: { speed in
                         guard let window = held else { return }
                         withAnimation(.snappy) {
                             switch FloatMath.settle(window, velocity: speed, in: bounds) {
                             case .here(let rest): keep(rest)
                             case .offLeft(let rest), .offRight(let rest): keep(rest); tucked = true
                             }
                             held = nil
                         }
                     })
    }

    private func keep(_ window: CGRect) {
        guard area.width > 0, area.height > 0 else { return }
        x = (window.midX - area.minX) / area.width
        y = (window.midY - area.minY) / area.height
        scale = window.width / area.width
    }

    private var menu: some View {
        Menu {
            options
            Menu("Size") {
                Button("Small") { withAnimation(.snappy) { scale = 0.22 } }
                Button("Medium") { withAnimation(.snappy) { scale = 0.29 } }
                Button("Large") { withAnimation(.snappy) { scale = 0.45 } }
            }
            Picker("Background", selection: $shade) {
                Text("Clear").tag(0.15)
                Text("Dimmed").tag(0.5)
                Text("Solid").tag(0.92)
            }.pickerStyle(.menu)
            Button("Tuck away") { withAnimation(.snappy) { tucked = true } }
        } label: {
            Image(systemName: "ellipsis").font(.caption.bold()).frame(width: 30, height: 30)
                .background(.black.opacity(0.35), in: Circle())
        }.padding(4).accessibilityLabel("Map options")
    }

    private var tab: some View {
        Button { withAnimation(.snappy) { tucked = false } } label: {
            Image(systemName: x > 0.5 ? "chevron.left" : "chevron.right").font(.caption.bold())
                .frame(width: 26, height: 60)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .padding(.horizontal, 6).padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: x > 0.5 ? area.maxX - 38 : area.minX, y: area.midY - 40)
        .accessibilityLabel("Show map")
    }
}
