// The app: one page without outside files, so it works with no internet. Open with ?demo to see it without an inverter.
#pragma once
#include <pgmspace.h>
static const char PAGE[] PROGMEM = R"PAGE(<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="mobile-web-app-capable" content="yes"><meta name="theme-color" content="#143642">
<title>EcoSafar Inverter</title>
<style>
:root{--bg:#eef3f3;--card:#fff;--ink:#143642;--soft:#54707a;--line:#d2dedf;--sun:#b56a00;--batt:#0f7a55;--grid:#3b62a8;--bad:#b3261e;--accent:#143642;--on:#fff}
@media(prefers-color-scheme:dark){:root{--bg:#0d1f26;--card:#15303a;--ink:#eaf3f3;--soft:#9fb8bf;--line:#2a4a55;--sun:#ffb547;--batt:#4fd09b;--grid:#8fb3ff;--bad:#ff9086;--accent:#eaf3f3;--on:#0d1f26}}
*{box-sizing:border-box}[hidden]{display:none!important}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.45 system-ui,Roboto,sans-serif}
main{max-width:560px;margin:auto;padding:16px 16px calc(32px + env(safe-area-inset-bottom))}
header{display:flex;justify-content:space-between;align-items:baseline;gap:12px;margin-bottom:12px}
h1{font-size:18px;margin:0}h2{font-size:17px;margin:28px 0 4px}h3{font-size:16px;margin:18px 0 6px}
p{margin:4px 0 12px}.soft{color:var(--soft);font-size:14px}
.card{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:16px}
.warn{border-color:var(--bad);margin-bottom:12px}.warn b{color:var(--bad)}.warn ul{margin:4px 0 0;padding-left:20px}
svg{display:block;width:100%;height:auto}svg text{fill:var(--ink);text-anchor:middle;font-size:13px}
svg .v{font-size:23px;font-weight:650;font-variant-numeric:tabular-nums}svg .s{fill:var(--soft);font-size:12px}
.wire{fill:none;stroke:var(--line);stroke-width:3}.flow{fill:none;stroke-width:4;stroke-linecap:round;stroke-dasharray:2 12;animation:f 1s linear infinite}
.back{animation-direction:reverse}@keyframes f{to{stroke-dashoffset:-14}}
@media(prefers-reduced-motion:reduce){.flow{animation:none;stroke-dasharray:none}}
.stale{opacity:.45}
dl{display:grid;grid-template-columns:1fr auto;gap:8px 16px;margin:0}dt{color:var(--soft)}dd{margin:0;text-align:right;font-variant-numeric:tabular-nums}
.opts{display:grid;gap:8px}.opts button{text-align:left}
button,select,input{font:inherit;color:inherit;min-height:48px;border-radius:8px;border:1px solid var(--line);background:var(--card);padding:10px 14px;width:100%}
button{cursor:pointer}button:disabled{opacity:.5;cursor:default}
button[aria-pressed=true]{border:2px solid var(--accent);font-weight:650}
.main{background:var(--accent);color:var(--on);border-color:var(--accent);font-weight:650}
:focus-visible{outline:3px solid var(--grid);outline-offset:2px}
label{display:block;margin:12px 0 4px}.row{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin-top:16px}
dialog{border:0;border-radius:12px;background:var(--card);color:var(--ink);padding:20px;width:min(420px,calc(100vw - 32px))}dialog::backdrop{background:#0009}
details{margin-top:28px}summary{cursor:pointer;min-height:44px;font-weight:650}
code{font:13px/1.5 ui-monospace,monospace;overflow-wrap:anywhere}#note{min-height:24px;margin:12px 0 0}
</style></head><body><main>
<header><h1>EcoSafar Inverter</h1><span id="link" class="soft" role="status">Connecting</span></header>
<div id="warn" class="card warn" role="alert" hidden><b>The inverter reports</b><ul id="warnList"></ul></div>

<section id="search" class="card" hidden><h2 style="margin-top:0">No inverter found yet</h2>
<p id="searchText"></p><div id="probes"></div></section>

<section id="live" hidden><div class="card">
<svg viewBox="0 0 340 300" role="img" aria-labelledby="flowText"><title id="flowText">Power now</title>
<path class="wire" d="M75 88V140H138M265 88V140H202M138 160H75V205M202 160H265V205"/>
<path id="fSun" class="flow" stroke="var(--sun)" d="M75 88V140H138"/><path id="fGrid" class="flow" stroke="var(--grid)" d="M265 88V140H202"/>
<path id="fBatt" class="flow" stroke="var(--batt)" d="M138 160H75V205"/><path id="fHome" class="flow" stroke="var(--ink)" d="M202 160H265V205"/>
<rect x="138" y="124" width="64" height="52" rx="8" fill="var(--card)" stroke="var(--ink)" stroke-width="2"/>
<text x="170" y="147" id="temp">-</text><text x="170" y="164" class="s">inverter</text>
<text x="75" y="18">Solar</text><text x="75" y="46" class="v" id="sun">-</text><text x="75" y="66" class="s" id="sunS"></text>
<text x="265" y="18">Grid</text><text x="265" y="46" class="v" id="grid">-</text><text x="265" y="66" class="s" id="gridS"></text>
<text x="75" y="228">Battery</text><text x="75" y="256" class="v" id="batt">-</text><text x="75" y="276" class="s" id="battS"></text>
<text x="265" y="228">Home</text><text x="265" y="256" class="v" id="home">-</text><text x="265" y="276" class="s" id="homeS"></text>
</svg><p id="mode" style="text-align:center;margin:4px 0 0"></p></div></section>

<section id="control" hidden><h2>Control</h2><p class="soft">Each change asks for your PIN and is read back from the inverter.</p>
<div class="card"><h3 style="margin-top:0">Which source runs the home first</h3><div class="opts" id="output"></div>
<h3>What charges the battery</h3><div class="opts" id="charger"></div>
<label for="maxTotal">Highest charging current, all sources</label><select id="maxTotal"></select>
<label for="maxGrid">Highest charging current from the grid</label><select id="maxGrid"></select>
<p class="soft" style="margin:12px 0 0">Keep both currents within the limit of your battery and its cables.</p></div>
<p id="note" role="status"></p></section>

<section id="details" hidden><h2>Readings</h2><div class="card"><dl id="table"></dl></div></section>

<details id="wifiBox"><summary>Wi-Fi and PIN</summary><form id="wifi" class="card">
<p id="wifiText" class="soft"></p>
<label for="ssid">Home Wi-Fi name (2.4 GHz)</label><input id="ssid" required maxlength="32" autocomplete="off" autocapitalize="none">
<label for="pass">Wi-Fi password</label><input id="pass" type="password" maxlength="63" autocomplete="off">
<label for="wpin" id="wpinL">PIN</label><input id="wpin" type="password" inputmode="numeric" required minlength="6" maxlength="12" autocomplete="off">
<button class="main" style="margin-top:16px">Save Wi-Fi</button><p id="wifiNote" role="status" style="margin:12px 0 0"></p></form></details>
</main>
<dialog id="ask"><form id="askForm"><h2 style="margin-top:0" id="askT"></h2><p id="askP"></p>
<label for="pin">PIN</label><input id="pin" type="password" inputmode="numeric" required maxlength="12" autocomplete="off">
<div class="row"><button type="button" id="no">Cancel</button><button class="main">Change setting</button></div></form></dialog>
<script>
"use strict";
const $=id=>document.getElementById(id),demo=location.search==="?demo"||location.protocol==="file:";
const OUT=[["Grid, then solar and battery","The battery is kept for load shedding."],["Solar, then grid, then battery","Solar runs the home first and the grid fills the gap."],["Solar, then battery, then grid","Lowest bill, but the battery is used every day."]];
const CHG={1:["Solar first","The grid charges only when there is no solar."],2:["Solar and grid together","Fastest, and takes units from the grid."],3:["Solar only","The grid never charges the battery in normal use."]};
const MODE={P:"Starting",S:"Standby",L:"The home is running on the grid line",B:"Running without the grid",F:"Fault: look at the inverter's screen",D:"Shut down"};
const W=n=>Math.abs(n)>=1000?(n/1000).toFixed(2)+" kW":Math.round(n)+" W";
let S=null,busy=false,pending=null,savedPin="";
const put=(id,t)=>{if($(id).textContent!==t)$(id).textContent=t};
const show=(id,on)=>{$(id).hidden=!on};
const flow=(id,on,back)=>{$(id).style.display=on?"":"none";$(id).classList.toggle("back",!!back)};
function draw(s){
  S=s;const l=s.live,old=!l||s.age>15||!s.linked;
  put("link",s.linked&&!old?"Live":l?"Last reading "+(s.age>90?Math.round(s.age/60)+" min":s.age+" s")+" ago":"No inverter");
  show("live",!!l);show("details",!!l);show("search",!s.linked);$("live").classList.toggle("stale",old);$("details").classList.toggle("stale",old);
  show("warn",s.linked&&s.warnings.length>0);
  $("warnList").replaceChildren(...s.warnings.map(t=>{const e=document.createElement("li");e.textContent=t;return e}));
  if(!s.linked){
    const heard=s.probes.some(p=>p.hex);
    put("searchText",heard?"Something answered, but not in the language this app knows. Send these lines to your developer. Control stays off.":s.everLinked?"The inverter stopped answering. Check that it is on and the cable is in.":!s.board?"The ESP32 does not feel the MAX3232 board. Check its 3V3 and GND wires, and its two data wires on GPIO 16 and 17.":"The MAX3232 board is there, but the inverter does not answer. Check that the inverter is on, then swap wires 1 and 2 of the RJ45 cable at the MAX3232 board.");
    $("probes").replaceChildren(...s.probes.map(p=>{const e=document.createElement("p"),c=document.createElement("code");e.append(p.name+" at "+p.baud+": ");c.textContent=p.hex?p.text+" ["+p.hex.trim()+"]":"no answer";e.append(c);return e}));
  }
  if(l){
    const sun=l.pv1W+(l.pv2W||0),b=l.battV*(l.chargeA-l.dischargeA),g=l.gridV>90;
    put("sun",W(sun));put("sunS",Math.round(l.pv1V)+" V"+(l.pv2V!==undefined?" and "+Math.round(l.pv2V)+" V":""));
    put("grid",g?Math.round(l.gridV)+" V":"Off");put("gridS",g?l.gridHz.toFixed(1)+" Hz":"no supply");
    put("batt",Math.round(l.battPct)+" %");put("battS",l.battV.toFixed(1)+" V, "+(b>5?"charging "+W(b):b<-5?"giving "+W(-b):"resting"));
    put("home",W(l.loadW));put("homeS",Math.round(l.loadPct)+" % of capacity");put("temp",Math.round(l.tempC)+" °C");
    put("mode",MODE[s.mode]||"");
    flow("fSun",sun>5);flow("fGrid",g&&s.mode==="L");flow("fBatt",Math.abs(b)>5,b<0);flow("fHome",l.loadW>5);
    const r=[["Output",l.outV.toFixed(1)+" V, "+l.outHz.toFixed(1)+" Hz"],["Apparent load",Math.round(l.loadVA)+" VA"],["Battery charging",l.chargeA.toFixed(0)+" A"],["Battery giving",l.dischargeA.toFixed(0)+" A"],["Solar input 1",W(l.pv1W)+", "+l.pv1A.toFixed(1)+" A"]];
    if(l.pv2W!==undefined)r.push(["Solar input 2",W(l.pv2W)+", "+l.pv2A.toFixed(1)+" A"]);
    $("table").replaceChildren(...r.flatMap(([k,v])=>{const a=document.createElement("dt"),d=document.createElement("dd");a.textContent=k;d.textContent=v;return[a,d]}));
  }
  const c=s.linked&&s.settings;show("control",!!c);
  if(c){
    choices("output",OUT.map((t,i)=>[i,t]),c.output);choices("charger",Object.entries(CHG).map(([k,t])=>[+k,t]),c.charger);
    amps("maxTotal",c.totalOptions,c.maxTotal);amps("maxGrid",c.gridOptions,c.maxGrid);
  }
  put("wifiText",s.wifi.online?"Connected to "+s.wifi.name+". Address: http://"+s.wifi.ip+" or http://inverter.local":s.wifi.name?"Not connected to "+s.wifi.name+" yet.":"Enter your home Wi-Fi and choose a PIN. The PIN protects every setting.");
  put("wpinL",s.setup?"PIN":"Choose a PIN (6 to 12 digits)");
  if(!s.setup&&!draw.opened){draw.opened=true;$("wifiBox").open=true}
}
function choices(id,items,now){
  const box=$(id);
  if(!box.children.length)for(const[v,[t,d]]of items){const b=document.createElement("button"),s=document.createElement("span");b.dataset.v=v;b.append(t);s.className="soft";s.style.cssText="display:block;font-weight:400";s.textContent=d;b.append(s);b.onclick=()=>ask(id,v,t,d);box.append(b)}
  for(const b of box.children){b.setAttribute("aria-pressed",String(+b.dataset.v===now));b.disabled=busy||!S.setup}
}
function amps(id,opts,now){
  const e=$(id),key=opts.join()+"|"+now;
  if(document.activeElement!==e&&(e.dataset.key!==key||+e.value!==now)&&!pending){
    const all=opts.includes(now)?opts:[now,...opts];
    e.replaceChildren(...all.map(a=>new Option(a+" A",a)));e.value=now;e.dataset.key=key}
  e.disabled=busy||!S.setup||!opts.length;
}
for(const id of["maxTotal","maxGrid"])$(id).onchange=e=>{const v=+e.target.value;e.target.blur();ask(id,v,v+" A",id==="maxTotal"?"This is the most the battery will be charged with from solar and grid together.":"This is the most the grid will charge the battery with.")};
function ask(name,value,title,text){
  if(S.settings[name]===value)return;
  pending={name,value};put("askT","Change to: "+title);put("askP",text);$("pin").value=savedPin;$("ask").showModal();$("pin").focus()}
$("no").onclick=()=>$("ask").close();
$("ask").onclose=()=>{pending=null;if(S)draw(S)};
$("askForm").onsubmit=async e=>{
  e.preventDefault();const p=pending,code=$("pin").value;if(!p)return;
  busy=true;$("ask").close();put("note","Sending to the inverter");
  const r=await post("/api/set",{name:p.name,value:p.value},code);
  savedPin=r.status===403?"":code;busy=false;put("note",r.message);await load();
};
$("wifi").onsubmit=async e=>{
  e.preventDefault();put("wifiNote","Saving");
  const r=await post("/api/setup",{ssid:$("ssid").value,pass:$("pass").value},$("wpin").value);
  put("wifiNote",r.ok?r.message+" Connect this phone to the same Wi-Fi and open http://inverter.local. If it does not connect, the EcoSafar-Inverter Wi-Fi stays on so you can try again.":r.message);
  if(r.ok){$("pass").value="";$("wpin").value=""}
};
async function post(url,data,pin){
  if(demo)return fake(url,data,pin);
  try{const r=await fetch(url,{method:"POST",headers:{"X-Pin":pin},body:new URLSearchParams(data),signal:AbortSignal.timeout(25000)});return{...(await r.json()),status:r.status}}
  catch{return{ok:false,message:"No answer from the ESP32. Check the setting before trying again."}}
}
async function load(){
  try{draw(demo?fakeStatus():await(await fetch("/api/status",{signal:AbortSignal.timeout(20000)})).json())}
  catch{put("link","ESP32 not reachable");$("live").classList.add("stale");$("details").classList.add("stale")}
}
const F={output:1,charger:1,maxTotal:60,maxGrid:30,totalOptions:[10,20,30,40,50,60,70,80,90,100,110,120],gridOptions:[2,10,20,30,40,50,60]};
function fakeStatus(){const n=Math.sin(Date.now()/9000)*60;return{linked:true,everLinked:true,setup:true,age:1,mode:"B",warnings:[],probes:[],settings:{...F},wifi:{name:"Home",online:true,ip:"192.168.1.50"},live:{gridV:0,gridHz:0,outV:230.1,outHz:50,loadVA:1310+n,loadW:1240+n,loadPct:19,battV:53.6,chargeA:31,dischargeA:0,battPct:78,tempC:44,pv1V:342,pv1A:5.1,pv1W:1744+n,pv2V:318,pv2A:3.9,pv2W:1240}}}
async function fake(url,d,pin){if(pin!=="123456")return{ok:false,status:403,message:"Demo: the PIN is 123456."};if(url==="/api/set")F[d.name]=+d.value;return{ok:true,status:200,message:"Demo: nothing was sent to an inverter."}}
(async function loop(){if(!busy&&!document.hidden)await load();setTimeout(loop,3000)})();
</script></body></html>)PAGE";
