import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct RacingLap: Decodable {
    // These three locations serve the identical recording and share a timeline.
    static let japanMP4 = [
        "https://ia802808.us.archive.org/5/items/japanese-grand-prix-2026/Japanese%20GP%202026.mp4",
        "https://ia902808.us.archive.org/5/items/japanese-grand-prix-2026/Japanese%20GP%202026.mp4",
        "https://archive.org/download/japanese-grand-prix-2026/Japanese%20GP%202026.mp4"
    ]

    static func suzukaPlaylist(_ value: String) -> URL? {
        guard value.utf8.count <= 8192, let url = URL(string: value),
              url.scheme == "https", url.host == "fr-cdn-0-vs.zfs-bucket.online",
              url.user == nil, url.password == nil, url.port == nil, url.fragment == nil,
              url.path.hasSuffix(".m3u8") else { return nil }
        return url
    }

    struct Series: Decodable { let key: String }
    struct Feed: Decodable {
        let name: String
        let language, embed, opens: String?
        let onboard: Bool?
        let backups: [String]?

        var players: [URL] {
            ([embed].compactMap { $0 } + (backups ?? [])).compactMap { value in
                guard let url = URL(string: value), url.scheme == "https",
                      url.user == nil, url.password == nil,
                      url.port == nil else { return nil }
                if RacingLap.japanMP4.contains(value) { return url }
                switch url.host {
                case "weellz.live": return url
                case "vidsonic.net":
                    guard value == "https://vidsonic.net/e/2ii7goiqh4cr" else { return nil }
                case "ok.ru":
                    guard url.query == nil, url.fragment == nil,
                          url.path.range(of: #"^/videoembed/[0-9]+$"#, options: .regularExpression) != nil else { return nil }
                case "hakunamatata5.org":
                    guard url.query == nil, url.fragment == nil,
                          url.path.range(of: #"^/lewis/[A-Za-z0-9]+\.html$"#, options: .regularExpression) != nil else { return nil }
                default: return nil
                }
                return url
            }
        }
    }

    struct Session: Decodable, Identifiable {
        let id, weekend, session: String
        let series: Series
        let type, date, start, state: String?
        let year: Int?
        let feeds, channels: [Feed]?
        var title: String { "\(weekend) · \(session)" }
        var isLive: Bool { state == "live" }
        var timestamp: Date? { RacingLap.time(date ?? start) }

        func english(at now: Date = Date()) -> [Feed] {
            (channels ?? feeds ?? []).filter {
                $0.language?.lowercased() == "en" && $0.onboard != true &&
                (RacingLap.time($0.opens) ?? .distantPast) <= now && !$0.players.isEmpty
            }
        }

        // Keep verified/expected English sources ahead of explicitly unlabelled alternatives.
        func choices(at now: Date = Date()) -> [Feed] {
            let unknown = isLive ? [] : (channels ?? feeds ?? []).filter {
                $0.language == "und" && $0.onboard != true && !$0.players.isEmpty &&
                $0.players.allSatisfy { $0.host == "ok.ru" } &&
                (RacingLap.time($0.opens) ?? .distantPast) <= now
            }
            return english(at: now) + unknown
        }

        func matches(_ kind: String, _ when: Date?) -> Bool {
            guard let when, let timestamp, kind == type else { return false }
            return abs(timestamp.timeIntervalSince(when)) < 12 * 3600
        }
    }

    let generated: String
    let refresh: Int
    let events, replays: [Session]?

    static func time(_ value: String?) -> Date? {
        guard let value else { return nil }
        return try? Date(value, strategy: .iso8601)
    }

    func available(live: Bool, now: Date = Date()) throws -> [Session] {
        guard let rows = live ? events : replays else { throw URLError(.cannotParseResponse) }
        if live {
            guard let stamp = Self.time(generated), abs(now.timeIntervalSince(stamp)) < 120
            else { throw URLError(.resourceUnavailable) }
        }
        return rows.filter {
            $0.series.key == "f1" && (live ? $0.isLive : $0.date != nil) && !$0.english(at: now).isEmpty
        }.sorted { ($0.date ?? "") > ($1.date ?? "") }
    }

    static func fetch(live: Bool) async throws -> RacingLap {
        let path = live ? "streams" : "replays"
        let url = URL(string: "https://racinglap.net/api/v1/\(path).json")!
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}

extension RacingLap.Session {
    func matchesTiming(name: String, start: Date?) -> Bool {
        let names = ["race": "Race", "qualifying": "Qualifying", "sprint": "Sprint",
                     "shootout": "Sprint Qualifying", "fp1": "Practice 1",
                     "fp2": "Practice 2", "fp3": "Practice 3"]
        guard let type, names[type] == name, let start, let timestamp else { return false }
        return abs(start.timeIntervalSince(timestamp)) < 6 * 3600
    }
}

extension RacingLap.Session {
    // Approximate the pre-roll from the observed 58:07 / lap 35 reference for this race only.
    var initialOffset: Double { id == "Obqa2gX7YQB" ? -138 : 0 }

    func initialOffset(for feed: String) -> Double {
        if feed == "Sky Sports · 480p", (channels ?? feeds ?? []).contains(where: {
            $0.name == feed && $0.embed == RacingLap.japanMP4.first
        }), let origin = timestamp, let lapTwo = RacingLap.time("2026-03-29T05:15:38Z") {
            // Sky's lap 2 graphic appears about 98 seconds into this recording.
            return lapTwo.timeIntervalSince(origin) - 98
        }
        return feed.contains("·") ? 0 : initialOffset
    }

    func mapTime(video: Double, offset: Double, start: Date, end: Date) -> Date {
        min(end, max(start, (timestamp ?? start).addingTimeInterval(video + offset)))
    }
}
