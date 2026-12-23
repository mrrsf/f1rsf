import UIKit
import WebKit

// Can a page keep drawing video plus a map into one picture-in-picture window after the app is left?
final class Launch: UIResponder, UIApplicationDelegate {}
@objc(Check) final class Check: UIResponder, UIWindowSceneDelegate, WKScriptMessageHandler {
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {}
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
        for source in [PlayerAudio.engineScript, PlayerAudio.script, PipMix.script] {
            config.userContentController.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        config.userContentController.add(self, name: "pitAudio")
        let clips = [file("v.mp4"), file("a.mp4")]
        web.loadHTMLString("""
        <video id=v playsinline style="width:600px;height:340px"></video><script>
        const bytes=t=>Uint8Array.from(atob(t),c=>c.charCodeAt(0));
        const clips=[['video/mp4;codecs=avc1.42c00d',bytes('\(clips[0])')],['audio/mp4;codecs=mp4a.40.2',bytes('\(clips[1])')]];
        const v=document.getElementById('v'); v.disableRemotePlayback=true; v.loop=true;
        const S=window.ManagedMediaSource||window.MediaSource, s=new S(); v.src=URL.createObjectURL(s);
        s.addEventListener('sourceopen',async()=>{ try {
          const b=clips.map(([t])=>s.addSourceBuffer(t));
          for(let i=0;i<2;i++){ const d=clips[i][1], cuts=[0]; for(let o=0;o+8<=d.length;){ const n=((d[o]<<24)|(d[o+1]<<16)|(d[o+2]<<8)|d[o+3])>>>0; if(String.fromCharCode(...d.slice(o+4,o+8))==='moof') cuts.push(o); o+=n; } cuts.push(d.length);
            for(let k=0;k+1<cuts.length;k++) await new Promise((y,n)=>{ b[i].onupdateend=y; b[i].onerror=n; b[i].appendBuffer(d.slice(cuts[k],cuts[k+1])); }); }
          s.endOfStream(); await v.play();
        } catch(e){ window.fail=String(e); } });
        </script>
        """, baseURL: URL(string: "https://example.com/"))
        Task {
            try? await Task.sleep(for: .seconds(6))
            func js(_ code: String) async -> String { (try? await web.callAsyncJavaScript(code, contentWorld: .page)) as? String ?? "none" }
            print("CHECK prepare \(await js("return await window.__pitMix.prepare()"))")
            _ = await js("window.__pitMix.map({x:.65,y:.05,w:.32,ratio:.82,shade:.5,path:[[.1,.1],[.9,.1],[.9,.9],[.1,.9]],from:0,step:.5,count:60,cars:[{id:'1',name:'NOR',color:'#f80',star:true,at:Array.from({length:60},(_,i)=>[.1+i*.013,.1])}]}); window.__pitMix.focus(['1']); return ''")
            try? await Task.sleep(for: .seconds(2))
            print("CHECK start \(await js("return await window.__pitMix.start()"))")
            for i in 0..<34 { try? await Task.sleep(for: .seconds(1)); await say("\(i) state \(UIApplication.shared.applicationState.rawValue)") }
            print("CHECK stop \(await js("return window.__pitMix.stop()"))"); print("CHECK DONE"); exit(0)
        }
    }
    func say(_ label: String) async {
        let r = try? await web.callAsyncJavaScript("return window.__pitMix.look()", contentWorld: .page)
        print("CHECK \(label) \(r ?? "no answer")")
    }
}
setvbuf(stdout, nil, _IONBF, 0)
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(Launch.self))
