import SwiftUI

/// The race being watched. It lives above the tabs, so it can shrink to a small window and keep playing.
@MainActor @Observable final class PlayerHub {
    static let shared = PlayerHub()
    struct Item: Identifiable {
        let id = UUID()
        let row: RacingLap.Session
        let showMap: Bool
    }
    private(set) var item: Item?
    var mini = false
    @ObservationIgnored weak var clock: VideoClock?
    @ObservationIgnored weak var window: UIWindow?

    var isFull: Bool { item != nil && !mini }

    func open(_ row: RacingLap.Session, showMap: Bool = false) {
        withAnimation(.snappy) {
            if item?.row.id != row.id { item = Item(row: row, showMap: showMap) }
            mini = false
        }
    }
    func shrink() { withAnimation(.snappy) { mini = true } }
    func expand() { withAnimation(.snappy) { mini = false } }
    func close() {
        withAnimation(.snappy) { item = nil }
        mini = false
        clock = nil
    }
}

struct PlayerHost: View {
    let item: PlayerHub.Item
    @State private var hub = PlayerHub.shared
    @AppStorage("pitwall.mini.x") private var x = 1.0
    @AppStorage("pitwall.mini.y") private var y = 1.0
    @AppStorage("pitwall.mini.width") private var width = 330.0
    @State private var held: CGRect?

    /// The player is laid out at this size and scaled down, so the map stays where he left it.
    private static let canvas = CGSize(width: 640, height: 360)
    private static let ratio: CGFloat = 9 / 16

    /// Clear of the screen edges and the tab bar.
    private func bounds(_ screen: CGSize) -> CGRect {
        CGRect(x: 8, y: 4, width: max(1, screen.width - 16), height: max(1, screen.height - 64))
    }
    private func widths(_ bounds: CGRect) -> ClosedRange<CGFloat> { 170...max(171, min(700, bounds.width, bounds.height / Self.ratio)) }
    private func resting(_ bounds: CGRect) -> CGRect {
        let range = widths(bounds), w = min(range.upperBound, max(range.lowerBound, width))
        return FloatMath.clamp(CGRect(x: bounds.minX + bounds.width * x - w / 2, y: bounds.minY + bounds.height * y - w * Self.ratio / 2,
                                      width: w, height: w * Self.ratio), in: bounds)
    }

    var body: some View {
        GeometryReader { geo in
            let mini = hub.mini, room = bounds(geo.size)
            let window = mini ? (held ?? resting(room)) : CGRect(origin: .zero, size: geo.size)
            RacingLapPlayer(row: item.row, showMap: item.showMap, mini: mini)
                .id(item.id)
                .frame(width: mini ? Self.canvas.width : geo.size.width, height: mini ? Self.canvas.height : geo.size.height)
                .allowsHitTesting(!mini)
                .scaleEffect(mini ? window.width / Self.canvas.width : 1, anchor: .topLeading)
                .frame(width: window.width, height: window.height, alignment: .topLeading)
                .clipShape(MiniShape(radius: mini ? 14 : 0, outset: mini ? 0 : 3000))
                .shadow(color: .black.opacity(mini ? 0.6 : 0), radius: 12, y: 4)
                .overlay {
                    if mini, let clock = hub.clock {
                        MiniControls(clock: clock).contentShape(Rectangle()).onTapGesture { hub.expand() }
                            .background(mover(room))
                    }
                }
                .offset(x: window.minX, y: window.minY)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: hub.mini)
        .onChange(of: hub.mini) { _, _ in held = nil }
    }

    private func mover(_ bounds: CGRect) -> some View {
        MoveAndPinch(began: { held = resting(bounds) },
                     moved: { step in held = held?.offsetBy(dx: step.width, dy: step.height) },
                     pinched: { factor, point in
                         held = held.map { FloatMath.pinch($0, by: factor, at: point, widths: widths(bounds), ratio: Self.ratio) }
                     },
                     ended: { speed in
                         guard let window = held else { return }
                         let rest: CGRect
                         switch FloatMath.settle(window, velocity: speed, in: bounds) {
                         case .here(let r), .offLeft(let r), .offRight(let r): rest = r
                         }
                         withAnimation(.snappy) {
                             x = (rest.midX - bounds.minX) / bounds.width
                             y = (rest.midY - bounds.minY) / bounds.height
                             width = rest.width
                             held = nil
                         }
                     })
    }
}

private struct MiniControls: View {
    @ObservedObject var clock: VideoClock
    var body: some View {
        ZStack {
            Color.clear
            VStack {
                HStack {
                    button("xmark", "Close") { PlayerHub.shared.close() }
                    Spacer()
                    button("arrow.up.left.and.arrow.down.right", "Open player") { PlayerHub.shared.expand() }
                }
                Spacer()
                HStack {
                    button(clock.tick.running || clock.tick.buffering ? "pause.fill" : "play.fill", "Play or pause") {
                        clock.send(clock.tick.running || clock.tick.buffering ? "pause" : "play")
                    }
                    Spacer()
                }
            }.padding(6)
        }
    }

    private func button(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.caption.bold()).foregroundStyle(.white).frame(width: 30, height: 30)
                .background(.black.opacity(0.55), in: Circle())
        }.buttonStyle(.plain).accessibilityLabel(name)
    }
}

/// Rounds the small window without clipping the full player, whose background runs under the safe areas.
private struct MiniShape: Shape {
    var radius: CGFloat
    var outset: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(roundedRect: rect.insetBy(dx: -outset, dy: -outset), cornerRadius: radius, style: .continuous)
    }
}
