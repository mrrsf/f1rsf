import Foundation
let decoder = JSONDecoder()
// Run from the project root with swiftc PitWall/Features/Watch/RacingLap.swift PitWall/Features/Watch/FreeArchive.swift Tests/RacingLap/main.swift -o /tmp/check-laps && /tmp/check-laps
let replay = """
{"refresh":300,"generated":"2026-12-06T19:00:00Z","replays":[{"id":"race-one","weekend":"Test GP","session":"Race","series":{"key":"f1"},"type":"race","date":"2026-12-06T13:00:00Z","feeds":[
{"name":"International Feed","language":"en","embed":"https://weellz.live/replay?id=test"},
{"name":"F1 TV","language":"en","embed":"https://weellz.live/replay?id=other"}]}]}
"""
let archive = try decoder.decode(RacingLap.self, from: Data(replay.utf8))
let all = try archive.available(live:false)
print(all.count, "English F1 sessions,", all.filter{$0.type == "race"}.count,"GPs")
precondition(all.first?.matches("race",RacingLap.time("2026-12-06T13:00:00Z")) == true)
precondition(all.first?.matches("fp1",all.first?.timestamp) == false)
precondition(all.first?.english().map{$0.name} == ["International Feed","F1 TV"])
let test = """
{"refresh":10,"generated":"2026-12-06T13:00:00Z","events":[{"id":"1","weekend":"Test","session":"Race","series":{"key":"f1"},"state":"live","channels":[
{"name":"Sky Sports","language":"en","embed":"https://weellz.live/beta?stream=test","backups":["https://weellz.live/beta?stream=backup","https://weellz.live.evil.invalid/"]},
{"name":"Other","language":"fr","embed":"https://weellz.live/beta"},
{"name":"Future","language":"en","opens":"2026-12-06T13:15:00Z","embed":"https://weellz.live/beta"},
{"name":"Radio","onboard":true,"language":"en","embed":"https://weellz.live/beta"}]}]}
"""
let now = RacingLap.time("2026-12-06T13:00:15Z")!
let data = try decoder.decode(RacingLap.self, from:Data(test.utf8))
let channels = try data.available(live:true,now:now)[0].english(at:now)
precondition(channels.count == 1 && channels[0].players.count == 2)
precondition((try? data.available(live:true,now:now.addingTimeInterval(130))) == nil)
let future = try decoder.decode(RacingLap.self, from:Data(test.replacingOccurrences(of:"\"live\"",with:"\"upcoming\"").utf8))
let results = try future.available(live:true,now:now)
precondition(results.isEmpty)
print("Matching, commentary, future, stale, backups, host checks passed")

precondition(all[0].matchesTiming(name: "Race", start: now))
precondition(!all[0].matchesTiming(name: "Sprint", start: now))
precondition(!all[0].matchesTiming(name: "Race", start: now.addingTimeInterval(86400)))
precondition(!all[0].matchesTiming(name: "Race", start: nil))

// Optional integration check against downloaded RacingLap and OpenF1 catalogues.
if CommandLine.arguments.count == 3 {
    struct Timing: Decodable { let session_name, date_start: String }
    func bytes(_ index: Int) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[index]))
    }
    let videos = try decoder.decode(RacingLap.self, from: bytes(1)).available(live: false)
    let timing = try decoder.decode([Timing].self, from: bytes(2))
    var matched = 0
    for video in videos {
        let matches = timing.filter { video.matchesTiming(name: $0.session_name, start: RacingLap.time($0.date_start)) }
        if matches.count == 1 { matched += 1 } else { print(video.title, matches.count) }
    }
    print("Unique session matches", matched, "of", videos.count)
}

// Regression: 58:07 on the 2026 Abu Dhabi broadcast falls inside lap 35.
let abuData = replay.replacingOccurrences(of: "race-one", with: "Obqa2gX7YQB")
let abu = try decoder.decode(RacingLap.self, from: Data(abuData.utf8)).replays![0]
let start = abu.timestamp!
let finish = start.addingTimeInterval(5700)
let synced = abu.mapTime(video: 3487, offset: abu.initialOffset, start: start, end: finish)
precondition((3297.338..<3401.498).contains(synced.timeIntervalSince(start)))
precondition(abu.mapTime(video: 0, offset: -100, start: start, end: finish) == start)
precondition(abu.mapTime(video: 7508, offset: 0, start: start, end: finish) == finish)
precondition(abu.mapTime(video: 500, offset: 10, start: start, end: finish) == start.addingTimeInterval(510))
print("Replay sync, trim and bounds passed", synced)

// The bundled archive is local fallback, never a replacement for working RacingLap entries.
let free = FreeArchive.rows
precondition(!free.isEmpty && Set(free.map(\.id)).count == free.count)
let china = free.first { $0.weekend == "Chinese Grand Prix" && $0.type == "race" }!
precondition(china.choices().count == 3)
precondition(china.english().contains { $0.name.hasPrefix("F1 TV") })
precondition(china.english().contains { $0.name.hasPrefix("Sky Sports") })
precondition(china.matchesTiming(name: "Race", start: RacingLap.time("2026-03-15T07:00:00Z")))
let chinaPrimary = try decoder.decode(RacingLap.self, from: Data(replay.replacingOccurrences(of: "2026-12-06T13:00:00Z", with: "2026-03-15T07:00:00Z").utf8)).available(live: false)
let merged = FreeArchive.merged(chinaPrimary)
let match = merged.filter { $0.matchesTiming(name: "Race", start: china.timestamp) }
precondition(match.count == 1 && match[0].id == "race-one" && match[0].choices().count == 5)
precondition(free.allSatisfy { !$0.choices().isEmpty })
let bad = ["https://ok.ru.evil.invalid/videoembed/123","https://ok.ru/videoembed/123?redirect=evil","https://ok.ru/notvideo/123","https://hakunamatata5.org/lewis/abc.html#evil","http://ok.ru/videoembed/123"]
for url in bad {
    let feed = try decoder.decode(RacingLap.Feed.self, from: JSONEncoder().encode(["name":"Bad", "language":"en", "embed":url]))
    precondition(feed.players.isEmpty)
}
print("Archive, China feed choices, merge and host validation passed:", free.count, "sessions")
let suzuka = free.first { $0.weekend == "Japanese Grand Prix" && $0.type == "race" }!
precondition(suzuka.matchesTiming(name: "Race", start: RacingLap.time("2026-03-29T05:00:00Z")))
precondition(suzuka.english().first?.players.map(\.absoluteString) == RacingLap.japanMP4)
precondition(suzuka.english().last?.players.first?.host == "vidsonic.net")
precondition(suzuka.english().count == 2 && RacingLap.japanMP4.count == 3)
for link in RacingLap.japanMP4 {
    for badLink in [link + "?other=1", link.replacingOccurrences(of: "archive.org", with: "archive.org.invalid"), link.replacingOccurrences(of: "2026.mp4", with: "other.mp4")] {
        let badFeed = try decoder.decode(RacingLap.Feed.self, from: JSONEncoder().encode(["name":"Unknown", "embed":badLink]))
        precondition(badFeed.players.isEmpty)
    }
}
let unrelated = try decoder.decode(RacingLap.Feed.self, from: JSONEncoder().encode(["name":"Unknown", "embed":"https://vidsonic.net/e/unrelated"]))
precondition(unrelated.players.isEmpty)

let mediaHost = "fr-cdn-0-vs.zfs-bucket.online"
precondition(RacingLap.suzukaPlaylist("https://\(mediaHost)/test.m3u8?example=1") != nil)
for invalid in ["http://\(mediaHost)/test.m3u8","https://\(mediaHost).invalid/test.m3u8",
                "https://\(mediaHost)/file.html","https://other@\(mediaHost)/test.m3u8",
                "https://\(mediaHost):8443/test.m3u8","https://\(mediaHost)/test.m3u8#fragment"] {
    precondition(RacingLap.suzukaPlaylist(invalid) == nil)
}
print("Native playlist validation passed")
precondition(suzuka.initialOffset(for: suzuka.english()[0].name) == 840)
precondition(suzuka.initialOffset(for: suzuka.english()[1].name) == 0)
precondition(china.initialOffset(for: suzuka.english()[0].name) == 0)
print("Suzuka native MP4, backup and lap sync passed")
