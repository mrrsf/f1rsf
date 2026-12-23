import UIKit
import WebKit

// Can a page keep drawing video plus a map into one picture-in-picture window after the app is left?
final class Launch: UIResponder, UIApplicationDelegate {}
@objc(Check) final class Check: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    var web: WKWebView!
    func file(_ name: String) -> String { try! Data(contentsOf: Bundle.main.bundleURL.appendingPathComponent(name)).base64EncodedString() }
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 700, height: 700), configuration: config)
        let root = UIViewController(); root.view = web
        window = UIWindow(windowScene: scene); window?.rootViewController = root; window?.makeKeyAndVisible()
        let mode = ProcessInfo.processInfo.arguments.last ?? "", mix = mode != "plain"
        web.loadHTMLString("""
        <video id=v playsinline style="width:600px;height:340px"></video><video id=m playsinline muted style="width:600px;height:340px"></video><script>
        const bytes=t=>Uint8Array.from(atob(t),c=>c.charCodeAt(0));
        const clips=[['video/mp4;codecs=avc1.42c00d',bytes('\(file("v.mp4"))')],['audio/mp4;codecs=mp4a.40.2',bytes('\(file("a.mp4"))')]];
        const v=document.getElementById('v'), m=document.getElementById('m'); v.disableRemotePlayback=true; v.loop=true;
        const S=window.ManagedMediaSource||window.MediaSource, s=new S(); v.src=URL.createObjectURL(s);
        let draws=0, frames=0, resumed=0, last='';
        s.addEventListener('sourceopen',async()=>{ try {
          const b=clips.map(([t])=>s.addSourceBuffer(t));
          for(let i=0;i<2;i++) await new Promise((y,n)=>{ b[i].onupdateend=y; b[i].onerror=n; b[i].appendBuffer(clips[i][1]); });
          s.endOfStream(); await v.play();
        } catch(e){ last=String(e); } });
        const c=document.createElement('canvas'); c.width=640; c.height=360; const g=c.getContext('2d',{willReadFrequently:true});
        setInterval(()=>{ try { g.drawImage(v,0,0,640,360); g.fillStyle='red'; g.beginPath(); g.arc(500+40*Math.cos(Date.now()/500),90+40*Math.sin(Date.now()/500),8,0,7); g.fill(); draws++; } catch(e){ last=String(e); } },40);
        m.srcObject=c.captureStream(25); m.play().catch(e=>last=String(e));
        // Try to keep the source going if iOS pauses it.
        const mode='\(mode)'; let left=false;
        if(mode==='session' && navigator.audioSession) navigator.audioSession.type='playback';
        if(mode==='muted') v.muted=true;
        const again=()=>{ if(left && v.paused){ resumed++; v.play().catch(e=>last='play '+e.name); } };
        v.addEventListener('pause',()=>setTimeout(again,50)); setInterval(again,500);
        const count=()=>{ frames++; m.requestVideoFrameCallback(count); }; m.requestVideoFrameCallback&&m.requestVideoFrameCallback(count);
        window.start=mix=>{ left=true; const x=mix?m:v; if(!x.webkitSupportsPresentationMode||!x.webkitSupportsPresentationMode('picture-in-picture')) return 'unsupported'; x.webkitSetPresentationMode('picture-in-picture'); return 'asked'; };
        window.look=()=>JSON.stringify({hidden:document.hidden,video:+v.currentTime.toFixed(1),paused:v.paused,resumed,draws,frames,vm:v.webkitPresentationMode,mm:m.webkitPresentationMode,last});
        </script>
        """, baseURL: URL(string: "https://example.com/"))
        Task {
            try? await Task.sleep(for: .seconds(6))
            await say("before")
            let r = try? await web.callAsyncJavaScript("return window.start(mix)", arguments: ["mix": mix], contentWorld: .page)
            print("CHECK \(mode) start \(r ?? "nil")")
            for i in 0..<34 { try? await Task.sleep(for: .seconds(1)); await say("\(i) state \(UIApplication.shared.applicationState.rawValue)") }
            print("CHECK DONE"); exit(0)
        }
    }
    func say(_ label: String) async {
        let r = try? await web.callAsyncJavaScript("return window.look()", contentWorld: .page)
        print("CHECK \(label) \(r ?? "no answer")")
    }
}
setvbuf(stdout, nil, _IONBF, 0)
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(Launch.self))
