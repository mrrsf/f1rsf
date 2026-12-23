import Foundation

/// Lines a recording up with the timing data by peeking at the lap counter in the TV graphics.
/// It reads one frame mid-race, closes in on the second the lap changes, then checks a lap far away.
/// About a dozen small frames, once per recording. No lap graphic is needed where the viewer is watching,
/// so the grid and formation lap are in step too.
enum LapFinder {
    /// `lapTime` is when a lap began and `read` is the lap shown at a video time. Returns lap time minus video time.
    static func offset(duration: Double, laps: Int, lapTime: (Int) -> Double?, read: (Double) async -> Int?) async -> Double? {
        guard duration > 1800, laps > 10 else { return nil }
        let lengths = (1..<laps).compactMap { lap in lapTime(lap).flatMap { a in lapTime(lap + 1).map { $0 - a } } }.filter { $0 > 0 }.sorted()
        guard let usual = lengths.isEmpty ? nil : lengths[lengths.count / 2] else { return nil }
        /// Racing laps, away from red flags and long stops.
        func steady(_ lap: Int) -> Bool {
            guard lap > 1, lap < laps, let a = lapTime(lap), let b = lapTime(lap + 1) else { return false }
            return b - a > 0 && b - a < usual * 1.7
        }
        func look(_ time: Double, _ nudges: [Double] = [0, 3]) async -> Int? {
            for nudge in nudges where time + nudge > 0 && time + nudge < duration - 5 {
                if Task.isCancelled { return nil }
                if let lap = await read(time + nudge) { return lap }
            }
            return nil
        }
        for share in [0.45, 0.65, 0.3, 0.8] {
            guard !Task.isCancelled else { return nil }
            // Recordings start up to about 20 minutes before the listed time. Aim for a lap that's then mid-race,
            // however late the race began.
            let aim = Int(Double(laps) * share)
            guard let target = (0..<8).lazy.flatMap({ [aim + $0, aim - $0] }).first(where: { steady($0) && steady($0 + 3) }),
                  let there = lapTime(target) else { continue }
            var low = min(duration - usual * 3, max(60, there + 600))
            guard let lap = await look(low, [0, 8, 20]), let begins = lapTime(lap), let ends = lapTime(lap + 1),
                  ends > begins, ends - begins < usual * 2 else { continue }
            // A nudged reading was taken a little later, which only makes this bracket safer.
            var high = low + (ends - begins) + 25
            guard let after = await look(high), after > lap, after <= lap + 2 else { continue }
            var clear = true
            while high - low > 1 {
                let middle = (low + high) / 2
                // Without a nudge near the end, so a later frame can't be mistaken for this one.
                guard let seen = await look(middle, high - low > 12 ? [0, 2, -2] : [0, 0.3]) else { clear = false; break }
                if seen > lap { high = middle } else { low = middle }
            }
            guard clear, !Task.isCancelled else { continue }
            let found = ends - (low + high) / 2
            for far in [lap + 15, lap - 8, lap + 6] {
                guard steady(far), let a = lapTime(far), let b = lapTime(far + 1) else { continue }
                guard let seen = await look((a + b) / 2 - found, [0, 10, -10]) else { continue }
                // A different lap means the recording has cuts, or a misread. Don't trust it.
                return seen == far ? found : nil
            }
        }
        return nil
    }
}

/// Who to highlight when the picture and the commentary differ. Never more than two.
enum Focus {
    static func merge(onScreen: [String], heard: [String]) -> [String] {
        if heard.count >= 2 { return Array(heard.prefix(2)) }
        var both = onScreen
        for number in heard where !both.contains(number) { both.append(number) }
        return Array(both.prefix(2))
    }
}
