import Foundation

/// Draws the race and the map into one picture inside the video's own page, so iOS's small window can show both.
/// iOS pauses a page's video outside the app unless it's muted or is the one in the window. So the race plays muted
/// behind the scenes, and the drawn picture, carrying the sound, is the one in the window.
enum PipMix {
    static let script = """
    (() => {
      if(!['weellz.live','hakunamatata5.org'].includes(location.hostname)) return;
      const W=960, H=540, FPS=25;
      let out=null, canvas, g, ctx, dest, meter, active=false, was=false, timer=null, map=null, focus=[], nodes=[], planned=null, queue=0;
      const stats={draws:0,from:0,at:0,dark:0,looks:0,loud:0,resumed:0,error:''};
      const race = () => Array.from(document.querySelectorAll('video')).filter(v=>v!==out).sort((a,b)=>b.clientWidth-a.clientWidth)[0];

      function drawMap(t){
        if(!map) return;
        const x=map.x*W, y=map.y*H, w=map.w*W, h=w*map.ratio;
        g.save(); g.beginPath(); g.roundRect ? g.roundRect(x,y,w,h,18) : g.rect(x,y,w,h); g.fillStyle='rgba(0,0,0,'+map.shade+')'; g.fill(); g.clip();
        const px=p=>[x+p[0]*w,y+p[1]*h];
        g.lineJoin='round'; g.lineCap='round';
        for(const [width,color] of [[9,'#3A3A48'],[2,'rgba(255,255,255,.55)']]){
          g.beginPath(); map.path.forEach((p,i)=>{ const q=px(p); i?g.lineTo(q[0],q[1]):g.moveTo(q[0],q[1]); }); g.closePath();
          g.lineWidth=width; g.strokeStyle=color; g.stroke();
        }
        const k=(t-map.from)/map.step, i=Math.floor(k), f=k-i;
        if(i>=0 && i+1<map.count){
          const cars=map.cars.map(c=>{ const a=c.at[i], b=c.at[i+1]; return a&&b ? {c,on:focus.includes(c.id),p:px([a[0]+(b[0]-a[0])*f,a[1]+(b[1]-a[1])*f])} : null; }).filter(Boolean).sort((a,b)=>a.on-b.on);
          for(const {c,on,p} of cars){
            g.beginPath(); g.arc(p[0],p[1],on?10:7,0,7); g.fillStyle=c.color; g.fill();
            g.lineWidth=on?4:2; g.strokeStyle=on?'#fff':'rgba(0,0,0,.7)'; g.stroke();
            if(on||c.star){ g.font='bold 20px -apple-system'; const m=g.measureText(c.name).width; g.fillStyle='rgba(0,0,0,.7)'; g.fillRect(p[0]+11,p[1]-25,m+10,24); g.fillStyle='#fff'; g.fillText(c.name,p[0]+16,p[1]-6); }
          }
        }
        g.restore();
      }
      function draw(){
        const v=race();
        if(!v) return;
        try {
          g.fillStyle='#000'; g.fillRect(0,0,W,H);
          if(v.videoWidth){ const s=Math.min(W/v.videoWidth,H/v.videoHeight), w=v.videoWidth*s, h=v.videoHeight*s; g.drawImage(v,(W-w)/2,(H-h)/2,w,h); }
          if(active && ++stats.draws%FPS===0){
            const d=g.getImageData(W*0.3,H*0.4,40,40).data; let sum=0; for(let i=0;i<d.length;i+=16) sum+=d[i]+d[i+1]+d[i+2];
            stats.looks++; if(sum<200) stats.dark++;
            const b=new Float32Array(meter.fftSize); meter.getFloatTimeDomainData(b); if(b.some(x=>Math.abs(x)>0.002)) stats.loud++;
          }
          drawMap(v.currentTime);
        } catch(e) { stats.error=String(e).slice(0,80); }
      }

      // The race's own audio, a segment at a time, each with a little of the one before to avoid a click.
      const frames=b=>{ const at=[]; for(let i=0;i+7<b.length;){ const n=((b[i+3]&3)<<11)|(b[i+4]<<3)|(b[i+5]>>5); if(n<8) break; at.push(i); i+=n; } return at; };
      async function sound(){
        const v=race(), store=window.__pitStore;
        if(!active || !v || !store || queue>1 || v.paused) return;
        const t=v.currentTime;
        if(planned===null || planned<t-0.3 || planned>t+12){ planned=t; nodes.forEach(n=>{ try{n.stop();}catch{} }); nodes=[]; }
        if(planned>t+6) return;
        const list=store.chunks, c=list.find(x=>x.start<=planned+0.05 && x.end>planned+0.05);
        if(!c) return;
        queue++;
        try {
          const before=list.find(x=>Math.abs(x.end-c.start)<0.03);
          let bytes=c.aac, lead=0;
          if(before){
            const f=frames(before.aac), from=f[Math.max(0,f.length-4)], tail=before.aac.subarray(from);
            lead=Math.min(4,f.length)*(before.end-before.start)/f.length;
            bytes=new Uint8Array(tail.length+c.aac.length); bytes.set(tail); bytes.set(c.aac,tail.length);
          }
          const audio=await new Promise((y,n)=>{ const p=ctx.decodeAudioData(bytes.slice().buffer,y,n); p&&p.catch&&p.catch(n); });
          if(!active) return;
          const now=race().currentTime, begin=Math.max(planned,now+0.02), node=ctx.createBufferSource();
          node.buffer=audio; node.connect(dest); node.connect(meter);
          const offset=Math.max(0,begin-c.start+lead), length=c.end-begin;
          if(length>0){ node.start(ctx.currentTime+begin-now,offset,length); nodes.push(node); node.onended=()=>{ nodes=nodes.filter(x=>x!==node); }; }
          planned=c.end;
        } catch(e) { stats.error='sound '+(e&&e.name||e); planned=c.end; }
        finally { queue--; }
      }
      function keep(){
        const v=race();
        if(!active || !v) return;
        if(v.paused && !out.paused){ stats.resumed++; v.play().catch(()=>{}); }
        if(ctx.state!=='running') ctx.resume().catch(()=>{});
        sound();
      }
      let keeper=null;

      window.__pitMix = {
        // Done ahead of time, so the switch is instant when the app is left.
        async prepare(){
          if(out) return 'ready';
          if(!window.__pitEngine || !HTMLCanvasElement.prototype.captureStream) return 'unsupported';
          canvas=document.createElement('canvas'); canvas.width=W; canvas.height=H;
          g=canvas.getContext('2d',{willReadFrequently:true});
          ctx=new (window.AudioContext||window.webkitAudioContext)();
          dest=ctx.createMediaStreamDestination(); meter=ctx.createAnalyser();
          out=document.createElement('video'); out.id='pitmix'; out.muted=true; out.playsInline=true;
          out.style.cssText='position:fixed;right:0;bottom:0;width:4px;height:3px;pointer-events:none';
          document.body.appendChild(out);
          draw();
          const stream=canvas.captureStream(FPS);
          dest.stream.getAudioTracks().forEach(t=>stream.addTrack(t));
          out.srcObject=stream;
          out.addEventListener('pause',()=>{ if(active){ race()?.pause(); nodes.forEach(n=>{ try{n.stop();}catch{} }); planned=null; } });
          out.addEventListener('play',()=>{ if(active) race()?.play().catch(()=>{}); });
          out.addEventListener('webkitpresentationmodechanged',()=>{ if(active && stats.shown && out.webkitPresentationMode==='inline'){ const v=race(), early=performance.now()-stats.at<2500; window.__pitMix.stop(); if(early){ v?.play().catch(()=>{}); window.__pitTransport('pipOn',0); } else v?.pause(); } if(out.webkitPresentationMode==='picture-in-picture') stats.shown=true; });
          draw(); const warm=setInterval(draw,200); setTimeout(()=>clearInterval(warm),2000);
          await out.play().catch(e=>{ stats.error='play '+e.name; });
          return out.webkitSupportsPresentationMode && out.webkitSupportsPresentationMode('picture-in-picture') ? 'ready' : 'waiting';
        },
        async start(){
          const v=race();
          if(!out || !v || v.paused || v.playbackRate!==1 || !(window.__pitStore&&window.__pitStore.chunks.length)) return 'no';
          if(!out.webkitSupportsPresentationMode('picture-in-picture')) return 'no';
          was=v.muted; active=true; planned=null; window.__pitMixing=true; window.__pitMix.closed=false;
          Object.assign(stats,{draws:0,from:v.currentTime,at:performance.now(),dark:0,looks:0,loud:0,resumed:0,error:'',shown:false});
          // The window first: everything else can happen a moment later.
          out.webkitSetPresentationMode('picture-in-picture');
          ctx.resume().catch(()=>{});
          draw(); timer=setInterval(draw,1000/FPS); keeper=setInterval(keep,400);
          for(let i=0;i<8 && out.webkitPresentationMode!=='picture-in-picture';i++){ await new Promise(r=>setTimeout(r,45)); if(i===3) out.webkitSetPresentationMode('picture-in-picture'); }
          if(out.webkitPresentationMode!=='picture-in-picture'){ window.__pitMix.stop(); return 'no'; }
          v.muted=true; out.muted=was; if(out.paused) out.play().catch(()=>{});
          keep();
          return 'on';
        },
        stop(){
          if(!active) return '';
          const v=race();
          active=false; window.__pitMixing=false; clearInterval(timer); clearInterval(keeper);
          nodes.forEach(n=>{ try{n.stop();}catch{} }); nodes=[]; planned=null;
          const report={seconds:(performance.now()-stats.at)/1000,video:v?v.currentTime-stats.from:0,draws:stats.draws,dark:stats.dark,looks:stats.looks,loud:stats.loud,resumed:stats.resumed,error:stats.error};
          out.muted=true; if(v) v.muted=was;
          if(out.webkitPresentationMode==='picture-in-picture') out.webkitSetPresentationMode('inline');
          return JSON.stringify(report);
        },
        map(next){ map=next; },
        focus(ids){ focus=ids; },
        look(){ const v=race(), b=new Float32Array(meter?meter.fftSize:0); let p=0; if(meter){ meter.getFloatTimeDomainData(b); for(const s of b) p=Math.max(p,Math.abs(s)); } return JSON.stringify({...stats,video:+v.currentTime.toFixed(1),paused:v.paused,muted:v.muted,mode:out?out.webkitPresentationMode:'',out:out?!out.paused&&!out.muted:false,ctx:ctx?ctx.state:'',now:+p.toFixed(2)}); }
      };
    })();
    """
}
