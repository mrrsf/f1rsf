import Foundation

/// The video types and weekend sessions understood by the provider selector.
enum VideoContentType: String, CaseIterable, Identifiable {
    case live = "Live"
    case replay = "Full replay"
    case highlights = "Highlights"
    var id: String { rawValue }
}

enum VideoSession: String, CaseIterable, Hashable {
    case practice1, practice2, practice3, sprintQualifying, sprint, qualifying, race

    var title: String {
        switch self {
        case .practice1: "Practice 1"
        case .practice2: "Practice 2"
        case .practice3: "Practice 3"
        case .sprintQualifying: "Sprint Qualifying"
        case .sprint: "Sprint"
        case .qualifying: "Qualifying"
        case .race: "Grand Prix"
        }
    }

    var typicalDuration: TimeInterval {
        switch self {
        case .practice1, .practice2, .practice3: 60 * 60
        case .sprintQualifying: 45 * 60
        case .sprint: 60 * 60
        case .qualifying: 110 * 60
        case .race: 2 * 60 * 60
        }
    }
}

/// A small, Foundation-only event value keeps provider matching easy to exercise without SwiftUI.
struct VideoEvent {
    let season: Int
    let circuitID: String
    let raceName: String
    let raceDate: Date?
}

enum VideoPlaybackRoute: Hashable {
    /// A provider-owned web player or programme page. It is loaded top-level in WKWebView.
    case providerPage(URL)
    /// A public YouTube playlist using YouTube's documented iframe player.
    case youtubePlaylist(String)
}

enum CommentaryLanguage: String {
    case englishConfirmed = "English commentary confirmed"
    case englishExpected = "English commentary expected"
    case other = "Non-English commentary"
    case unknown = "Commentary language unverified"
}

struct VideoProvider: Identifiable {
    let id: String
    let name: String
    let countryCode: String?
    let content: VideoContentType
    let sessions: Set<VideoSession>
    let freeLabel: String
    let registrationLabel: String
    let territoryLabel: String
    let availabilityLabel: String
    let route: VideoPlaybackRoute
    let supportedSeasons: Set<Int>?
    let includedCircuitIDs: Set<String>?
    let excludedCircuitIDs: Set<String>
    let replayDelayDays: Int?
    let healthLabel: String
    let commentaryLanguage: CommentaryLanguage

    func supports(event: VideoEvent, session: VideoSession, sessionStart: Date?, country: String, now: Date) -> Bool {
        guard sessions.contains(session) else { return false }
        // Keep the user's requested language requirement visible in selection logic:
        // only documented English feeds may appear as live/replay viewing options.
        if content == .live || content == .replay {
            guard commentaryLanguage == .englishConfirmed || commentaryLanguage == .englishExpected else { return false }
        }
        if let countryCode, countryCode != country { return false }
        if let supportedSeasons, !supportedSeasons.contains(event.season) { return false }
        if let includedCircuitIDs, !includedCircuitIDs.contains(event.circuitID) { return false }
        if excludedCircuitIDs.contains(event.circuitID) { return false }

        guard let eventDate = event.raceDate else { return false }
        let start = sessionStart ?? eventDate
        let sessionEnd = start.addingTimeInterval(session.typicalDuration)
        switch content {
        case .live:
            // A completed weekend must not be presented as a live option.
            return sessionEnd > now
        case .replay:
            let delay = TimeInterval(replayDelayDays ?? 0) * 24 * 3600
            return sessionEnd.addingTimeInterval(delay) <= now
        case .highlights:
            return true
        }
    }
}

enum VideoProviderRegistry {
    private static let raceOnly: Set<VideoSession> = [.race]
    private static let allSessions: Set<VideoSession> = Set(VideoSession.allCases)
    private static let practiceQualifyingRace: Set<VideoSession> = [.practice1, .practice2, .practice3, .qualifying, .race]

    // The official 2027 Austrian split: ORF has these 11 Grands Prix; ServusTV has the other 13.
    // Both common Madrid circuit IDs are accepted while the 2027 schedule data settles.
    private static let orf2027Circuits: Set<String> = [
        "bahrain", "shanghai", "villeneuve", "portimao", "red_bull_ring", "hungaroring",
        "madrid", "madring", "istanbul", "americas", "interlagos", "losail"
    ]
    private static let servus2027Circuits: Set<String> = [
        "jeddah", "albert_park", "suzuka", "miami", "monaco", "silverstone", "spa",
        "monza", "baku", "marina_bay", "rodriguez", "vegas", "yas_marina"
    ]
    private static let servus2027Sprints: Set<String> = [
        "albert_park", "suzuka", "monaco", "silverstone", "monza", "yas_marina"
    ]

    private static func page(_ value: String) -> VideoPlaybackRoute {
        .providerPage(URL(string: value)!)
    }

    private static func liveProviders(for event: VideoEvent, session: VideoSession, sessionStart: Date?, country: String, now: Date) -> [VideoProvider] {
        let providers: [VideoProvider] = [
            .init(id: "rtbf-live", name: "RTBF Auvio", countryCode: "BE", content: .live,
                  sessions: allSessions, freeLabel: "Free", registrationLabel: "Free RTBF account required",
                  territoryLabel: "Belgium; eligible EU portability may apply",
                  availabilityLabel: "All 2027 sessions are covered live", route: page("https://auvio.rtbf.be/emission/formule-1-6111"),
                  supportedSeasons: [2026, 2027], includedCircuitIDs: nil, excludedCircuitIDs: [], replayDelayDays: nil,
                  healthLabel: "Official F1 player catalogue is public; live video is territory-controlled.", commentaryLanguage: .other),
            .init(id: "rtl-live", name: "RTL Play / RTL Zwee", countryCode: "LU", content: .live,
                  sessions: [.sprintQualifying, .sprint, .qualifying, .race], freeLabel: "Free", registrationLabel: "Free RTL Play account required",
                  territoryLabel: "Luxembourg (RTL Play help also lists Belgium)",
                  availabilityLabel: "Races, qualifying and sprints live", route: page("https://play.rtl.lu/live/rtl-zwee"),
                  supportedSeasons: [2027, 2028, 2029], includedCircuitIDs: nil, excludedCircuitIDs: [], replayDelayDays: nil,
                  healthLabel: "Official RTL Zwee live player page is public; sign-in and territory checks remain provider-controlled.", commentaryLanguage: .other),
            .init(id: "servus-live", name: "ServusTV On", countryCode: "AT", content: .live,
                  sessions: raceOnly, freeLabel: "Free", registrationLabel: "Service account requirement not confirmed",
                  territoryLabel: "Austria", availabilityLabel: "Selected 2027 Grands Prix live",
                  route: page("https://www.servustv.com/de/page/AA-25HKBV8C52111"),
                  supportedSeasons: [2027], includedCircuitIDs: servus2027Circuits, excludedCircuitIDs: [], replayDelayDays: nil,
                  healthLabel: "Official F1 player and live sports pages are public; live stream is geo-restricted.", commentaryLanguage: .other),
            .init(id: "servus-sprint-live", name: "ServusTV On", countryCode: "AT", content: .live,
                  sessions: [.sprint], freeLabel: "Free", registrationLabel: "Service account requirement not confirmed",
                  territoryLabel: "Austria", availabilityLabel: "Six confirmed 2027 Sprint events live",
                  route: page("https://www.servustv.com/de/page/AA-25HKBV8C52111"),
                  supportedSeasons: [2027], includedCircuitIDs: servus2027Sprints, excludedCircuitIDs: [], replayDelayDays: nil,
                  healthLabel: "Official F1 player and live sports pages are public; live stream is geo-restricted.", commentaryLanguage: .other),
            .init(id: "orf-live", name: "ORF ON", countryCode: "AT", content: .live,
                  sessions: raceOnly, freeLabel: "Free", registrationLabel: "ORF says live TV is available without registration",
                  territoryLabel: "Austria", availabilityLabel: "Selected 2027 Grands Prix live",
                  route: page("https://on.orf.at/live"), supportedSeasons: [2027], includedCircuitIDs: orf2027Circuits,
                  excludedCircuitIDs: [], replayDelayDays: nil,
                  healthLabel: "Official public ORF ON live page; this listing only claims confirmed live Grand Prix races.", commentaryLanguage: .other),
            .init(id: "m4-live", name: "M4 Sport", countryCode: "HU", content: .live,
                  sessions: practiceQualifyingRace, freeLabel: "Free", registrationLabel: "Account requirement not confirmed",
                  territoryLabel: "Hungary", availabilityLabel: "All 2027 practice, qualifying and race sessions",
                  route: page("https://m4sport.hu/elo/"), supportedSeasons: [2026, 2027], includedCircuitIDs: nil,
                  excludedCircuitIDs: [], replayDelayDays: nil,
                  healthLabel: "Official M4 Sport live channel page is public; stream is territory-controlled.", commentaryLanguage: .other),
            .init(id: "tv8-live", name: "TV8", countryCode: "IT", content: .live,
                  sessions: [.qualifying, .race], freeLabel: "Free", registrationLabel: "Account requirement not confirmed",
                  territoryLabel: "Italy", availabilityLabel: "Italian Grand Prix qualifying and race live",
                  route: page("https://www.tv8.it/streaming"), supportedSeasons: [2026, 2027], includedCircuitIDs: ["monza"],
                  excludedCircuitIDs: [], replayDelayDays: nil,
                  healthLabel: "Official TV8 live channel page is public; the F1 race page confirms the Monza live schedule.", commentaryLanguage: .other)
        ]
        return providers.filter { $0.supports(event: event, session: session, sessionStart: sessionStart, country: country, now: now) }
    }

    private static func replayProviders(for event: VideoEvent, session: VideoSession, sessionStart: Date?, country: String, now: Date) -> [VideoProvider] {
        let providers: [VideoProvider] = [
            .init(id: "rtbf-replay", name: "RTBF Auvio", countryCode: "BE", content: .replay,
                  sessions: [.sprint, .qualifying, .race], freeLabel: "Free", registrationLabel: "Free RTBF account required",
                  territoryLabel: "Belgium; eligible EU portability may apply",
                  availabilityLabel: "Full races, qualifying and sprint replays in the F1 catalogue",
                  route: page("https://auvio.rtbf.be/emission/formule-1-6111"), supportedSeasons: [2026, 2027],
                  includedCircuitIDs: nil, excludedCircuitIDs: [], replayDelayDays: 0,
                  healthLabel: "Official F1 catalogue lists full-length race and qualifying replays; per-video availability can vary.", commentaryLanguage: .other),
            .init(id: "servus-replay", name: "ServusTV On", countryCode: "AT", content: .replay,
                  sessions: raceOnly, freeLabel: "Free", registrationLabel: "Service account requirement not confirmed",
                  territoryLabel: "Austria", availabilityLabel: "2027 races that ServusTV does not show live are re-live",
                  route: page("https://www.servustv.com/de/page/AA-25HKBV8C52111"), supportedSeasons: [2027],
                  includedCircuitIDs: orf2027Circuits, excludedCircuitIDs: [], replayDelayDays: 0,
                  healthLabel: "Official rights announcement confirms re-live coverage; event appears in ServusTV's own F1 catalogue.", commentaryLanguage: .other),
            .init(id: "plex-f1-replay", name: "F1 Channel on Plex", countryCode: "US", content: .replay,
                  sessions: raceOnly, freeLabel: "Free, ad-supported", registrationLabel: "Plex account may be requested; no Plex Pass",
                  territoryLabel: "United States", availabilityLabel: "Full race reruns are scheduled at least five days after each Grand Prix; exact airtime varies",
                  route: page("https://watch.plex.tv/en-US/live-tv/channel/f1-channel"), supportedSeasons: nil,
                  includedCircuitIDs: nil, excludedCircuitIDs: [], replayDelayDays: 5,
                  healthLabel: "Official F1 FAST channel is publicly listed on Plex; this is a linear guide, not guaranteed on-demand selection.",
                  commentaryLanguage: .englishExpected)
        ]
        return providers.filter { $0.supports(event: event, session: session, sessionStart: sessionStart, country: country, now: now) }
    }

    static func providers(for content: VideoContentType, event: VideoEvent, session: VideoSession,
                          sessionStart: Date? = nil, country: String, now: Date = Date()) -> [VideoProvider] {
        switch content {
        case .live: liveProviders(for: event, session: session, sessionStart: sessionStart, country: country, now: now)
        case .replay: replayProviders(for: event, session: session, sessionStart: sessionStart, country: country, now: now)
        case .highlights:
            [
                .init(id: "f1-youtube-highlights", name: "Formula 1 on YouTube", countryCode: nil, content: .highlights,
                      sessions: allSessions, freeLabel: "Free", registrationLabel: "YouTube account optional",
                      territoryLabel: "Public videos; individual clip restrictions may apply",
                      availabilityLabel: "Official session highlights, onboard videos and F1 features",
                      route: .youtubePlaylist("UUB_qr75-ydFVKSF9Dmo6izg"), supportedSeasons: nil,
                      includedCircuitIDs: nil, excludedCircuitIDs: [], replayDelayDays: nil,
                      healthLabel: "YouTube's documented IFrame player is used in WKWebView with the app bundle ID as Referer.", commentaryLanguage: .englishConfirmed),
                .init(id: "sky-youtube-highlights", name: "Sky Sports F1 on YouTube", countryCode: nil, content: .highlights,
                      sessions: allSessions, freeLabel: "Free", registrationLabel: "YouTube account optional",
                      territoryLabel: "Public videos; individual clip restrictions may apply",
                      availabilityLabel: "Official broadcaster highlights, interviews and analysis",
                      route: .youtubePlaylist("UU3kxJQ9RfaS5CKeYbbFMi4Q"), supportedSeasons: nil,
                      includedCircuitIDs: nil, excludedCircuitIDs: [], replayDelayDays: nil,
                      healthLabel: "Uses YouTube's documented IFrame player; original YouTube playback controls and quality menu are retained.", commentaryLanguage: .englishConfirmed)
            ]
        }
    }

    static func videoEvent(from race: Jolpica.Race) -> VideoEvent {
        VideoEvent(season: Int(race.season) ?? 0, circuitID: race.Circuit.circuitId.lowercased(),
                   raceName: race.raceName, raceDate: race.raceDate)
    }

    static func videoSession(from kind: Jolpica.WeekendSession.Kind) -> VideoSession {
        switch kind {
        case .fp1: .practice1
        case .fp2: .practice2
        case .fp3: .practice3
        case .sprintQualifying: .sprintQualifying
        case .sprint: .sprint
        case .qualifying: .qualifying
        case .race: .race
        }
    }
}
