import SwiftUI
import WebKit

/// Transport state only. No stream URLs, account data or provider cookies cross this bridge.
@MainActor final class VideoClock: ObservableObject {
    struct Tick: Equatable {
        var time = 0.0
        var duration = 0.0
        var running = false
        var buffering = false
        var muted = false
    }
    @Published var tick = Tick()
    @Published var ready = false
    weak var web: WKWebView?
    var frame: WKFrameInfo?

    func reset() {
        frame = nil
        web = nil
        tick = Tick()
        ready = false
    }

    func send(_ verb: String, _ time: Double = 0) {
        guard let web, let frame, time.isFinite else { return }
        web.callAsyncJavaScript("window.__pitTransport(verb,time)",
            arguments: ["verb": verb, "time": time], in: frame, in: .page) { _ in }
    }

    static let script = """
    (() => {
      const legacy = location.hostname === 'weellz.live';
      if (!legacy && !['ok.ru','hakunamatata5.org'].includes(location.hostname)) return;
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
        } else if(verb==='pip') {
          if(v.webkitSupportsPresentationMode?.('picture-in-picture')) v.webkitSetPresentationMode('picture-in-picture');
          else v.requestPictureInPicture?.().catch(()=>{});
        }
      };
      let last='';
      function sample(){
        const v=video();
        if(!v || (!legacy && v.readyState < 1 && !v.error)) return;
        const msg=[v.currentTime||0,Number.isFinite(v.duration)?v.duration:0,
                   !v.paused&&!v.ended&&!v.seeking&&v.readyState>=3,
                   v.seeking||(!v.paused&&v.readyState<3),v.muted,!!v.error||!!document.querySelector('.jw-state-error')];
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
                Button { clock.send("pip") } label: { Image(systemName: "pip.enter") }.accessibilityLabel("Picture in Picture")
            }.font(.title3)
        }.padding(.horizontal,16).disabled(!clock.ready).background(.black)
    }
}
