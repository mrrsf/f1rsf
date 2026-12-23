# Pit Wall: handoff (updated 23 Dec 2026)

## START HERE: where things stand

Latest: 1.0.49. Build and publish with `~/pitwall/pi/build.sh --publish` on the Pi 400 (see "Building on the Pi 400"). Read this section first. Older notes further down about leaving the app are history.

**His 1.0.47 report (log, a 30 s video and a screenshot)**

1. *Small window, Qatar (weellz.live):* it WORKED on his iPhone for the first time. Swipe at 3:25:48, window with map and video open after 1.06 s, 10 s outside, race moved 10 s, 245 pictures, none black, sound in 9 of 9 checks, back in the player and playing. So map+video in the window, with sound, is confirmed.
2. *Second swipe, 3:26:08:* iOS took the swipe itself (app inactive 62 ms after ours began), so the window was refused. Two other exits (3:25:39 and 3:26:38) never reached our swipe code at all. So iOS doesn't always hand over the swipe. Cause not known.
3. *"Everything continued playing but touching it did nothing":* touches still worked after the good trip (he jumped to lap 13 four seconds later), and he reports them dead later, so the refused attempt is the likely trigger. Likely cause, NOT proven: WebKit's own see-through UIWindow for picture in picture stays on top when iOS cancels the window. A stuck gesture is the other suspect.
4. *The video, Belgium (ok.ru):* "Search with the video" jumped his race around 12 times and failed, four times over. That player gives the app a black picture ("Picture came back black"), so it can never read the lap number. It should not have been offered. It also blocks its sound, so no names or captions there either.

**Changed in 1.0.48, none of it confirmed on his phone yet**

- `StrayWindows.clear()` 1 s and 2.5 s after coming back: lets touches through any leftover WebKit window, frees stuck gestures, and logs both as `[touch]`. No `[touch]` lines after dead touches means the theory is wrong.
- The player check and jam reload now run after every return, not only after a good window. Nothing more is asked of iOS once the app is closing (`__pitLate`).
- The swipe reacts after 12 points rather than 28 and is re-armed after every return. If the window is missed, the log says why: `Leaving without the small window: swipe armed/not armed, finger seen ...`.
- Black-picture players: no more video search. The map asks him to pick the lap when the number changes ("Pick the lap").
- "Not synced" no longer runs down the side one letter at a time. One small window button (bottom bar), which uses the new method. The old one there used the old method.

**Changed in 1.0.49, not confirmed on his phone**

- The floating map stays clear of the camera and clock column (his Qatar screenshot had a third of it underneath).
- `SwipeAway`: a finger still down as the app left could make it ignore every later swipe. Fixed. The bottom strip it watches is also taller (36 points or more).
- The map window's hidden video is 2x1 instead of 4x3, it showed as a dot in the corner of the picture.
- Raphael says he'll do any native stream porting himself. Claude isn't working on that.
- Belgium: he's been told to try the "OvertakeFans" feed under the ⋯ menu (hakunamatata5.org, readable picture and sound). If it works for him, prefer it automatically where the first feed is ok.ru.

**Next**

- Get his log after a few swipes. If swipes still go missing with "no finger seen", iOS isn't deferring the edge swipe. Then rely on the button.
- Opening takes about 1 s with the map. Could be quicker.
- Dynamic Island updates only a few times while he's out.

**Decided, don't revisit without him**

- He has asked three times to pipe the stream straight into a native player like Jellyjam. Declined for the unofficial rebroadcast sites. Fine for a source he may play that way.

Personal F1 iPhone app for Raphael. Native SwiftUI, iOS 17+, built with the iOS 27 SDK (Xcode 27.2) so it runs full screen on the iPhone Duo.

## Where things are

- **Install page:** https://f1rsf.web.app (open in Safari on the iPhone, tap Install).
- **Code:** public repo https://github.com/mrrsf/f1rsf, branch `main`. It's saved to the "New f1 app" project.
- **App:** name "Pit Wall", bundle ID `com.rsf.pitwall`, version `1.0.<run number>`.
- **Build:** `.github/workflows/build-ios.yml` runs on every push to `main` that touches app files, or by hand (Actions > Run workflow). It runs on the `xcode-27` runner label with Xcode 27.2, generates the project with XcodeGen (`project.yml`), archives, then exports ad hoc (`release-testing`) with automatic provisioning through the App Store Connect key, so every registered device is included. After a check step, it uploads the .ipa as a 14-day artifact, copies it to `install/public/PitWall.ipa` and deploys the page with `scripts/install_page.sh` and `firebase deploy` (site `f1rsf` in Firebase project `shir-admin`, see `install/firebase.json` and `install/.firebaserc`).
- **Secrets:** stored only in the repo's encrypted Actions secrets: `APPLE_TEAM_ID`, `BUILD_CERTIFICATE_BASE64`, `P12_PASSWORD`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_BASE64`, `FIREBASE_SERVICE_ACCOUNT`. They were set with `gh secret set` on the Pi 400 from `~/shir-private/signing` (the same material Shir uses), so the files never left the Pi. The workflow only runs when the actor is the repo owner.
- **Pipeline origin:** copied from Shir's `shir-swift-ios.yml` (repo mrrsf/shir).

## Fixes along the way

1. First build: a CGFloat/Double type error in `TrackMapView.swift` (MapFit). Fixed.
2. "Unable to install": the manifest pointed at `ipa/PitWall.ipa` in the `shir-admin` Firebase Storage bucket, which answers 403 (its rules only allow Shir's file). Fixed by serving the .ipa from Firebase Hosting (`https://f1rsf.web.app/PitWall.ipa`). Verified: it downloads, and the ad hoc profile covers 6 devices, including both of Shir's. Raphael hasn't confirmed an install yet.

## Features

- **Live tab:** official F1 live timing over SignalR (`wss://livetiming.formula1.com/signalrcore`, JSON hub protocol, topics in `LiveTimingClient.freeTopics`). It starts automatically when a calendar session is live, or with "Connect to live timing now".
  - **Track map:** circuit outline plus car dots and labels. A favourite driver gets a halo, tap a car to select it. Shows "GPS" or "ESTIMATED".
  - **Timing tower:** interval, gap, last or best lap and pits (from a column menu), tyre and age, PIT/OUT badges, mini-sectors on wide screens.
  - **Feeds and extras:** race control, playable team radio, weather, a driver panel, an SC/VSC/red-flag banner and haptic, and a lap counter or session clock.
- **Replays:** any session from 2023 with exact positions from OpenF1, at 1 to 60×, with a scrub bar, ±30 s, jump to lap, and the selected driver's telemetry gauges.
- **Lap compare:** two drivers' fastest laps (speed, throttle, brake, gear against distance), with sector deltas.
- **Home:** live or next-session countdown hero, favourite driver card, last race podium, top 5, quick links.
- **Calendar:** local times, countdowns, sprint tags. Each weekend page has an Open-Meteo forecast (within 14 days), results (race, sprint, qualifying), a MapKit circuit map, and a "Replay this race" link.
- **Standings, results, drivers, teams:** driver and team standings with a title-fight chart (race points only), and driver and team pages with stats, charts and race-by-race results.
- **Watch:** RacingLap native archive, English live listings and embedded player. Use Watch → All sessions for qualifying and practice. Map shows Live timing or an OpenF1 replay driven by video time, with per-feed trim. Calendar is under More. The API can change independently of Pit Wall. See VIDEO_PROVIDER_RESEARCH.md.
- **Other video:** event/session/country-aware free provider registry; English-commentary requirement; in-app Plex F1 Channel page for scheduled US full-race reruns; documented YouTube iframe players for Formula 1 and Sky Sports F1 highlights; official broadcaster links and F1 TV outbound link. F1 TV playback stays in its official app/site because its terms prohibit embedding the service in another app. Provider findings and runtime limits are in `VIDEO_PROVIDER_RESEARCH.md`.
- **Settings:** country, favourite team and driver, notifications (lead time, practice sessions, result alerts), spoiler-free mode, °F, optional F1 TV sign-in, run setup again.
- **Onboarding:** welcome, then country, favourite team, favourite driver and alerts. Raphael asked for these questions in-app.
- **Video playback validation:** source research and registry logic were checked locally. There is no Xcode or iOS Simulator on the Linux development host, so the WKWebView players have not been exercised on a real iPhone; full-screen, audio track, orientation and stream start remain unverified.
- **Notifications:** local session reminders (at most 50 pending), and a background refresh (`com.rsf.pitwall.refresh`) that posts the race winner once.

## Data and its limits

- **Live car positions (`Position.z`) and car telemetry (`CarData.z`)** have needed an F1 TV subscription token since late 2025. Without one, `EstimatedPositions` places cars by completed mini-sectors and the last lap time, assuming segments are evenly spaced and that the circuit outline starts at the finish line. With a token (F1 TV login in a WKWebView reads the `login-session` cookie, or paste it; stored in the Keychain), `BufferedPositions` interpolates real GPS. The token lasts about a week.
- **OpenF1** (`api.openf1.org/v1`) is used for history only, because real-time is paid. The app throttles it to 0.4 s per request and retries on 429. Comparison filters are percent-encoded (`date%3E=`), which works (checked).
- **Circuit outline:** one real lap of OpenF1 location data (cached on disk by circuit key), with corners and rotation from MultiViewer (`api.multiviewer.app/api/v1/circuits/{key}/{year}`) when it's reachable.
- **Jolpica** (`api.jolpi.ca/ergast/f1`) for the calendar, results and standings. When the current season has ended, the app also tries next year's calendar.
- **Checked from the Pi on 20 Dec:** live timing negotiate 200, OpenF1 filtered location OK, MultiViewer 200, Jolpica OK.

## Not tested yet

- Running on a real iPhone or the Duo (no simulator was available here).
- Live timing during a real session: the next one is the 2027 season. Replays are the best test until then.
- The estimated map's accuracy, the F1 TV login flow, and background refresh.

## Code map

- `PitWall/App/PitWallApp.swift`: entry point, tabs (Home, Live, Calendar, Standings, More), onboarding gate.
- `PitWall/Core`: `HTTP` (cache, throttle), `Jolpica`, `OpenF1`, `JSONValue` (live-feed deep merge), `AppSettings`, `SeasonStore`, `Notifications`, `Theme`.
- `PitWall/Live`: `SignalRClient` (LiveTimingClient), `LiveTimingStore` (parser and position providers), `SessionState`, `SessionModels`, `CircuitLoader`, `TrackMapView`, `TimingTowerView`, `SessionPanels`, `SessionScreen` (switches layout at 600 pt and 900 pt), `LiveTab`.
- `PitWall/Replay`: `ReplayEngine` (time series, chunked location loading), `ReplayViews`.
- `PitWall/Features`: Home, Schedule, Standings, Results, Drivers, Telemetry, Watch (`VideoProviderRegistry`, `ProviderWebPlayer`, `OfficialF1VideoEmbed`), Settings (plus the F1 TV login), Onboarding.
- **Assets:** `Assets.xcassets` (generated icon), `install/` (Firebase config), `scripts/install_page.sh`.

## Ideas not done

Live Activities and widgets (each extension needs its own provisioning), sprint points in the title chart, smarter mini-sector spacing for the estimated map, and an iPad sidebar layout.

## Watch, driver telemetry and broadcast cues

RacingLap uses a persistent split-view preference, native transport controls, AirPlay, fullscreen, header swipe dismissal, and a map/tower switch. Select a driver on the map or tower to pin their telemetry. OpenF1 brake is binary. Invalid pedal data is shown as a dash. Live car data requires a working telemetry feed.

Auto is an optional local Vision reader on the RacingLap pane. It samples visible captions during playback without saving frames. A recognised surname briefly highlights the driver unless another driver is pinned. Replay offsets use a confirmed lap change or a rolling one-hour practice countdown. User adjustments override corrections. WebKit may return blank frames. No face recognition or camera ID feed is used. Live timing remains independent of video delay.


### Commentary listening (22 Dec 2026)

1.0.28 used the microphone; Raphael said it worked about 75% of the time. He doesn't want the microphone, so later builds take the player's own sound.
- `PlayerAudio.swift`: native MP4 uses an audio tap; native HLS can't be tapped. For web players (weellz.live, hakunamatata5.org) `engineScript` makes the page use its bundled hls.js instead of Apple's player, copies the AAC segments as they're appended, and `script` decodes them around the playback position and sends 16 kHz mono to the app. Only when Auto is listening, because that engine loses AirPlay video. WebRTC is removed so nothing is shared peer to peer.
- CONFIRMED on his phone (1.0.30): Web Audio (`createMediaElementSource`) connects but gets silence while the race is audible. Don't go back to it.
- `Tests/PlayerAudio` + workflow "Player audio on iPhone": runs those scripts in WebKit on an iPhone simulator with a generated clip and checks the captured sound against the original. Passed 22 Dec 2026 (managed media source, tones in order). Chromium on the Pi is not proof.
- Recordings can start with minutes of real silence (Qatar: 5+), so silence never means blocked.
- With that engine, `VideoClock.still()` gives `CaptionReader` a real picture.
- The microphone is off by default and only used if turned on in the ear menu. Screen recording (ReplayKit) was offered as a fallback; he chose direct audio.
- `CommentaryEar.swift`: on-device `SFSpeechRecognizer` only. Highlight lasts 15 s or until someone else is named. The log shows each match and the words heard, for example `Lando NORRIS (heard "nor is")`; use it to add mishearings.
- `CommentaryCue.swift` (tested in `Tests/BroadcastCue`): nicknames and mishearings for all drivers since 2021, but only those in the current session can match. A team name highlights both cars, unless one of its drivers was named just before ("Leclerc in the Ferrari").
- `ReplayEngine.selectedDrivers` loads car data for up to two drivers.
- CONFIRMED on his phone: weellz.live returns an all-black picture, so captions can't be read there.
- The "Watch navigation on iPhone" workflow has failed on every run so far (no tab bar found). It now runs by hand only, because it delayed app builds.

### Race layout and lap sync (22 Dec 2026)

- `RacingLapPlayer.arrange` places everything in one ZStack (so the web view is never rebuilt): Duo inner landscape = full-width video, floating map top right, strip underneath with the driver readout or leaders; other landscape = 66/34 side by side; portrait = map underneath. The button on the map switches floating/side. Controls fade after 4 s; tap the video to bring them back.
- His 1.0.31 log confirmed direct audio and captions work on his phone. His screenshot showed broadcast lap 10 against map lap 21.
- `CueAlignment.jump`: two matching lap readings on the wrong lap move the map to the middle of the right lap; the next lap change makes it exact and is saved per recording (`pitwall.autosync.*`).
- Captions naming two drivers highlight both.

### Peeking ahead to sync (23 Dec 2026)

- `LapFinder` + `__pitPeek`: a 2 px muted second hls.js player at the lowest quality reads the lap counter mid-race, bisects to the second it changes, checks a distant lap, then is destroyed. Once per recording, saved in `pitwall.autosync.*`. Needs the page engine (Auto on) and JW Player's playlist, so weellz.live only; others fall back to `CueAlignment`.
- Checked on the Pi with Qatar 2026: lap 11 appears at 2163 s and lap 41 at 4853.5 s, giving offsets of -1066.8 and -1067.5 s. No drift. A second player in iOS WebKit is not yet confirmed on his phone; look for `[sync]` in the log.
- Race replays now start 300 s before lap 1 so the formation lap shows.
- Until a race recording is matched the map is dimmed with "Finding the race start…" instead of showing a wrong lap. If peeking fails or the player can't, "Search with the video" jumps his own video to find a lap change and returns to where he was.
- `Focus.merge`: on-screen and spoken drivers show together, a spoken team wins, two at most.

### Floating map and extras (23 Dec 2026)

- `FloatingPanel`: drag or flick the map to a corner, pinch to resize, double tap for large/medium, flick off the side to tuck it (the map stops drawing). Its ... menu has size, background and "Beside the video". With the timing tower showing, only the handle drags. Position and size are remembered.
- Captions tolerate OCR slips (SAIN2, N0RRIS, one wrong letter in names of 7+, joined words). Once a recording is lined up only the name strip is read, every 2.2 s.
- Speech requests overlap by 1.5 s so names aren't lost when one is renewed.
- Double tap the video's sides for 10 s, resume where he left off per recording and feed, "Skip to start", and a lap menu that jumps the video.

### Small window, speeds, braking (23 Dec 2026)

- His 1.0.35 log confirmed peeking works on the phone: Brazil lined up in 8 s, 10 looks.
- `PlayerHub`/`PlayerHost`: the player sits above the tabs instead of in a full-screen cover. The arrow (or swiping the header down) shrinks it with the floating map in place; X closes it. The same view is kept, so playback isn't interrupted.
- Leaving the app: `leaveApp()` asks the page for system picture in picture when the scene goes inactive, `returnToApp()` undoes it. iOS shows only the video there, so no map. Not yet confirmed on his phone. Native replays use AVKit's automatic start. Needs the `audio` background mode.
- Speeds 1, 1.5, 2 with sound; 4 and 6 muted at the lowest quality. Hold the video for 2x. The map follows `clock.rate`.
- OpenF1 brake is only 0 or 100, so the readout shows slowing force in g worked out from speed. Live timing still shows on/off.

### Floating windows and units (23 Dec 2026)

- `MoveAndPinch` puts UIKit pan and pinch recognisers on the window so both work together; SwiftUI cancelled its drag when a second finger landed, which made the window jump. `FloatMath` (tested) keeps the point under the fingers fixed. Both the mini player and the map now stay where they're put; a flick sends them to a corner, and the map can be thrown off the side.
- He asked for video and map combined in system picture in picture. A native player on the raw stream was declined (unofficial site). Built instead inside the page, see below.
- `leaveApp()` logs the result as `[video] Leaving the app`.
- `AppSettings.mph`: asked in setup, or once by an alert for existing installs; in Settings too. Data stays in km/h internally.

### Lock Screen and Dynamic Island (23 Dec 2026)

- New widget extension `PitWallLive` (com.rsf.pitwall.live) with `Shared/RaceActivity.swift`; `RaceActivityController` starts it while a synced race plays and ends it when the player closes. Shows lap, top three with gaps, who's in focus, and SC/VSC/red flags.
- Updates come from the app itself, so they only continue if iOS keeps the app running while the video plays in picture in picture. `[island] Updated N times while the app was closed` shows whether that works.
- `ReplayEngine.timingOnly` stops position and car-data downloads outside the app.

### Freezing fixed (23 Dec 2026)

- 1.0.38 froze about every second on Malaysia (called Bahrain in OpenF1's data): a 4 h recording with a very late start, so the hidden search looked before the race and kept a second stream loading for 45 s+. `LapFinder` now aims from the real lap times, skips red-flag laps, waits for his video to have 6 s in hand, stops after two stalls, 26 looks or 40 s, and tries once per recording per launch.

### Map and video in one small window (23 Dec 2026)

- `PipMix.swift`: a canvas draws the race plus the map, `captureStream()` feeds a second video, and that goes into picture in picture. Sound is decoded from the copied audio segments and carried by the same stream.
- iPad simulator results (branch `check/pip`): page drawing continues after leaving the app; an unmuted source video is paused by iOS and can't be resumed; a MUTED one keeps playing. Hence the muted source. The full code with sound was only checked with the app open, NOT in the background, and the simulator doesn't enforce the background graphics limits of a real phone.
- `returnToApp()` logs `[window] Back after ...` and falls back to the plain video window for that app version if it froze, went black or lost sound. Toggle in the ... menu.
- Swift sends 45 s of car positions at a time and refreshes every 15 s, so the map stops if iOS suspends the app.

### Leaving the app and dead space (23 Dec 2026)

- He reported swiping out didn't always start picture in picture. Same approach as Jellyjam's `PiPHandle`: act on `willResignActiveNotification` (earlier than `scenePhase`), claim the audio session, and retry up to 12 times. The map is sent to the page every 12 s beforehand, so leaving only flips the switch.
- Landscape layouts now use the whole screen, including the camera side (84 pt was left black on the Duo); buttons stay in the safe area through `clear`.

### Swiping out stopped the video (23 Dec 2026)

- 1.0.41 on his phone: leaving the app just stopped the race. Suspects, not confirmed: `PipMix` treated a refused window as him closing it and paused the race, and `leaveApp()` activated the audio session. Both removed/fixed; the map window is now off by default (`pitwall.player.mapWindow`). If the window never opened, the race resumes on return.
- His log confirmed the first suspect: "Leaving the app: map and video" with no "Back after" line, so iOS refused the window and the mix stopped itself. The same log shows the race pausing about 9 s after a normal window opened (now resumed automatically), and the Dynamic Island updating only once or twice per trip out, so iOS suspends the app soon after leaving.
- `[window] What happened:` lists timed page events (mode, pause, hidden) for each time he leaves. Use it before changing this again.

## Battery and heat (22 Dec 2026)

- `Core/PowerLog.swift`: while the player is open, samples battery and heat every 30 s, counting only time with video running and the phone unplugged. Sessions of 5+ min are kept (last 30) in Settings > Battery & heat, and summarised in the diagnostics log. It records map, Auto, inner-screen and Low Power minutes, plus scan count and average scan time. Battery level can be coarse, so a 2-hour rate needs 45+ min.
- `CaptionReader` now recognises text only in two crops (caption strip, lap/clock corner), not the whole frame.
- `ScanPace` (in `BroadcastCue.swift`, tested in `Tests/BroadcastCue`): 1.8 s normally, 3 s when nothing changes or the phone is warm, 4.5 s when hot or in Low Power Mode, stopped when critical. No scanning when the map is hidden in full screen, or when a pinned driver makes it pointless.
- Next, only after real measurements: driver guesses from race data (overtakes, pits, race control), cached results for rewinds, Eco/Balanced modes. Audio transcription and visual car recognition are parked.
- 1.0.26 (run 50915347089) built and published to f1rsf.web.app and TestFlight, 22 Dec 2026. Battery log and new caption crops not yet tried on a real phone; waiting for Raphael's Auto on / Auto off replays.

## Leaving the app, 1.0.45 (23 Dec 2026)

- His 1.0.42 log: the window opened at 0 ms, iOS shut it at 116 ms, paused the race at 1152 ms, and the page then seems to have frozen (no retry timers ran). The old code stopped asking once the window had opened.
- `LeaveScript.swift` now asks again whenever the window shuts before it has stayed open 1.5 s, and plays again after early pauses. After that, closing or pausing is treated as the viewer's choice.
- Leaving also stops the hidden search for the race start (it was running in that log) and restarts it on return. `holdOpen()` asks iOS for extra running time. `nudgeWindow()` asks again once the app is in the background.
- `node Tests/LeaveScript/run.js` tests the script against a pretend video. Not confirmed on a real iPhone.

## Building on the Pi 400 (23 Dec 2026)

- `~/pitwall/pi/build.sh --publish` (xtool) builds, signs ad hoc and publishes to f1rsf.web.app. No GitHub needed. Commit first.
- It swaps the freshly built program into `~/pitwall/pi/base.ipa`, the last Xcode build, because the Pi reuses that build's Lock Screen extension, icons and Info.plist. If `PitWallLive`, `Shared`, `Assets.xcassets` or `project.yml` changed since `base.commit`, it stops: run the GitHub workflow by hand, then refresh both files.
- New iPhone registered: run `~/pitwall/pi/profiles.py` first.
- Pi builds don't go to TestFlight. GitHub no longer builds on push.
- The Pi cannot run the iOS 27 `@State` macro, so `build.sh` swaps it for a plain wrapper (`PiState`) in its own copy of the sources.

## Float button, 1.0.46 (23 Dec 2026)

- His 1.0.45 log: asked on leaving, page mode flipped in 2 ms, race kept playing for the 7 s he was away. That mode flips on asking, so it does NOT prove iOS showed the window. Coming back, the page then stayed stuck in that mode, so the next trip couldn't ask again ("asked 0").
- Logs now say `REALLY OPEN` / `REALLY SHUT` from iOS's own events, and `Settled after coming back`.
- New `pip.enter` button in the player's top bar (`popOut()`): opens the window while the app is in front. It survives leaving and coming back until closed.
- He asked again to pipe the stream straight into a native player. Declined again for the unofficial rebroadcast site.

## Small window rebuilt, 1.0.47 (23 Dec 2026). Replaces every earlier note about leaving the app

- His 1.0.46 log proved it: asked after the app starts closing, iOS shuts the window within ~0.1 s every time, and repeated asks jam the page player ("picture-in-picture, no window", grey placeholder on screen). The one window that really opened had been asked for while the app was in front.
- Now: `.defersSystemGestures(on: .bottom)` while the race plays, `SwipeAway` watches the bottom edge, `VideoClock.float(from:)` opens the window in front, waits for `enterpictureinpicture`, then sends the app Home (`suspend` selector, private: fine for ad hoc, not for the App Store). Never asks once closing. Leaving any other way (notification, lock button) opens no window, and the race resumes on return.
- Hiding the Home bar cancels deferral, so it's no longer hidden while the swipe is armed.
- Map+video window (`PipMix`) is on by default again. Its earlier refusals had the same cause. If it can't keep up outside the app, `mixBadKey` switches that build to plain video.
- A jammed player reloads itself where it was.
- Map vanishing after coming back: not reproduced. Likely a drag cut short (`held` left off screen) or a transition frozen by the app closing. Both removed, and the panel is redrawn on return. `[map] Back:` logs where it is.
- Not tested on a real iPhone.
