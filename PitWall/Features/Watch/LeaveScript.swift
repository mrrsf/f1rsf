import Foundation

/// The race in iOS's own small window.
/// iOS refuses to open it once the app has started closing, and asking then jams the page's player. So it's only ever
/// asked for while Pit Wall is in front, and Pit Wall goes to the Home Screen once the window is really there.
enum LeaveScript {
    /// The page says "picture in picture" the moment it's asked. Only `enterpictureinpicture` means iOS really opened the window.
    private static let watch = """
    if(!window.__pitReal){
      const R=window.__pitReal={open:false,shutAt:0,log:[],from:performance.now()};
      const say=x=>{ if(R.log.length<40) R.log.push(Math.round(performance.now()-R.from)+' '+x); };
      const name=e=>e.target&&e.target.id==='pitmix'?'map ':'';
      document.addEventListener('enterpictureinpicture',e=>{ R.open=true; say(name(e)+'open'); },true);
      document.addEventListener('leavepictureinpicture',e=>{ if(R.open) R.shutAt=performance.now(); R.open=false; say(name(e)+'shut'); },true);
      document.addEventListener('pause',e=>{ if(e.target.id!=='pitpeek') say(name(e)+'pause'); },true);
      document.addEventListener('play',e=>{ if(e.target.id!=='pitpeek') say(name(e)+'play'); },true);
    }
    const R=window.__pitReal, wait=ms=>new Promise(r=>setTimeout(r,ms));
    const v=[...document.querySelectorAll('video')].filter(x=>x.id!=='pitmix'&&x.id!=='pitpeek').sort((a,b)=>b.clientWidth-a.clientWidth)[0];
    """

    static let open = watch + """
    if(!v) return 'no video';
    if(R.open) return 'video only';
    R.log=[]; R.from=performance.now(); R.shutAt=0; window.__pitLate=false;
    // The hidden search for the race start has its own video. Stop it.
    try { window.__pitPeekEnd&&window.__pitPeekEnd(); } catch {}
    let why='';
    if(mix && window.__pitMix){
      why=await window.__pitMix.start();
      if(why==='on') return 'map and video';
      why=', map: '+why;
    }
    if(window.__pitLate) return 'app closed first'+why;
    if(v.webkitPresentationMode==='picture-in-picture') return 'jammed'+why;
    if(!v.webkitSupportsPresentationMode?.('picture-in-picture')) return 'not supported'+why;
    try { v.webkitSetPresentationMode('picture-in-picture'); } catch(e) { return 'error '+e.name+why; }
    for(let i=0;i<36 && !R.open;i++) await wait(50);
    if(R.open){ if(v.paused) v.play().catch(()=>{}); return 'video only'+why; }
    if(v.webkitPresentationMode==='picture-in-picture') v.webkitSetPresentationMode('inline');
    return 'refused'+why;
    """

    /// Back in the app: the race returns to the player. It carries on unless he closed or paused the window himself.
    static let back = watch + """
    const wasOpen=R.open;
    const report=window.__pitMix?window.__pitMix.stop():'';
    const paused=!!v&&v.paused, closed=R.shutAt>0 && performance.now()-R.shutAt>2000;
    const off=()=>{ if(v && v.webkitPresentationMode==='picture-in-picture') v.webkitSetPresentationMode('inline'); };
    off(); setTimeout(off,400);
    // iOS pauses the video as its window shuts. Closing it to come back isn't him pausing it.
    if(!closed && !(paused&&wasOpen)) for(const ms of [60,500]) setTimeout(()=>{ if(v&&v.paused) v.play().catch(()=>{}); },ms);
    return JSON.stringify({trail:R.log.join(' | ')+' | back, '+(paused?'paused':'playing'),report});
    """

    static let after = watch + """
    if(!v) return 'no video';
    return (v.webkitPresentationMode==='picture-in-picture'&&!R.open?'jammed':v.webkitPresentationMode)+(v.paused?', paused':', playing');
    """
}
