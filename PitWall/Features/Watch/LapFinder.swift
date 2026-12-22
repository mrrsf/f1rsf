import Foundation

/// Lines a recording up with the timing data by peeking at the lap counter in the TV graphics.
/// It reads one frame mid-race, closes in on the second the lap changes, then checks a lap far away.
/// About a dozen small frames, once per recording. No lap graphic is needed where the viewer is watching,
/// so the grid and formation lap are in step too.
enum LapFinder {
    /// `lapTime` is when a lap began and `read` is the lap shown at a video time. Returns lap time minus video time.
    static func offset(duration: Double, lapTime: (Int) -> Double?, read: (Double) async -> Int?) async -> Double? {
        guard duration > 1800 else { return nil }
        func look(_ time: Double, _ nudges: [Double] = [0, 3]) async -> Int? {
            for nudge in nudges where time + nudge > 0 && time + nudge < duration - 5 {
                if Task.isCancelled { return nil }
                if let lap = await read(time + nudge) { return lap }
            }
            return nil
        }
        for share in [0.35, 0.5, 0.42, 0.6] {
            guard !Task.isCancelled else { return nil }
            var low = duration * share
            guard let lap = await look(low, [0, 8, 20]), let begins = lapTime(lap), let ends = lapTime(lap + 1),
                  ends > begins, ends - begins < 400 else { continue }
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
                guard let a = lapTime(far), let b = lapTime(far + 1), b > a, b - a < 400 else { continue }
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
