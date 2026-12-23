import UIKit
import WebKit
import AVKit

// Can iOS's own automatic picture in picture show a picture drawn inside a web page, and does the page keep drawing after the app is left?
final class Launch: UIResponder, UIApplicationDelegate {}

final class LayerView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var display: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

@objc(Check) final class Check: UIResponder, UIWindowSceneDelegate, WKScriptMessageHandler, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    var window: UIWindow?
    var web: WKWebView!
    let shown = LayerView()
    var pip: AVPictureInPictureController?
    let engine = AVAudioEngine()
    let mode = CommandLine.arguments.dropFirst().first ?? "quiet"
    var got = 0, bytes = 0, page = ""

    func file(_ name: String) -> String { try! Data(contentsOf: Bundle.main.bundleURL.appendingPathComponent(name)).base64EncodedString() }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let body = m.body as? [String: Any], let text = body["jpeg"] as? String, let data = Data(base64Encoded: text) else { return }
        got += 1; bytes += data.count; page = body["info"] as? String ?? ""
        show(data)
    }

    func show(_ data: Data) {
        guard let image = UIImage(data: data)?.cgImage else { return }
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        guard let buffer = made else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        let g = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        g?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format)
        guard let format else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample)
        guard let sample else { return }
        if let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            list.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        if shown.display.status == .failed { shown.display.flush() }
        shown.display.enqueue(sample)
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let native = mode != "full"
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(self, name: "frame")
        web = WKWebView(frame: CGRect(x: 0, y: 420, width: 700, height: 400), configuration: config)
        let root = UIViewController(); root.view.backgroundColor = .darkGray
        root.view.addSubview(web)
        shown.frame = CGRect(x: 20, y: 30, width: 640, height: 360); shown.display.videoGravity = .resizeAspect
        root.view.addSubview(shown)
        window = UIWindow(windowScene: scene); window?.rootViewController = root; window?.makeKeyAndVisible()

        if native {
            // Stands in for the race's sound being played by the app itself.
            var phase = 0.0
            let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
            let tone = AVAudioSourceNode { _, _, count, list in
                for buffer in UnsafeMutableAudioBufferListPointer(list) {
                    let out = buffer.mData!.assumingMemoryBound(to: Float.self)
                    for i in 0..<Int(count) { out[i] = Float(sin(phase + Double(i) * 2 * .pi * 440 / rate) * 0.1) }
                }
                phase += Double(count) * 2 * .pi * 440 / rate
                return noErr
            }
            engine.attach(tone); engine.connect(tone, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
            do { try engine.start() } catch { print("CHECK engine \(error)") }
            let made = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: shown.display, playbackDelegate: self))
            made.delegate = self
            made.canStartPictureInPictureAutomaticallyFromInline = true
            pip = made
        }
        web.loadHTMLString("""
        <video id=v playsinline \(mode == "voice" ? "" : "muted") style="width:300px;height:170px"></video><canvas id=c width=960 height=540 style="width:300px"></canvas><script>
        const bytes=t=>Uint8Array.from(atob(t),c=>c.charCodeAt(0));
        const clips=[['video/mp4;codecs=avc1.42c00d',bytes('\(file("v.mp4"))')],['audio/mp4;codecs=mp4a.40.2',bytes('\(file("a.mp4"))')]];
        const v=document.getElementById('v'), c=document.getElementById('c'), g=c.getContext('2d',{willReadFrequently:true}); v.disableRemotePlayback=true; v.loop=true;
        const S=window.ManagedMediaSource||window.MediaSource, s=new S(); v.src=URL.createObjectURL(s);
        window.S={draws:0,moved:0,changes:0,events:[],fail:''}; let last=0, mark='', busy=false;
        const note=x=>window.S.events.push(Math.round(performance.now()/100)/10+' '+x);
        for(const e of ['pause','play']) v.addEventListener(e,()=>note(e));
        document.addEventListener('visibilitychange',()=>note('hidden '+document.hidden));
        s.addEventListener('sourceopen',async()=>{ try {
          const b=clips.map(([t])=>s.addSourceBuffer(t));
          for(let i=0;i<2;i++) await new Promise((y,n)=>{ b[i].onupdateend=y; b[i].onerror=n; b[i].appendBuffer(clips[i][1]); });
          s.endOfStream(); await v.play();
        } catch(e){ window.S.fail=String(e); } });
        function info(){ return JSON.stringify({draws:window.S.draws,moved:+window.S.moved.toFixed(1),changes:window.S.changes,resumed:window.S.resumed||0,paused:v.paused,fail:window.S.fail,ev:window.S.events.slice(-6)}); }
        function draw(){
          const S=window.S, t=v.currentTime; S.draws++; if(t>last&&t-last<3) S.moved+=t-last; last=t;
          g.fillStyle='#000'; g.fillRect(0,0,960,540); if(v.videoWidth) g.drawImage(v,0,0,960,540);
          const d=g.getImageData(400,200,60,60).data; let h=0; for(let i=0;i<d.length;i+=4) h=(h*31+d[i]+d[i+1]*3+d[i+2]*7)|0; if(h!==mark){ S.changes++; mark=h; }
          g.fillStyle='rgba(0,0,0,.6)'; g.fillRect(620,20,320,240); g.strokeStyle='#fff'; g.lineWidth=6; g.strokeRect(660,60,240,160);
          g.fillStyle='#f80'; g.beginPath(); g.arc(660+(S.draws*2)%240,60,12,0,7); g.fill(); g.font='bold 34px sans-serif'; g.fillText('MAP '+S.draws,680,150);
        }
        setInterval(()=>{ if(v.paused && window.S.moved>1){ window.S.resumed=(window.S.resumed||0)+1; v.play().catch(()=>{}); } },400);
        setInterval(()=>{ draw(); if(\(native) && !busy){ busy=true; const u=c.toDataURL('image/jpeg',.7); window.webkit.messageHandlers.frame.postMessage({jpeg:u.slice(u.indexOf(',')+1),info:info()}); busy=false; } },40);
        </script>
        """, baseURL: URL(string: "https://example.com/"))
        Task { await run() }
    }

    func js(_ code: String) async -> String { (try? await web.callAsyncJavaScript(code, contentWorld: .page)) as? String ?? "none" }
    func run() async {
        print("CHECK mode \(mode) supported \(AVPictureInPictureController.isPictureInPictureSupported())")
        try? await Task.sleep(for: .seconds(6))
        if mode == "hum" {
            print("CHECK hum", await js("const a=new AudioContext(),o=a.createOscillator(),n=a.createGain(); n.gain.value=.05; o.connect(n).connect(a.destination); o.start(); await a.resume(); window.hum=a; return a.state"))
        }
        if mode == "stream" {
            print("CHECK stream", await js("""
            const o=document.createElement('video'); o.id='o'; o.playsInline=true; o.style.width='300px'; document.body.appendChild(o);
            const a=new AudioContext(),d=a.createMediaStreamDestination(),n=a.createOscillator(),q=a.createGain(); q.gain.value=.05; n.connect(q).connect(d); n.start(); await a.resume();
            const st=c.captureStream(25); d.stream.getAudioTracks().forEach(t=>st.addTrack(t)); o.srcObject=st;
            for(const e of ['pause','play']) o.addEventListener(e,()=>note('mix '+e));
            setInterval(()=>{ if(o.paused) o.play().catch(()=>{}); },400);
            await o.play(); return 'playing'
            """))
        }
        if mode == "manual" { pip?.startPictureInPicture() }
        if mode == "full" {
            print("CHECK full", await js("""
            const o=document.createElement('video'); o.id='o'; o.playsInline=true; o.style.width='300px'; document.body.appendChild(o);
            const a=new AudioContext(),d=a.createMediaStreamDestination(),n=a.createOscillator(),q=a.createGain(); q.gain.value=.05; n.connect(q).connect(d); n.start(); await a.resume();
            const st=c.captureStream(25); d.stream.getAudioTracks().forEach(t=>st.addTrack(t)); o.srcObject=st;
            for(const e of ['enterpictureinpicture','leavepictureinpicture','pause','play','webkitbeginfullscreen','webkitendfullscreen','webkitpresentationmodechanged']) o.addEventListener(e,()=>note('mix '+e+' '+o.webkitPresentationMode));
            await o.play(); await new Promise(r=>setTimeout(r,800)); try{ o.webkitEnterFullscreen(); }catch(e){ return 'refused '+e; } return 'asked '+o.webkitPresentationMode
            """))
        }
        for i in 0..<50 {
            try? await Task.sleep(for: .seconds(1))
            let state = UIApplication.shared.applicationState.rawValue
            if mode == "full" {
                let asked = Task { await js("return info()+' '+document.getElementById('o')?.webkitPresentationMode") }
                Task { try? await Task.sleep(for: .milliseconds(800)); asked.cancel() }
                Task { print("CHECK \(i) state \(state) \(await asked.value)") }
            } else {
                print("CHECK \(i) state \(state) pip \(pip?.isPictureInPictureActive == true) possible \(pip?.isPictureInPicturePossible == true) frames \(got) kb \(bytes / 1024) layer \(shown.display.status.rawValue) tone \(engine.isRunning) page \(page)")
            }
        }
        print("CHECK DONE"); exit(0)
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) { print("CHECK PIP STARTED") }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) { print("CHECK PIP STOPPED") }
    func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) { print("CHECK PIP FAILED \(error)") }
    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) { print("CHECK setPlaying \(playing)") }
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange { CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity) }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { false }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize size: CMVideoDimensions) {}
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval interval: CMTime, completion: @escaping () -> Void) { completion() }
}
setvbuf(stdout, nil, _IONBF, 0)
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(Launch.self))
