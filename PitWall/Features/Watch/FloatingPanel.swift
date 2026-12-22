import SwiftUI

/// A small window over the video: drag or flick it to any corner, pinch to resize, flick it off the side to tuck it away.
struct FloatingPanel<Content: View, Options: View>: View {
    let area: CGRect
    /// The player's buttons are showing, so keep clear of them.
    let controls: Bool
    /// A scrolling list needs its own drags, so then only the handle moves the window.
    let dragAnywhere: Bool
    @ViewBuilder var content: Content
    @ViewBuilder var options: Options

    @AppStorage("pitwall.map.right") private var right = true
    @AppStorage("pitwall.map.bottom") private var bottom = false
    @AppStorage("pitwall.map.scale") private var scale = 0.29
    @AppStorage("pitwall.map.tucked") private var tucked = false
    @AppStorage("pitwall.map.shade") private var shade = 0.5
    @GestureState(resetTransaction: Transaction(animation: .snappy)) private var drag = CGSize.zero
    @GestureState private var pinch: CGFloat = 1

    static var ratio: CGFloat { 0.82 }

    private var size: CGSize {
        let limit = max(150, min(area.width * 0.7, (area.height - 20) / Self.ratio))
        let width = min(limit, max(150, area.width * scale * pinch))
        return CGSize(width: width, height: width * Self.ratio)
    }

    private func origin(_ size: CGSize) -> CGPoint {
        let top = area.minY + (controls ? 54 : 10), low = area.maxY - size.height - (controls ? 100 : 10)
        return CGPoint(x: right ? area.maxX - size.width - 10 : area.minX + 10,
                       y: max(area.minY + 4, bottom ? low : min(top, area.maxY - size.height - 4)))
    }

    var body: some View {
        let size = size, home = origin(size)
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            if tucked {
                tab
            } else {
                content
                    .frame(width: size.width, height: size.height)
                    .background(Color.black.opacity(shade))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(Rectangle())
                    .gesture(move(size, home).simultaneously(with: stretch), including: dragAnywhere ? .all : .subviews)
                    .overlay(alignment: .top) {
                        Capsule().fill(.white.opacity(0.45)).frame(width: 34, height: 4).padding(.vertical, 6).padding(.horizontal, 30)
                            .contentShape(Rectangle())
                            .gesture(move(size, home).simultaneously(with: stretch))
                            .accessibilityHidden(true)
                    }
                    .overlay(alignment: .topTrailing) {
                        Menu {
                            options
                            Menu("Size") {
                                Button("Small") { resize(to: 0.22) }
                                Button("Medium") { resize(to: 0.29) }
                                Button("Large") { resize(to: 0.45) }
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
                    .offset(x: home.x + drag.width, y: home.y + drag.height)
                    .animation(.snappy, value: controls)
                    .transition(.move(edge: right ? .trailing : .leading).combined(with: .opacity))
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: "\(right)\(bottom)\(tucked)")
    }

    private var tab: some View {
        Button { withAnimation(.snappy) { tucked = false } } label: {
            Image(systemName: right ? "chevron.left" : "chevron.right").font(.caption.bold())
                .frame(width: 26, height: 60)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .padding(.horizontal, 6).padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: right ? area.maxX - 38 : area.minX, y: area.midY - 40)
        .accessibilityLabel("Show map")
    }

    private func resize(to value: Double) { withAnimation(.snappy) { scale = value } }

    private func move(_ size: CGSize, _ home: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in
                let x = home.x + size.width / 2 + value.predictedEndTranslation.width
                let y = home.y + size.height / 2 + value.predictedEndTranslation.height
                withAnimation(.snappy) {
                    right = x > area.midX
                    bottom = y > area.midY
                    // Thrown off the side of the video.
                    if x > area.maxX || x < area.minX { tucked = true }
                }
            }
    }

    private var stretch: some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in
                let limit = min(0.7, (area.height - 20) / Self.ratio / max(1, area.width))
                scale = min(limit, max(150 / max(1, area.width), scale * value.magnification))
            }
    }
}
