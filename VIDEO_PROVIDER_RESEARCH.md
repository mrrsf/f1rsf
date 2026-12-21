# F1 video provider investigation

Updated 21 December 2026. The Watch tab only offers video choices with English commentary confirmed or reasonably expected from the provider's English-language feed. RacingLap is a third-party embed provider. Its public API documents embedding. The underlying broadcast rights and regional availability have not been independently verified.

## Integrated options

| Provider | What is available | Free / account / region | Player route and language | Status |
|---|---|---|---|---|
| [RacingLap](https://racinglap.net/api) | English live F1 sessions and on-demand archive, subject to catalogue availability | Ad-supported with no API key | Provider iframe in a dedicated nonpersistent WKWebView. Feed names come from RacingLap. | Live API empty on 21 Dec. Verified 51 F1 sessions including 11 races using the Swift client. iPhone playback untested. |
| F1 Channel on Plex | Scheduled full race replays, highlights and classic races; current-event full replays are added five days after a GP. It is linear, so a specific race is not guaranteed to be on demand or on now. | Ad-supported and free; Plex says Live TV availability varies by country. App currently lists the confirmed US route only. Plex account prompt may depend on the client. | Public Plex channel page opened top-level in WKWebView. English is expected from the US F1 Channel feed, but audio has not been device-tested. | Integrated, runtime untested. |
| Formula 1 YouTube | Public highlights, onboard clips and F1 features. Not full live races or a reliable source for full race replays. | Free; video availability can vary. | Documented YouTube IFrame player in WKWebView with the app bundle identifier as Referer and YouTube's own playback controls. English-language channel/video feed. | Integrated, runtime untested. |
| Sky Sports F1 YouTube | Public highlights, interviews and analysis, not full live races. | Free public clips; video availability can vary. | Documented YouTube IFrame player in WKWebView. English-language broadcaster channel. | Integrated, runtime untested. |

Plex's F1 page is a scheduled channel, not an on-demand replay catalogue. The selector uses the published five-day delay to avoid showing a replay before it can air, but it cannot know a particular programme's exact slot. Playback and geoblocking remain controlled by Plex.

## Verified regional services excluded by the English requirement

These have genuine free F1 rights and public player/catalogue routes, but they are not listed as video playback choices because their official coverage is in another language and no English commentary track was documented:

| Provider | Verified coverage / route | Why excluded |
|---|---|---|
| RTBF Auvio (Belgium) | Live F1 sessions through 2027; its catalogue carries full races, qualifying and sprint content. Free account; Belgium territory rules. Public catalogue: [Auvio Formule 1](https://auvio.rtbf.be/emission/formule-1-6111). | French commentary. |
| RTL Play / RTL Zwee (Luxembourg) | Free account; RTL has live race, qualifying and sprint coverage. Public live route: [RTL Zwee](https://play.rtl.lu/live/rtl-zwee). | German/French RTL Zwee feed; no English track confirmed. |
| ServusTV On (Austria) | Official 2027 rights list: 13 races and six sprints live, with re-live coverage for the other races. Public event/player pages. | German commentary. |
| ORF ON (Austria) | Official 2027 split includes 11 live Grands Prix. Public live route: [ORF ON](https://on.orf.at/live). | German commentary. |
| M4 Sport (Hungary) | Free live practice, qualifying and races through 2027. Public live route: [M4 Sport](https://m4sport.hu/elo/). | Hungarian commentary. |
| TV8 (Italy) | Free Italian GP qualifying and race coverage; the public [TV8 stream page](https://www.tv8.it/streaming) is a live linear player. | Italian commentary. |

These providers remain useful to viewers who choose their local commentary; they are deliberately not silently presented as satisfying this app's English-audio requirement. The annual race allocation and each provider's country checks can change.

## Other candidates investigated

| Candidate | Finding | Decision |
|---|---|---|
| Network 10 / 10 Play (Australia) | Officially free live coverage of the 2026 Australian GP weekend, with English commentary. F1 says Network 10 remains the free-to-air partner for the Australian GP, but a 2027 online event stream/player schedule has not been published yet. 10's sport page says it publishes live event fixtures and its [2026 F1 fixture](https://10.com.au/sport/articles/how-to-watch-sport-on-10-play/tpa211215knxmf) is listed. | Strong candidate; don't show a 2027 playable option until the event-specific live stream is published. It is not a season-wide provider. |
| Tubi “The Fast Lane” | Free, English creator-led altcasts for selected 2026 US races (Miami, Austin and Las Vegas), not the conventional world-feed race broadcast. | Past event pilot; no 2027 schedule. No current playable live option. |
| Channel 4 (UK) | Free highlights and British GP live coverage were confirmed through 2026. The 2027 UK rights announcement preserves free-to-air highlights and British GP coverage but does not yet name a streaming player/platform. | Keep as a broadcaster link only; no confirmed 2027 in-app player route. |
| Pluto TV F1 Channel | F1's US FAST channel distribution includes Pluto, but no public third-party embed integration was found; platform terms restrict unauthorised embedding. | Plex offers a public channel page and is the supported route integrated here. |
| Apple TV (US) | Holds US F1 rights from 2026. Apple TV's service is subscription-based and no supported public third-party embed route was found. | Not a free embed provider. |
| F1 TV | Official live and replay service where sold, but its subscription terms prohibit framing/embedding in another app. | Existing outbound link retained; do not wrap it in WKWebView. |
| Globo, Televisa/ViX, SRF/RTS/RSI and other regional broadcasters | Some have free-to-air selected events or public catalogues; online coverage is event/territory dependent, usually local-language, account/TV-provider gated, or without a supported public embed contract. | Not an English in-app option on current evidence. Retain appropriate broadcaster links where already supported. |
| Unofficial aggregators and “embed” sites | A page that lists a race or nests a third-party player does not establish rights, stable public integration, supported referrer use, or an English audio feed. No provider meeting all those tests was found. | Do not integrate unauthorized streams, hidden stream URLs, DRM workarounds or access-control bypasses. |

## Sources

- [F1 2027 calendar](https://www.formula1.com/en/racing/2027) and [FIA calendar announcement](https://www.fia.com/news/2027-fia-formula-one-world-championship-calendar-announced).
- [ServusTV 2027 rights and event allocation](https://presse.servustv.com/news-13-rennen-und-6-sprints-live-die-formel-1-gibt-2027-bei-servustv-servustv-on-vollgas?id=251378&l=deutsch&menueid=18705); [ORF 2027 race allocation](https://der.orf.at/unternehmen/aktuell/formel1_fahrplan104.html).
- [RTBF and F1 renewal](https://corp.formula1.com/formula-1-and-rtbf-announce-multi-year-renewal-to-broadcast-f1-in-belgium/); [RTBF catalogue](https://auvio.rtbf.be/emission/formule-1-6111); [RTBF free-account help](https://support.rtbf.be/hc/fr-fr/articles/15711012839441-Dois-je-m-inscrire-pour-profiter-des-contenus-RTBF-Auvio).
- [RTL account and coverage details](https://today.rtl.lu/sport/international/rtl-introduces-login-requirement-for-formula-1-streaming-on-rtl-play-2284846); [RTL agreement through 2029](https://today.rtl.lu/sport/f1/news/formula-1-and-rtl-luxembourg-extend-broadcasting-partnership-through-2029-1487442809).
- [M4 Sport 2026–27 rights](https://m4sport.hu/forma-1/cikk/2025/12/07/az-m4-sport-marad-a-forma-1-otthona-2027-ig/); [TV8 2026 Monza schedule](https://www.tv8.it/sport/f1/italia-1); [Sky/F1 Italy agreement](https://www.skygroup.sky/en-gb/article/sky-and-formula-1-agree-long-term-partnership-across-uk-ireland-and-italy).
- [F1 Channel rights, replay delay and distribution](https://corp.formula1.com/formula-1-and-c15-studio-renew-multi-year-partnership-to-operate-the-formula-1-channel-in-the-us/); [Plex free Live TV support](https://support.plex.tv/articles/free-live-tv-streaming-overview/); [Plex availability FAQ](https://support.plex.tv/articles/faq-live-tv-on-plex/); [Plex F1 Channel (UK listing)](https://watch.plex.tv/en-GB/live-tv/channel/f1-channel).
- [Network 10 free sports streaming guide](https://10.com.au/sport/articles/how-to-watch-sport-on-10-play/tpa211215knxmf); [F1/Kayo/Network 10 announcement](https://corp.formula1.com/formula-1-and-kayo-sports-extend-multi-year-broadcast-deal-for-australia/); [2026 English commentary and event coverage](https://www.tomsguide.com/entertainment/sports/watch-australian-grand-prix-2026-formula-1).
- [Tubi 2026 altcast announcement](https://corporate.tubitv.com/press/tubi-revs-up-for-2026-formula-1-season-on-apple-tv-with-creator-led-live-altcasts-the-fast-lane/); [Channel 4 2026 rights](https://www.channel4.com/press/news/sky-and-channel-4-extend-partnership-keep-formula-1-highlights-and-british-gp-free-air); [2027 Sky/F1 rights](https://www.skygroup.sky/en-gb/article/sky-and-formula-1-agree-long-term-partnership-across-uk-ireland-and-italy).
- [YouTube IFrame minimum requirements](https://developers.google.com/youtube/terms/required-minimum-functionality); [YouTube embedded player guide](https://support.google.com/youtube/answer/171780?hl=en-GB).
- [F1 TV subscription terms](https://www.formula1.com/en/information/f1-tv-subscription-terms.384sQqjslhQ2Rhm1LdKgfD).

## Test boundary

The provider selection rules and public source facts were checked. The project was parsed with the available Swift compiler and a standalone registry harness exercised regional rights, session matching, replay delay, stale-live suppression and English-language filtering. This environment is Linux and has no Xcode, iOS Simulator or WKWebView, so actual playback start, audio language, full-screen, orientation, cookies, return navigation and provider error recovery have **not** been tested on iPhone. They are implemented where supported by WKWebView but remain runtime-unverified.

### December 21, 2026 — additional free replay embeds

Pit Wall now merges a bundled snapshot of public FullRaces embed listings (OK)
and OvertakeFans race listings into the live RacingLap replay catalog. The
snapshot includes 101 sessions, 21 Grands Prix and 139 feed listings. It skips
blocked/missing OK entries, multipart Dailymotion videos, and a Bahrain-labelled
October event whose timing metadata gives a different location. RacingLap stays
the primary source, and matching rows retain its identifier for saved sync.
Provider labels are used for F1 TV and Sky Sports versions; unlabelled audio is
explicitly marked, and OvertakeFans English is expected rather than individually
confirmed. China F1 TV, Sky Sports and OvertakeFans were tested for playback and
seeking in a desktop browser. No subscription is required by these public embeds.
The third-party hosts may change or remove their listings.

The WebKit transport now handles the supported embed hosts and a shadow-root
video element, while retaining the existing navigation restrictions and
third-party script/content filtering. Filtering reduces unexpected advertising
but is not a guarantee of ad-free playback. No embedded media URLs are extracted.
Map offsets and caption-assisted sync are isolated by feed. A longer recording
may need calibration even if the same commentary is used.

RacingLap remains the dynamically updated live source. Additional live providers
were investigated, but those requiring unfiltered advertising or lacking a
testable live event are not automatically included. The next live race is
required to confirm availability and playback. No simulator testing was requested.

### Suzuka and player sizing

The 2026 Japanese race has a WatchF1Full listing labelled Sky F1 HD. The
Vidsonic embed reported a duration of 2:03:36 and started during browser testing.
Startup varied, including a timeout. Only this exact embed URL is accepted.
It runs in a sandboxed frame with no popup or top navigation permission.
Its separate rules allow the player, jsDelivr and provider analytics scripts
(Plausible and Cloudflare). The other providers retain their filtering.
Third-party availability, in-video ads and playback on the device can vary.

Fullscreen defaults to Fit. Fill crops a 16:9 picture to the viewport.
The gear uses provider controls for quality and reports decoded video height
when available. Some providers expose bitrates or a single automatic option.

### Suzuka native HLS handoff

The direct player page returns HTML. For this single replay, the isolated
player supplies a session-scoped HTTPS playlist. Check the exact host and
media extension before handing it to AVPlayer. The web view is removed when
the native surface takes over. Do not store playlist URLs or tokens in logs.
The session uses AVPlayerLayer, the existing SwiftUI transport, and AVPlayer
time for the map. Caption assistance samples decoded frames on device when
enabled. Reacquire the playlist once on failure or a sustained stall, retain
the last position for this session, and offer embedded playback separately.

An independent probe identified AVC 1280x720 and AAC. Of 2226 segments, the
first and midpoint were sampled successfully on retry. Earlier timeouts
showed that host availability is intermittent. The listing's 1080p label
does not describe the observed playlist. No iPhone playback test was run.
