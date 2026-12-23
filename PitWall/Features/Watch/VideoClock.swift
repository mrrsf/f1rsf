import SwiftUI
import WebKit
import AVKit

/// Session-scoped media state. No URLs or credentials are written to diagnostics.
@MainActor final class VideoClock: ObservableObject {
    struct Tick: Equatable {
        var time = 0.0
        var duration = 0.0
        var running = false
        var buffering = false
        var muted = false
    }
    var replayBuffer: ReplayBuffer?
    var replaySource: URL?
    var startupFailure: String?
    var resumeAt = 0.0
    /// Full screen keeps the map alive but hidden, so caption reading can rest.
    var mapHidden = false
    @Published var videoStage = ""
    @Published var native: AVPlayer?
    var pip: AVPictureInPictureController?
    var output: AVPlayerItemVideoOutput?
    @Published var tick = Tick()
    /// Playback speed. Above 2x the sound is off and the picture drops to the lightest quality.
    @Published private(set) var rate = 1.0
    /// Out of the app with the video carrying on in the system's small window.
    @Published private(set) var leftForPip = false
    static let speeds = [1, 1.5, 2, 4, 6]
    static func label(_ rate: Double) -> String { (rate == rate.rounded() ? String(Int(rate)) : String(rate)) + "×" }

    func setRate(_ value: Double) {
        guard value != rate else { return }
        if let player = native {
            player.currentItem?.audioTimePitchAlgorithm = .timeDomain
            if value > 2 && rate <= 2 { wasMuted = player.isMuted; player.isMuted = true }
            if value <= 2 && rate > 2 { player.isMuted = wasMuted }
            player.defaultRate = Float(value)
            if player.rate != 0 { player.rate = Float(value) }
        } else { send("rate", value) }
        rate = value
    }
    private var wasMuted = false

    /// The map to draw into the small window, as JSON, and who to highlight. Nil when there's nothing worth showing.
    var mixMap: (() -> String?)?
    var mixFocus: [String] = []
    private(set) var mixing = false
    private var mixPrepared = false
    /// Set if this phone froze or blacked out the combined picture with this version of the app.
    private static var mixBadKey: String { "pitwall.mix.bad." + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") }
    private var mixAllowed: Bool {
        let defaults = UserDefaults.standard
        return webEngine && native == nil && rate == 1 && defaults.object(forKey: "pitwall.player.mapWindow") as? Bool != false && !defaults.bool(forKey: Self.mixBadKey)
    }

    func prepareMix() {
        guard !mixPrepared, mixAllowed, ready, let web, let frame else { return }
        mixPrepared = true
        web.callAsyncJavaScript("return window.__pitMix ? await window.__pitMix.prepare() : 'missing'", arguments: [:], in: frame, in: .page) { result in
            AppLog.add("window", "Map and video window: \((try? result.get()) as? String ?? "no answer")")
        }
    }

    private var mapReady = false
    /// Keeps the page's copy of the map a little ahead, in the app as well as out of it.
    func refreshMix() {
        guard mixPrepared, mixAllowed, let web, let frame else { return }
        guard let map = mixMap?() else { mapReady = false; return }
        mapReady = true
        web.callAsyncJavaScript("window.__pitMix.map(JSON.parse(map)); window.__pitMix.focus(focus)", arguments: ["map": map, "focus": mixFocus], in: frame, in: .page) { _ in }
    }

    /// Swiping up in the player, or its small window button: open iOS's small window while Pit Wall is still in front, then go to the Home Screen.
    var canFloat: Bool { native == nil && ready && (tick.running || tick.buffering) && !leftForPip }
    private var opening = false
    private var extraTime = UIBackgroundTaskIdentifier.invalid

    func float(from source: String) {
        guard canFloat, !opening, let web, let frame else { return }
        opening = true
        holdOpen()
        mixing = mixPrepared && mapReady && mixAllowed
        let map = mixing, began = Date()
        Task { @MainActor in
            defer { opening = false }
            let answer = (try? await web.callAsyncJavaScript(LeaveScript.open, arguments: ["mix": map], in: frame, contentWorld: .page)) as? String ?? "no answer"
            let opened = answer.hasPrefix("map and video") || answer.hasPrefix("video only")
            mixing = answer.hasPrefix("map and video")
            AppLog.add("window", "Small window (\(source)): \(answer), \(Int(Date().timeIntervalSince(began) * 1000)) ms")
            if answer.hasPrefix("jammed") { audioLost = true }
            leftForPip = opened
            if !opened { letGo() }
            guard UIApplication.shared.applicationState == .active, opened || source == "swipe" else { return }
            // Let the window settle, then leave the way the Home gesture would.
            try? await Task.sleep(for: .milliseconds(opened ? 250 : 0))
            UIApplication.shared.perform(NSSelectorFromString("suspend"))
        }
    }

    /// Asks iOS for time after closing, so nothing is frozen while the window takes over.
    private func holdOpen() {
        letGo()
        extraTime = UIApplication.shared.beginBackgroundTask(withName: "Race window") { [weak self] in
            MainActor.assumeIsolated { self?.letGo() }
        }
    }
    private func letGo() {
        guard extraTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(extraTime)
        extraTime = .invalid
    }

    /// Left some other way (a notification, the lock button): iOS pauses the race, so carry on afterwards.
    private var playingWhenLeft = false
    func willLeave(armed: Bool) {
        guard native == nil, !leftForPip else { return }
        playingWhenLeft = tick.running
        if opening {
            // Too late to ask for anything else. A request made while closing is what jams the player.
            if let web, let frame { web.callAsyncJavaScript("window.__pitLate=true", arguments: [:], in: frame, in: .page) { _ in } }
        } else {
            let touched = Date().timeIntervalSince(SwipeAway.Swipe.lastTouch)
            AppLog.add("window", "Leaving without the small window: swipe \(armed ? "armed" : "not armed"), playing \(tick.running), \(touched < 2 ? "finger seen \(Int(touched * 1000)) ms ago" : "no finger seen")")
        }
    }

    /// A moment after coming back: is the page's player all right, and can he touch things?
    private func checkUp() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            StrayWindows.clear()
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !self.leftForPip, !self.opening, let web = self.web, let frame = self.frame else { return }
            StrayWindows.clear()
            let state = try? await web.callAsyncJavaScript(LeaveScript.after, arguments: [:], in: frame, contentWorld: .page)
            let text = state as? String ?? "no answer"
            AppLog.add("window", "Settled after coming back: \(text)")
            if text.hasPrefix("jammed") { self.audioLost = true }   // reloads the player where it was
        }
    }

    func returnToApp() {
        letGo()
        if native == nil && ready { checkUp() }
        guard !opening else { return }
        guard leftForPip else {
            if playingWhenLeft && native == nil && !tick.running { send("play") }
            playingWhenLeft = false
            return
        }
        leftForPip = false
        mixing = false
        guard let web, let frame else { return }
        web.callAsyncJavaScript(LeaveScript.back, arguments: [:], in: frame, in: .page) { [weak self] result in
            func open(_ text: String?) -> [String: Any]? { text?.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
            let whole = open((try? result.get()) as? String)
            AppLog.add("window", "What happened: \(whole?["trail"] as? String ?? "no answer")")
            guard let report = open(whole?["report"] as? String) else { return }
            func number(_ key: String) -> Double { (report[key] as? NSNumber)?.doubleValue ?? 0 }
            let seconds = number("seconds"), moved = number("video")
            AppLog.add("window", "Back after \(Int(seconds))s: race moved \(Int(moved))s, \(Int(number("draws"))) pictures, \(Int(number("dark")))/\(Int(number("looks"))) black, sound in \(Int(number("loud"))), resumed \(Int(number("resumed"))) \(report["error"] as? String ?? "")")
            guard seconds > 5 else { return }
            if moved < seconds * 0.6 || number("draws") < seconds * 6 || (number("looks") > 3 && number("dark") == number("looks")) || (number("looks") > 8 && number("loud") == 0) {
                UserDefaults.standard.set(true, forKey: Self.mixBadKey)
                AppLog.add("window", "It didn't keep up, so the plain video will be used next time")
            }
        }
    }
    @Published var ready = false
    @Published var scrubbing = false
    @Published var qualityOpen = false
    @Published var levels: [String] = []
    @Published var resolution = 0
    @Published var selectedLevel = ""
    private var generation = 0

    func quality(_ choice: String = "") {
        if let player = native {
            let height = player.currentItem?.presentationSize.height ?? 0
            resolution = height.isFinite ? Int(min(16384, max(0, height))) : 0
            levels = []
            qualityOpen = true
            return
        }
        guard let web, let frame else { return }
        let token = generation
        web.callAsyncJavaScript("return await window.__pitQuality(choice)",
            arguments: ["choice": choice], in: frame, in: .page) { [weak self] result in
            guard let self, self.generation == token else { return }
            let info = (try? result.get()) as? [String: Any]
            self.resolution = min(16384, max(0, info?["height"] as? Int ?? 0))
            self.levels = Array((info?["levels"] as? [String] ?? []).filter { !$0.isEmpty && $0.count < 32 }.prefix(24))
            self.selectedLevel = info?["selected"] as? String ?? ""
            if choice.isEmpty { self.qualityOpen = true }
        }
    }
    weak var web: WKWebView?
    var frame: WKFrameInfo?

    /// Sound shared by the web player, as base64 samples.
    var onAudio: ((String) -> Void)?
    /// This player refuses to share its sound.
    var audioBlocked = false
    /// Sharing works but nothing has been heard yet. Recordings can open with minutes of silence.
    @Published var audioQuiet = false
    /// The page is using its own playback engine, which exposes sound and picture.
    var webEngine = false
    /// Use that engine the next time the video loads.
    var wantsWebEngine = false
    /// It didn't start on this visit, so don't try again until the player is reopened.
    var engineFailed = false
    /// Set when the player must reload, to change engine.
    @Published var audioLost = false

    private var audioKey: String? {
        guard let host = frame?.securityOrigin.host else { return nil }
        return "pitwall.audio.blocked.v3.\(UIDevice.current.systemVersion).\(host)"
    }
    func rememberAudioBlocked() {
        audioBlocked = true
        if let audioKey { UserDefaults.standard.set(true, forKey: audioKey) }
    }
    func forgetAudioBlocked() {
        audioBlocked = false
        if let audioKey { UserDefaults.standard.removeObject(forKey: audioKey) }
    }
    func shareAudio(_ on: Bool) async -> String {
        guard native == nil, let web, let frame else { return "waiting" }
        if on, let audioKey, UserDefaults.standard.bool(forKey: audioKey) { return "blocked:remembered" }
        let answer = try? await web.callAsyncJavaScript("return window.__pitAudio ? await window.__pitAudio(want) : 'blocked:page'",
                                                        arguments: ["want": on], in: frame, contentWorld: .page)
        guard let answer = answer as? String else { return "waiting" }
        if answer == "needs:engine", !PlayerAudio.engineHosts.contains(frame.securityOrigin.host) { return "blocked:unsupported player" }
        return answer
    }
    /// A still of the video for reading captions, when the page allows it.
    func still() async -> CGImage? {
        guard webEngine, native == nil, let web, let frame else { return nil }
        let answer = try? await web.callAsyncJavaScript("return window.__pitFrame ? window.__pitFrame() : ''",
                                                        arguments: [:], in: frame, contentWorld: .page)
        guard let text = answer as? String, text.count < 4_000_000, let data = Data(base64Encoded: text) else { return nil }
        return UIImage(data: data)?.cgImage
    }
    /// The top-left corner of the picture at another moment, without moving the viewer's video.
    func peek(at time: Double) async -> (image: CGImage?, state: Peek) {
        guard webEngine, native == nil, let web, let frame else { return (nil, .unsupported) }
        let answer = try? await web.callAsyncJavaScript("return window.__pitPeek ? await window.__pitPeek(t) : 'none'",
                                                        arguments: ["t": time], in: frame, contentWorld: .page)
        guard let text = answer as? String, text != "none" else { return (nil, .unsupported) }
        if text == "busy" { return (nil, .busy) }
        guard text.count < 2_000_000, let data = Data(base64Encoded: text) else { return (nil, .fine) }
        return (UIImage(data: data)?.cgImage, .fine)
    }
    enum Peek { case fine, unsupported, busy }
    func endPeek() {
        guard let web, let frame else { return }
        web.callAsyncJavaScript("if(window.__pitPeekEnd) window.__pitPeekEnd()", arguments: [:], in: frame, in: .page) { _ in }
    }
    func reloadWithEngine() {
        guard !wantsWebEngine else { return }
        AppLog.add("commentary", "Reloading the video with the page's own engine to reach its sound")
        wantsWebEngine = true
        audioLost = true
    }
    func reset() {
        rate = 1
        leftForPip = false
        mixing = false
        mixPrepared = false
        mapReady = false
        audioBlocked = false
        audioLost = false
        audioQuiet = false
        webEngine = false
        replayBuffer?.stop()
        replayBuffer = nil
        replaySource = nil
        startupFailure = nil
        videoStage = ""
        native?.pause()
        native?.replaceCurrentItem(with: nil)
        pip = nil
        output = nil
        native = nil
        generation += 1
        scrubbing = false
        levels = []
        qualityOpen = false
        selectedLevel = ""
        resolution = 0
        frame = nil
        web = nil
        tick = Tick()
        ready = false
    }

    func send(_ verb: String, _ time: Double = 0) {
        if let player = native {
            switch verb {
            case "pause": player.pause()
            case "play":
                if tick.duration > 0 && tick.time >= tick.duration - 0.1 { player.seek(to: .zero) }
                player.play()
            case "seek" where time.isFinite:
                let target = CMTime(seconds: max(0, min(time, tick.duration)), preferredTimescale: 600)
                player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                AppLog.add("video", "Native seek to \(Int(min(time.magnitude, 604800)))s")
            case "mute": player.isMuted.toggle()
            case "pip":
                if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
                else { pip?.startPictureInPicture() }
            default: break
            }
            return
        }
        guard let web, let frame, time.isFinite else { return }
        web.callAsyncJavaScript("window.__pitTransport(verb,time)",
            arguments: ["verb": verb, "time": time], in: frame, in: .page) { _ in }
    }

    static let script = """
    (() => {
      const legacy = location.hostname === 'weellz.live';
      if (!legacy && !['ok.ru','hakunamatata5.org','vidsonic.net'].includes(location.hostname)) return;
      const style = document.createElement('style');
      style.textContent = 'html,body{background:black!important}body,body *{visibility:hidden!important;pointer-events:none!important}body video{visibility:visible!important;opacity:1!important;object-fit:contain!important}';
      function protect() {
        if (!document.documentElement) return;
        document.documentElement.appendChild(style);
      }
      if(legacy) { if(document.documentElement) protect(); else document.addEventListener('DOMContentLoaded', protect, {once:true}); }
      const video = () => {
        const root = document.querySelector('.shadow-root-container')?.shadowRoot || document;
        return Array.from(root.querySelectorAll('video')).sort((a,b)=>b.clientWidth-a.clientWidth)[0];
      };
      window.__pitQuality = async choice => {
        const height = video()?.videoHeight || 0;
        const settle = () => new Promise(resolve => setTimeout(resolve,300));
        try {
          if(legacy){
            const j=window.jwplayer(), levels=j.getQualityLevels().map(x=>x.label || (x.height ? x.height+'p' : 'Auto'));
            const index=levels.indexOf(choice);
            if(index>=0) j.setCurrentQuality(index);
            return {height,levels,selected:levels[j.getCurrentQuality()]||''};
          }
          if(location.hostname==='ok.ru'){
            const d=document.querySelector('.shadow-root-container')?.shadowRoot || document;
            const icon=d.querySelector('.settings-icon-wrapper');
            if(!icon) return {height};
            const menu=d.querySelector('.settings-menu-container');
            if(!menu || menu.classList.contains('hidden')) { icon.click(); await settle(); }
            const current=d.querySelector('.sub.quality');
            const selected=current?.textContent.trim().split(' ')[0] || '';
            current?.click(); await settle();
            const options=()=>Array.from(d.querySelectorAll('.quality:not(.sub)'));
            const other=options().find(x=>x.textContent.trim().startsWith('Other'));
            if(other){ other.click(); await settle(); }
            const buttons=options().filter(x=>/^(Auto|[0-9]+p[0-9]*)$/i.test(x.textContent.trim()));
            const levels=buttons.map(x=>x.textContent.trim());
            if(levels.length<2 && choice && choice!=='Auto'){
              if(d.querySelector('.settings-menu-container:not(.hidden)')) icon.click();
              return {height,levels:[],selected};
            }
            const i=levels.indexOf(choice);
            if(i>=0){buttons[i].click(); await settle();}
            if(d.querySelector('.settings-menu-container:not(.hidden)')) icon.click();
            return {height,levels,selected:i>=0 ? choice : selected};
          }
          if(location.hostname==='vidsonic.net'){
            const buttons=Array.from(document.querySelectorAll('button[data-plyr="quality"][value]'));
            const levels=buttons.map(x=>x.value==='0' ? 'Auto' : x.value+'p');
            const i=levels.indexOf(choice);
            if(i>=0) buttons[i].click();
            const current=buttons.findIndex(x=>x.getAttribute('aria-checked')==='true');
            return {height,levels,selected:levels[current]||''};
          }
          const buttons=Array.from(document.querySelectorAll('a[data-level-selector-select]'));
          const levels=buttons.map(x=>x.textContent.trim());
          const i=levels.indexOf(choice);
          if(i>=0)buttons[i].click();
          return {height,levels,selected:buttons.find(x=>x.parentElement.classList.contains('current'))?.textContent.trim() || ''};
        }catch{return {height};}
      };
      window.__pitTransport = (verb,t) => {
        const v = video();
        if(!v) return;
        let j;
        try { if(legacy) j = window.jwplayer?.(); } catch {}
        if(verb==='play') {
          if(j?.play) j.play(true); else v.play().catch(()=>{});
        } else if(verb==='pause') {
          if(j?.pause) j.pause(true); else v.pause();
        } else if(verb==='seek' && Number.isFinite(t)) {
          if(j?.seek) j.seek(t); else v.currentTime=t;
        } else if(verb==='mute') {
          if(j?.setMute) j.setMute(!v.muted); else v.muted=!v.muted;
        } else if(verb==='rate' && t>0) {
          const fast=t>2, was=window.__pitFast;
          window.__pitRate=t;
          v.playbackRate=t;
          if(fast && !was) {
            window.__pitFast={muted:v.muted,quality:-1};
            v.muted=true;
            try { if(j?.getQualityLevels) { window.__pitFast.quality=j.getCurrentQuality(); j.setCurrentQuality(j.getQualityLevels().length-1); } } catch {}
          } else if(!fast && was) {
            v.muted=was.muted;
            try { if(was.quality>=0) j.setCurrentQuality(was.quality); } catch {}
            window.__pitFast=null;
          }
        } else if(verb==='pipOn') {
          if(v.webkitSupportsPresentationMode?.('picture-in-picture')) v.webkitSetPresentationMode('picture-in-picture');
        } else if(verb==='pipOff') {
          if(v.webkitPresentationMode==='picture-in-picture') v.webkitSetPresentationMode('inline');
        } else if(verb==='pip') {
          if(v.webkitSupportsPresentationMode?.('picture-in-picture')) v.webkitSetPresentationMode('picture-in-picture');
          else v.requestPictureInPicture?.().catch(()=>{});
        }
      };
      let offered=false;
      function offerReplay(){
        if(offered || location.hostname!=='vidsonic.net') return;
        const sources=[video()?.currentSrc,...performance.getEntriesByType('resource').map(entry=>entry.name)];
        for(const value of sources){
          if(!value || !value.startsWith('https://')) continue;
          const candidate=new URL(value);
          if(candidate.hostname!=='fr-cdn-0-vs.zfs-bucket.online' || !candidate.pathname.endsWith('.m3u8')) continue;
          offered=true;
          window.webkit.messageHandlers.pitClock.postMessage({playlist:value});
          break;
        }
      }
      let last='';
      function sample(){
        if(location.hostname==='vidsonic.net'){
          const modal=document.getElementById('webviewModal');
          if(modal && modal.getClientRects().length && getComputedStyle(modal).visibility!=='hidden'){
            if(last!=='browserRequired'){
              last='browserRequired';
              window.webkit.messageHandlers.pitClock.postMessage(last);
            }
            return;
          }
        }
        offerReplay();
        const v=video();
        if(!v || (!legacy && v.readyState < 1 && !v.error)) return;
        if(v.dataset.pitSized!=='1'){
          v.dataset.pitSized='1';
          v.setAttribute('playsinline','');
          for(const [key,value] of Object.entries({position:'fixed',inset:'0',width:'100vw',height:'100vh','max-width':'none','max-height':'none','object-fit':'contain',transform:'none'})) v.style.setProperty(key,value,'important');
        }
        if(window.__pitRate && v.playbackRate!==window.__pitRate) v.playbackRate=window.__pitRate;
        const msg=[v.currentTime||0,Number.isFinite(v.duration)?v.duration:0,
                   !v.paused&&!v.ended&&!v.seeking&&v.readyState>=3,
                   v.seeking||(!v.paused&&v.readyState<3),window.__pitMixing?false:v.muted,!!v.error||!!document.querySelector('.jw-state-error')];
        const key=JSON.stringify(msg);
        if(key===last) return;
        last=key;
        window.webkit.messageHandlers.pitClock.postMessage(msg);
      }
      setInterval(sample,250);
      ['seeked','pause','playing','ended','waiting','loadedmetadata'].forEach(e=>document.addEventListener(e,sample,true));
    })();
    """
}

struct TransportBar: View {
    @ObservedObject var clock: VideoClock
    let live: Bool
    var overlay = false
    /// Extra space at the edges, for the camera and corners.
    var room = EdgeInsets()
    @State private var drag: Double?
    private func stamp(_ value: Double) -> String {
        let seconds = Int(value)
        return String(format: "%d:%02d:%02d", seconds/3600, seconds/60%60, seconds%60)
    }
    var body: some View {
        let tick = clock.tick
        VStack(spacing: 0) {
            if !live, tick.duration > 0 {
                HStack(spacing: 6) {
                    Text(stamp(drag ?? tick.time))
                    Slider(value: Binding(get: { drag ?? min(tick.time, tick.duration) }, set: { drag = $0 }),
                           in: 0...tick.duration, onEditingChanged: { editing in
                        clock.scrubbing = editing
                        if !editing, let target = drag { clock.send("seek", target); drag = nil }
                    }).accessibilityLabel("Replay position").tint(Theme.accent)
                    Text(stamp(tick.duration))
                }.font(.caption.monospacedDigit())
            }
            HStack {
                Button { clock.send("mute") } label: {
                    Image(systemName: tick.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }.accessibilityLabel(tick.muted ? "Unmute" : "Mute")
                Spacer()
                if !live {
                    Button { clock.send("seek", max(0,tick.time-10)) } label: { Image(systemName: "gobackward.10") }
                        .disabled(tick.duration == 0)
                }
                Button { clock.send(tick.running || tick.buffering ? "pause" : "play") } label: {
                    Image(systemName: tick.running || tick.buffering ? "pause.circle.fill" : "play.circle.fill")
                        .font(.largeTitle).frame(width: 68,height: 44)
                }.accessibilityLabel(tick.running || tick.buffering ? "Pause" : "Play")
                if !live {
                    Button { clock.send("seek", min(tick.duration,tick.time+10)) } label: { Image(systemName: "goforward.10") }
                        .disabled(tick.duration == 0)
                }
                Spacer()
                if !live {
                    Menu {
                        ForEach(VideoClock.speeds.reversed(), id: \.self) { speed in
                            Button((clock.rate == speed ? "✓ " : "") + VideoClock.label(speed) + (speed > 2 ? " · no sound" : "")) { clock.setRate(speed) }
                        }
                    } label: {
                        Text(VideoClock.label(clock.rate)).font(.subheadline.bold().monospacedDigit()).frame(width: 40, height: 44)
                            .foregroundStyle(clock.rate == 1 ? .white : Theme.accent)
                    }.accessibilityLabel("Playback speed")
                }
                Button { clock.quality() } label: {
                    Image(systemName: "gearshape").frame(width: 36, height: 44)
                }
                .accessibilityLabel("Video quality")
                .confirmationDialog(clock.resolution > 0 ? "Video quality · Playing at \(clock.resolution)p" : "Video quality",
                                    isPresented: $clock.qualityOpen, titleVisibility: .visible) {
                    ForEach(Array(clock.levels.enumerated()), id: \.offset) { _, level in
                        Button((clock.selectedLevel == level ? "✓ " : "") + level) { clock.quality(level) }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    if clock.levels.isEmpty { Text("This feed manages quality automatically or has one resolution.") }
                }
                Button { if clock.native == nil { clock.float(from: "button") } else { clock.send("pip") } } label: { Image(systemName: "pip.enter") }.accessibilityLabel("Picture in Picture")
            }.font(.title3)
        }.onDisappear { clock.scrubbing = false }.padding(.horizontal, 12).padding(room).disabled(!clock.ready)
            .background(Color.black.opacity(overlay ? 0.52 : 1))
    }
}
