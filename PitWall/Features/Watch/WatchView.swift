import SwiftUI

/// Official ways to watch. This app doesn't play race video itself: F1 races are only
/// licensed to broadcasters, so these buttons open their apps or websites.
struct Broadcaster: Hashable, Identifiable {
    var name: String
    var detail: String
    var url: String
    var free: Bool = false
    var id: String { name }
}

enum Broadcasters {
    static let countries: [(code: String, name: String)] = [
        ("GB", "United Kingdom"), ("IE", "Ireland"), ("US", "United States"), ("CA", "Canada"), ("AU", "Australia"),
        ("NZ", "New Zealand"), ("DE", "Germany"), ("AT", "Austria"), ("CH", "Switzerland"), ("NL", "Netherlands"),
        ("BE", "Belgium"), ("LU", "Luxembourg"), ("FR", "France"), ("IT", "Italy"), ("ES", "Spain"), ("PT", "Portugal"), ("IL", "Israel"),
        ("AE", "United Arab Emirates"), ("IN", "India"), ("JP", "Japan"), ("BR", "Brazil"), ("MX", "Mexico"),
        ("ZA", "South Africa"), ("OTHER", "Somewhere else")
    ]

    static let f1tv = Broadcaster(name: "F1 TV", detail: "Official F1 streaming, where available in your country",
                                  url: "https://f1tv.formula1.com")
    static let youtube = Broadcaster(name: "F1 on YouTube", detail: "Free official highlights after each session",
                                     url: "https://www.youtube.com/@Formula1", free: true)

    /// Every free, official live option we know of, with the country it works in.
    static let freeLive: [(country: String, b: Broadcaster)] = [
        ("Belgium", .init(name: "RTBF Auvio", detail: "Every race live (French commentary)", url: "https://auvio.rtbf.be", free: true)),
        ("Luxembourg", .init(name: "RTL Play / RTL Zwee", detail: "Every race live", url: "https://www.rtlplay.lu", free: true)),
        ("Austria", .init(name: "ORF On", detail: "About half the races live", url: "https://on.orf.at", free: true)),
        ("Austria", .init(name: "ServusTV On", detail: "The other half live", url: "https://www.servustv.com", free: true)),
        ("United States", .init(name: "Apple TV", detail: "Practice sessions and selected races free", url: "https://tv.apple.com", free: true)),
        ("United Kingdom", .init(name: "Channel 4", detail: "British GP live, highlights of the rest", url: "https://www.channel4.com/programmes/formula-1", free: true)),
        ("Australia", .init(name: "10Play", detail: "Australian GP live", url: "https://10play.com.au", free: true)),
        ("Canada", .init(name: "CTV", detail: "Canadian GP live", url: "https://www.ctv.ca", free: true)),
    ]

    static func forCountry(_ code: String) -> [Broadcaster] {
        var list: [Broadcaster]
        switch code {
        case "GB": list = [.init(name: "Sky Sports F1", detail: "Every session live", url: "https://www.skysports.com/f1"),
                           .init(name: "NOW", detail: "Sky Sports without a contract", url: "https://www.nowtv.com/watch/sports"),
                           .init(name: "Channel 4", detail: "Free: British GP live, highlights of every other race", url: "https://www.channel4.com/programmes/formula-1", free: true)]
        case "IE": list = [.init(name: "Sky Sports F1", detail: "Every session live", url: "https://www.skysports.com/f1"), f1tv]
        case "US": list = [.init(name: "Apple TV", detail: "Every session live; practice sessions and selected races are free", url: "https://tv.apple.com", free: true)]
        case "CA": list = [.init(name: "TSN / RDS", detail: "Live coverage", url: "https://www.tsn.ca/formula-1"), f1tv]
        case "NZ": list = [.init(name: "Sky Sport NZ", detail: "Live coverage", url: "https://www.sky.co.nz/sport"), f1tv]
        case "DE": list = [.init(name: "Sky Deutschland", detail: "Live coverage", url: "https://sport.sky.de/formel-1"), f1tv]
        case "AT": list = [.init(name: "ORF On", detail: "Free live races (about half the season)", url: "https://on.orf.at", free: true),
                           .init(name: "ServusTV On", detail: "Free live races (the other half)", url: "https://www.servustv.com", free: true), f1tv]
        case "CH": list = [.init(name: "SRF / RSI / RTS", detail: "Free-to-air in Switzerland", url: "https://www.srf.ch/sport/motorsport/formel-1", free: true), f1tv]
        case "NL": list = [.init(name: "Viaplay", detail: "Every session live", url: "https://viaplay.nl"), f1tv]
        case "BE": list = [.init(name: "RTBF Auvio", detail: "Every race free and live (French)", url: "https://auvio.rtbf.be", free: true),
                           .init(name: "Play Sports", detail: "Live coverage (Dutch)", url: "https://www.playsports.be"), f1tv]
        case "FR": list = [.init(name: "Canal+", detail: "Every session live", url: "https://www.canalplus.com/sport/formule-1"), f1tv]
        case "IT": list = [.init(name: "Sky Sport F1", detail: "Every session live", url: "https://sport.sky.it/formula-1"),
                           .init(name: "TV8", detail: "Free-to-air selected races and highlights", url: "https://www.tv8.it", free: true)]
        case "ES": list = [.init(name: "DAZN", detail: "Every session live", url: "https://www.dazn.com"), f1tv]
        case "LU": list = [.init(name: "RTL Play / RTL Zwee", detail: "Every race free and live", url: "https://www.rtlplay.lu", free: true), f1tv]
        case "AU": list = [.init(name: "Kayo / Foxtel", detail: "Every session live", url: "https://kayosports.com.au"),
                           .init(name: "10Play", detail: "Free: Australian GP live, highlights of the rest", url: "https://10play.com.au", free: true), f1tv]
        case "PT": list = [.init(name: "Sport TV", detail: "Live coverage", url: "https://www.sporttv.pt"), f1tv]
        case "JP": list = [.init(name: "DAZN / Fuji TV", detail: "Live coverage", url: "https://www.dazn.com"), f1tv]
        case "IN": list = [.init(name: "FanCode", detail: "Live coverage", url: "https://www.fancode.com"), f1tv]
        case "MX": list = [.init(name: "F1 TV Pro / Fox", detail: "Live coverage", url: "https://f1tv.formula1.com"), f1tv]
        default: list = [f1tv]
        }
        if !list.contains(f1tv), code != "US" { list.append(f1tv) }
        list.append(youtube)
        return list
    }
}

struct WatchView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                ForEach(Broadcasters.forCountry(settings.countryCode)) { b in
                    Button { if let u = URL(string: b.url) { openURL(u) } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: b.free ? "play.tv" : "tv")
                                .font(.title3).frame(width: 36, height: 36)
                                .background(Theme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(b.name).font(.headline)
                                    if b.free { Text("FREE").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2).background(Theme.green.opacity(0.25), in: Capsule()) }
                                }
                                Text(b.detail).font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right").foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .tint(.primary)
                }
            } header: {
                Text("Official ways to watch in \(Broadcasters.countries.first { $0.code == settings.countryCode }?.name ?? "your country")")
            } footer: {
                Text("Pit Wall doesn't stream race video, because unofficial streams are pirated and unreliable. The live map, timing, team radio and race control in the Live tab are free and pair well with any broadcast. TV rights change: if a link is out of date, F1's own \"Where to watch\" page has the current list.")
            }
            Section {
                Button("BBC Radio 5 Live") { openURL(BBCCommentary.fiveLive) }
                Button("BBC 5 Sports Extra") { openURL(BBCCommentary.sportsExtra) }
                Button("BBC 5 Sports Extra 2") { openURL(BBCCommentary.sportsExtra2) }
            } header: {
                Text("Free English commentary")
            } footer: {
                Text("Every session of every race, free in the UK. Play it over any picture.")
            }
            Section {
                ForEach(Broadcasters.freeLive.indices, id: \.self) { idx in
                    let item = Broadcasters.freeLive[idx]
                    Button { if let u = URL(string: item.b.url) { openURL(u) } } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(item.b.name).font(.headline); Spacer(); Text(item.country).font(.caption).foregroundStyle(Theme.secondaryText) }
                            Text(item.b.detail).font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .tint(.primary)
                }
            } header: {
                Text("Free and official, by country")
            } footer: {
                Text("These are legal free streams, but each only works inside its own country. Free trials (F1 TV Pro, Apple TV) are another legal way to watch a race weekend.")
            }
            Section {
                Button("F1's \"Where to watch\" page") { openURL(URL(string: "https://www.formula1.com/en/toolbar/where-to-watch")!) }
                Picker("My country", selection: Binding(get: { settings.countryCode }, set: { settings.countryCode = $0 })) {
                    ForEach(Broadcasters.countries, id: \.code) { Text($0.name).tag($0.code) }
                }
            }
        }
        .navigationTitle("Watch")
    }
}
