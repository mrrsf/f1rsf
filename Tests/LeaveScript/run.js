// Runs the page scripts against a pretend iPhone page. node Tests/LeaveScript/run.js
const fs=require('fs'),t=fs.readFileSync(__dirname+'/../../PitWall/Features/Watch/LeaveScript.swift','utf8').split('"""');
const F=Object.getPrototypeOf(async function(){}).constructor, wait=ms=>new Promise(r=>setTimeout(r,ms));
const open=new F('mix',t[1]+t[3]), back=new F(t[1]+t[5]), after=new F(t[1]+t[7]);
function page({refuse=false,map=null}={}){
  const d={}, fire=(e,x)=>(d[e]||[]).forEach(f=>f({target:x}));
  const v={id:'',clientWidth:300,paused:false,webkitPresentationMode:'inline',shown:false,asks:0,webkitSupportsPresentationMode:()=>true,
    play(){ if(v.paused){ v.paused=false; fire('play',v); } return Promise.resolve(); }, pause(){ if(!v.paused){ v.paused=true; fire('pause',v); } },
    webkitSetPresentationMode(m){ if(m===v.webkitPresentationMode) return; v.webkitPresentationMode=m; if(m!=='inline') v.asks++;
      if(m==='inline'){ if(v.shown){ v.shown=false; fire('leavepictureinpicture',v); setTimeout(()=>v.pause(),20); } }
      else setTimeout(()=>{ if(refuse) v.webkitPresentationMode='inline'; else { v.shown=true; fire('enterpictureinpicture',v); } },150); }};
  global.window=map?{__pitMix:{start:async()=>map,stop:()=>'{}'}}:{}; global.document={querySelectorAll:()=>[v],addEventListener:(e,f)=>(d[e]??=[]).push(f)};
  return v;
}
let bad=0; const ok=(n,c)=>{ console.log((c?'ok   ':'FAIL ')+n); if(!c) bad++; };
(async()=>{
  let v=page(), a=await open(false); ok('opens and waits for the real window',a==='video only'&&v.shown);
  await back(); await wait(700); ok('coming back: in the player and playing',!v.shown&&!v.paused&&(await after())==='inline, playing');
  for(let i=0;i<5;i++){ a=await open(false); if(a!=='video only'||!v.shown) break; await back(); await wait(700); } ok('works five more times',a==='video only'&&!v.paused&&v.asks===6);
  await open(false); v.pause(); await back(); await wait(700); ok('paused in the window stays paused',v.paused);
  v=page(); await open(false); v.webkitSetPresentationMode('inline'); await wait(2200); await back(); await wait(700); ok('closed by him stays paused',v.paused);
  v=page({refuse:true}); a=await open(false); ok('refused is reported, one ask, not jammed',a==='refused'&&v.asks===1&&(await after())==='inline, playing');
  v=page({map:'on'}); ok('map and video',(await open(true))==='map and video'&&v.asks===0);
  v=page({map:'no sound yet'}); ok('no map yet: video only',(await open(true)).startsWith('video only, map: no sound yet')&&v.shown);
  v=page(); v.webkitPresentationMode='picture-in-picture'; ok('jam is noticed',(await open(false))==='jammed'&&(await after())==='jammed, playing');
  process.exit(bad?1:0);
})();
