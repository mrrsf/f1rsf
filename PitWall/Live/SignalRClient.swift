import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Compression)
import Compression
#endif

/// A minimal ASP.NET Core SignalR client (JSON hub protocol over WebSockets) for the official
/// F1 live timing feed at livetiming.formula1.com/signalrcore. That's the same free feed the
/// F1 website's live timing uses. With an optional F1 TV token, the feed also includes car
/// positions (Position.z) and car telemetry (CarData.z).
final class LiveTimingClient: NSObject, @unchecked Sendable {
    enum Event {
        case snapshot(JSONValue)                  // full state of every subscribed topic
        case update(topic: String, data: JSONValue, date: Date)
        case status(String)
        case closed(Error?)
    }

    static let freeTopics = [
        "Heartbeat", "ExtrapolatedClock", "TimingStats", "TimingAppData", "WeatherData", "TrackStatus",
        "DriverList", "RaceControlMessages", "SessionInfo", "SessionData", "LapCount", "TimingData",
        "TeamRadio", "TopThree", "SessionStatus"
    ]
    static let subscriberTopics = ["Position.z", "CarData.z", "ChampionshipPrediction", "PitLaneTimeCollection"]

    private let host = "livetiming.formula1.com"
    private let recordSeparator: Character = "\u{1e}"
    private var session: URLSession!
    private var socket: URLSessionWebSocketTask?
    private var pingTask: Task<Void, Never>?
    private var buffer = ""
    private var token: String?
    private let onEvent: @Sendable (Event) -> Void
    private var invocationId = 0
    private var stopped = false

    init(token: String?, onEvent: @escaping @Sendable (Event) -> Void) {
        self.token = token
        self.onEvent = onEvent
        super.init()
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        session = URLSession(configuration: config)
    }

    func start() async {
        stopped = false
        do {
            onEvent(.status("Connecting…"))
            // 1. Negotiate a connection token.
            var req = URLRequest(url: URL(string: "https://\(host)/signalrcore/negotiate?negotiateVersion=1")!)
            req.httpMethod = "POST"
            if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            let (data, resp) = try await session.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200, let neg = JSONValue.parse(data) else {
                throw HTTPError.badStatus((resp as? HTTPURLResponse)?.statusCode ?? 0)
            }
            let connToken = neg["connectionToken"].string ?? neg["connectionId"].string ?? ""

            // 2. Open the WebSocket.
            var comps = URLComponents(string: "wss://\(host)/signalrcore")!
            comps.queryItems = [URLQueryItem(name: "id", value: connToken)]
            if let token { comps.queryItems?.append(URLQueryItem(name: "access_token", value: token)) }
            var wsReq = URLRequest(url: comps.url!)
            if let token { wsReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            let ws = session.webSocketTask(with: wsReq)
            ws.maximumMessageSize = 64 << 20
            socket = ws
            ws.resume()

            // 3. Handshake, then subscribe.
            try await send(#"{"protocol":"json","version":1}"#)
            receiveLoop()
            invocationId += 1
            let topics = Self.freeTopics + (token != nil ? Self.subscriberTopics : [])
            let topicsJSON = topics.map { "\"\($0)\"" }.joined(separator: ",")
            try await send(#"{"type":1,"invocationId":"\#(invocationId)","target":"Subscribe","arguments":[[\#(topicsJSON)]]}"#)
            startPinging()
            onEvent(.status("Connected"))
        } catch {
            onEvent(.closed(error))
        }
    }

    func stop() {
        stopped = true
        pingTask?.cancel()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
    }

    private func send(_ text: String) async throws {
        try await socket?.send(.string(text + String(recordSeparator)))
    }

    private func startPinging() {
        pingTask?.cancel()
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                try? await self?.send(#"{"type":6}"#)
            }
        }
    }

    private func receiveLoop() {
        socket?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                switch message {
                case .string(let s): self.handle(text: s)
                case .data(let d): self.handle(text: String(decoding: d, as: UTF8.self))
                @unknown default: break
                }
                if !self.stopped { self.receiveLoop() }
            case .failure(let error):
                self.pingTask?.cancel()
                if !self.stopped { self.onEvent(.closed(error)) }
            }
        }
    }

    private func handle(text: String) {
        buffer += text
        while let idx = buffer.firstIndex(of: recordSeparator) {
            let frame = String(buffer[..<idx])
            buffer = String(buffer[buffer.index(after: idx)...])
            handle(frame: frame)
        }
    }

    private func handle(frame: String) {
        guard !frame.isEmpty, let msg = JSONValue.parse(frame) else { return }
        switch msg["type"].int {
        case 1 where msg["target"].string?.lowercased() == "feed":
            let args = msg["arguments"].elements
            guard args.count >= 2, let topic = args[0].string else { return }
            let date = args.count > 2 ? (OpenF1.date(args[2].string) ?? Date()) : Date()
            let (name, data) = Self.decodeTopic(topic, args[1])
            onEvent(.update(topic: name, data: data, date: date))
        case 3:
            // Completion of our Subscribe call carries the full current state.
            var state = msg["result"]
            if case .object(let o) = state {
                var decoded: [String: JSONValue] = [:]
                for (k, v) in o { let (n, d) = Self.decodeTopic(k, v); decoded[n] = d }
                state = .object(decoded)
            }
            if !state.isNull { onEvent(.snapshot(state)) }
            if let err = msg["error"].string { onEvent(.status("Feed error: \(err)")) }
        case 7:
            onEvent(.closed(nil))
        default:
            break
        }
    }

    /// Topics ending in ".z" are base64 raw-deflate compressed JSON.
    static func decodeTopic(_ topic: String, _ value: JSONValue) -> (String, JSONValue) {
        guard topic.hasSuffix(".z") else { return (topic, value) }
        let name = String(topic.dropLast(2))
        guard let b64 = value.string, let data = Data(base64Encoded: b64),
              let inflated = inflate(data), let json = JSONValue.parse(inflated) else { return (name, .null) }
        return (name, json)
    }

    static func inflate(_ data: Data) -> Data? {
        #if canImport(Compression)
        // Apple's COMPRESSION_ZLIB is raw DEFLATE (RFC 1951), exactly what the feed uses.
        var capacity = max(data.count * 8, 64 * 1024)
        while capacity <= 64 << 20 {
            var out = Data(count: capacity)
            let written = out.withUnsafeMutableBytes { dst in
                data.withUnsafeBytes { src in
                    compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, capacity,
                                              src.bindMemory(to: UInt8.self).baseAddress!, data.count,
                                              nil, COMPRESSION_ZLIB)
                }
            }
            if written > 0 && written < capacity { out.count = written; return out }
            capacity *= 4
        }
        return nil
        #else
        return nil
        #endif
    }
}
