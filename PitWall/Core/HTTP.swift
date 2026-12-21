import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum HTTPError: LocalizedError {
    case badStatus(Int)
    case decoding(String)
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .badStatus(429): return "The data service is busy. Try again in a moment."
        case .badStatus(let c): return "The server answered with an error (\(c))."
        case .decoding(let m): return "Unexpected data from the server. \(m)"
        case .invalidURL: return "Bad address."
        }
    }
}

/// A small HTTP helper shared by all free data sources. It keeps a disk cache, spaces out
/// requests per host (the free APIs have rate limits) and retries politely on HTTP 429.
actor HTTP {
    static let shared = HTTP()

    private let session: URLSession
    private var lastRequest: [String: Date] = [:]
    private let minSpacing: [String: TimeInterval] = [
        "api.openf1.org": 0.40,   // free tier: about 3 requests per second
        "api.jolpi.ca": 0.30      // about 4 requests per second
    ]
    private var memory: [URL: (Date, Data)] = [:]

    init() {
        let config = URLSessionConfiguration.default
        #if os(Linux)
        config.urlCache = URLCache(memoryCapacity: 20 << 20, diskCapacity: 200 << 20, diskPath: nil)
        #else
        config.urlCache = URLCache(memoryCapacity: 20 << 20, diskCapacity: 200 << 20)
        #endif
        config.requestCachePolicy = .useProtocolCachePolicy
        config.timeoutIntervalForRequest = 25
        config.httpAdditionalHeaders = ["User-Agent": "PitWall-personal-iOS/1.0"]
        session = URLSession(configuration: config)
    }

    /// Fetches raw data. `maxAge` keeps a response in memory for that many seconds.
    func data(_ url: URL, maxAge: TimeInterval = 60, headers: [String: String] = [:]) async throws -> Data {
        if let (date, data) = memory[url], Date().timeIntervalSince(date) < maxAge { return data }
        var attempt = 0
        let started = Date()
        let label = "\(url.host ?? "")\(url.path)\(url.query.map { "?" + $0.prefix(120) } ?? "")"
        while true {
            try await waitForSlot(host: url.host ?? "")
            var req = URLRequest(url: url)
            for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
            let data: Data, response: URLResponse
            do { (data, response) = try await session.data(for: req) }
            catch { AppLog.add("net", "ERROR \(label): \(error.localizedDescription)"); throw error }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 200
            AppLog.add("net", "\(code) \(label) \(data.count / 1024) KB in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
            if code == 429 || code == 503, attempt < 4 {
                attempt += 1
                try await Task.sleep(nanoseconds: UInt64(Double(attempt) * 1.5 * 1_000_000_000))
                continue
            }
            guard (200..<300).contains(code) else { throw HTTPError.badStatus(code) }
            memory[url] = (Date(), data)
            if memory.count > 400 { memory.removeAll() }
            return data
        }
    }

    func decode<T: Decodable>(_ type: T.Type, from url: URL, maxAge: TimeInterval = 60) async throws -> T {
        let d = try await data(url, maxAge: maxAge)
        do {
            return try JSONDecoder().decode(T.self, from: d)
        } catch {
            throw HTTPError.decoding(String(describing: error).prefix(160).description)
        }
    }

    func json(_ url: URL, maxAge: TimeInterval = 60) async throws -> JSONValue {
        let d = try await data(url, maxAge: maxAge)
        guard let v = JSONValue.parse(d) else { throw HTTPError.decoding("Not JSON") }
        return v
    }

    private func waitForSlot(host: String) async throws {
        let spacing = minSpacing[host] ?? 0
        guard spacing > 0 else { return }
        let now = Date()
        let next = (lastRequest[host] ?? .distantPast).addingTimeInterval(spacing)
        lastRequest[host] = max(now, next)
        if next > now {
            try await Task.sleep(nanoseconds: UInt64(next.timeIntervalSince(now) * 1_000_000_000))
        }
    }
}

extension URL {
    /// Builds an API URL. Each query item is (name, operator, value), where operator is one of
    /// "=", ">=", "<=", ">", "<" as OpenF1 supports comparison filters.
    static func api(_ base: String, _ query: [(String, String, String)] = []) -> URL {
        guard !query.isEmpty else { return URL(string: base)! }
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "+&=<>"))
        let q = query.map { name, op, value in
            let encodedOp = op.replacingOccurrences(of: "<", with: "%3C").replacingOccurrences(of: ">", with: "%3E")
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return name + encodedOp + v
        }.joined(separator: "&")
        return URL(string: base + "?" + q)!
    }
}
