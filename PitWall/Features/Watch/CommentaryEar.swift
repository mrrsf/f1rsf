import SwiftUI
import AVFoundation
import Speech

/// Hears the commentary through the microphone and reports which driver was just named.
/// Speech is recognised on the phone only. No audio or text is saved, logged or sent.
@MainActor final class CommentaryEar: ObservableObject {
    enum Status: String { case off, listening, headphones, denied, unavailable }
    @Published private(set) var status = Status.off
    @Published private(set) var driver: String?

    private var engine: AVAudioEngine?
    private let sink = AudioSink()
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var names: [String: String] = [:]
    private var token = 0
    private var requestBegan = Date.distantPast
    private var needsRequest = false
    private var last: CommentaryCue.Mention?
    private var heardAt = Date.distantPast
    private var failures = 0
    private var loggedErrors = Set<Int>()

    /// Runs until cancelled. `wanted` turns false when Auto is off, a driver is pinned or the map is hidden.
    func run(clock: VideoClock, wanted: () -> Bool, drivers: () -> [String: String]) async {
        defer { stop(); set(.off) }
        var idle = 0
        while !Task.isCancelled {
            if driver != nil, Date().timeIntervalSince(heardAt) > 7 { driver = nil }
            if !wanted() {
                stop(); set(.off); driver = nil; failures = 0
            } else if Self.headphones {
                stop(); set(.headphones)
            } else if !clock.tick.running || clock.tick.muted {
                // Ride out short buffering pauses before letting go of the microphone.
                idle += 1
                if idle > 5 { stop(); set(.off) }
            } else {
                idle = 0
                names = drivers()
                if engine != nil, sink.silentFor > 6 {
                    AppLog.add("commentary", "Microphone stopped, restarting")
                    failures += 1
                    stop()
                    if failures >= 4 { set(.unavailable) }
                }
                if engine == nil, !names.isEmpty, failures < 4, status != .denied {
                    await start(clock)
                } else if engine != nil, needsRequest || Date().timeIntervalSince(requestBegan) > 50 {
                    if Date().timeIntervalSince(requestBegan) > 2 { listen() }
                }
            }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
    }

    func clear() { driver = nil }

    private func set(_ value: Status) {
        guard status != value else { return }
        status = value
        AppLog.add("commentary", "Status: \(value.rawValue)")
    }

    private static var headphones: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains {
            [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio].contains($0.portType)
        }
    }

    private func start(_ clock: VideoClock) async {
        guard await Self.allowed() else { set(.denied); return }
        guard !Task.isCancelled else { return }
        if recognizer == nil {
            recognizer = ["en-GB", "en-US"].lazy
                .compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
                .first { $0.supportsOnDeviceRecognition }
        }
        guard recognizer != nil else { failures = 4; set(.unavailable); return }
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
            sink.touch()
            try engine.start()
            listen()
            set(.listening)
        } catch {
            AppLog.add("commentary", "Couldn't start, code \((error as NSError).code)")
            failures += 1
            stop()
            if failures >= 4 { set(.unavailable) }
            return
        }
        // Switching the audio mode can pause the video. Resume it once if so.
        do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
        if !clock.tick.running && !clock.tick.buffering {
            AppLog.add("commentary", "Video paused when the microphone started, resuming")
            clock.send("play")
        }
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
        request.contextualStrings = CommentaryCue.vocabulary(names)
        sink.swap(request)
        task = recognizer.recognitionTask(with: request, resultHandler: Self.handler(self, token))
    }

    private func heard(_ text: String?, ended: Bool, code: Int?, token: Int) {
        guard token == self.token, engine != nil else { return }
        if let text, let found = CommentaryCue.latest(in: text, names: names) {
            failures = 0
            if last == nil || found.driver != last?.driver || abs(found.word - (last?.word ?? 0)) > 2 {
                last = found
                heardAt = Date()
                driver = found.driver
            }
        }
        if let code, loggedErrors.insert(code).inserted { AppLog.add("commentary", "Recogniser code \(code)") }
        if ended { needsRequest = true }
    }

    private func stop() {
        guard engine != nil else { return }
        token += 1
        task?.cancel()
        task = nil
        sink.swap(nil)
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
    }

    // These callbacks arrive on audio and system threads, so they must not belong to the main actor.
    nonisolated private static func tap(_ sink: AudioSink) -> AVAudioNodeTapBlock {
        { buffer, _ in sink.append(buffer) }
    }

    nonisolated private static func handler(_ ear: CommentaryEar, _ token: Int) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak ear] result, error in
            let text = result?.bestTranscription.formattedString
            let ended = error != nil || result?.isFinal == true
            let code = error.map { ($0 as NSError).code }
            Task { @MainActor [weak ear] in ear?.heard(text, ended: ended, code: code, token: token) }
        }
    }

    nonisolated private static func allowed() async -> Bool {
        guard await AVAudioApplication.requestRecordPermission() else { return false }
        return await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
    }
}

/// Hands microphone buffers to whichever recognition request is current.
private final class AudioSink: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var latest = Date()

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        latest = Date()
        request?.append(buffer)
    }
    func swap(_ next: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); defer { lock.unlock() }
        request?.endAudio()
        request = next
    }
    func touch() { lock.lock(); latest = Date(); lock.unlock() }
    var silentFor: TimeInterval { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(latest) }
}
