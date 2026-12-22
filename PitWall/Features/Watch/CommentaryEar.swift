import SwiftUI
import AVFoundation
import Speech

/// Reports which driver or team the commentators just named.
/// Takes the player's own sound. The microphone is used only if Raphael turns it on for players that refuse.
/// Speech is recognised on the phone. Audio is never saved or sent; the log keeps only matched names.
@MainActor final class CommentaryEar: ObservableObject {
    enum Status: String { case off, connecting, listening, blocked, headphones, denied, unavailable }
    private enum Source { case web, native, microphone }
    static let hold: TimeInterval = 15

    @Published private(set) var status = Status.off
    @Published private(set) var drivers: [String] = []

    private var owner: UUID?
    private var source: Source?
    private var engine: AVAudioEngine?
    private let sink = AudioSink()
    private weak var tapped: AVPlayerItem?
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var grid: [CommentaryCue.Person] = []
    private var cue = CommentaryCue([])
    private var token = 0
    private var requestBegan = Date.distantPast
    private var checked = Date.distantPast
    private var needsRequest = false
    private var last: CommentaryCue.Mention?
    private var heardAt = Date.distantPast
    private var failures = 0
    private var waited = 0
    private var loggedErrors = Set<Int>()

    /// Runs until cancelled. `wanted` turns false when a driver is pinned or the map is hidden.
    func run(clock: VideoClock, wanted: () -> Bool, microphone: Bool, people: () -> [CommentaryCue.Person]) async {
        // Changing a setting starts a new run before the old one has finished. Only the newest may clean up.
        let mine = UUID()
        owner = mine
        stop(clock)
        set(.off)
        defer { if owner == mine { stop(clock); set(.off); drivers = []; clock.onAudio = nil } }
        failures = 0
        waited = 0
        clock.onAudio = { [sink] base64 in
            if let buffer = PlayerAudio.buffer(base64) { sink.append(buffer) }
        }
        var idle = 0
        while !Task.isCancelled, owner == mine {
            if !drivers.isEmpty, Date().timeIntervalSince(heardAt) > Self.hold { drivers = [] }
            if !wanted() {
                stop(clock); set(.off); drivers = []
            } else if microphone && Self.headphones {
                stop(clock); set(.headphones)
            } else if !clock.tick.running || clock.tick.muted {
                // Ride out short buffering pauses.
                idle += 1
                sink.touch()
                if idle > 5 { stop(clock); set(.off) }
            } else {
                idle = 0
                let now = people().sorted { $0.number < $1.number }
                if now.map(\.number) != grid.map(\.number) || now.map(\.name) != grid.map(\.name) {
                    grid = now
                    cue = CommentaryCue(now)
                }
                await step(clock, microphone)
            }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
    }

    func clear() { drivers = [] }

    private func step(_ clock: VideoClock, _ microphone: Bool) async {
        guard status != .denied, failures < 4, !grid.isEmpty else { return }
        if source == nil {
            guard await ready() else { return }
            if microphone { await startMicrophone(clock) } else { await connect(clock) }
        } else if source == .web, sink.silentFor > 6, !(await clock.shareAudio(true)).hasPrefix("on") {
            // A new feed or a reloaded page, not a fault.
            stop(clock)
            set(.connecting)
        } else if sink.silentFor > 6 {
            AppLog.add("commentary", "Sound stopped arriving, reconnecting")
            failures += 1
            stop(clock)
            if failures >= 4 { set(.unavailable) }
        } else {
            // The player can swap its video, for example when the quality changes.
            if source == .web, Date().timeIntervalSince(checked) > 4 {
                checked = Date()
                if clock.audioBlocked { stop(clock); set(.blocked); return }
                _ = await clock.shareAudio(true)
            }
            if source == .native, clock.native?.currentItem !== tapped { stop(clock); return }
            let age = Date().timeIntervalSince(requestBegan)
            if age > 50 || (needsRequest && age > 2) { listen() }
        }
    }

    /// Speech permission and an on-phone recogniser.
    private func ready() async -> Bool {
        guard await Self.speechAllowed() else { set(.denied); return false }
        if recognizer == nil {
            recognizer = ["en-GB", "en-US"].lazy
                .compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
                .first { $0.supportsOnDeviceRecognition }
        }
        guard recognizer != nil else { failures = 4; set(.unavailable); return false }
        return !Task.isCancelled
    }

    private func connect(_ clock: VideoClock) async {
        if clock.audioBlocked { set(.blocked); return }
        set(.connecting)
        if let item = clock.native?.currentItem {
            guard await PlayerAudio.attach(to: item, sink: sink) else {
                AppLog.add("commentary", "Direct audio: not available for this native stream")
                clock.audioBlocked = true
                set(.blocked)
                return
            }
            tapped = item
            begin(.native, "video file")
            return
        }
        let answer = await clock.shareAudio(true)
        if answer.hasPrefix("on") {
            waited = 0
            begin(.web, answer)
        } else if answer.hasPrefix("waiting") {
            waited += 1
            if waited == 12 { AppLog.add("commentary", "Still no audio data (\(answer))") }
        } else if answer == "needs:engine" {
            if clock.engineFailed || clock.wantsWebEngine { clock.audioBlocked = true; set(.blocked) }
            else { clock.reloadWithEngine() }
        } else if answer.hasPrefix("blocked") {
            AppLog.add("commentary", "Direct audio \(answer)")
            clock.rememberAudioBlocked()
            set(.blocked)
        }
    }

    private func begin(_ value: Source, _ detail: String) {
        source = value
        checked = Date()
        sink.touch()
        listen()
        set(.listening)
        AppLog.add("commentary", "Direct audio connected (\(detail))")
    }

    private func startMicrophone(_ clock: VideoClock) async {
        guard await AVAudioApplication.requestRecordPermission() else { set(.denied); return }
        guard !Task.isCancelled else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP, .allowAirPlay])
            try session.setActive(true)
            let engine = AVAudioEngine()
            let format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw URLError(.resourceUnavailable) }
            engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format, block: Self.tap(sink))
            engine.prepare()
            self.engine = engine
            source = .microphone
            sink.touch()
            try engine.start()
            listen()
            set(.listening)
            AppLog.add("commentary", "Using the microphone")
        } catch {
            AppLog.add("commentary", "Microphone couldn't start, code \((error as NSError).code)")
            failures += 1
            stop(clock)
            if failures >= 4 { set(.unavailable) }
        }
    }

    private static var headphones: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains {
            [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio].contains($0.portType)
        }
    }

    private func set(_ value: Status) {
        guard status != value else { return }
        status = value
        AppLog.add("commentary", "Status: \(value.rawValue)")
    }

    /// A fresh request each time keeps the running text short.
    private func listen() {
        guard let recognizer else { return }
        task?.cancel()
        token += 1
        last = nil
        needsRequest = false
        requestBegan = Date()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.contextualStrings = cue.vocabulary
        sink.swap(request)
        task = recognizer.recognitionTask(with: request, resultHandler: Self.handler(self, token))
    }

    private func heard(_ guesses: [String], ended: Bool, code: Int?, token: Int) {
        guard token == self.token, source != nil else { return }
        if let found = cue.latest(in: guesses) {
            failures = 0
            if last == nil || found.drivers != last?.drivers || abs(found.word - (last?.word ?? 0)) > 2 {
                last = found
                heardAt = Date()
                if drivers != found.drivers { drivers = found.drivers }
                let who = found.drivers.compactMap { n in grid.first { $0.number == n }?.name }.joined(separator: " + ")
                AppLog.add("commentary", "\(who) (heard \"\(found.heard.lowercased())\")")
            }
        }
        if let code, loggedErrors.insert(code).inserted { AppLog.add("commentary", "Recogniser code \(code)") }
        if ended { needsRequest = true }
    }

    private func stop(_ clock: VideoClock) {
        guard let old = source else { return }
        source = nil
        token += 1
        task?.cancel()
        task = nil
        sink.swap(nil)
        switch old {
        case .web: Task { _ = await clock.shareAudio(false) }
        case .native: tapped?.audioMix = nil; tapped = nil
        case .microphone:
            engine?.inputNode.removeTap(onBus: 0)
            engine?.stop()
            engine = nil
            try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        }
    }

    // These callbacks arrive on audio and system threads, so they must not belong to the main actor.
    nonisolated private static func tap(_ sink: AudioSink) -> AVAudioNodeTapBlock {
        { buffer, _ in sink.append(buffer) }
    }

    nonisolated private static func handler(_ ear: CommentaryEar, _ token: Int) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak ear] result, error in
            let guesses = result.map(Self.guesses) ?? []
            let ended = error != nil || result?.isFinal == true
            let code = error.map { ($0 as NSError).code }
            Task { @MainActor [weak ear] in ear?.heard(guesses, ended: ended, code: code, token: token) }
        }
    }

    /// The best text, then the recogniser's other ideas for the most recent words.
    nonisolated private static func guesses(_ result: SFSpeechRecognitionResult) -> [String] {
        let best = result.bestTranscription
        var all = [best.formattedString] + result.transcriptions.dropFirst().prefix(3).map(\.formattedString)
        let words = best.segments.map(\.substring)
        for i in words.indices.suffix(3) {
            for other in best.segments[i].alternativeSubstrings.prefix(3) {
                var copy = words
                copy[i] = other
                all.append(copy.joined(separator: " "))
            }
        }
        return all
    }

    nonisolated private static func speechAllowed() async -> Bool {
        if SFSpeechRecognizer.authorizationStatus() == .authorized { return true }
        return await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
    }
}

/// Hands sound to whichever recognition request is current.
final class AudioSink: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var latest = Date()
    private var recent: [(at: Date, sound: AVAudioPCMBuffer)] = []

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        latest = Date()
        recent.append((latest, buffer))
        recent.removeAll { latest.timeIntervalSince($0.at) > 1.5 }
        request?.append(buffer)
    }
    func swap(_ next: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); defer { lock.unlock() }
        request?.endAudio()
        request = next
        // Give the new request the last moment again, so a name spoken across the change isn't lost.
        if let next {
            let format = recent.last?.sound.format
            for item in recent where item.sound.format == format { next.append(item.sound) }
        } else { recent = [] }
    }
    func touch() { lock.lock(); latest = Date(); lock.unlock() }
    var silentFor: TimeInterval { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(latest) }
}
