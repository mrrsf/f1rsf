import Foundation

/// Keeps the race going in the system's small window when the app is left.
/// iOS can open the window and shut it again a tenth of a second later while the app is closing, and pauses the video.
/// So this keeps asking and keeps playing until the window has stayed open, then leaves it to the viewer.
enum LeaveScript {
    /// The page says "picture in picture" the moment it's asked. Only `enterpictureinpicture` means iOS really opened the window.
    private static let watch = """
    if(!window.__pitReal){
      const R=window.__pitReal={open:false,mine:false,log:[]};
      document.addEventListener('enterpictureinpicture',()=>{ R.open=true; R.say?.('REALLY OPEN'); },true);
      document.addEventListener('leavepictureinpicture',()=>{ R.open=false; R.mine=false; R.say?.('REALLY SHUT'); },true);
    }
    const R=window.__pitReal;
    """

    /// The button: opens the window while the app is still in front, when iOS allows it. It then stays until the viewer closes it.
    static let popOut = watch + """
    const wait=ms=>new Promise(r=>setTimeout(r,ms));
    const v=[...document.querySelectorAll('video')].filter(x=>x.id!=='pitmix'&&x.id!=='pitpeek').sort((a,b)=>b.clientWidth-a.clientWidth)[0];
    if(!v) return 'no video';
    if(R.open){ R.mine=false; v.webkitSetPresentationMode('inline'); return 'closing'; }
    if(!v.webkitSupportsPresentationMode?.('picture-in-picture')) return 'not supported';
    const before=v.webkitPresentationMode;
    if(before==='picture-in-picture'){ v.webkitSetPresentationMode('inline'); await wait(300); }
    R.mine=true;
    try { v.webkitSetPresentationMode('picture-in-picture'); } catch(e) { return 'error '+e.name; }
    for(let i=0;i<30 && !R.open;i++) await wait(100);
    if(v.paused) v.play().catch(()=>{});
    if(!R.open) R.mine=false;
    return (R.open?'really open':'did not open')+', was '+before+', now '+v.webkitPresentationMode+(v.paused?', paused':', playing');
    """

    static let after = """
    const v=[...document.querySelectorAll('video')].filter(x=>x.id!=='pitmix'&&x.id!=='pitpeek').sort((a,b)=>b.clientWidth-a.clientWidth)[0];
    return v?(v.webkitPresentationMode+(window.__pitReal?.open?', window really open':', no window')+(v.paused?', paused':', playing')):'no video';
    """

    static let leave = watch + """
    const wait=ms=>new Promise(r=>setTimeout(r,ms));
    const v=[...document.querySelectorAll('video')].filter(x=>x.id!=='pitmix'&&x.id!=='pitpeek').sort((a,b)=>b.clientWidth-a.clientWidth)[0];
    if(!v) return 'no video';
    const t0=performance.now(), now=()=>Math.round(performance.now()-t0), trail=[];
    const note=x=>{ if(trail.length<60) trail.push(now()+' '+x); };
    const open=()=>v.webkitPresentationMode==='picture-in-picture';
    const L=window.__pitLeave={on:true,asks:0,since:0,settled:false,closed:false,trail};
    R.say=note;
    if(R.open && R.mine){ L.on=false; return 'already in its own window'; }
    // The hidden search for the race start has its own video. Stop it.
    try { window.__pitPeekEnd&&window.__pitPeekEnd(); } catch {}
    if(mix && window.__pitMix){ note('map window'); if(await window.__pitMix.start()==='on') return 'map and video'; note('map window refused'); }
    const play=()=>{ if(L.on && !L.closed && v.paused){ note('play'); v.play().catch(e=>note('play refused '+e.name)); } };
    const ask=why=>{
      if(!L.on || L.closed || open() || L.asks>=20) return;
      L.asks++; note('ask, '+why);
      try { v.webkitSetPresentationMode('picture-in-picture'); } catch(e) { note('error '+e.name); }
    };
    L.check=why=>{ if(L.on && !L.closed){ ask(why); play(); if(open() && L.since && performance.now()-L.since>1500 && !v.paused) L.settled=true; } };
    const mode=()=>{
      note('mode '+v.webkitPresentationMode);
      if(open()){ L.since=performance.now(); setTimeout(play,20); return; }
      if(!L.on) return;
      // Shut after staying open: that's the viewer. Shut straight away: that's iOS, so ask again.
      if(L.settled) L.closed=true; else { L.since=0; setTimeout(()=>L.check('shut early'),30); }
    };
    const paused=()=>{ note('pause'); if(!L.settled) setTimeout(play,20); };
    v.addEventListener('webkitpresentationmodechanged',mode); v.addEventListener('pause',paused);
    L.end=()=>{ L.on=false; v.removeEventListener('webkitpresentationmodechanged',mode); v.removeEventListener('pause',paused); };
    note('left, paused '+v.paused+', mode '+v.webkitPresentationMode);
    if(open()){ v.webkitSetPresentationMode('inline'); await wait(40); }
    ask('leaving');
    for(const ms of [90,180,300,450,700,1000,1400,1900,2500,3300,4500,6000]) setTimeout(()=>L.check('not open'),ms);
    await wait(700);
    return (R.open?'window really open':open()?'asked, not confirmed':'window not open')+', '+(v.paused?'paused':'playing')+', asked '+L.asks;
    """

    static let back = """
    const r=window.__pitMix?window.__pitMix.stop():'', L=window.__pitLeave;
    const v=[...document.querySelectorAll('video')].filter(x=>x.id!=='pitmix'&&x.id!=='pitpeek').sort((a,b)=>b.clientWidth-a.clientWidth)[0];
    const trail=L?L.trail.slice():[];
    if(L&&L.end) L.end(); else if(L) L.on=false;
    const R=window.__pitReal, mine=()=>R&&R.open&&R.mine;
    // A late window can still open after coming back, so check more than once.
    const off=()=>{ if(!window.__pitLeave?.on && v && !mine() && v.webkitPresentationMode==='picture-in-picture'){ v.webkitSetPresentationMode('inline'); if(document.pictureInPictureElement) document.exitPictureInPicture?.().catch(()=>{}); } };
    off(); setTimeout(off,350); setTimeout(off,1000); setTimeout(off,1800);
    if(v && v.paused && !(L&&L.closed) && !(L&&L.settled)) v.play().catch(()=>{});
    trail.push('back, '+(v?(v.paused?'paused':'playing')+' '+v.webkitPresentationMode:''));
    return JSON.stringify({trail:trail.join(' | '),report:r});
    """
}
