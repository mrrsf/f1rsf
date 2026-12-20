import SwiftUI

enum Theme {
    static let accent = Color(hex: "E10600")          // F1 red
    static let background = Color(hex: "0B0B10")
    static let card = Color(hex: "16161E")
    static let cardRaised = Color(hex: "1F1F2A")
    static let hairline = Color.white.opacity(0.08)
    static let secondaryText = Color.white.opacity(0.6)
    static let purple = Color(hex: "B14CFF")
    static let green = Color(hex: "2BD46B")
    static let yellow = Color(hex: "FFD60A")

    static func compound(_ c: TyreCompound) -> Color {
        switch c {
        case .soft: Color(hex: "FF3B30")
        case .medium: Color(hex: "FFD60A")
        case .hard: Color(hex: "F2F2F2")
        case .inter: Color(hex: "34C759")
        case .wet: Color(hex: "0A84FF")
        case .unknown: .gray
        }
    }

    static func flag(_ f: TrackFlag) -> Color {
        switch f {
        case .green: green
        case .yellow, .doubleYellow, .safetyCar, .vsc, .vscEnding: yellow
        case .red: accent
        case .chequered: .white
        case .unknown: .gray
        }
    }

    /// Fallback team colours by Jolpica constructor id; live data overrides these when available.
    static let teamColors: [String: String] = [
        "red_bull": "3671C6", "ferrari": "E8002D", "mercedes": "27F4D2", "mclaren": "FF8000",
        "aston_martin": "229971", "alpine": "0093CC", "williams": "64C4FF", "rb": "6692FF",
        "racing_bulls": "6692FF", "sauber": "52E252", "audi": "BB0A30", "haas": "B6BABD", "cadillac": "C8A96B"
    ]

    static func team(_ constructorId: String?) -> Color {
        Color(hex: teamColors[constructorId ?? ""] ?? "8E8E93")
    }
}

extension Color {
    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        let r, g, b: Double
        if h.count == 6 {
            r = Double((v >> 16) & 0xFF) / 255; g = Double((v >> 8) & 0xFF) / 255; b = Double(v & 0xFF) / 255
        } else { r = 0.55; g = 0.55; b = 0.58 }
        self.init(red: r, green: g, blue: b)
    }
}

extension DriverInfo {
    var color: Color { Color(hex: teamColorHex) }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline))
    }
}

struct SectionHeader: View {
    var title: String
    var trailing: String? = nil
    var body: some View {
        HStack {
            Text(title.uppercased()).font(.caption.weight(.bold)).tracking(1.2).foregroundStyle(Theme.secondaryText)
            Spacer()
            if let trailing { Text(trailing).font(.caption).foregroundStyle(Theme.secondaryText) }
        }
        .padding(.horizontal, 4)
    }
}

struct TeamStripe: View {
    var color: Color
    var body: some View {
        RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4, height: 18)
    }
}

struct TyreBadge: View {
    var compound: TyreCompound
    var size: CGFloat = 20
    var body: some View {
        ZStack {
            Circle().stroke(Theme.compound(compound), lineWidth: size * 0.16)
            Text(compound.letter).font(.system(size: size * 0.5, weight: .heavy, design: .rounded))
        }
        .frame(width: size, height: size)
    }
}

struct FlagPill: View {
    var flag: TrackFlag
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: flag == .chequered ? "flag.checkered" : "flag.fill")
            Text(flag.label)
        }
        .font(.caption.weight(.bold))
        .padding(.horizontal, 10).padding(.vertical, 5)
        .foregroundStyle(flag == .chequered || (flag.isNeutralised && flag != .red) ? Color.black : Color.white)
        .background(Theme.flag(flag), in: Capsule())
    }
}

struct LoadingCard: View {
    var text: String = "Loading…"
    var body: some View {
        HStack(spacing: 10) { ProgressView(); Text(text).foregroundStyle(Theme.secondaryText) }
            .frame(maxWidth: .infinity).padding(30)
    }
}

struct ErrorCard: View {
    var text: String
    var retry: (() -> Void)?
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark").font(.title2).foregroundStyle(Theme.secondaryText)
            Text(text).font(.callout).multilineTextAlignment(.center).foregroundStyle(Theme.secondaryText)
            if let retry { Button("Try again", action: retry).buttonStyle(.bordered) }
        }
        .frame(maxWidth: .infinity).padding(24)
    }
}

extension View {
    /// Hides results when spoiler-free mode is on, until tapped.
    func spoilerGuard(_ active: Bool) -> some View { modifier(SpoilerGuard(active: active)) }
}

struct SpoilerGuard: ViewModifier {
    var active: Bool
    @State private var revealed = false
    func body(content: Content) -> some View {
        if active && !revealed {
            content.blur(radius: 14).allowsHitTesting(false).overlay {
                Button { withAnimation { revealed = true } } label: {
                    Label("Spoiler-free: tap to reveal", systemImage: "eye.slash")
                        .font(.callout.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                }.buttonStyle(.plain)
            }
        } else {
            content
        }
    }
}
