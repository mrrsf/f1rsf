import Foundation

/// Keeps the race going in the system's small window when the app is left.
/// iOS can open the window and shut it again a tenth of a second later while the app is closing, and pauses the video.
/// So this keeps asking and keeps playing until the window has stayed open, then leaves it to the viewer.
enum LeaveScript {
    static let leave = """
    const wait=ms=>new Promise(r=>setTimeout(r,ms));
    const v=[...document.querySelectorAll('video')].filter(x=>x.id!=='pitmix'&&x.id!=='pitpeek').sort((a,b)=>b.clientWidth-a.clientWidth)[0];
    if(!v) return 'no video';
    const t0=performance.now(), now=()=>Math.round(performance.now()-t0), trail=[];
    const note=x=>{ if(trail.length<60) trail.push(now()+' '+x); };
    const open=()=>v.webkitPresentationMode==='picture-in-picture';
    const L=window.__pitLeave={on:true,asks:0,since:0,settled:false,closed:false,trail};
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
    return (open()?'window open':'window not open yet')+', '+(v.paused?'paused':'playing')+', asked '+L.asks;
    """

    static let back = """
    const r=window.__pitMix?window.__pitMix.stop():'', L=window.__pitLeave;
    const v=[...document.querySelectorAll('video')].filter(x=>x.id!=='pitmix'&&x.id!=='pitpeek').sort((a,b)=>b.clientWidth-a.clientWidth)[0];
    const trail=L?L.trail.slice():[];
    if(L&&L.end) L.end(); else if(L) L.on=false;
    // A late window can still open after coming back, so check more than once.
    const off=()=>{ if(!window.__pitLeave?.on && v && v.webkitPresentationMode==='picture-in-picture') v.webkitSetPresentationMode('inline'); };
    off(); setTimeout(off,350); setTimeout(off,1000);
    if(v && v.paused && !(L&&L.closed) && !(L&&L.settled)) v.play().catch(()=>{});
    trail.push('back, '+(v?(v.paused?'paused':'playing')+' '+v.webkitPresentationMode:''));
    return JSON.stringify({trail:trail.join(' | '),report:r});
    """
}
