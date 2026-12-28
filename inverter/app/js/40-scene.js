// ---------------------------------------------------------------- the house: sky by the hour, energy as moving beads
const SKY = [  // hour, sky top, sky bottom, far town, near town, wall, wall in shade, trim, ground, leaves, glass
  [0, '#07121d', '#14304a', '#0f2436', '#0b1c2b', '#24394a', '#192a38', '#2f4759', '#0b1721', '#12302a', '#ffd27a'],
  [5, '#0b1c2d', '#2a4763', '#1a3348', '#132838', '#2c4253', '#1f3241', '#385164', '#101f2b', '#163a30', '#ffd27a'],
  [6.4, '#33608c', '#f3b27c', '#7d8397', '#59657c', '#c0a78e', '#8e7c72', '#d8c1a6', '#3c4654', '#2f5e44', '#f6d9a0'],
  [8.2, '#4eaadb', '#d3edf7', '#a9cbda', '#86b2c5', '#f3e7d3', '#cdb995', '#fff8ec', '#e4dac5', '#4f9a4a', '#7fb7cf'],
  [16.2, '#4aa6d9', '#dbeef3', '#a9cbda', '#86b2c5', '#f3e7d3', '#cdb995', '#fff8ec', '#e4dac5', '#4f9a4a', '#7fb7cf'],
  [17.5, '#44608f', '#f4a66e', '#86738a', '#63597a', '#d5a786', '#96705f', '#eac4a2', '#3a3d50', '#3a6446', '#ffd99a'],
  [19, '#0f2136', '#33506e', '#1a3348', '#132838', '#2c4253', '#1f3241', '#385164', '#101f2b', '#163a30', '#ffd27a'],
  [24, '#07121d', '#14304a', '#0f2436', '#0b1c2b', '#24394a', '#192a38', '#2f4759', '#0b1721', '#12302a', '#ffd27a']
];
const mix = (a, b, t) => '#' + [1, 3, 5].map(i => Math.round(parseInt(a.slice(i, i + 2), 16) * (1 - t) + parseInt(b.slice(i, i + 2), 16) * t).toString(16).padStart(2, '0')).join('');

const SCENE = (() => {
  const cells = [217, 242, 267].map((x, i) => `M${x} 180L${x + 18} 134`).join('') + 'M201 157H301';
  const town = 'M0 316V268H22V256H50V268H64V240H70V233H84V240H104V262H128V316ZM300 316V252H318V244H330V252H350V270H372V246H400V316Z';
  const town2 = 'M0 316V286H30V278H58V290H92V316ZM318 316V284H344V276H386V288H400V316Z';
  const flow = (id, d) => `<path class="track" d="${d}"/><path class="flow" id="f-${id}" d="${d}" stroke="var(--${id})"/>`;
  return `<svg viewBox="0 -36 400 454" preserveAspectRatio="xMidYMax slice" aria-hidden="true">
<defs><linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="var(--c1)"/><stop offset=".82" stop-color="var(--c2)"/></linearGradient>
<linearGradient id="pan" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#3b79b8"/><stop offset="1" stop-color="#143257"/></linearGradient>
<clipPath id="lvl"><rect x="262" y="277" width="22" height="33" rx="2.500"/></clipPath></defs>
<rect y="-36" width="400" height="366" fill="url(#sky)"/>
<g id="stars" fill="#fff"><circle cx="42" cy="118" r="1.200"/><circle cx="96" cy="76" r="1"/><circle cx="168" cy="58" r="1.300"/><circle cx="236" cy="92" r="1"/><circle cx="292" cy="50" r="1.200"/><circle cx="330" cy="100" r="1"/><circle cx="22" cy="190" r="1"/><circle cx="386" cy="176" r="1.200"/><circle cx="200" cy="24" r="1"/></g>
<g id="orb"><circle r="34" class="halo"/><circle r="17" class="disc"/><path class="moon" d="M5 -16A17 17 0 1 0 5 16A13.500 13.500 0 1 1 5 -16Z"/></g>
<g id="clouds" fill="#fff"><path d="M30 206c0-9 9-14 17-11 3-10 20-11 25-1 9-3 17 3 16 11z"/><path d="M192 60c0-8 8-12 15-9 3-9 18-10 22-1 8-2 14 3 14 10z"/></g>
<path d="${town}" fill="var(--c3)"/><path d="M46 316V214l4-12 4 12V316Z" fill="var(--c3)"/><circle cx="50" cy="214" r="5.500" fill="var(--c3)"/>
<path d="${town2}" fill="var(--c4)"/>
<rect y="314" width="400" height="110" fill="var(--c8)"/><path d="M0 314H400V318H0Z" fill="#000" opacity=".12"/>
<g><path d="M66 318C67 296 65 286 68 262H74C76 286 75 298 78 318Z" fill="#6b4c36"/><path d="M38 262C28 246 38 226 54 226C58 208 88 208 92 226C110 228 116 250 104 262C96 274 48 276 38 262Z" fill="var(--c9)"/><path d="M52 268C76 266 98 252 104 236C116 250 110 258 104 262C96 274 66 274 52 268Z" fill="#000" opacity=".16"/></g>
<g><ellipse cx="216" cy="318" rx="118" ry="5" fill="#000" opacity=".16"/>
<path d="M296 206L314 198V316H296Z" fill="var(--c6)"/><rect x="112" y="206" width="184" height="110" fill="var(--c5)"/>
<rect x="122" y="154" width="50" height="40" fill="var(--c5)"/><path d="M172 154L184 149V194H172Z" fill="var(--c6)"/><path d="M118 148H176L188 143V150L176 156H118Z" fill="var(--c7)"/>
<rect x="130" y="122" width="32" height="26" rx="5" fill="#2c78ad"/><path d="M152 122h5a5 5 0 015 5v16a5 5 0 01-5 5h-5z" fill="#000" opacity=".18"/><rect x="138" y="117" width="16" height="6" rx="3" fill="#235f8a"/><path d="M130 131H162M130 139H162" stroke="#fff" stroke-opacity=".28"/>
<path d="M192 192H312L300 186H204Z" fill="#000" opacity=".14"/>
<path d="M199 192V176M289 192V176M214 192V136M306 190V136" stroke="#7d8b96" stroke-width="3"/>
<path d="M192 180H292L310 134H210Z" fill="url(#pan)"/><path id="glint" d="M226 180H246L264 134H244Z" fill="#fff"/><path d="${cells}" stroke="#cfe3f4" stroke-opacity=".55" fill="none"/><path d="M192 180H292L310 134H210Z" fill="none" stroke="#dfe9f1" stroke-width="2"/>
<path d="M106 192H302V208H106Z" fill="var(--c7)"/><path d="M302 192L320 184V200L302 208Z" fill="var(--c6)"/><path d="M112 208H296V213H112Z" fill="#000" opacity=".12"/>
<rect x="128" y="236" width="58" height="40" rx="2" fill="var(--c7)"/><rect id="win" x="132" y="240" width="50" height="32" fill="var(--c10)"/><path d="M148.500 240V272M165.500 240V272M132 256H182" stroke="var(--c7)" stroke-width="2.500"/><rect x="125" y="276" width="64" height="4" fill="var(--c7)"/>
<rect x="214" y="262" width="30" height="54" fill="#7a4d30"/><path d="M218 267H240V286H218ZM218 291H240V311H218Z" fill="#000" opacity=".14"/><circle cx="239" cy="290" r="1.600" fill="#f0d9a8"/><rect x="211" y="314" width="36" height="4" fill="var(--c7)"/>
</g>
${flow('solar', 'M250 160V222H273V228')}${flow('home', 'M260 242H200V256H184')}${flow('batt', 'M273 256V273')}${flow('grid', 'M347 127Q330 182 312 204L300 216V242H287')}
<rect x="260" y="228" width="26" height="28" rx="4" fill="#f5f8fa"/><path d="M281 228h1a4 4 0 014 4v20a4 4 0 01-4 4h-1z" fill="#000" opacity=".12"/><rect x="264" y="233" width="14" height="8" rx="1.500" fill="#16313f"/><circle id="lamp" cx="271" cy="249" r="2.300"/>
<rect x="258" y="273" width="30" height="41" rx="4.500" fill="#1c2b36"/><rect x="262" y="277" width="22" height="33" rx="2.500" fill="#0d171e"/><g clip-path="url(#lvl)"><rect id="level" x="262" y="277" width="22" height="33"/></g>
<g><path d="M378 127Q390 137 402 134M362 127Q386 145 402 144" stroke="var(--c4)" stroke-width="1.500" fill="none"/><rect x="359.500" y="116" width="6" height="204" rx="1" fill="#8a7a6c"/><path d="M363.500 116h2v204h-2z" fill="#000" opacity=".2"/><rect x="340" y="129" width="45" height="5" rx="1" fill="#75675b"/><path d="M345 124h4v6h-4zM376 124h4v6h-4z" fill="#dfe8ee"/><rect x="350" y="152" width="25" height="28" rx="3" fill="#9aa7b0"/><path d="M356 152v28M362.500 152v28M369 152v28" stroke="#000" stroke-opacity=".18" stroke-width="2"/></g>
</svg>`;
})();

// Colours of the hour, the sun's place, how fast the beads run.
function dressScene(root, s, when) {
  const d = when || new Date(), h = d.getHours() + d.getMinutes() / 60, l = s && s.live;
  let i = 0;
  while (SKY[i + 1][0] < h) i++;
  const a = SKY[i], b = SKY[i + 1], t = (h - a[0]) / (b[0] - a[0]);
  for (let k = 1; k <= 10; k++) root.style.setProperty('--c' + k, mix(a[k], b[k], t));
  const day = h > 7.2 && h < 17, up = h > 5.8 && h < 18.4;
  root.classList.toggle('day', day);
  root.classList.toggle('night', !up);
  const p = up ? (h - 5.8) / 12.6 : ((h + 5.6) % 24) / 11.4;
  $('#orb', root).setAttribute('transform', `translate(${24 + 352 * p} ${212 - 132 * Math.sin(Math.PI * p)})`);
  const solar = l ? l.solarW || 0 : 0, peak = Math.max(1500, (s && s.inverter && s.inverter.ratedW * .8) || 0);
  $('#stars', root).style.opacity = up ? 0 : .8;
  $('#clouds', root).style.opacity = up ? (h > 10 && h < 15 && solar < peak * .25 ? .85 : .4) : .05;
  $('#glint', root).style.opacity = up ? .1 + .35 * Math.min(1, solar / peak) : 0;
  const old = isOld(), on = l && !old && s.mode !== 'F' && s.mode !== 'D';
  const beads = (id, w, back) => {
    const f = $('#f-' + id, root), run = on && Math.abs(w) > 25;
    f.classList.toggle('on', !!run);
    f.classList.toggle('back', !!back);
    if (run) f.style.animationDuration = [2.2, 1.5, 1, .7, .5][Math.min(4, Math.floor(Math.sqrt(Math.abs(w) / 160)))] + 's';
  };
  beads('solar', solar);
  beads('home', l ? l.loadW : 0);
  beads('batt', l ? l.battW : 0, l && l.battW < 0);
  beads('grid', l ? l.gridW || 0 : 0, l && l.gridW < 0);
  const soc = l && ok(l.soc) ? Math.max(0, Math.min(100, l.soc)) : 0, level = $('#level', root);
  level.setAttribute('y', 277 + 33 * (1 - soc / 100));
  level.style.fill = soc <= 12 ? '#e5484d' : soc <= 25 ? '#e0961a' : '#6abf00';
  $('#lamp', root).style.fill = !l || old ? '#93a3ad' : s.fault || s.mode === 'F' ? '#e5484d' : '#4fc21a';
  root.classList.toggle('dark-home', !!(l && !old && (!on || !(l.outV > 90))));
}
