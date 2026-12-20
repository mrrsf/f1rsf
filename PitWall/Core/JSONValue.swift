import Foundation

/// A dynamic JSON tree. The F1 live timing feed sends a full state object first and then
/// partial patches that must be deep-merged into it, so a dynamic representation is simpler
/// and more robust than strict Codable models.
enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(any: Any?) {
        switch any {
        case nil, is NSNull: self = .null
        case let n as NSNumber:
            #if canImport(Darwin)
            if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue) } else { self = .number(n.doubleValue) }
            #else
            self = .number(n.doubleValue)
            #endif
        case let b as Bool: self = .bool(b)
        case let s as String: self = .string(s)
        case let a as [Any]: self = .array(a.map { JSONValue(any: $0) })
        case let d as [String: Any]: self = .object(d.mapValues { JSONValue(any: $0) })
        default: self = .null
        }
    }

    static func parse(_ data: Data) -> JSONValue? {
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        return JSONValue(any: obj)
    }

    static func parse(_ string: String) -> JSONValue? {
        guard let d = string.data(using: .utf8) else { return nil }
        return parse(d)
    }

    // MARK: Accessors

    subscript(key: String) -> JSONValue {
        switch self {
        case .object(let o): return o[key] ?? .null
        case .array(let a):
            if let i = Int(key), a.indices.contains(i) { return a[i] }
            return .null
        default: return .null
        }
    }

    subscript(index: Int) -> JSONValue {
        switch self {
        case .array(let a): return a.indices.contains(index) ? a[index] : .null
        case .object(let o): return o[String(index)] ?? .null
        default: return .null
        }
    }

    var isNull: Bool { if case .null = self { return true } else { return false } }

    var string: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() ? String(Int(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    var double: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "+", with: ""))
        case .bool(let b): return b ? 1 : 0
        default: return nil
        }
    }

    var int: Int? { double.map { Int($0) } }

    var bool: Bool? {
        switch self {
        case .bool(let b): return b
        case .number(let n): return n != 0
        case .string(let s): return s.lowercased() == "true" || s == "1"
        default: return nil
        }
    }

    var object: [String: JSONValue]? { if case .object(let o) = self { return o } else { return nil } }

    /// Elements of an array, or of an object keyed by integer strings (sorted by key).
    var elements: [JSONValue] {
        switch self {
        case .array(let a): return a
        case .object(let o):
            return o.sorted { (Int($0.key) ?? .max, $0.key) < (Int($1.key) ?? .max, $1.key) }.map(\.value)
        default: return []
        }
    }

    /// Key/value pairs of an object, or index/value pairs of an array.
    var entries: [(String, JSONValue)] {
        switch self {
        case .object(let o): return o.map { ($0.key, $0.value) }
        case .array(let a): return a.enumerated().map { (String($0.offset), $0.element) }
        default: return []
        }
    }

    // MARK: Merging

    /// Deep-merges a live timing patch into this value, following the feed's conventions:
    /// objects merge key-by-key, arrays can be patched with an object keyed by index,
    /// and `_deleted` lists keys to remove.
    mutating func merge(_ patch: JSONValue) {
        switch (self, patch) {
        case (.object(var base), .object(let p)):
            for (k, v) in p {
                if k == "_deleted" {
                    for key in v.elements.compactMap(\.string) { base.removeValue(forKey: key) }
                    continue
                }
                if var existing = base[k] {
                    existing.merge(v)
                    base[k] = existing
                } else {
                    base[k] = v
                }
            }
            self = .object(base)
        case (.array(var base), .object(let p)):
            for (k, v) in p.sorted(by: { (Int($0.key) ?? 0) < (Int($1.key) ?? 0) }) {
                guard let i = Int(k) else { continue }
                if i < base.count {
                    var existing = base[i]
                    existing.merge(v)
                    base[i] = existing
                } else {
                    while base.count < i { base.append(.null) }
                    base.append(v)
                }
            }
            self = .array(base)
        default:
            self = patch
        }
    }
}
