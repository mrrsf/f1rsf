# Pit Wall

A personal Formula 1 app for iPhone (SwiftUI, iOS 17+), built for normal iPhones and the iPhone Duo. Everything uses free data.

**Install:** open https://f1rsf.web.app in Safari on your iPhone and tap Install (it works on iPhones registered in the Apple developer account).

## Features

- **Live track map**: every car on the circuit during a live session, with the timing tower beside it. Tap a car or a row for that driver's details.
  - Free: positions are *estimated* from the official live timing (mini-sectors and lap pace), so the order, gaps and battles are right but a dot can be a little off exactly where the car is.
  - Optional F1 TV sign-in (Settings): exact GPS positions plus live speed, throttle, brake, gear and DRS. Since late 2025 F1 only sends those to F1 TV subscribers.
- **Timing tower**: position, interval or gap to leader, last lap, best lap, pit stops, mini-sectors (purple/green/yellow) and tyres with age. Purple means fastest overall.
- **Race control** messages, flags, safety car and VSC banners with a haptic tap, **team radio** you can play, and **track weather**.
- **Replays** of any session since 2023 with exact car positions, at 1 to 60× speed, with scrubbing, lap jumps and per-driver telemetry.
- **Lap compare**: two drivers' fastest laps overlaid (speed, throttle, brake, gear) with sector deltas.
- **Calendar** in your time zone with countdowns, sprint weekends, a weekend weather forecast and a circuit map.
- **Results** (race, sprint, qualifying), **standings** with a title-fight chart, **driver and team pages** with season stats and charts.
- **Notifications**: session reminders and a race result alert, all local to the phone.
- **Spoiler-free mode** blurs results until you tap.
- **Watch**: The tab beside Live and the Home shortcut open the same screen. Use Map during playback for live timing or OpenF1 replay positions linked to video time. F1 TV is preferred. Use Adjust to align pre-roll or set a lap start. Calendar is in More. RacingLap live listings and searchable session replays with English feed selection, race/session-aware free provider selection, an in-app Plex F1 Channel player for scheduled full race reruns in the US, and embedded Formula 1 and Sky Sports F1 YouTube highlights. Live and replay choices require English commentary; regional free services with non-English commentary are not offered as English options. F1 TV remains an official outbound link because its terms prohibit framing. See [the provider investigation](VIDEO_PROVIDER_RESEARCH.md) for coverage, restrictions and test limits.
- **Setup screen** on first launch: country, favourite team and favourite driver. Your driver's dot glows on the map and gets a star everywhere.

## Layout on different iPhones

The session screen switches on available width rather than device model. Below 600 points (every normal iPhone in portrait, and the Duo's outer screen) the map sits above the tower with tabs. At 600 points and up (the Duo's unfolded inner screen, and landscape on larger iPhones) the map and the race control, radio and weather feed sit side by side with the full tower. Above 900 points the tower adds last-lap and sector columns. It's built with the iOS 27 SDK, so it runs full screen on the Duo.

## Data sources (all free)

| What | Source |
|---|---|
| Live timing, race control, radio, weather | Official F1 live timing feed, `livetiming.formula1.com/signalrcore` (SignalR) |
| Replays, telemetry, lap data, circuit outlines | [OpenF1](https://openf1.org) historical API (free from 2023; real-time OpenF1 is paid, so it isn't used live) |
| Calendar, results, standings, driver and team info | [Jolpica F1](https://github.com/jolpica/jolpica-f1) (Ergast successor) |
| Circuit corners and rotation | MultiViewer public circuit API |
| Weekend forecast | [Open-Meteo](https://open-meteo.com) |

## Building

Pushes to `main` build automatically on GitHub Actions (`.github/workflows/build-ios.yml`). The workflow:

1. generates the Xcode project with XcodeGen (`project.yml`),
2. archives with Xcode 27.2 and signs ad hoc with automatic provisioning (App Store Connect API key), so every registered iPhone is included,
3. publishes the .ipa and the install page to Firebase Hosting (`f1rsf.web.app`).

You can also run it by hand from the Actions tab (Run workflow). The signed .ipa is kept as a build artifact for 14 days, if you'd rather sideload it with your own tools.

Signing material only lives in the repository's encrypted Actions secrets: `APPLE_TEAM_ID`, `BUILD_CERTIFICATE_BASE64`, `P12_PASSWORD`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_BASE64`, `FIREBASE_SERVICE_ACCOUNT`. The workflow only runs for the repository owner, so forks and pull requests from other people never see them.

To build on a Mac instead: `brew install xcodegen && xcodegen generate`, open `PitWall.xcodeproj`, choose your team, and run.

## Code map

- `PitWall/Live`: SignalR client, live timing parser, estimated and GPS position providers, track map, timing tower, session screen
- `PitWall/Replay`: OpenF1 replay engine and screens
- `PitWall/Core`: HTTP with rate limiting and caching, API models, settings, notifications, theme
- `PitWall/Features`: home, calendar, standings, results, drivers, telemetry, watch (provider registry and WKWebView video players), settings, onboarding

Personal, non-commercial project. Not affiliated with Formula 1. F1 and Formula 1 are trademarks of Formula One Licensing B.V.
