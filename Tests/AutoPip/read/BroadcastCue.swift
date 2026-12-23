import Foundation

struct BroadcastCue {
    var caption = ""
    var lap: Int?
    var remaining: Int?

    static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .uppercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
    }

    func driver(in names: [String: String]) -> String? {
        let tokens = Set(Self.words(caption))
        let matches = names.filter { pair in
            guard let surname = Self.words(pair.value).last, surname.count >= 3 else { return false }
            return tokens.contains(surname)
        }
        return matches.count == 1 ? matches.first?.key : nil
    }

    /// Text recognition swaps look-alikes such as SAIN2 and N0RRIS.
    static func captionWords(_ text: String) -> [String] {
        let swaps: [Character: Character] = ["0": "O", "1": "I", "2": "Z", "5": "S", "6": "G", "8": "B", "|": "I"]
        return text.split(whereSeparator: { $0.isWhitespace || "-/•.,→".contains($0) }).flatMap { piece -> [String] in
            let letters = piece.filter(\.isLetter).count
            return words(letters >= 3 ? String(piece.map { swaps[$0] ?? $0 }) : String(piece))
        }
    }

    /// Longer names can be one letter out, or run into the word beside them.
    static func resembles(_ word: String, _ surname: String) -> Bool {
        if surname.count >= 6 && word.count > surname.count && (word.hasPrefix(surname) || word.hasSuffix(surname)) { return true }
        return surname.count >= 7 && abs(word.count - surname.count) <= 1 && CommentaryCue.distance(word, surname) <= 1
    }

    /// One driver, or two for a head-to-head caption, in reading order. More than two is a list, not a caption.
    func drivers(in names: [String: String]) -> [String] {
        let words = Self.captionWords(caption)
        let found = names.compactMap { number, name -> (Int, String)? in
            let parts = Self.words(name)
            guard let surname = parts.first(where: { CommentaryCue.people[$0] != nil }) ?? parts.last, surname.count >= 3,
                  let at = words.firstIndex(of: surname) ?? words.firstIndex(where: { Self.resembles($0, surname) }) else { return nil }
            return (at, number)
        }.sorted { $0.0 < $1.0 }.map(\.1)
        return found.count <= 2 ? found : []
    }

    init(lower: String, upper: String) {
        caption = lower
        let text = upper.uppercased().filter { !$0.isWhitespace }
        if let r = text.range(of: #"LAP[0-9]{1,3}/[0-9]{1,3}"#, options: .regularExpression) {
            lap = Int(text[r].dropFirst(3).prefix(while: { $0.isNumber }))
        }
        if let r = text.range(of: #"P[123][0-5][0-9]:[0-5][0-9]"#, options: .regularExpression) {
            let parts = text[r].dropFirst(2).split(separator: ":")
            if parts.count == 2, let m = Int(parts[0]), let s = Int(parts[1]) { remaining = m * 60 + s }
        }
    }
}

/// Confirm a changing clock or a lap transition before adjusting a replay.
struct CueAlignment {
    var previous: (cue: BroadcastCue, video: Double)?
    private var steady: (lap: Int, video: Double)?

    /// The map is on a different lap from the broadcast. Two matching readings are enough to jump to the middle
    /// of the right lap; the next lap change then makes it exact.
    mutating func jump(_ cue: BroadcastCue, video: Double, offset: Double, synced: Bool = true, lapTime: (Int) -> Double?) -> Double? {
        guard let lap = cue.lap else { return nil }
        defer { steady = (lap, video) }
        guard let steady, steady.lap == lap, video - steady.video > 0.3, video - steady.video < 12,
              let start = lapTime(lap) else { return nil }
        let end = lapTime(lap + 1) ?? start + 90
        let now = video + offset
        guard end > start else { return nil }
        // Already on the right lap: nothing to move, but an unmatched map can now be trusted.
        guard now < start - 3 || now > end + 3 else { return synced ? nil : offset }
        return (start + end) / 2 - video
    }
    mutating func correction(_ cue: BroadcastCue, video: Double, practice: Bool,
                             lapTime: (Int) -> Double?) -> Double? {
        defer { previous = (cue, video) }
        guard let previous else { return nil }
        let elapsed = video - previous.video
        guard elapsed > 0.3, elapsed < 6 else { return nil }
        if practice, let a = previous.cue.remaining, let b = cue.remaining,
           a > b, abs(Double(a-b) - elapsed) < 1.3 {
            return Double(3600-b) - video
        }
        if let a = previous.cue.lap, let b = cue.lap, b == a+1, let time = lapTime(b) {
            return time - (previous.video + video) / 2
        }
        return nil
    }
}

/// How long to wait between caption scans, in seconds. Nil means stop until the phone cools.
/// Heat follows ProcessInfo.ThermalState: 0 normal, 1 fair, 2 serious, 3 critical.
/// Waits stay under 6 seconds because CueAlignment needs two nearby readings.
enum ScanPace {
    /// Once the map is lined up, the picture is only needed for names, so each look costs half as much.
    static func seconds(quiet: Bool, lowPower: Bool, heat: Int, synced: Bool = false) -> Double? {
        if heat >= 3 { return nil }
        if heat == 2 || lowPower { return 4.5 }
        if synced { return heat == 1 ? 3 : 2.2 }
        return quiet || heat == 1 ? 3 : 1.8
    }
}
