import UIKit
import WebKit

// Plays a clip through WebKit's managed media source with Pit Wall's scripts and checks the captured sound.
// The clip's tone rises by 200 Hz every 2 seconds, from 300 Hz.
final class Launch: UIResponder, UIApplicationDelegate {}

@objc(Check) final class Check: UIResponder, UIWindowSceneDelegate, WKScriptMessageHandler {
    var window: UIWindow?
    var web: WKWebView!
    var pcm = Data()
    var notes: [String] = []

    func file(_ name: String) -> Data { try! Data(contentsOf: Bundle.main.bundleURL.appendingPathComponent(name)) }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        print("CHECK started")
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        for source in [PlayerAudio.engineScript, PlayerAudio.script] {
            config.userContentController.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        config.userContentController.add(self, name: "pitAudio")
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: config)
        let root = UIViewController()
        root.view = web
        window = UIWindow(windowScene: scene)
        window?.rootViewController = root
        window?.makeKeyAndVisible()
        let html = """
        <video playsinline style="width:300px;height:170px"></video><script>
        const bytes=t=>Uint8Array.from(atob(t),c=>c.charCodeAt(0));
        const clips=[['video/mp4;codecs=avc1.42c00d',bytes('\(file("v.mp4").base64EncodedString())')],['audio/mp4;codecs=mp4a.40.2',bytes('\(file("a.mp4").base64EncodedString())')]];
        const v=document.querySelector('video'); v.disableRemotePlayback=true;
        const S=window.ManagedMediaSource||window.MediaSource, m=new S();
        v.src=URL.createObjectURL(m);
        m.addEventListener('sourceopen',async()=>{ try {
          const buffers=clips.map(([type])=>m.addSourceBuffer(type));
          for(let i=0;i<2;i++){
            // Split at each moof, as a player would.
            const b=clips[i][1], cuts=[0];
            for(let o=0;o+8<=b.length;){ const n=((b[o]<<24)|(b[o+1]<<16)|(b[o+2]<<8)|b[o+3])>>>0; if(String.fromCharCode(...b.slice(o+4,o+8))==='moof') cuts.push(o); o+=n; }
            cuts.push(b.length);
            for(let k=0;k+1<cuts.length;k++) await new Promise((yes,no)=>{ buffers[i].onupdateend=yes; buffers[i].onerror=no; buffers[i].appendBuffer(b.slice(cuts[k],cuts[k+1])); });
          }
          m.endOfStream(); await v.play();
        } catch(e) { window.failure=String(e); } });
        </script>
        """
        web.loadHTMLString(html, baseURL: URL(string: "https://weellz.live/"))
        Task { await run() }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if let text = body["pcm"] as? String, let data = Data(base64Encoded: text) { pcm.append(data) }
        else { notes.append("\(body)") }
    }

    func run() async {
        var answer = ""
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(500))
            answer = (try? await web.callAsyncJavaScript("return await window.__pitAudio(true)", contentWorld: .page)) as? String ?? "no answer"
            if answer.hasPrefix("on") { break }
        }
        try? await Task.sleep(for: .seconds(11))
        let state = try? await web.callAsyncJavaScript("const v=document.querySelector('video');return JSON.stringify({managed:!!window.ManagedMediaSource,t:v.currentTime,ready:v.readyState,paused:v.paused,failure:window.failure||'',store:[__pitStore.chunks.length,__pitStore.buffers,__pitStore.error],still:__pitFrame().length})", contentWorld: .page)
        print("CHECK answer \(answer) state \(state ?? "none") notes \(notes)")
        let samples = pcm.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        // Tone in each half second, from zero crossings.
        var tones: [Int] = []
        for start in stride(from: 0, to: samples.count - 8000, by: 8000) {
            let part = samples[start..<(start + 8000)]
            tones.append(2 * zip(part, part.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count)
        }
        print("CHECK seconds \(Double(samples.count) / 16000) tones \(tones)")
        let good = tones.filter { tone in (0..<12).contains { abs(tone - (300 + 200 * $0)) <= 12 } }.count
        let passed = samples.count > 8 * 16000 && samples.count < 14 * 16000 && good * 10 >= tones.count * 6 && Set(tones).count > 3
        print(passed ? "CHECK PASSED" : "CHECK FAILED")
        exit(passed ? 0 : 1)
    }
}
setvbuf(stdout, nil, _IONBF, 0)
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(Launch.self))
