import Foundation
let decoder = JSONDecoder()
// Run from the project root with swiftc PitWall/Features/Watch/RacingLap.swift Tests/RacingLap/main.swift -o /tmp/check-laps && /tmp/check-laps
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
