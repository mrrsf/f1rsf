import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Only accept this provider's finite, plain MPEG-TS replay format.
struct ReplayIndex {
    let segments: [URL]
    let starts: [Double]
    let playlist: Data

    static func resolve(_ line: String, base: URL) throws -> URL {
        guard let url = URL(string: line, relativeTo: base)?.absoluteURL,
              url.scheme == "https", url.host == "fr-cdn-0-vs.zfs-bucket.online",
              url.user == nil, url.password == nil, url.port == nil, url.fragment == nil
        else { throw URLError(.badURL) }
        return url
    }

    init(_ text: String, base: URL) throws {
        let lines = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
        guard lines.first == "#EXTM3U", lines.last == "#EXT-X-ENDLIST" else {
            throw URLError(.cannotParseResponse)
        }
        var urls = [URL](), offsets = [Double](), output = [String]()
        var elapsed = 0.0, pending = 0.0
        for line in lines {
            if line.hasPrefix("#EXTINF:") {
                guard pending == 0, let value = Double(line.dropFirst(8).prefix { $0 != "," }),
                      value > 0, value <= 60 else { throw URLError(.cannotParseResponse) }
                pending = value
            } else if line.hasPrefix("#") {
                guard ["#EXTM3U","#EXT-X-VERSION","#EXT-X-PLAYLIST-TYPE","#EXT-X-TARGETDURATION",
                       "#EXT-X-MEDIA-SEQUENCE","#EXT-X-ENDLIST"].contains(String(line.prefix { $0 != ":" }))
                else { throw URLError(.unsupportedURL) }
            } else {
                let url = try Self.resolve(line, base: base)
                guard url.path.hasSuffix(".ts"), pending > 0, urls.count < 10000 else { throw URLError(.cannotParseResponse) }
                output.append("\(urls.count).ts")
                urls.append(url)
                offsets.append(elapsed)
                elapsed += pending
                pending = 0
                continue
            }
            output.append(line)
        }
        guard !urls.isEmpty, pending == 0 else { throw URLError(.cannotParseResponse) }
        segments = urls
        starts = offsets
        playlist = Data((output.joined(separator: "\n") + "\n").utf8)
    }

    func index(at seconds: Double) -> Int { starts.lastIndex { $0 <= seconds } ?? 0 }
}

#if canImport(Network)
import Network

private final class NoReplayRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Session-only prefetch. Only the phone's loopback interface and this session's paths are served.
@MainActor final class ReplayBuffer {
    private let path = "/" + UUID().uuidString + "/"
    private let session: URLSession
    private var listener: NWListener?
    private var index: ReplayIndex?
    private var cache = [Int: Data]()
    private var jobs = [Int: Task<Data, Error>]()
    private var stopped = false
    private var preparing = true
    private(set) var expired = false
    private(set) var stage = "Playlist"
    private var listening = false
    private var failed = false
    private var focus = 0
    private var generation = 0

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 65
        config.timeoutIntervalForResource = 90
        config.httpMaximumConnectionsPerHost = 6
        config.urlCache = nil
        session = URLSession(configuration: config, delegate: NoReplayRedirects(), delegateQueue: nil)
    }

    func stop() {
        stopped = true
        listener?.cancel()
        session.invalidateAndCancel()
        jobs.values.forEach { $0.cancel() }
        jobs.removeAll()
        cache.removeAll()
    }

    private func read(_ url: URL, stage: String, media: Bool) async throws -> Data {
        for attempt in 1...2 {
            try Task.checkCancellation()
            guard !stopped else { throw CancellationError() }
            let startup = preparing
            let started = Date()
            var request = URLRequest(url: url)
            // Allow slow initial responses. During playback leave time for a retry
            // before the 45 second AVPlayer stall watchdog intervenes.
            request.timeoutInterval = startup ? 65 : 18
            do {
                let (data, response) = try await session.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard code == 200 else {
                    AppLog.add("video", "\(stage) HTTP \(code)")
                    throw URLError(.badServerResponse)
                }
                if media {
                    guard data.count > 376, data.count < 16_000_000, data.first == 71, data[188] == 71
                    else { throw URLError(.cannotDecodeContentData) }
                } else if data.count > 4_000_000 || !data.starts(with: "#EXTM3U".utf8) {
                    throw URLError(.cannotParseResponse)
                }
                if !media || startup {
                    AppLog.add("video", "\(stage) received \(data.count) bytes in \(Int(Date().timeIntervalSince(started)))s")
                }
                return data
            } catch {
                guard !stopped, !Task.isCancelled else { throw CancellationError() }
                AppLog.add("video", "\(stage) attempt \(attempt), error \((error as NSError).code)")
                if attempt == 2 { throw error }
                AppLog.add("video", "Retrying \(stage)")
            }
        }
        throw URLError(.unknown)
    }

    func prepare(_ url: URL, at seconds: Double, progress: (String) -> Void) async throws -> URL {
        let limit = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(120)) } catch { return }
            guard let self, self.preparing, !self.stopped else { return }
            self.expired = true
            self.stop()
        }
        defer { preparing = false; limit.cancel() }
        progress("Loading race playlist…")
        let first = String(decoding: try await read(url, stage: "Playlist", media: false), as: UTF8.self)
        let text: String, base: URL
        if first.contains("#EXT-X-STREAM-INF:") {
            guard let line = first.components(separatedBy: .newlines).first(where: { !$0.isEmpty && !$0.hasPrefix("#") }) else { throw URLError(.badURL) }
            base = try ReplayIndex.resolve(line, base: url)
            guard base.path.hasSuffix(".m3u8") else { throw URLError(.badURL) }
            stage = "Video index"
            progress("Loading video index…")
            text = String(decoding: try await read(base, stage: "Video index", media: false), as: UTF8.self)
        } else { text = first; base = url }
        let parsed = try ReplayIndex(text, base: base)
        index = parsed
        let start = parsed.index(at: seconds)
        AppLog.add("video", "Index ready, \(parsed.segments.count) segments, starting at \(start)")
        stage = "Opening video"
        progress("Buffering replay…")
        prefetch(start)
        _ = try await segment(start)
        if start + 1 < parsed.segments.count { _ = try await segment(start + 1) }
        try Task.checkCancellation()
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: params)
        listener = server
        server.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                guard let self, !self.stopped else { connection.cancel(); return }
                connection.start(queue: .main)
                self.receive(connection, Data())
            }
        }
        server.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                switch state {
                case .ready: self?.listening = true
                case .failed, .cancelled: self?.failed = true
                default: break
                }
            }
        }
        server.start(queue: .main)
        for _ in 0..<100 {
            if listening, let port = server.port,
               let local = URL(string: "http://127.0.0.1:\(port.rawValue)\(path)race.m3u8") {
                AppLog.add("video", "Opening segments buffered")
                return local
            }
            if failed { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        throw URLError(.cannotConnectToHost)
    }

    private func prefetch(_ n: Int) {
        guard let index, !stopped else { return }
        if abs(n - focus) > 6 {
            generation += 1
            jobs.values.forEach { $0.cancel() }
            jobs.removeAll()
        }
        let token = generation
        focus = n
        cache = cache.filter { (n-3...n+6).contains($0.key) }
        for i in n..<min(n+4,index.segments.count) where jobs[i] == nil && cache[i] == nil {
            let url = index.segments[i]
            jobs[i] = Task { [weak self] in
                guard let self else { throw CancellationError() }
                defer { if self.generation == token { self.jobs[i] = nil } }
                let data = try await self.read(url, stage: "Segment \(i)", media: true)
                if !self.stopped, abs(self.focus-i) <= 6 { self.cache[i] = data }
                return data
            }
        }
    }

    private func segment(_ n: Int) async throws -> Data {
        prefetch(n)
        if let data = cache[n] { return data }
        guard let task = jobs[n] else { throw URLError(.resourceUnavailable) }
        return try await task.value
    }

    private func receive(_ connection: NWConnection, _ prefix: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, done, error in
            Task { @MainActor in
                guard let self, !self.stopped, let data, error == nil, prefix.count + data.count <= 16384 else { connection.cancel(); return }
                let request = prefix + data
                guard let header = String(data: request, encoding: .utf8), header.contains("\r\n\r\n") else {
                    if done { connection.cancel() } else { self.receive(connection, request) }
                    return
                }
                await self.respond(connection, header)
            }
        }
    }

    private func respond(_ connection: NWConnection, _ header: String) async {
        let words = header.prefix { !$0.isNewline }.split(separator: " ")
        guard let index, words.count == 3, ["GET","HEAD"].contains(String(words[0])),
              words[1].hasPrefix(path) else { connection.cancel(); return }
        let name = String(words[1].dropFirst(path.count))
        let body: Data, mime: String
        if name == "race.m3u8" {
            body = index.playlist
            mime = "application/vnd.apple.mpegurl"
        } else if name.hasSuffix(".ts"), let i = Int(name.dropLast(3)), index.segments.indices.contains(i) {
            do { body = try await segment(i) } catch { connection.cancel(); return }
            mime = "video/mp2t"
        } else { connection.cancel(); return }
        var range = 0..<body.count
        var status = "200 OK", extra = ""
        if let line = header.lowercased().components(separatedBy: "\r\n").first(where: { $0.hasPrefix("range: bytes=") }) {
            let bounds = line.dropFirst(13).split(separator: "-", omittingEmptySubsequences: false)
            if bounds.count == 2, let lower = Int(bounds[0]), range.contains(lower) {
                let upper = min(Int(bounds[1]) ?? (body.count-1), body.count-1)
                guard upper >= lower else { connection.cancel(); return }
                range = lower..<(upper+1)
                status = "206 Partial Content"
                extra = "Content-Range: bytes \(lower)-\(upper)/\(body.count)\r\n"
            }
        }
        var reply = Data("HTTP/1.1 \(status)\r\nContent-Type: \(mime)\r\nContent-Length: \(range.count)\r\n\(extra)Accept-Ranges: bytes\r\nConnection: close\r\n\r\n".utf8)
        if words[0] == "GET" { reply.append(body.subdata(in: range)) }
        connection.send(content: reply, completion: .contentProcessed { _ in connection.cancel() })
    }
}
#endif
