import Foundation

/// Lines the map up from one picture. The gaps on the TV timing tower are the same numbers as the timing data, and
/// about twenty of them together fit only one moment of a race.
struct TowerReading: Equatable, Sendable {
    /// Seconds beside each driver's three letters.
    var gaps: [String: Double] = [:]

    /// `y` runs down the picture. All positions are fractions of the picture's height.
    static func parse(_ found: [(text: String, y: Double)], codes: Set<String>) -> TowerReading {
        var rows: [(code: String, y: Double, gap: Double?)] = []
        var loose: [(gap: Double, y: Double)] = []
        for item in found {
            let gap = number(in: item.text)
            if let code = code(in: item.text, codes) { rows.append((code, item.y, gap)) }
            else if let gap { loose.append((gap, item.y)) }
        }
        var reading = TowerReading()
        for row in rows {
            // The same driver twice means a list somewhere else on the screen.
            guard rows.filter({ $0.code == row.code }).count == 1 else { continue }
            if let gap = row.gap { reading.gaps[row.code] = gap }
            else if let near = loose.min(by: { abs($0.y - row.y) < abs($1.y - row.y) }), abs(near.y - row.y) < 0.013 { reading.gaps[row.code] = near.gap }
        }
        return reading
    }

    static func code(in text: String, _ codes: Set<String>) -> String? {
        let swaps: [Character: Character] = ["0": "O", "1": "I", "5": "S", "8": "B"]
        for piece in text.uppercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) where piece.count == 3 {
            if codes.contains(String(piece)) { return String(piece) }
            let mended = String(piece.map { swaps[$0] ?? $0 })
            if piece.contains(where: \.isLetter), codes.contains(mended) { return mended }
        }
        return nil
    }

    static func number(in text: String) -> Double? {
        guard let r = text.range(of: #"(?<![0-9:.,])[0-9]{1,2}[.,][0-9]{1,3}(?![0-9:.,])"#, options: .regularExpression) else { return nil }
        return Double(text[r].filter { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: "."))
    }
}

struct TowerMatch: Sendable {
    struct Line: Sendable {
        let times: [Double]
        /// To the car ahead, and to the leader. NaN when it wasn't a time, such as "+1 LAP".
        let ahead, leader: [Double]
    }
    let lines: [String: Line]
    let from, to: Double

    struct Found: Equatable, Sendable { let time, error: Double; let cars: Int }

    /// The moment these gaps belong to, or nil if it isn't clear-cut.
    func find(_ reading: TowerReading) -> Found? {
        guard reading.gaps.count >= 7, to > from else { return nil }
        let steps = min(20000, Int(to - from))
        var best: (cost: Double, step: Int)?
        var costs: [Double] = []
        for useLeader in [false, true] {
            var row = [Double](repeating: 9, count: steps)
            let wanted = reading.gaps.compactMap { code, gap in lines[code].map { ($0, gap + 0.05) } }   // the TV drops the last digits
            guard wanted.count >= 7 else { return nil }
            var at = [Int](repeating: -1, count: wanted.count)
            var off = [Double](); off.reserveCapacity(wanted.count)
            for step in 0..<steps {
                let now = from + Double(step)
                off.removeAll(keepingCapacity: true)
                for (i, (line, gap)) in wanted.enumerated() {
                    while at[i] + 1 < line.times.count, line.times[at[i] + 1] <= now { at[i] += 1 }
                    guard at[i] >= 0 else { continue }
                    let value = useLeader ? line.leader[at[i]] : line.ahead[at[i]]
                    off.append(value.isNaN ? 1.5 : min(1.5, abs(value - gap)))
                }
                guard off.count >= 7 else { continue }
                off.sort()
                // A few numbers are always misread or a moment out of date.
                let keep = max(6, off.count * 3 / 4)
                row[step] = off.prefix(keep).reduce(0, +) / Double(keep)
            }
            if let i = row.indices.min(by: { row[$0] < row[$1] }), row[i] < (best?.cost ?? .infinity) { best = (row[i], i); costs = row }
        }
        guard let best, best.cost <= 0.16 else { return nil }
        // The next best moment elsewhere in the race has to be clearly worse.
        for (i, cost) in costs.enumerated() where abs(i - best.step) > 45 && cost < best.cost * 1.5 + 0.03 { return nil }
        // The middle of the stretch where it fits equally well.
        let near = costs.indices.filter { abs($0 - best.step) <= 6 && costs[$0] <= best.cost + 0.01 }
        return Found(time: from + Double(near.first! + near.last!) / 2 + 0.5, error: best.cost, cars: reading.gaps.count)
    }
}

/// Collects readings while he watches. One is enough to move the map, and agreeing ones make it precise.
struct TowerSync {
    private(set) var offsets: [Double] = []
    private var astray = 0
    /// The last picture disagreed, so look again soon.
    var doubt: Bool { astray > 0 }
    static let enough = 4

    enum Answer: Equatable { case none, move(Double), settled(Double) }

    /// `found` is session time and `video` the video time of the same picture. `offset` is what the map uses now, if anything.
    mutating func add(_ found: Double, video: Double, offset: Double?) -> Answer {
        let value = found - video
        var moved = false
        if let middle, abs(value - middle) > 6 {
            // One odd reading is ignored. Two in a row mean the recording has a cut, or the first was wrong.
            astray += 1
            if astray < 2 { return .none }
            offsets = []
            moved = true
        }
        astray = 0
        offsets.append(value)
        if offsets.count > 8 { offsets.removeFirst() }
        guard let middle else { return .none }
        // A saved match isn't thrown away for a single picture.
        if let offset, !moved, offsets.count == 1, abs(offset - middle) >= 5 { return .none }
        if let offset, abs(offset - middle) < (offsets.count < Self.enough ? 5 : 2) { return offsets.count == Self.enough ? .settled(offset) : .none }
        return offsets.count >= Self.enough ? .settled(middle) : .move(middle)
    }
    var middle: Double? { offsets.isEmpty ? nil : offsets.sorted()[offsets.count / 2] }
}
