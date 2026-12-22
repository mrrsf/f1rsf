import SwiftUI

/// The live track map: circuit outline plus a dot and label per car.
struct TrackMapView: View {
    var state: SessionState
    @Binding var selected: String?
    var favoriteCode: String?
    var showLabels = true
    var broadcastDrivers: Set<String> = []
    /// In a floating window, drags and pinches move the window and a double tap changes its size.
    var onDoubleTap: (() -> Void)? = nil

    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    @State private var pan: CGSize = .zero
    @GestureState private var drag: CGSize = .zero

    /// Zoom/pan applied on top of the fitted map. When zoomed in with a car selected, the map follows it.
    struct Xform {
        var z: CGFloat; var off: CGPoint; var c: CGPoint
        func apply(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - c.x) * z + c.x + off.x, y: (p.y - c.y) * z + c.y + off.y) }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                if let circuit = state.circuit {
                    let fit = MapFit(shape: circuit, size: geo.size)
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                        let provider = state.positionProvider
                        let date = provider?.renderDate() ?? ctx.date
                        let cars = provider?.positions(at: date) ?? [:]
                        let xf = xform(fit: fit, size: geo.size, cars: cars)
                        Canvas { g, _ in
                            drawTrack(g, fit: fit, circuit: circuit, xf: xf)
                            drawCars(g, fit: fit, cars: cars, xf: xf)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            if let onDoubleTap { onDoubleTap(); return }
                            withAnimation(.snappy) { zoom = zoom > 1.2 ? 1 : 2.5; pan = .zero } }
                        .onTapGesture { loc in
                            let nearest = cars.min { a, b in
                                dist(xf.apply(fit.map(a.value)), loc) < dist(xf.apply(fit.map(b.value)), loc)
                            }
                            if let n = nearest, dist(xf.apply(fit.map(n.value)), loc) < 40 {
                                selected = selected == n.key ? nil : n.key
                            } else {
                                selected = nil
                            }
                        }
                    }
                    .id(state.providerVersion)
                    .gesture(
                        MagnifyGesture()
                            .updating($pinch) { v, st, _ in st = v.magnification }
                            .onEnded { v in zoom = min(6, max(1, zoom * v.magnification)); if zoom == 1 { pan = .zero } }
                            .simultaneously(with:
                                DragGesture(minimumDistance: 8)
                                    .updating($drag) { v, st, _ in if zoom > 1 { st = v.translation } }
                                    .onEnded { v in if zoom > 1 { pan.width += v.translation.width; pan.height += v.translation.height } }
                            ),
                        including: onDoubleTap == nil ? .all : .subviews
                    )
                    if zoom > 1.05 {
                        Button { withAnimation(.snappy) { zoom = 1; pan = .zero } } label: {
                            Label(selected == nil ? "Fit" : "Following · Fit", systemImage: "arrow.down.right.and.arrow.up.left")
                                .font(.caption2.bold()).padding(.horizontal, 9).padding(.vertical, 6)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .tint(.white).padding(10)
                    }
                } else {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Loading track map…").font(.caption).foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }

    private func xform(fit: MapFit, size: CGSize, cars: [String: CGPoint]) -> Xform {
        let z = min(8, max(1, zoom * pinch))
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        if z > 1.05, let s = selected, let raw = cars[s] {
            let f = fit.map(raw)
            return Xform(z: z, off: CGPoint(x: -(f.x - c.x) * z, y: -(f.y - c.y) * z), c: c)
        }
        return Xform(z: z, off: CGPoint(x: pan.width + drag.width, y: pan.height + drag.height), c: c)
    }

    private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    private func drawTrack(_ g: GraphicsContext, fit: MapFit, circuit: CircuitShape, xf: Xform) {
        var path = Path()
        let pts = fit.mappedOutline.map(xf.apply)
        guard let first = pts.first else { return }
        path.move(to: first)
        for p in pts.dropFirst() { path.addLine(to: p) }
        path.closeSubpath()
        let w = max(6, min(14, fit.scaleHint * 9)) * min(xf.z, 2.2)
        g.stroke(path, with: .color(.white.opacity(0.10)), style: StrokeStyle(lineWidth: w + 6, lineCap: .round, lineJoin: .round))
        g.stroke(path, with: .color(Color(hex: "3A3A48")), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
        g.stroke(path, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        if pts.count > 2 {
            let a = pts[0], b = pts[2]
            let ang = atan2(b.y - a.y, b.x - a.x) + .pi / 2
            let half = w * 0.9
            var line = Path()
            line.move(to: CGPoint(x: a.x + cos(ang) * half, y: a.y + sin(ang) * half))
            line.addLine(to: CGPoint(x: a.x - cos(ang) * half, y: a.y - sin(ang) * half))
            g.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 3, dash: [3, 3]))
            g.draw(Text(Image(systemName: "flag.checkered")).font(.system(size: 11)).foregroundColor(.white.opacity(0.8)),
                   at: CGPoint(x: a.x + cos(ang) * (half + 10), y: a.y + sin(ang) * (half + 10)))
        }
        if fit.size.width * xf.z > 280 {
            for c in circuit.corners {
                let p = xf.apply(fit.map(CGPoint(x: c.x, y: c.y)))
                g.draw(Text("\(c.number)").font(.system(size: 8 * min(xf.z, 1.6), weight: .semibold)).foregroundColor(.white.opacity(0.35)), at: p)
            }
        }
    }

    private func drawCars(_ g: GraphicsContext, fit: MapFit, cars: [String: CGPoint], xf: Xform) {
        let order = Dictionary(uniqueKeysWithValues: state.rows.map { ($0.number, $0.position) })
        let sorted = cars.keys.sorted { (order[$0] ?? 99) > (order[$1] ?? 99) } // leader drawn last (on top)
        let r: CGFloat = (fit.size.width > 500 ? 8 : 6.5) * min(1.5, sqrt(xf.z))
        // When cars bunch up on a small map, only label the selected/favourite and the top 3.
        let crowded = fit.size.width * xf.z < 380
        for num in sorted {
            guard let raw = cars[num] else { continue }
            let p = xf.apply(fit.map(raw))
            let driver = state.drivers[num]
            let color = driver?.color ?? .gray
            let isSel = selected == num
            let onAir = selected == nil && broadcastDrivers.contains(num)
            let isFav = favoriteCode != nil && driver?.tla == favoriteCode
            let dim = selected != nil && !isSel
            let rr = isSel || onAir ? r * 1.35 : r
            let dot = Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: rr * 2, height: rr * 2))
            if onAir {
                g.stroke(Path(ellipseIn: dot.boundingRect.insetBy(dx: -4, dy: -4)),
                         with: .color(.white), lineWidth: 3)
            }
            if isSel || isFav || onAir {
                let halo = Path(ellipseIn: CGRect(x: p.x - rr - 5, y: p.y - rr - 5, width: (rr + 5) * 2, height: (rr + 5) * 2))
                g.fill(halo, with: .color(color.opacity(0.35)))
            }
            g.fill(dot, with: .color(color.opacity(dim ? 0.35 : 1)))
            g.stroke(dot, with: .color(.black.opacity(0.7)), lineWidth: 1.5)
            let showThis = onAir || isSel || isFav || (!dim && (!crowded || (order[num] ?? 99) <= 3))
            if showLabels, let tla = driver?.tla, showThis {
                let label = Text(tla).font(.system(size: isSel ? 12 : 10, weight: .heavy, design: .rounded)).foregroundColor(.white)
                let resolved = g.resolve(label)
                let sz = resolved.measure(in: CGSize(width: 100, height: 30))
                let origin = CGPoint(x: p.x + rr + 4, y: p.y - rr - sz.height - 1)
                let bg = Path(roundedRect: CGRect(x: origin.x - 4, y: origin.y - 1, width: sz.width + 8, height: sz.height + 2), cornerRadius: 5)
                g.fill(bg, with: .color(.black.opacity(0.65)))
                g.draw(resolved, at: origin, anchor: .topLeading)
            }
        }
    }
}

/// Maps circuit coordinates into a view rectangle (rotation, fit, flipped Y).
struct MapFit {
    let size: CGSize
    let mappedOutline: [CGPoint]
    let scaleHint: CGFloat
    private let cosR: Double, sinR: Double
    private let minX: Double, minY: Double, scale: Double, offX: Double, offY: Double, cx: Double, cy: Double

    init(shape: CircuitShape, size: CGSize) {
        self.size = size
        let rad = shape.rotation * .pi / 180
        cosR = cos(rad); sinR = sin(rad)
        let pts = shape.points
        cx = (pts.map(\.x).min()! + pts.map(\.x).max()!) / 2
        cy = (pts.map(\.y).min()! + pts.map(\.y).max()!) / 2
        let (c, s, ccx, ccy) = (cosR, sinR, cx, cy)
        let rotated = pts.map { p -> CGPoint in
            let x = p.x - ccx, y = p.y - ccy
            return CGPoint(x: x * c - y * s, y: x * s + y * c)
        }
        let xsR: [Double] = rotated.map { Double($0.x) }
        let ysR: [Double] = rotated.map { Double($0.y) }
        minX = xsR.min() ?? 0
        minY = ysR.min() ?? 0
        let w: Double = (xsR.max() ?? 1) - minX
        let h: Double = (ysR.max() ?? 1) - minY
        let pad: Double = 26
        scale = min((size.width - pad * 2) / max(w, 1), (size.height - pad * 2) / max(h, 1))
        offX = (size.width - w * scale) / 2
        offY = (size.height - h * scale) / 2
        scaleHint = CGFloat(min(size.width, size.height) / 400)
        let (mx, my, sc, ox, oy, hh) = (minX, minY, scale, offX, offY, h)
        mappedOutline = rotated.map { CGPoint(x: ox + ($0.x - mx) * sc, y: oy + (hh - ($0.y - my)) * sc) }
        heightSpan = h
    }

    private let heightSpan: Double

    func map(_ p: CGPoint) -> CGPoint {
        let x = p.x - cx, y = p.y - cy
        let rx = x * cosR - y * sinR, ry = x * sinR + y * cosR
        return CGPoint(x: offX + (rx - minX) * scale, y: offY + (heightSpan - (ry - minY)) * scale)
    }
}
