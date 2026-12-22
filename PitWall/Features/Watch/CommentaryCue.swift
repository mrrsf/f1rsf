import Foundation

/// Finds who the commentators most recently named: one driver, or both cars of a team.
/// Only people in the session being watched can match.
struct CommentaryCue {
    struct Person { var number: String; var name: String; var team: String }
    struct Mention: Equatable { var drivers: [String]; var word: Int; var heard: String }

    /// Nicknames and likely mishearings for everyone who has raced since 2021, written without spaces.
    static let people: [String: [String]] = [
        "VERSTAPPEN": ["VERSTAPEN", "FIRSTAPPEN", "FIRSTOPPEN", "SUPERMAX"],
        "PEREZ": ["PERES", "CHECO", "CHECKO"],
        "HAMILTON": ["HAMMILTON"],
        "RUSSELL": ["RUSSEL", "RUSTLE"],
        "ANTONELLI": ["KIMMY", "KIMMIE", "KIMY", "ANTONELLY"],
        "LECLERC": ["LECLAIR", "LECLAIRE", "LECLARE", "LACLAIR", "LUCLAIR", "LECLERCQ"],
        "SAINZ": ["SAENZ", "SAINTZ", "SEINZ"],
        "NORRIS": ["NORIS", "NORISS", "NORICE", "NORSE", "NOURISH", "MORRIS", "DORIS", "BORIS", "HORRIS", "NORRISH", "LANDER"],
        "PIASTRI": ["PASTRY", "PASTRIE", "PIASTRE", "PIESTRY", "PASTRI"],
        "RICCIARDO": ["RICARDO", "RICHARDO", "DANNYRIC", "DANIELRIC"],
        "ALONSO": ["ALONZO", "NANDO"],
        "STROLL": ["STROL", "STROHL"],
        "VETTEL": ["VETEL", "SEB"],
        "OCON": ["OKON", "OCCON", "OAKEN", "AUCON", "OCONN"],
        "GASLY": ["GASTLY", "GHASTLY", "GASLEY", "GAZLEY", "GAZLY", "GASLEE"],
        "DOOHAN": ["DOOEN", "DUHAN", "DOOAN"],
        "COLAPINTO": ["COLOPINTO"],
        "TSUNODA": ["SUNODA", "SONODA", "SUNADA", "SOONODA"],
        "VRIES": ["DEVRIES", "DEVREES", "DEFREESE", "DEFRIES"],
        "LAWSON": ["LAWSEN", "LOSSON"],
        "HADJAR": ["HAJAR", "HAJJAR", "HADJA", "ADJAR", "ISAAC", "ISAC"],
        "LINDBLAD": ["LINBLAD", "LIMBLAD", "LINDBLATT", "ARVED"],
        "ALBON": ["ALBAN", "ALBUM", "ALBONE", "ALEX"],
        "LATIFI": ["LATEEFI", "LATIFFI"],
        "SARGEANT": ["SARGENT", "SERGEANT"],
        "BOTTAS": ["BOTAS", "BODAS", "VALTERI"],
        "ZHOU": ["GUANYU"],
        "BORTOLETO": ["BORTOLETTO", "GABBY"],
        "HULKENBERG": ["HULK", "HULKENBURG", "NIKO", "NICKO"],
        "MAGNUSSEN": ["KMAG", "MAGNUSSON"],
        "SCHUMACHER": ["SHUMACHER", "MICK"],
        "BEARMAN": ["BEERMAN", "BAREMAN", "OLLIE", "OLLY"],
        "RAIKKONEN": ["RAIKONEN", "RYKKONEN"],
        "GIOVINAZZI": ["JOVINAZZI"],
        "MAZEPIN": ["MAZAPIN"],
        "CAMARA": ["KAMARA"],
    ]
    /// Matched against the session's team name with spaces removed. First match wins.
    private static let teams: [(key: String, said: [String])] = [
        ("RACINGBULLS", ["RACINGBULLS", "RACINGBULL", "VCARB"]),
        ("REDBULL", ["REDBULL", "REDBULLS"]),
        ("MERCEDES", ["MERCEDES", "MERC", "MERCS", "SILVERARROW", "SILVERARROWS"]),
        ("FERRARI", ["FERRARI", "FERRARIS", "SCUDERIA"]),
        ("MCLAREN", ["MCLAREN", "MCLARENS", "MACLAREN", "MACLARENS", "MCCLAREN", "MCCLARENS", "PAPAYA", "PAPAYAS"]),
        ("ASTONMARTIN", ["ASTONMARTIN", "ASTONMARTINS", "ASTON", "ASTONS"]),
        ("ALPINE", ["ALPINE", "ALPINES"]),
        ("ALPHATAURI", ["ALPHATAURI", "ALPHATAURIS", "ALFATAURI"]),
        ("ALFAROMEO", ["ALFAROMEO", "ALFAROMEOS", "ALPHAROMEO", "ALFA", "ALFAS"]),
        ("WILLIAMS", ["WILLIAMS", "WILLIAMSES"]),
        ("HAAS", ["HAAS", "HASS", "HAASES"]),
        ("SAUBER", ["SAUBER", "SAUBERS"]),
        ("AUDI", ["AUDI", "AUDIS"]),
        ("CADILLAC", ["CADILLAC", "CADILLACS"]),
    ]
    /// Real words that sit one letter from a surname.
    private static let ordinary: Set<String> = ["CAMERA", "CAMERAS", "GERMAN", "SAINT", "SCROLL", "STROLLED"]
    private static let notMax: Set<String> = ["POWER", "SPEED", "PACE", "EFFORT", "PUSH", "ATTACK"]
    private static let notCars: Set<String> = ["ENGINE", "ENGINES", "POWER", "POWERED", "GARAGE"]

    private var exact = [String: String]()
    private var surnames = [String: String]()
    private var teamCars = [String: [String]]()
    let vocabulary: [String]

    init(_ grid: [Person]) {
        var claims = [String: Set<String>](), names = [String: Set<String>](), cars = [String: [String]]()
        var phrases = Set<String>()
        for person in grid {
            let words = BroadcastCue.words(person.name)
            // "ZHOU Guanyu" and "Nyck DE VRIES" don't follow first-name, surname.
            guard let surname = words.first(where: { Self.people[$0] != nil }) ?? words.last, surname.count >= 3 else { continue }
            names[surname, default: []].insert(person.number)
            for word in words where word.count >= 3 { claims[word, default: []].insert(person.number) }
            for alias in Self.people[surname] ?? [] { claims[alias, default: []].insert(person.number) }
            phrases.insert(words.map(\.capitalized).joined(separator: " "))
            for word in words where word.count >= 3 { phrases.insert(word.capitalized) }
            let team = BroadcastCue.words(person.team).joined()
            if !team.isEmpty {
                phrases.insert(person.team)
                let said = team == "RB" ? Self.teams[0].said : Self.teams.first { team.contains($0.key) }?.said ?? [team]
                for phrase in said { cars[phrase, default: []].append(person.number) }
            }
        }
        exact = claims.compactMapValues { $0.count == 1 ? $0.first : nil }
        surnames = names.compactMapValues { $0.count == 1 ? $0.first : nil }
        teamCars = cars.mapValues { $0.sorted() }
        vocabulary = Array(phrases.sorted().prefix(100))
    }

    /// The best guess first, then alternatives. An alternative counts only if it names someone later on.
    func latest(in guesses: [String]) -> Mention? {
        var best: Mention?
        for text in guesses {
            if let found = latest(in: text), best.map({ found.word > $0.word }) ?? true { best = found }
        }
        return best
    }

    func latest(in text: String) -> Mention? {
        let words = BroadcastCue.words(text)
        let start = max(0, words.count - 14)
        for end in stride(from: words.count - 1, through: start, by: -1) {
            if let one = driver(words, end, start) { return Mention(drivers: [one.number], word: end, heard: one.heard) }
            if let team = team(words, end, start) {
                // "Leclerc in the Ferrari" is about Leclerc, not both cars.
                for back in stride(from: team.first - 1, through: max(start, team.first - 5), by: -1) {
                    if let one = driver(words, back, start), team.cars.contains(one.number) {
                        return Mention(drivers: [one.number], word: end, heard: one.heard)
                    }
                }
                return Mention(drivers: team.cars, word: end, heard: words[team.first...end].joined(separator: " "))
            }
        }
        return nil
    }

    private func team(_ words: [String], _ end: Int, _ start: Int) -> (cars: [String], first: Int)? {
        if end + 1 < words.count, Self.notCars.contains(words[end + 1]) { return nil }
        for length in 1...2 where end - length + 1 >= start {
            if let cars = teamCars[words[(end - length + 1)...end].joined()] { return (cars, end - length + 1) }
        }
        return nil
    }

    private func driver(_ words: [String], _ end: Int, _ start: Int) -> (number: String, heard: String)? {
        if words[end] == "MAX", end + 1 < words.count, Self.notMax.contains(words[end + 1]) { return nil }
        // Names can be split in two or three, such as "ver stappen".
        for length in 1...3 where end - length + 1 >= start {
            let span = words[(end - length + 1)...end]
            let joined = span.joined()
            if let number = exact[joined] ?? possessive(joined, length) ?? close(joined) {
                return (number, span.joined(separator: " "))
            }
        }
        return nil
    }

    /// "Russell's" arrives as RUSSELL and S.
    private func possessive(_ heard: String, _ length: Int) -> String? {
        length > 1 && heard.hasSuffix("S") ? exact[String(heard.dropLast())] : nil
    }

    private func close(_ heard: String) -> String? {
        guard heard.count >= 5, !Self.ordinary.contains(heard) else { return nil }
        let near = surnames.filter { name, _ in
            let allowed = name.count >= 8 ? 2 : name.count >= 6 ? 1 : 0
            return allowed > 0 && abs(name.count - heard.count) <= allowed && Self.distance(name, heard) <= allowed
        }
        return near.count == 1 ? near.first?.value : nil
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a.utf8), b = Array(b.utf8)
        var row = Array(0...b.count)
        for i in a.indices {
            var corner = row[0]
            row[0] = i + 1
            for j in b.indices {
                let next = min(row[j+1] + 1, row[j] + 1, corner + (a[i] == b[j] ? 0 : 1))
                corner = row[j+1]
                row[j+1] = next
            }
        }
        return row[b.count]
    }
}
