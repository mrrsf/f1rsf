// Runs the page script against a pretend iPhone video. node Tests/LeaveScript/run.js
const fs=require('fs'),t=fs.readFileSync(__dirname+'/../../PitWall/Features/Watch/LeaveScript.swift','utf8').split('"""');
const F=Object.getPrototypeOf(async function(){}).constructor, leave=new F('mix',t[1]), back=new F(t[3]), wait=ms=>new Promise(r=>setTimeout(r,ms));
function phone(shuts,ignores=0){
  const h={}; const fire=e=>(h[e]||[]).slice().forEach(f=>f());
  const v={id:'',clientWidth:300,paused:false,webkitPresentationMode:'inline',asks:0,
    addEventListener:(e,f)=>(h[e]??=[]).push(f), removeEventListener:(e,f)=>h[e]=(h[e]||[]).filter(x=>x!==f),
    play(){ v.paused=false; return Promise.resolve(); }, pause(){ if(!v.paused){ v.paused=true; setTimeout(()=>fire('pause'),1); } },
    set(m){ if(v.webkitPresentationMode===m) return; v.webkitPresentationMode=m; setTimeout(()=>fire('webkitpresentationmodechanged'),1); },
    webkitSetPresentationMode(m){ if(m==='inline') return v.set(m); v.asks++; if(ignores-->0) return; v.set(m); if(shuts-->0) setTimeout(()=>{ v.set('inline'); v.pause(); },116); }};
  global.window={}; global.document={querySelectorAll:()=>[v]}; return v;
}
let bad=0; const ok=(n,c)=>{ console.log((c?'ok   ':'FAIL ')+n); if(!c) bad++; };
(async()=>{
  for(const [n,s,i] of [['opens first time',0,0],['shut once by iOS',1,0],['shut three times',3,0],['two asks ignored',0,2]]){
    const v=phone(s,i); await leave(false); await wait(2600);
    ok(n+': window open and playing', v.webkitPresentationMode==='picture-in-picture'&&!v.paused);
    await wait(1200); v.pause(); await wait(300); ok(n+': viewer can pause',v.paused); v.play();
    v.set('inline'); v.pause(); await wait(3000); ok(n+': viewer can close it',v.webkitPresentationMode==='inline'&&v.paused);
    await back();
  }
  let v=phone(0); await leave(false); await wait(200); await back(); await wait(1200); ok('back quickly: inline and playing',v.webkitPresentationMode==='inline'&&!v.paused);
  await leave(false); await wait(800); ok('straight out again',v.webkitPresentationMode==='picture-in-picture'&&!v.paused); await back();
  process.exit(bad?1:0);
})();
