import AVFoundation
import MediaToolbox
import WebKit

/// Copies the sound a player is already making, so names can be recognised without the microphone.
/// The sound itself still plays normally. Nothing is stored.
enum PlayerAudio {
    static let engineHosts: Set<String> = ["weellz.live", "hakunamatata5.org"]

    /// iPhone pages normally hand streams to Apple's player, which hides sound and picture from the app.
    /// This makes the page use its own bundled engine (hls.js) and copies the audio it feeds to the video.
    /// Web Audio can't be used for that: iOS plays the sound but gives Web Audio silence.
    /// Must run before the page's scripts. Peer connections are off so the engine can't share video with other viewers.
    static let engineScript = """
    (() => {
      if(!['weellz.live','hakunamatata5.org'].includes(location.hostname)) return;
      for(const k of ['RTCPeerConnection','webkitRTCPeerConnection','RTCDataChannel']) {
        try { Object.defineProperty(window,k,{value:undefined,configurable:false,writable:false}); } catch {}
      }
      const Source=window.ManagedMediaSource||window.MediaSource;
      if(!Source) return;
      const original=HTMLMediaElement.prototype.canPlayType;
      HTMLMediaElement.prototype.canPlayType=function(type){ return /mpegurl/i.test(type) ? '' : original.call(this,type); };
      if(!window.MediaSource) window.MediaSource=window.ManagedMediaSource;
      if(!window.SourceBuffer && window.ManagedSourceBuffer) window.SourceBuffer=window.ManagedSourceBuffer;

      const LIMIT=40e6;
      const store=window.__pitStore={chunks:[],bytes:0,buffers:0,error:''};
      const u32=(b,o)=>((b[o]<<24)|(b[o+1]<<16)|(b[o+2]<<8)|b[o+3])>>>0;
      const name=(b,o)=>String.fromCharCode(b[o],b[o+1],b[o+2],b[o+3]);
      function* boxes(b,from,to){
        let o=from;
        while(o+8<=to){
          let size=u32(b,o), head=8;
          if(size===1){ if(o+16>to) return; size=u32(b,o+8)*4294967296+u32(b,o+12); head=16; }
          else if(size===0) size=to-o;
          if(size<head) return;
          yield {type:name(b,o+4),start:o,body:o+head,end:o+size};
          o+=size;
        }
      }
      const child=(b,box,type)=>{ for(const x of boxes(b,box.body,Math.min(box.end,b.length))) if(x.type===type) return x; };
      const path=(b,box,...types)=>types.reduce((at,type)=>at&&child(b,at,type),box);
      function readInit(b,moov){
        for(const trak of boxes(b,moov.body,moov.end)){
          if(trak.type!=='trak') continue;
          const mdia=child(b,trak,'mdia'), hdlr=mdia&&child(b,mdia,'hdlr');
          if(!hdlr || name(b,hdlr.body+8)!=='soun') continue;
          const tkhd=child(b,trak,'tkhd'), mdhd=child(b,mdia,'mdhd'), stsd=path(b,mdia,'minf','stbl','stsd');
          if(!tkhd || !mdhd || !stsd) continue;
          const id=u32(b,tkhd.body+(b[tkhd.body]===1?20:12)), scale=u32(b,mdhd.body+(b[mdhd.body]===1?20:12));
          // The decoder settings sit in the esds box: tag 4 (object 0x40), then tag 5.
          let config=null;
          for(let i=stsd.body;i+4<stsd.end;i++){
            if(name(b,i)!=='esds') continue;
            for(let j=i+8;j<stsd.end-2;j++){
              if(b[j]!==5) continue;
              let k=j+1,len=0,n=0;
              do { len=(len<<7)|(b[k]&127); n++; } while(b[k++]&128 && n<4);
              if(len>=2 && len<=16 && k+len<=stsd.end){ config=b.slice(k,k+len); break; }
            }
            break;
          }
          if(!config) return null;
          const rate=((config[0]&7)<<1)|(config[1]>>7), channels=(config[1]>>3)&15;
          if(rate>12) return null;
          let size=0;
          const mvex=child(b,moov,'mvex');
          if(mvex) for(const trex of boxes(b,mvex.body,mvex.end)) if(trex.type==='trex' && u32(b,trex.body+4)===id) size=u32(b,trex.body+16);
          return {id,scale,rate,channels,size};
        }
        return null;
      }
      // Plain AAC frames with a small header each, which every decoder accepts.
      function readFragment(b,moof,track,offset){
        for(const traf of boxes(b,moof.body,moof.end)){
          if(traf.type!=='traf') continue;
          const tfhd=child(b,traf,'tfhd'), tfdt=child(b,traf,'tfdt');
          if(!tfhd || !tfdt || u32(b,tfhd.body+4)!==track.id) continue;
          const flags=u32(b,tfhd.body)&0xffffff;
          let p=tfhd.body+8, base=moof.start, size=track.size;
          if(flags&1){ base=u32(b,p)*4294967296+u32(b,p+4)-(b.origin||0); p+=8; }
          if(flags&2) p+=4;
          if(flags&8) p+=4;
          if(flags&16) size=u32(b,p);
          const time=b[tfdt.body]===1 ? u32(b,tfdt.body+4)*4294967296+u32(b,tfdt.body+8) : u32(b,tfdt.body+4);
          const frames=[]; let total=0, next=null;
          for(const trun of boxes(b,traf.body,traf.end)){
            if(trun.type!=='trun') continue;
            const f=u32(b,trun.body)&0xffffff, count=u32(b,trun.body+4);
            let q=trun.body+8, at=next===null?moof.end+8:next;
            if(f&1){ at=base+(u32(b,q)|0); q+=4; }
            if(f&4) q+=4;
            for(let i=0;i<count;i++){
              let n=size;
              if(f&0x100) q+=4;
              if(f&0x200){ n=u32(b,q); q+=4; }
              if(f&0x400) q+=4;
              if(f&0x800) q+=4;
              if(at+n>b.length) return;
              if(n>0 && n<8180){ frames.push([at,n]); total+=n+7; }
              at+=n;
            }
            next=at;
          }
          if(!frames.length) return;
          const out=new Uint8Array(total); let o=0;
          for(const [at,n] of frames){
            const len=n+7;
            out[o]=0xff; out[o+1]=0xf1;
            out[o+2]=0x40|(track.rate<<2)|(track.channels>>2);
            out[o+3]=((track.channels&3)<<6)|(len>>11);
            out[o+4]=(len>>3)&255; out[o+5]=((len&7)<<5)|31; out[o+6]=0xfc;
            out.set(b.subarray(at,at+n),o+7); o+=len;
          }
          const start=time/track.scale+offset;
          const hz=[96000,88200,64000,48000,44100,32000,24000,22050,16000,12000,11025,8000,7350][track.rate];
          keep({start,end:start+frames.length*1024/hz,aac:out});
          return;
        }
      }
      function keep(chunk){
        const list=store.chunks, old=list.findIndex(c=>Math.abs(c.start-chunk.start)<0.02);
        if(old>=0){ store.bytes-=list[old].aac.length; list.splice(old,1); }
        list.push(chunk); store.bytes+=chunk.aac.length;
        const now=document.querySelector('video')?.currentTime||0;
        while(store.bytes>LIMIT && list.length>1){
          let far=0;
          for(let i=1;i<list.length;i++) if(Math.abs(list[i].start-now)>Math.abs(list[far].start-now)) far=i;
          store.bytes-=list[far].aac.length; list.splice(far,1);
        }
      }
      function watch(buffer){
        store.buffers++;
        const append=buffer.appendBuffer;
        let track=null, rest=null;
        buffer.appendBuffer=function(data){
          try {
            let b=data instanceof ArrayBuffer ? new Uint8Array(data) : new Uint8Array(data.buffer,data.byteOffset,data.byteLength);
            if(rest && !['ftyp','styp','moov','moof','sidx','emsg','prft'].includes(name(b,4))){
              const joined=new Uint8Array(rest.length+b.length); joined.set(rest); joined.set(b,rest.length); b=joined;
            }
            rest=null;
            const top=[...boxes(b,0,b.length)];
            for(let i=0;i<top.length;i++){
              const box=top[i];
              if(box.type==='moov') track=readInit(b,box);
              else if(box.type==='moof' && track){
                const data=top.slice(i+1).find(x=>x.type==='mdat'||x.type==='moof');
                if(!data || data.type==='moof' || data.end>b.length){ if(b.length<8e6) rest=b.slice(box.start); break; }
                readFragment(b,box,track,buffer.timestampOffset||0);
              }
            }
          } catch(e) { store.error=String(e&&e.message||e).slice(0,80); }
          return append.call(this,data);
        };
      }
      let proto=Source.prototype;
      while(proto && !Object.prototype.hasOwnProperty.call(proto,'addSourceBuffer')) proto=Object.getPrototypeOf(proto);
      if(!proto) return;
      const add=proto.addSourceBuffer;
      proto.addSourceBuffer=function(type){
        const buffer=add.call(this,type);
        try { if(/mp4a|^audio/i.test(type) && !window.__pitProbing) watch(buffer); } catch(e) { store.error=String(e).slice(0,80); }
        return buffer;
      };
      window.__pitEngine=true;
    })();
    """

    /// Decodes the copied audio around the playback position and sends it to the app as 16 kHz mono.
    /// The video's own sound is never touched.
    static let script = """
    (() => {
      if(!['weellz.live','ok.ru','hakunamatata5.org','vidsonic.net'].includes(location.hostname)) return;
      const video = () => {
        const root = document.querySelector('.shadow-root-container')?.shadowRoot || document;
        return Array.from(root.querySelectorAll('video')).sort((a,b)=>b.clientWidth-a.clientWidth)[0];
      };
      const post = m => window.webkit.messageHandlers.pitAudio.postMessage(m);
      const RATE=16000, LEAD=0.6;
      let on=false, cursor=null, lastTime=0, heard=false, quiet=0, told=false, busy=0, failures=0, reported='';
      const report = text => { if(text!==reported){ reported=text; post({problem:text}); } };
      let decoder=null;
      function decode(bytes){
        if(!decoder){
          const C=window.OfflineAudioContext||window.webkitOfflineAudioContext;
          try { decoder=new C(1,1,RATE); } catch { decoder=new C(1,1,48000); }
        }
        return new Promise((yes,no)=>{ const p=decoder.decodeAudioData(bytes.slice().buffer,yes,no); if(p&&p.catch) p.catch(no); });
      }
      function mono(audio){
        const a=audio.getChannelData(0), b=audio.numberOfChannels>1 ? audio.getChannelData(1) : null;
        const step=audio.sampleRate/RATE, n=Math.floor(audio.length/step), out=new Int16Array(n);
        for(let i=0;i<n;i++){
          const from=Math.floor(i*step), to=Math.max(from+1,Math.floor((i+1)*step));
          let sum=0; for(let j=from;j<to;j++) sum+=b ? (a[j]+b[j])/2 : a[j];
          out[i]=Math.max(-1,Math.min(1,sum/(to-from)))*32767;
        }
        return out;
      }
      function prepare(t){
        for(const c of window.__pitStore.chunks){
          if(c.end<t-20 || c.start>t+40){ c.pcm=null; continue; }
          if(c.pcm || c.busy || c.bad || c.end<t-1 || c.start>t+12 || busy>=2) continue;
          c.busy=true; busy++;
          decode(c.aac).then(a=>{ c.pcm=mono(a); failures=0; })
            .catch(e=>{ c.bad=true; if(++failures===3) report('decode '+(e&&e.name||'failed')); })
            .then(()=>{ c.busy=false; busy--; });
        }
      }
      function send(pcm){
        let peak=0;
        for(let i=0;i<pcm.length;i+=3) peak=Math.max(peak,Math.abs(pcm[i]));
        if(peak>16){ if(!heard){ heard=true; post({quiet:false}); } quiet=0; }
        else if(!heard){ quiet+=pcm.length/RATE; if(quiet>8 && !told){ told=true; post({quiet:true}); } }
        const bytes=new Uint8Array(pcm.buffer,pcm.byteOffset,pcm.byteLength); let text='';
        for(let i=0;i<bytes.length;i+=8192) text+=String.fromCharCode.apply(null,bytes.subarray(i,i+8192));
        post({pcm:btoa(text)});
      }
      function pump(){
        const v=video();
        if(!on || !v || !window.__pitStore) return;
        const t=v.currentTime;
        prepare(t);
        if(v.paused || v.seeking || v.readyState<3) return;
        if(cursor===null || Math.abs(t-lastTime)>3 || cursor<t-3 || cursor>t+3) cursor=t;
        lastTime=t;
        const goal=t+LEAD;
        for(let guard=0; guard<8 && cursor<goal-0.05; guard++){
          const c=window.__pitStore.chunks.find(x=>x.start<=cursor+0.03 && x.end>cursor+0.03);
          if(!c){
            const next=window.__pitStore.chunks.filter(x=>x.start>cursor && x.start<goal).sort((a,b)=>a.start-b.start)[0];
            if(!next) break;
            cursor=next.start; continue;
          }
          if(c.bad){ cursor=c.end; continue; }
          if(!c.pcm) break;
          const from=Math.max(0,Math.round((cursor-c.start)*RATE)), to=Math.min(c.pcm.length,Math.round((goal-c.start)*RATE));
          if(to>from) send(c.pcm.slice(from,to));
          cursor=to>=c.pcm.length ? c.end : c.start+to/RATE;
        }
      }
      setInterval(pump,250);
      window.__pitAudio = async want => {
        if(!want){ on=false; return 'off'; }
        const v=video();
        if(!v || v.readyState<3 || v.paused) return on ? 'on' : 'waiting';
        if(!window.__pitEngine) return 'needs:engine';
        if(!(v.currentSrc||'').startsWith('blob:') && !v.srcObject) return 'blocked:native';
        const s=window.__pitStore;
        if(!s.chunks.length) return s.error ? 'blocked:'+s.error : 'waiting:'+s.buffers+' audio tracks';
        if(!on){ on=true; cursor=null; heard=false; quiet=0; told=false; }
        return 'on:'+s.chunks.length+' chunks';
      };
      // A tiny muted second copy at the lowest quality, used only to read the lap counter elsewhere in the race.
      let peek=null, peeker=null;
      const until=async(test,ms)=>{ for(let i=0;i<ms/50 && !test();i++) await new Promise(r=>setTimeout(r,50)); return test(); };
      window.__pitPeek = async t => {
        if(window.__pitReal?.open) return 'busy';
        if(!peek){
          let url; try { url=window.jwplayer().getPlaylistItem().file; } catch {}
          if(!url || !window.Hls) return 'none';
          peek=document.createElement('video'); peek.id='pitpeek';
          peek.muted=true; peek.playsInline=true; peek.disableRemotePlayback=true;
          peek.style.cssText='position:fixed;left:0;bottom:0;width:2px;height:2px;pointer-events:none';
          document.body.appendChild(peek);
          peeker=new window.Hls({maxBufferLength:2,maxMaxBufferLength:4,backBufferLength:0,startPosition:t,enableWorker:false,startLevel:0,autoLevelCapping:0});
          window.__pitProbing=true;
          const done=()=>{ window.__pitProbing=false; };
          peeker.on(window.Hls.Events.BUFFER_CREATED,done); setTimeout(done,8000);
          peeker.on(window.Hls.Events.MANIFEST_PARSED,()=>{
            let low=0; peeker.levels.forEach((l,i)=>{ if((l.height||9999)<(peeker.levels[low].height||9999)) low=i; });
            peeker.autoLevelCapping=low; peeker.currentLevel=low;
          });
          peeker.loadSource(url); peeker.attachMedia(peek);
          if(!(await until(()=>peek.readyState>=1,12000))) return 'none';
        }
        // The viewer's own video comes first: wait until it has some in hand, and give up if it's struggling.
        const spare=()=>{ const m=video(); if(!m) return 0; for(let i=0;i<m.buffered.length;i++) if(m.buffered.start(i)<=m.currentTime+0.3 && m.buffered.end(i)>m.currentTime) return m.buffered.end(i)-m.currentTime; return 0; };
        if(!(await until(()=>spare()>6 || video()?.paused,6000)) && spare()<2) return 'busy';
        const v=peek;
        v.currentTime=t;
        await new Promise(r=>setTimeout(r,60));
        if(!(await until(()=>!v.seeking && v.readyState>=2,6000))) return '';
        const c=document.createElement('canvas'); c.width=900; c.height=450;
        try { c.getContext('2d').drawImage(v,0,0,v.videoWidth*0.3,v.videoHeight*0.267,0,0,900,450); return c.toDataURL('image/jpeg',0.85).split(',')[1]||''; } catch { return ''; }
      };
      window.__pitPeekEnd = () => { try { peeker&&peeker.destroy(); } catch {} if(peek) peek.remove(); peek=null; peeker=null; window.__pitProbing=false; };
      // A still for reading captions. Only the page's own engine allows it.
      window.__pitFrame = () => {
        const v=video();
        if(!v || v.readyState<2 || !(v.currentSrc||'').startsWith('blob:') || !v.videoWidth) return '';
        const w=Math.min(1280,v.videoWidth), h=Math.round(w*v.videoHeight/v.videoWidth);
        const c=window.__pitCanvas||(window.__pitCanvas=document.createElement('canvas'));
        if(c.width!==w||c.height!==h){ c.width=w; c.height=h; }
        try { c.getContext('2d').drawImage(v,0,0,w,h); return c.toDataURL('image/jpeg',0.8).split(',')[1]||''; } catch { return ''; }
      };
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
