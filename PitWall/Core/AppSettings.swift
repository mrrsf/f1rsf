import SwiftUI
import Observation
import Security

/// User preferences, saved in UserDefaults (the F1 TV token goes in the Keychain).
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    var onboarded: Bool { didSet { d.set(onboarded, forKey: "onboarded") } }
    var countryCode: String { didSet { d.set(countryCode, forKey: "countryCode") } }
    var favoriteDriverId: String? { didSet { d.set(favoriteDriverId, forKey: "favoriteDriverId") } }
    var favoriteDriverCode: String? { didSet { d.set(favoriteDriverCode, forKey: "favoriteDriverCode") } }
    var favoriteDriverNumber: String? { didSet { d.set(favoriteDriverNumber, forKey: "favoriteDriverNumber") } }
    var favoriteTeamId: String? { didSet { d.set(favoriteTeamId, forKey: "favoriteTeamId") } }
    var favoriteTeamName: String? { didSet { d.set(favoriteTeamName, forKey: "favoriteTeamName") } }
    var notificationsOn: Bool { didSet { d.set(notificationsOn, forKey: "notificationsOn") } }
    var notifyLeadMinutes: Int { didSet { d.set(notifyLeadMinutes, forKey: "notifyLeadMinutes") } }
    var notifyAllSessions: Bool { didSet { d.set(notifyAllSessions, forKey: "notifyAllSessions") } }
    var notifyResults: Bool { didSet { d.set(notifyResults, forKey: "notifyResults") } }
    var spoilerFree: Bool { didSet { d.set(spoilerFree, forKey: "spoilerFree") } }
    var fahrenheit: Bool { didSet { d.set(fahrenheit, forKey: "fahrenheit") } }
    var mph: Bool { didSet { d.set(mph, forKey: "mph"); unitsChosen = true } }
    /// Asked once, in setup or the next time the app opens.
    private(set) var unitsChosen: Bool
    var showEstimatedMap: Bool { didSet { d.set(showEstimatedMap, forKey: "showEstimatedMap") } }
    var f1tvToken: String? { didSet { Keychain.set(f1tvToken, for: "f1tv-subscription-token") } }

    private init() {
        onboarded = d.bool(forKey: "onboarded")
        countryCode = d.string(forKey: "countryCode") ?? (Locale.current.region?.identifier ?? "GB")
        favoriteDriverId = d.string(forKey: "favoriteDriverId")
        favoriteDriverCode = d.string(forKey: "favoriteDriverCode")
        favoriteDriverNumber = d.string(forKey: "favoriteDriverNumber")
        favoriteTeamId = d.string(forKey: "favoriteTeamId")
        favoriteTeamName = d.string(forKey: "favoriteTeamName")
        notificationsOn = d.bool(forKey: "notificationsOn")
        notifyLeadMinutes = d.object(forKey: "notifyLeadMinutes") as? Int ?? 15
        notifyAllSessions = d.bool(forKey: "notifyAllSessions")
        notifyResults = d.object(forKey: "notifyResults") as? Bool ?? true
        spoilerFree = d.bool(forKey: "spoilerFree")
        fahrenheit = d.bool(forKey: "fahrenheit")
        unitsChosen = d.object(forKey: "mph") != nil
        mph = d.object(forKey: "mph") as? Bool ?? ["GB", "US"].contains(Locale.current.region?.identifier ?? "")
        showEstimatedMap = d.object(forKey: "showEstimatedMap") as? Bool ?? true
        f1tvToken = Keychain.get("f1tv-subscription-token")
    }

    var favoriteTeamColor: Color { Theme.team(favoriteTeamId) }

    func temperature(_ c: Double?) -> String {
        guard let c else { return "–" }
        return fahrenheit ? String(format: "%.0f°F", c * 9 / 5 + 32) : String(format: "%.0f°C", c)
    }

    var speedUnit: String { mph ? "mph" : "km/h" }
    /// All the F1 data is in km/h.
    func speed(_ kmh: Double) -> Double { mph ? kmh * 0.621371 : kmh }

    func isFavorite(code: String?) -> Bool {
        guard let code, let f = favoriteDriverCode else { return false }
        return code.uppercased() == f.uppercased()
    }

    /// The token's expiry and subscription status, read from the JWT itself.
    var f1tvTokenInfo: (expires: Date, active: Bool)? {
        guard let t = f1tvToken else { return nil }
        let parts = t.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var b = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        guard let data = Data(base64Encoded: b), let json = JSONValue.parse(data), let exp = json["exp"].double else { return nil }
        return (Date(timeIntervalSince1970: exp), (json["SubscriptionStatus"].string ?? json["subscriptionStatus"].string)?.lowercased() == "active")
    }

    /// A token that's present, active and not expired; otherwise nil.
    var usableF1TVToken: String? {
        guard let info = f1tvTokenInfo, info.active, info.expires > Date() else { return nil }
        return f1tvToken
    }
}

enum Keychain {
    static func set(_ value: String?, for key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}
