// Draws the Admin app's logo and every launcher icon size from one shape: node make_logo.js <this folder>
// The ring is the EcoSafar gauge, cut into battery cells.
const {chromium}=require('playwright');const fs=require('fs'),path=require('path');
const root=process.argv[2];
const N=11,R=150,W=44,A0=-225,A1=45,gap=5.2;
const mix=(a,b,t)=>a.map((x,i)=>Math.round(x+(b[i]-x)*t));
const pt=(r,a)=>{const t=a*Math.PI/180;return [(256+r*Math.cos(t)).toFixed(2),(256+r*Math.sin(t)).toFixed(2)]};
const cells=mono=>{let s='';const step=(A1-A0+gap)/N;for(let i=0;i<N;i++){const a=A0+i*step,b=a+step-gap;const c=mono?'#fff':`rgb(${mix([0,190,240],[120,214,0],i/(N-1))})`;
 const o=R+W/2,n=R-W/2;const g=1.1;const [x1,y1]=pt(o,a),[x2,y2]=pt(o,b),[x3,y3]=pt(n,b-g),[x4,y4]=pt(n,a+g);
 s+=`<path d="M${x1} ${y1}A${o} ${o} 0 0 1 ${x2} ${y2}L${x3} ${y3}A${n} ${n} 0 0 0 ${x4} ${y4}Z" fill="${c}" stroke="${c}" stroke-width="9" stroke-linejoin="round"/>`}return s};
const bolt='M283 158 L194 284 L247 284 L226 394 L322 246 L265 246 Z';
const mark=mono=>`<g>${cells(mono)}${mono?`<path d="${bolt}" fill="#fff" stroke="#fff" stroke-width="12" stroke-linejoin="round"/>`:
`<path d="${bolt}" fill="url(#b)" stroke="url(#b)" stroke-width="12" stroke-linejoin="round"/><path d="M283 158 L194 284 L247 284 L256 246 Z" fill="#fff" opacity=".55"/>`}</g>`;
const defs=`<defs><linearGradient id="b" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="#cfe9f5"/></linearGradient>
<radialGradient id="bg" cx=".5" cy=".38" r=".8"><stop offset="0" stop-color="#16303c"/><stop offset=".55" stop-color="#0a141b"/><stop offset="1" stop-color="#04070a"/></radialGradient></defs>`;
const svg=(inner,size)=>`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="${size}" height="${size}">${defs}${inner}</svg>`;
const at=(k,inner)=>`<g transform="translate(${256-256*k} ${256-256*k}) scale(${k})">${inner}</g>`;
// the ring is open at the bottom: moved down a little it looks centred
const down=(y,x)=>`<g transform="translate(0 ${y})">${x}</g>`;
const icon=`<rect x="8" y="8" width="496" height="496" rx="116" fill="url(#bg)"/><rect x="10" y="10" width="492" height="492" rx="114" fill="none" stroke="#fff" stroke-opacity=".10" stroke-width="4"/>${at(1.04,down(20,mark()))}`;
(async()=>{const b=await chromium.launch();const p=await b.newPage();
const out=async(f,inner,size)=>{await p.setViewportSize({width:size,height:size});await p.setContent(`<body style="margin:0;background:transparent">${svg(inner,size)}</body>`);fs.mkdirSync(path.dirname(f),{recursive:true});await p.locator('svg').screenshot({path:f,omitBackground:true})};
fs.writeFileSync(root+'/logo.svg',svg(icon,512));
await out(root+'/assets/mark.png',down(18,mark()),512);
await out(root+'/assets/icon.png',icon,512);
for(const [d,k] of [['mdpi',1],['hdpi',1.5],['xhdpi',2],['xxhdpi',3],['xxxhdpi',4]]){
 await out(`${root}/res/mipmap-${d}/ic_launcher.png`,icon,48*k);
 await out(`${root}/res/mipmap-${d}/ic_launcher_foreground.png`,at(.82,down(20,mark())),108*k);
 await out(`${root}/res/mipmap-${d}/ic_launcher_monochrome.png`,at(.82,down(20,mark(true))),108*k)}
await out(`${root}/res/drawable-xxhdpi/splash_logo.png`,at(.62,down(20,mark())),864);
await b.close()})();
