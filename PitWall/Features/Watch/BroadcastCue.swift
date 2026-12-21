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
    static func seconds(quiet: Bool, lowPower: Bool, heat: Int) -> Double? {
        if heat >= 3 { return nil }
        if heat == 2 || lowPower { return 4.5 }
        return quiet || heat == 1 ? 3 : 1.8
    }
}

/// Finds the driver most recently named in recognised commentary, allowing for small mishearings.
enum CommentaryCue {
    struct Mention: Equatable { var driver: String; var word: Int }

    /// Spellings speech recognition tends to produce that are too far off for the distance check.
    private static let heardAs = ["PASTRY": "PIASTRI", "GHASTLY": "GASLY", "GASLEY": "GASLY", "OKON": "OCON",
                                  "SCIENCE": "", "SAINT": ""]
    private static let notMax: Set<String> = ["POWER", "SPEED", "PACE", "EFFORT", "PUSH", "ATTACK"]

    private static func people(_ names: [String: String]) -> (surnames: [String: String], first: [String: String]) {
        var surnames = [String: [String]](), first = [String: [String]]()
        for (number, name) in names {
            let words = BroadcastCue.words(name)
            guard let surname = words.last, surname.count >= 3 else { continue }
            surnames[surname, default: []].append(number)
            for word in Set(words.dropLast()) where word.count >= 3 { first[word, default: []].append(number) }
        }
        return (surnames.compactMapValues { $0.count == 1 ? $0[0] : nil },
                first.compactMapValues { $0.count == 1 ? $0[0] : nil })
    }

    static func vocabulary(_ names: [String: String]) -> [String] {
        Array(Set(names.values.flatMap { name -> [String] in
            let words = BroadcastCue.words(name).map(\.capitalized)
            return [words.joined(separator: " ")] + words.filter { $0.count >= 3 }
        })).sorted()
    }

    static func latest(in text: String, names: [String: String]) -> Mention? {
        let words = BroadcastCue.words(text)
        let (surnames, first) = people(names)
        let start = max(0, words.count - 14)
        for end in stride(from: words.count - 1, through: start, by: -1) {
            // Names can be split in two or three, such as "ver stappen".
            for length in 1...3 where end - length + 1 >= start {
                let joined = words[(end - length + 1)...end].joined()
                if let number = surname(joined, in: surnames, split: length > 1) { return Mention(driver: number, word: end) }
            }
            if let number = first[words[end]] {
                if words[end] == "MAX", end + 1 < words.count, notMax.contains(words[end + 1]) { continue }
                return Mention(driver: number, word: end)
            }
        }
        return nil
    }

    private static func surname(_ heard: String, in surnames: [String: String], split: Bool) -> String? {
        if let exact = surnames[heard] { return exact }
        if let alias = heardAs[heard] { return surnames[alias] }
        // "Russell's" becomes RUSSELL and S.
        if split, heard.hasSuffix("S"), surnames[String(heard.dropLast())] != nil { return surnames[String(heard.dropLast())] }
        let close = surnames.filter { name, _ in
            let allowed = name.count >= 8 ? 2 : name.count >= 6 ? 1 : 0
            return allowed > 0 && abs(name.count - heard.count) <= allowed && distance(name, heard) <= allowed
        }
        return close.count == 1 ? close.first?.value : nil
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a.utf8), b = Array(b.utf8)
        var row = Array(0...b.count)
        for i in 1...max(1, a.count) where i <= a.count {
            var corner = row[0]
            row[0] = i
            for j in 1...max(1, b.count) where j <= b.count {
                let next = min(row[j] + 1, row[j-1] + 1, corner + (a[i-1] == b[j-1] ? 0 : 1))
                corner = row[j]
                row[j] = next
            }
        }
        return row[b.count]
    }
}
