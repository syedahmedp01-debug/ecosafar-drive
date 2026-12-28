// Draws the app's icon in every size: node inverter/android/icon.js
// The EcoSafar gauge as a sun: the ring and its bolt, with rays around it.
const {chromium} = require('playwright'), path = require('path'), fs = require('fs');
const res = path.join(__dirname, 'app/src/main/res'), A0 = -225, A1 = 45, R = 112, N = 9;
const at = (r, a) => { const t = a * Math.PI / 180; return (256 + r * Math.cos(t)).toFixed(1) + ' ' + (256 + r * Math.sin(t)).toFixed(1); };
const rays = c => Array.from({length: N}, (_, i) => { const a = A0 + (A1 - A0) * i / (N - 1); return `<path d="M${at(162, a)}L${at(194, a)}" stroke="${c}" stroke-width="25" stroke-linecap="round"/>`; }).join('');
const ring = c => `<path d="M${at(R, A0)}A${R} ${R} 0 1 1 ${at(R, A1)}" fill="none" stroke="${c}" stroke-width="30" stroke-linecap="round"/>`;
const bolt = c => `<path d="M276 178L208 274L249 274L233 352L306 246L263 246Z" fill="${c}" stroke="${c}" stroke-width="9" stroke-linejoin="round"/>`;
const mark = one => one ? rays(one) + ring(one) + bolt(one) : rays('#ffb21a') + ring('url(#g)') + bolt('#fff');
const defs = `<defs><linearGradient id="g" x1="0" y1=".9" x2="1" y2=".9"><stop offset="0" stop-color="#00bef0"/><stop offset="1" stop-color="#78d600"/></linearGradient>
<radialGradient id="bg" cx=".5" cy=".38" r=".8"><stop offset="0" stop-color="#16303c"/><stop offset=".55" stop-color="#0a141b"/><stop offset="1" stop-color="#04070a"/></radialGradient></defs>`;
const scaled = (k, inner) => `<g transform="translate(${256 - 256 * k} ${256 - 256 * k + 14 * k}) scale(${k})">${inner}</g>`;
const tile = `<rect x="8" y="8" width="496" height="496" rx="116" fill="url(#bg)"/><rect x="10" y="10" width="492" height="492" rx="114" fill="none" stroke="#fff" stroke-opacity=".1" stroke-width="4"/>${scaled(1, mark())}`;
(async () => {
  const b = await chromium.launch(), p = await b.newPage();
  const out = async (name, inner, size) => {
    await p.setViewportSize({width: size, height: size});
    await p.setContent(`<body style="margin:0;background:transparent"><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="${size}" height="${size}">${defs}${inner}</svg></body>`);
    fs.mkdirSync(path.dirname(name), {recursive: true});
    await p.locator('svg').screenshot({path: name, omitBackground: true});
  };
  for (const [d, k] of [['mdpi', 1], ['hdpi', 1.5], ['xhdpi', 2], ['xxhdpi', 3], ['xxxhdpi', 4]]) {
    await out(`${res}/mipmap-${d}/ic_launcher.png`, tile, 48 * k);
    await out(`${res}/mipmap-${d}/ic_launcher_foreground.png`, scaled(.73, mark()), 108 * k);
    await out(`${res}/mipmap-${d}/ic_launcher_monochrome.png`, scaled(.73, mark('#fff')), 108 * k);
  }
  await b.close();
})();
