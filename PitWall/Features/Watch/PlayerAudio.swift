import AVFoundation
import MediaToolbox
import WebKit

/// Copies the sound a player is already making, so names can be recognised without the microphone.
/// The sound itself still plays normally. Nothing is stored.
enum PlayerAudio {
    /// iPhone pages normally hand streams to Apple's player, which hides sound and picture from the app.
    /// This makes the page use its own bundled engine (hls.js) instead. It must run before the page's scripts.
    /// Peer connections are switched off so that engine can never share video with other viewers.
    static let engineScript = """
    (() => {
      if(location.hostname!=='weellz.live') return;
      for(const k of ['RTCPeerConnection','webkitRTCPeerConnection','RTCDataChannel']) {
        try { Object.defineProperty(window,k,{value:undefined,configurable:false,writable:false}); } catch {}
      }
      if(!window.MediaSource && !window.ManagedMediaSource) return;
      const original=HTMLMediaElement.prototype.canPlayType;
      HTMLMediaElement.prototype.canPlayType=function(type){ return /mpegurl/i.test(type) ? '' : original.call(this,type); };
      if(!window.MediaSource) window.MediaSource=window.ManagedMediaSource;
      if(!window.SourceBuffer && window.ManagedSourceBuffer) window.SourceBuffer=window.ManagedSourceBuffer;
      window.__pitEngine=true;
    })();
    """

    /// Runs inside the video's own frame. Routing the sound can't be undone on a page, so anything known
    /// not to work is refused first.
    static let script = """
    (() => {
      if(!['weellz.live','ok.ru','hakunamatata5.org','vidsonic.net'].includes(location.hostname)) return;
      const video = () => {
        const root = document.querySelector('.shadow-root-container')?.shadowRoot || document;
        return Array.from(root.querySelectorAll('video')).sort((a,b)=>b.clientWidth-a.clientWidth)[0];
      };
      const post = m => window.webkit.messageHandlers.pitAudio.postMessage(m);
      let ctx, proc, on=false, current=null, heard=false, quiet=0, told=false;
      let acc=0, count=0, phase=0, out=new Int16Array(4000), filled=0;
      const wake = async () => {
        if(ctx.state!=='running') await Promise.race([ctx.resume().catch(()=>{}), new Promise(r=>setTimeout(r,1500))]);
        return ctx.state==='running';
      };
      function send(){
        const bytes=new Uint8Array(out.buffer,0,filled*2);
        post({pcm:btoa(String.fromCharCode.apply(null,bytes))});
        filled=0;
      }
      function process(e){
        const v=current, input=e.inputBuffer;
        if(!v || v.paused || v.seeking || v.readyState<3) return;
        const chans=[];
        for(let c=0;c<Math.min(2,input.numberOfChannels);c++) chans.push(input.getChannelData(c));
        let peak=0;
        const step=16000/input.sampleRate;
        for(let i=0;i<input.length;i++){
          let x=chans[0][i];
          if(chans[1]) x=(x+chans[1][i])/2;
          const a=Math.abs(x); if(a>peak) peak=a;
          acc+=x; count++; phase+=step;
          if(phase>=1){
            phase-=1;
            if(on){ out[filled++]=Math.max(-1,Math.min(1,acc/count))*32767; if(filled===out.length) send(); }
            acc=0; count=0;
          }
        }
        if(peak>0.0005){ if(!heard) post({quiet:false}); heard=true; }
        else if(!heard && !v.muted && v.volume>0){
          quiet+=input.duration;
          if(quiet>8 && !told){ told=true; post({quiet:true}); }
        }
      }
      window.__pitAudio = async want => {
        on=want;
        if(!want){ filled=0; return 'off'; }
        const v=video();
        if(!v || v.readyState<3 || v.paused) return 'waiting';
        if(v===current) return (await wake()) ? 'on' : 'waiting';
        const src=v.currentSrc||'';
        const buffered=!!v.srcObject || src.startsWith('blob:');
        const hls=src.toLowerCase().includes('.m3u8');
        if(!buffered && (hls || location.hostname==='weellz.live')) return window.__pitEngine ? 'blocked:native' : 'needs:engine';
        if(!buffered){
          let same=false; try{ same=new URL(src).origin===location.origin; }catch{}
          if(!same && v.crossOrigin===null) return 'blocked:file';
        }
        try {
          ctx=ctx||new (window.AudioContext||window.webkitAudioContext)();
          if(!(await wake())) return 'asleep';
          const node=ctx.createMediaElementSource(v);
          node.connect(ctx.destination);
          if(!proc){
            proc=ctx.createScriptProcessor(4096,2,1);
            proc.onaudioprocess=process;
            proc.connect(ctx.destination);
          }
          node.connect(proc);
          current=v; heard=false; quiet=0; told=false;
          return 'on:'+(buffered?'buffered':'file');
        } catch(e) { return 'blocked:'+(e.name||'error'); }
      };
      // A still for reading captions. Only the page's own engine allows it.
      window.__pitFrame = () => {
        const v=video();
        if(!v || v.readyState<2 || !(v.currentSrc||'').startsWith('blob:') || !v.videoWidth) return '';
        const w=Math.min(1280,v.videoWidth), h=Math.round(w*v.videoHeight/v.videoWidth);
        const c=window.__pitCanvas||(window.__pitCanvas=document.createElement('canvas'));
        if(c.width!==w||c.height!==h){ c.width=w; c.height=h; }
        try { c.getContext('2d').drawImage(v,0,0,w,h); return c.toDataURL('image/jpeg',0.8).split(',')[1]||''; } catch { return ''; }
      };
      // A call or a trip out of the app can suspend the sound. Bring it back.
      setInterval(()=>{ if(ctx && current && !current.paused && ctx.state!=='running') ctx.resume().catch(()=>{}); },1000);
    })();
    """

    /// 16 kHz mono samples sent by the page.
    static func buffer(_ base64: String) -> AVAudioPCMBuffer? {
        guard base64.count < 100_000, let data = Data(base64Encoded: base64), data.count >= 2,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(data.count / 2)),
              let samples = buffer.floatChannelData?[0] else { return nil }
        let frames = data.count / 2
        data.withUnsafeBytes { raw in
            for i in 0..<frames { samples[i] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768 }
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        return buffer
    }

    /// Only ordinary video files expose their sound this way. iOS gives no access to streamed (HLS) playback.
    @MainActor static func attach(to item: AVPlayerItem, sink: AudioSink) async -> Bool {
        guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first else { return false }
        guard let tap = makeTap(sink) else { return false }
        let input = AVMutableAudioMixInputParameters(track: track)
        input.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [input]
        item.audioMix = mix
        return true
    }

    private final class TapState {
        let sink: AudioSink
        var rate = 0.0
        var usable = false
        init(_ sink: AudioSink) { self.sink = sink }
    }

    nonisolated private static func makeTap(_ sink: AudioSink) -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(TapState(sink)).toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, _, format in
                let state = Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let f = format.pointee
                state.rate = f.mSampleRate
                state.usable = f.mFormatFlags & kAudioFormatFlagIsFloat != 0 && f.mBitsPerChannel == 32
            },
            unprepare: { _ in },
            process: { tap, frames, _, list, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, list, flagsOut, nil, framesOut) == noErr else { return }
                let state = Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let count = framesOut.pointee
                let channels = UnsafeMutableAudioBufferListPointer(list)
                guard state.usable, count > 0, let first = channels.first, let data = first.mData,
                      let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: state.rate, channels: 1, interleaved: false),
                      let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
                      let out = copy.floatChannelData?[0] else { return }
                let stride = Int(max(1, first.mNumberChannels))
                let left = data.assumingMemoryBound(to: Float.self)
                for i in 0..<count { out[i] = left[i * stride] }
                copy.frameLength = AVAudioFrameCount(count)
                state.sink.append(copy)
            })
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        return status == noErr ? tap : nil
    }
}
