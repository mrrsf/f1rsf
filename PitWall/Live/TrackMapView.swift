import SwiftUI

/// The live track map: circuit outline plus a dot and label per car.
struct TrackMapView: View {
    var state: SessionState
    @Binding var selected: String?
    var favoriteCode: String?
    var showLabels = true

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let circuit = state.circuit {
                    let fit = MapFit(shape: circuit, size: geo.size)
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                        let provider = state.positionProvider
                        let date = provider?.renderDate() ?? ctx.date
                        let cars = provider?.positions(at: date) ?? [:]
                        Canvas { g, _ in
                            drawTrack(g, fit: fit, circuit: circuit)
                            drawCars(g, fit: fit, cars: cars)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { loc in
                            let nearest = cars.min { a, b in
                                dist(fit.map(a.value), loc) < dist(fit.map(b.value), loc)
                            }
                            if let n = nearest, dist(fit.map(n.value), loc) < 40 {
                                selected = selected == n.key ? nil : n.key
                            } else {
                                selected = nil
                            }
                        }
                    }
                    .id(state.providerVersion)
                } else {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Loading track map…").font(.caption).foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    private func drawTrack(_ g: GraphicsContext, fit: MapFit, circuit: CircuitShape) {
        var path = Path()
        let pts = fit.mappedOutline
        guard let first = pts.first else { return }
        path.move(to: first)
        for p in pts.dropFirst() { path.addLine(to: p) }
        path.closeSubpath()
        let w = max(6, min(14, fit.scaleHint * 9))
        g.stroke(path, with: .color(.white.opacity(0.10)), style: StrokeStyle(lineWidth: w + 6, lineCap: .round, lineJoin: .round))
        g.stroke(path, with: .color(Color(hex: "3A3A48")), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
        g.stroke(path, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        // Start/finish line marker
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
        // Corner numbers
        if fit.size.width > 280 {
            for c in circuit.corners {
                let p = fit.map(CGPoint(x: c.x, y: c.y))
                g.draw(Text("\(c.number)").font(.system(size: 8, weight: .semibold)).foregroundColor(.white.opacity(0.35)), at: p)
            }
        }
    }

    private func drawCars(_ g: GraphicsContext, fit: MapFit, cars: [String: CGPoint]) {
        let order = Dictionary(uniqueKeysWithValues: state.rows.map { ($0.number, $0.position) })
        let sorted = cars.keys.sorted { (order[$0] ?? 99) > (order[$1] ?? 99) } // leader drawn last (on top)
        let r: CGFloat = fit.size.width > 500 ? 8 : 6.5
        for num in sorted {
            guard let raw = cars[num] else { continue }
            let p = fit.map(raw)
            let driver = state.drivers[num]
            let color = driver?.color ?? .gray
            let isSel = selected == num
            let isFav = favoriteCode != nil && driver?.tla == favoriteCode
            let dim = selected != nil && !isSel
            let rr = isSel ? r * 1.35 : r
            let dot = Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: rr * 2, height: rr * 2))
            if isSel || isFav {
                let halo = Path(ellipseIn: CGRect(x: p.x - rr - 5, y: p.y - rr - 5, width: (rr + 5) * 2, height: (rr + 5) * 2))
                g.fill(halo, with: .color(color.opacity(0.35)))
            }
            g.fill(dot, with: .color(color.opacity(dim ? 0.35 : 1)))
            g.stroke(dot, with: .color(.black.opacity(0.7)), lineWidth: 1.5)
            if showLabels, let tla = driver?.tla, !dim || isFav {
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
