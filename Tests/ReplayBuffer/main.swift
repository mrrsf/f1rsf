import Foundation
let base = URL(string: "https://fr-cdn-0-vs.zfs-bucket.online/folder/movie.m3u8")!
let sample = """
#EXTM3U
#EXT-X-TARGETDURATION:5
#EXTINF:4.5,
a.ts?temporary=1
#EXTINF:3.25,
b.ts
#EXT-X-ENDLIST
"""
let index = try ReplayIndex(sample, base: base)
precondition(index.index(at: 4.49) == 0 && index.index(at: 4.5) == 1)
precondition(index.segments.count == 2 && index.segments[0].path == "/folder/a.ts")
let rewritten = String(decoding: index.playlist, as: UTF8.self)
precondition(rewritten.contains("0.ts\n") && rewritten.contains("1.ts\n") && !rewritten.contains("temporary"))
for invalid in ["https://example.com/x.ts","http://fr-cdn-0-vs.zfs-bucket.online/a.ts","file:///tmp/a.ts","#EXT-X-KEY:METHOD=AES-128\nb.ts","foo.html"] {
    precondition((try? ReplayIndex(sample.replacingOccurrences(of: "b.ts", with: invalid), base: base)) == nil)
}
precondition((try? ReplayIndex(String(sample.dropLast()), base: base)) == nil)
if let file = CommandLine.arguments.dropFirst().first {
    let real = try ReplayIndex(String(contentsOfFile: file, encoding: .utf8), base: base)
    print("Parsed",real.segments.count,"segments; 58:07 falls in segment",real.index(at: 3487))
    precondition(real.segments.count > 2000)
}
print("Replay buffer tests passed")
