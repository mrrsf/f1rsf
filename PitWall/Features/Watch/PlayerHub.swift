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
    @AppStorage("pitwall.mini.right") private var right = true
    @AppStorage("pitwall.mini.bottom") private var bottom = true
    @AppStorage("pitwall.mini.width") private var width = 330.0
    @GestureState(resetTransaction: Transaction(animation: .snappy)) private var drag = CGSize.zero
    @GestureState private var pinch: CGFloat = 1

    /// The player is laid out at this size and scaled down, so the map stays where he left it.
    private static let canvas = CGSize(width: 640, height: 360)

    var body: some View {
        GeometryReader { geo in
            let mini = hub.mini
            let shown = min(geo.size.width - 20, max(200, width * pinch))
            let scale = mini ? shown / Self.canvas.width : 1
            let size = mini ? CGSize(width: shown, height: shown * 9 / 16) : geo.size
            let home = mini ? CGPoint(x: right ? geo.size.width - size.width - 10 : 10,
                                      y: bottom ? geo.size.height - size.height - 62 : 10) : .zero
            RacingLapPlayer(row: item.row, showMap: item.showMap, mini: mini)
                .id(item.id)
                .frame(width: mini ? Self.canvas.width : geo.size.width, height: mini ? Self.canvas.height : geo.size.height)
                .allowsHitTesting(!mini)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipShape(MiniShape(radius: mini ? 14 : 0, outset: mini ? 0 : 3000))
                .shadow(color: .black.opacity(mini ? 0.6 : 0), radius: 12, y: 4)
                .overlay {
                    if mini, let clock = hub.clock {
                        MiniControls(clock: clock)
                            .contentShape(Rectangle())
                            .onTapGesture { hub.expand() }
                            .gesture(move(geo.size, size, home).simultaneously(with: stretch))
                    }
                }
                .offset(x: home.x + (mini ? drag.width : 0), y: home.y + (mini ? drag.height : 0))
        }
        .sensoryFeedback(.impact(weight: .light), trigger: "\(right)\(bottom)\(hub.mini)")
    }

    private func move(_ screen: CGSize, _ size: CGSize, _ home: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in
                withAnimation(.snappy) {
                    right = home.x + size.width / 2 + value.predictedEndTranslation.width > screen.width / 2
                    bottom = home.y + size.height / 2 + value.predictedEndTranslation.height > screen.height / 2
                }
            }
    }

    private var stretch: some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in width = min(620, max(200, width * value.magnification)) }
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
