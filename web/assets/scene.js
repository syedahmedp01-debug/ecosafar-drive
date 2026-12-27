// The EcoSafar car, a converted Suzuki Mehran in real millimetres: the same drawing as in the Drive app
// (lib/ui/drive/scene.dart). What stands still is drawn once into pictures, a frame only places them.
//
//   const s = new EcoScene(canvas, { place: 'road', state: 'driving', speed: 43, soc: 63 });
//   s.set({ soc: 62 });           places: 'road', 'home' (at the charger), 'pump' (the petrol car)
//   new EcoScene(canvas, { split: true })   the petrol car left of s.cut (0..1), the electric one right of it
(function (root) {
  'use strict';
  const TAU = Math.PI * 2, REAR = 585, FRONT = 2735, WHEEL = 262;
  const BLUE = '#00b5e2', GREEN = '#6abf00';
  // [sky top, sky low, far hills, near hills, ground, road, dark text on it?]
  const SKY = {
    night: ['#0b1f30', '#24506a', '#1b3e54', '#13303f', '#10262f', '#1c3640', true],
    dawn: ['#b9dbea', '#fde4cd', '#b2c8cf', '#8aad9f', '#dbe5dd', '#c0cdca', false],
    day: ['#9ad8f0', '#eef9fc', '#a3c9d3', '#76ab86', '#dbe8d9', '#bfcec8', false],
    dusk: ['#a6bedc', '#ffd3a5', '#b19cae', '#7a8090', '#e0d6cf', '#c6bebb', false],
    haze: ['#b8ab97', '#e6d9c1', '#cbbda6', '#bdae96', '#c9bfae', '#a9a093', false]
  };
  const skyAt = d => { const h = d.getHours() + d.getMinutes() / 60; return h < 5.4 || h >= 18.6 ? 'night' : h < 7.6 ? 'dawn' : h < 16.6 ? 'day' : 'dusk'; };

  function dice(seed) { let a = seed; return () => { a = (a + 0x6D2B79F5) | 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; }
  const hex = c => [1, 3, 5].map(i => parseInt(c.substr(i, 2), 16));
  const mix = (a, b, k) => { const x = hex(a), y = hex(b); return '#' + x.map((v, i) => Math.round(v + (y[i] - v) * k).toString(16).padStart(2, '0')).join(''); };
  const socColour = s => (s == null ? '#223640' : s <= 20 ? '#ff5a5f' : s <= 40 ? '#ffb020' : GREEN);

  // millimetres of the car to the picture: x from the rear bumper, y up from the road
  class Mm {
    constructor(x0, ground, k) { this.x0 = x0; this.g = ground; this.k = k; }
    x(v) { return this.x0 + v * this.k; }
    y(v) { return this.g - v * this.k; }
    path(d) { // "M 78 232 L ..." with every pair in millimetres
      let out = '', n = 0;
      d.split(/\s+/).forEach(t => { if (/^[MLQCZ]$/.test(t)) { out += t + ' '; n = 0; } else { out += (n++ % 2 ? this.y(+t) : this.x(+t)).toFixed(2) + ' '; } });
      return new Path2D(out);
    }
    box(c, l, t, r, b, rad) {
      const x = this.x(l), y = this.y(t), w = (r - l) * this.k, h = (t - b) * this.k, q = Math.min((rad || 0) * this.k, w / 2, h / 2);
      c.beginPath();
      if (c.roundRect) { c.roundRect(x, y, w, h, q); return; }
      c.moveTo(x + q, y); // an iPhone before iOS 16
      c.arcTo(x + w, y, x + w, y + h, q); c.arcTo(x + w, y + h, x, y + h, q); c.arcTo(x, y + h, x, y, q); c.arcTo(x, y, x + w, y, q); c.closePath();
    }
    ring(c, x, y, r) { c.beginPath(); c.arc(this.x(x), this.y(y), r * this.k, 0, TAU); }
  }
  const BODY = 'M 78 232 L 48 320 Q 30 440 44 575 L 66 805 Q 74 878 116 925 L 335 1292 Q 372 1362 462 1380 Q 900 1418 1500 1410 Q 1800 1404 1948 1374 Q 2026 1356 2074 1300 ' +
    'L 2432 918 Q 2470 884 2545 872 L 3118 806 Q 3222 790 3244 716 L 3262 560 Q 3290 486 3280 396 L 3264 306 Q 3250 238 3188 232 Z';
  const GLASS = ['M 505 935 L 618 1262 L 690 1310 L 1286 1332 L 1286 935 Z', 'M 1372 935 L 1372 1332 L 1905 1312 L 1990 1268 L 2300 935 Z', 'M 2092 1262 L 2040 1322 L 2010 1334 L 2386 936 L 2414 916 Z', 'M 142 942 L 344 1284 L 372 1318 L 430 1330 L 205 942 Z'];

  function shade(c, x0, y0, x1, y1, stops) { const g = c.createLinearGradient(x0, y0, x1, y1); stops.forEach((s, i) => (Array.isArray(s) ? g.addColorStop(s[0], s[1]) : g.addColorStop(i / (stops.length - 1), s))); return g; }

  function drawBody(c, m, night, lit, plain) {
    const k = m.k;
    // shadow on the ground
    c.save(); c.translate(m.x(1650), m.y(4)); c.scale(1, 0.055);
    const sh = c.createRadialGradient(0, 0, 600 * k, 0, 0, 1800 * k); sh.addColorStop(0, 'rgba(0,0,0,' + (night ? 0.6 : 0.36) + ')'); sh.addColorStop(1, 'rgba(0,0,0,0)');
    c.fillStyle = sh; c.beginPath(); c.arc(0, 0, 1800 * k, 0, TAU); c.fill(); c.restore();
    // wheel houses and floor behind the body
    c.fillStyle = '#0b1419'; m.box(c, 300, 640, 3020, 215, 30); c.fill();
    const body = m.path(BODY), cut = document.createElement('canvas').getContext('2d');
    // the body with its wheel arches is made on its own picture, then put on top
    const W = c.canvas.width, H = c.canvas.height, t = c.getTransform();
    cut.canvas.width = W; cut.canvas.height = H; cut.setTransform(t);
    cut.fillStyle = shade(cut, 0, m.y(1410), 0, m.y(232), night ? (lit ? [[0, '#f2f8fa'], [0.42, '#c6d6de'], [0.7, '#8ca3b0'], [1, '#566c79']] : [[0, '#b9c9d1'], [0.42, '#93a8b3'], [0.7, '#647a87'], [1, '#3f525d']]) : [[0, '#ffffff'], [0.42, '#f4f8fa'], [0.7, '#d3dee4'], [1, '#a3b4bd']]);
    cut.fill(body); cut.save(); cut.clip(body);
    cut.fillStyle = shade(cut, 0, m.y(905), 0, m.y(800), ['rgba(255,255,255,' + (night ? 0.35 : 0.9) + ')', 'rgba(255,255,255,0)']); cut.fillRect(m.x(0), m.y(905), 3300 * k, 105 * k);
    cut.strokeStyle = 'rgba(0,0,0,.13)'; cut.lineWidth = Math.max(0.7, 11 * k); cut.stroke(m.path('M 70 792 L 3240 742'));
    if (!plain) cut.fillStyle = shade(cut, m.x(700), 0, m.x(2405), 0, [BLUE, GREEN]), cut.fillRect(m.x(700), m.y(604), 1705 * k, 38 * k);
    cut.strokeStyle = 'rgba(0,0,0,.16)'; cut.lineWidth = Math.max(0.6, 9 * k); cut.stroke(m.path('M 2424 905 L 2436 610'));
    cut.fillStyle = shade(cut, m.x(0), 0, m.x(260), 0, ['rgba(0,0,0,.2)', 'rgba(0,0,0,0)']); cut.fillRect(m.x(0), m.y(1410), 260 * k, 1180 * k);
    cut.restore();
    cut.lineWidth = 1; cut.strokeStyle = night ? 'rgba(255,255,255,.35)' : 'rgba(128,151,163,.5)'; cut.stroke(body);
    cut.fillStyle = shade(cut, m.x(500), m.y(1340), m.x(1200), m.y(900), night ? ['#274a5b', '#0c1b24'] : ['#7fafc4', '#27485a']);
    GLASS.forEach(g => cut.fill(m.path(g)));
    cut.save(); const panes = new Path2D(); panes.addPath(m.path(GLASS[0])); panes.addPath(m.path(GLASS[1])); cut.clip(panes);
    cut.fillStyle = 'rgba(0,0,0,.3)'; [[1470, 1230, 1580], [760, 1180, 860]].forEach(s => { m.box(cut, s[0], s[1], s[2], 900, 50); cut.fill(); });
    cut.fillStyle = 'rgba(255,255,255,' + (night ? 0.1 : 0.26) + ')';
    [760, 930, 1610].forEach(x => { const w = x === 930 ? 34 : 110; cut.fill(m.path('M ' + x + ' 900 L ' + (x + w) + ' 900 L ' + (x + w + 250) + ' 1360 L ' + (x + 250) + ' 1360 Z')); });
    cut.restore();
    cut.strokeStyle = 'rgba(51,70,79,' + (night ? 0.55 : 0.34) + ')'; cut.lineWidth = Math.max(0.7, 9 * k);
    ['M 1329 930 L 1329 272', 'M 2310 930 Q 2372 700 2356 272', 'M 498 930 Q 520 700 850 480 L 905 272'].forEach(p => cut.stroke(m.path(p)));
    cut.fillStyle = '#22323a'; [1375, 560].forEach(x => { m.box(cut, x, 842, x + 125, 812, 12); cut.fill(); }); m.box(cut, 2230, 1010, 2345, 912, 24); cut.fill();
    cut.fillStyle = '#2b3c45'; m.box(cut, 2985, 458, 3292, 330, 34); cut.fill(); m.box(cut, 28, 470, 300, 340, 34); cut.fill();
    cut.fillStyle = lit ? '#fffbea' : '#cbd7dc'; m.box(cut, 3150, 742, 3250, 612, 22); cut.fill();
    cut.fillStyle = '#e59a3c'; m.box(cut, 3092, 735, 3146, 615, 14); cut.fill();
    cut.fillStyle = lit ? '#f4454c' : '#9a3a3f'; m.box(cut, 52, 800, 128, 610, 18); cut.fill();
    cut.globalCompositeOperation = 'destination-out'; [REAR, FRONT].forEach(x => { m.ring(cut, x, 262, 326); cut.fill(); });
    c.save(); c.setTransform(1, 0, 0, 1, 0, 0); c.drawImage(cut.canvas, 0, 0); c.restore();
  }

  function wheel(c, m, x, turn) {
    const r = WHEEL * m.k, o = [m.x(x), m.y(WHEEL)];
    const disc = (q, col) => { c.fillStyle = col; c.beginPath(); c.arc(o[0], o[1], r * q, 0, TAU); c.fill(); };
    disc(1, '#12191d'); disc(0.86, '#1c262b'); disc(0.66, '#b9c7ce'); disc(0.58, '#6f828c');
    c.strokeStyle = '#dce6eb'; c.lineWidth = r * 0.15; c.lineCap = 'round'; c.beginPath();
    for (let i = 0; i < 5; i++) { const a = turn + i * TAU / 5; c.moveTo(o[0], o[1]); c.lineTo(o[0] + Math.cos(a) * r * 0.55, o[1] + Math.sin(a) * r * 0.55); }
    c.stroke(); disc(0.15, '#3b4c55');
  }

  // ---- inside the petrol car: engine, tank, exhaust
  function petrolParts(c, m) {
    const k = m.k, dark = 'rgba(16,14,12,.93)';
    c.fillStyle = dark; m.box(c, 2490, 824, 3110, 350, 60); c.fill(); m.box(c, 760, 520, 1500, 240, 60); c.fill();
    c.strokeStyle = '#6d625a'; c.lineCap = 'round'; c.lineWidth = 42 * k; c.stroke(m.path('M 2560 330 L 2350 262 L 1500 262')); c.stroke(m.path('M 760 262 L 330 262 L 20 262'));
    c.fillStyle = '#8a7c70'; m.box(c, 250, 330, 560, 200, 60); c.fill();
    c.fillStyle = '#7c4a22'; m.box(c, 800, 488, 1460, 270, 40); c.fill(); // tank, half full
    c.fillStyle = '#e08a2e'; m.box(c, 800, 400, 1460, 270, 40); c.fill();
    c.fillStyle = '#92877d'; m.box(c, 2600, 660, 2990, 430, 26); c.fill(); // block
    c.fillStyle = '#b1a69b'; m.box(c, 2560, 752, 2960, 646, 26); c.fill(); // head
    c.fillStyle = '#5c534c'; for (let i = 0; i < 3; i++) { m.box(c, 2620 + i * 112, 800, 2690 + i * 112, 748, 14); c.fill(); }
    c.strokeStyle = '#3a332e'; c.lineWidth = 20 * k; [[2905, 560, 60], [2700, 600, 36]].forEach(q => { m.ring(c, q[0], q[1], q[2]); c.stroke(); });
    c.fillStyle = '#4a423c'; m.box(c, 3030, 720, 3076, 400, 14); c.fill(); // radiator
  }

  // ---- inside the electric car: 24 cells, cable, motor
  function electricParts(c, m, o, t) {
    const k = m.k, l = 925, r = 2342, n = o.cells && o.cells.length ? o.cells.length : 24, f = Math.max(0, Math.min(1, (o.soc == null ? 0 : o.soc) / 100));
    c.fillStyle = 'rgba(10,22,29,.94)'; m.box(c, l - 24, 536, r + 24, 238, 46); c.fill();
    const slot = (r - l) / n * k, g = Math.max(0.7, slot * 0.16), top = m.y(512), h = 250 * k, x0 = m.x(l), col = o.state === 'off' ? mix(socColour(o.soc), '#7d919c', 0.55) : socColour(o.soc);
    const wave = o.state === 'charging' ? (t * 0.55) % 1.35 * n : -9;
    for (let i = 0; i < n; i++) {
      const x = x0 + i * slot + g / 2, w = slot - g, near = Math.max(0, 1 - Math.abs(i - wave) / 3.2);
      c.fillStyle = '#223640'; c.fillRect(x, top, w, h);
      c.fillStyle = near > 0 ? mix(col, '#ffffff', near * 0.65) : col; c.fillRect(x, top + h * (1 - f), w, h * f);
      if (i === o.weak) { c.fillStyle = '#ffb020'; c.fillRect(x, top - 2.4, w, 1.6); }
    }
    if (o.state === 'charging' && !o.motor) return;
    const way = 'M 2368 392 Q 2470 392 2480 520 Q 2500 640 2735 640', live = o.state === 'driving' && Math.abs(o.kw || 0) > 0.3, regen = (o.kw || 0) > 0;
    const cl = live ? (regen ? '#8be02b' : '#39cbf3') : '#4d7382';
    c.strokeStyle = 'rgba(10,22,29,.8)'; c.lineWidth = Math.max(1.6, 30 * k); c.stroke(m.path(way));
    if (live) for (let i = 0; i < 5; i++) {
      let u = (t * (0.5 + Math.min(2.2, Math.abs(o.kw) / 14)) + i / 5) % 1; if (regen) u = 1 - u;
      const q = quad(u); c.fillStyle = cl; m.ring(c, q[0], q[1], Math.max(1.3 / k, 20)); c.fill();
    }
    c.fillStyle = 'rgba(10,22,29,.9)'; m.ring(c, 2735, 640, 92); c.fill();
    c.strokeStyle = cl; c.lineWidth = Math.max(1.4, 24 * k); m.ring(c, 2735, 640, 74); c.stroke();
    c.fillStyle = cl; m.ring(c, 2735, 640, 26); c.fill();
  }
  function quad(u) { // a point on the cable between battery and motor
    const a = u < 0.4 ? [[2368, 392], [2470, 392], [2480, 520], u / 0.4] : [[2480, 520], [2500, 640], [2735, 640], (u - 0.4) / 0.6], s = a[3], q = 1 - s;
    return [0, 1].map(i => q * q * a[0][i] + 2 * q * s * a[1][i] + s * s * a[2][i]);
  }

  // ---- hills, mosque, trees
  function ridge(w, base, amp, seed, waves, fine) {
    const r = dice(seed), ph = Array.from({ length: 6 }, () => r() * TAU);
    return x => { const u = x / w * TAU; return base - amp * (0.55 + 0.5 * (0.52 * Math.sin(u * (waves === 11 ? 2 : 3) + ph[0]) + 0.26 * Math.sin(u * 5 + ph[1]) + 0.13 * Math.sin(u * waves + ph[2]) + 0.06 * Math.sin(u * 19 + ph[3]) + (fine ? 0.03 * Math.sin(u * 41 + ph[4]) : 0))); };
  }
  function hills(c, w, h, base, amp, col, ground, seed, waves, extra) {
    const y = ridge(w, base, amp, seed, waves, !extra.trees);
    c.beginPath(); c.moveTo(0, h); for (let x = 0; x <= w; x += 2) c.lineTo(x, y(x)); c.lineTo(w, h); c.closePath();
    c.fillStyle = shade(c, 0, base - amp, 0, base + amp * 1.2, [col, mix(col, ground, 0.75)]); c.fill();
    if (extra.mosque) { // Faisal Mosque under the hills
      const x = w * extra.mosque, b = y(x) + 5, s = h * 0.1; c.fillStyle = extra.tint;
      c.beginPath(); c.moveTo(x - s * 0.62, b); c.lineTo(x - s * 0.1, b - s * 0.5); c.lineTo(x + s * 0.1, b - s * 0.5); c.lineTo(x + s * 0.62, b); c.fill();
      [-0.8, -0.52, 0.52, 0.8].forEach(d => { const m = x + d * s, t = Math.abs(d) > 0.6 ? 1 : 0.92; c.beginPath(); c.moveTo(m - 1.6, b); c.lineTo(m - 1, b - s * t * 0.86); c.lineTo(m, b - s * t); c.lineTo(m + 1, b - s * t * 0.86); c.lineTo(m + 1.6, b); c.fill(); });
    }
    if (extra.trees) {
      const r = dice(seed + 9), n = Math.round(w / 26); c.fillStyle = mix(col, extra.night ? '#000000' : '#2e5a44', 0.28);
      for (let i = 0; i < n; i++) { const x = 8 + r() * (w - 16), q = (5 + r() * 9) * extra.trees, b = y(x) + 2 + r() * 8; c.beginPath(); c.ellipse(x, b - q * 0.6, q * (0.4 + r() * 0.3), q * 0.6, 0, 0, TAU); c.fill(); c.fillRect(x - 0.6, b - q * 0.2, 1.2, q * 0.5); }
    }
  }
  function tree(c, x, y, s, col) { c.fillStyle = mix(col, '#1a120a', 0.45); c.fillRect(x - s * 0.04, y - s * 0.4, s * 0.08, s * 0.4); [[0, 0.72, 0.3], [-0.2, 0.56, 0.22], [0.21, 0.58, 0.22], [0.02, 0.5, 0.26]].forEach((q, i) => { c.fillStyle = i ? col : mix(col, '#ffffff', 0.08); c.beginPath(); c.arc(x + q[0] * s, y - q[1] * s, q[2] * s, 0, TAU); c.fill(); }); }

  // ---- the petrol station
  function station(c, m, w) {
    const k = m.k, g = m.g, top = Math.max(m.y(3050), 330 * m.k * 0.62), right = w + 40, left = Math.min(-20, m.x(-1500));
    c.fillStyle = '#7d7468'; [m.x(-560), m.x(2950)].forEach(x => c.fillRect(x, top, 130 * k, g - top)); // pillars
    c.fillStyle = shade(c, 0, top - 330 * k, 0, top, ['#f3ece0', '#d9cfbf']); c.fillRect(left, top - 330 * k, right - left, 330 * k); // roof
    c.fillStyle = '#c4473a'; c.fillRect(left, top - 120 * k, right - left, 90 * k);
    c.fillStyle = 'rgba(40,30,20,.16)'; c.fillRect(left, top, right - left, 60 * k);
    c.fillStyle = 'rgba(60,45,30,.10)'; c.beginPath(); c.moveTo(m.x(-1300), g); c.lineTo(m.x(-1000), top + 60 * k); c.lineTo(m.x(3500), top + 60 * k); c.lineTo(m.x(3900), g); c.fill();
  }
  function pump(c, m, t) {
    const k = m.k, x = -760;
    c.fillStyle = '#a59b8c'; m.box(c, x - 320, 130, x + 420, 0, 20); c.fill();
    c.fillStyle = shade(c, m.x(x - 200), 0, m.x(x + 300), 0, ['#d95547', '#a93529']); m.box(c, x - 200, 1720, x + 300, 120, 40); c.fill();
    c.fillStyle = '#f7f1e6'; m.box(c, x - 140, 1640, x + 240, 1240, 24); c.fill();
    c.fillStyle = '#2b2520'; m.box(c, x - 105, 1600, x + 205, 1440, 12); c.fill();
    c.fillStyle = '#ffb35c'; for (let i = 0; i < 5; i++) { m.box(c, x - 82 + i * 56, 1566, x - 46 + i * 56, 1474, 6); c.fill(); }
    c.fillStyle = '#7f281f'; m.box(c, x - 140, 1160, x + 240, 340, 20); c.fill();
    // hose to the filler neck
    c.strokeStyle = '#1c1815'; c.lineCap = 'round'; c.lineWidth = 46 * k; c.stroke(m.path('M ' + (x + 300) + ' 1300 C ' + (x + 640) + ' 1280 ' + (x + 380) + ' 120 -130 420 Q 60 560 250 820'));
    c.fillStyle = '#1c1815'; m.box(c, 200, 905, 330, 790, 26); c.fill();
    // petrol on its way
    c.fillStyle = '#ffb35c'; for (let i = 0; i < 5; i++) { const u = (t * 0.45 + i / 5) % 1, q = cubic([x + 300, 1300], [x + 640, 1280], [x + 380, 120], [-130, 420], u); m.ring(c, q[0], q[1], 17); c.fill(); }
  }
  function cubic(a, b, d, e, u) { const v = 1 - u; return [0, 1].map(i => v * v * v * a[i] + 3 * v * v * u * b[i] + 3 * v * u * u * d[i] + u * u * u * e[i]); }
  let puff = null;
  function smoke(c, m, t) { // from the tail pipe: one soft round picture, placed many times
    if (!puff) { puff = document.createElement('canvas'); puff.width = puff.height = 128; const q = puff.getContext('2d'), g = q.createRadialGradient(64, 64, 0, 64, 64, 64); g.addColorStop(0, 'rgba(74,66,57,.85)'); g.addColorStop(0.45, 'rgba(78,70,60,.42)'); g.addColorStop(1, 'rgba(84,76,66,0)'); q.fillStyle = g; q.fillRect(0, 0, 128, 128); }
    for (let i = 0; i < 16; i++) {
      const u = (t * 0.13 + i / 16) % 1, a = i * 2.4, x = m.x(-20 - u * 1900 - Math.cos(a) * 90 * u), y = m.y(255 + u * u * 1050 + Math.sin(a + t * 0.6) * 190 * u), r = (80 + u * 620) * m.k;
      c.globalAlpha = 0.62 * Math.pow(1 - u, 1.3) * Math.min(1, u * 10); c.drawImage(puff, x - r, y - r, r * 2, r * 2);
    }
    c.globalAlpha = 1;
  }

  // ---- at home, at night: the wall, the house with solar panels, the charger
  function house(c, m, w, look, night) {
    const k = m.k, g = m.g, x = m.x(3500), wide = Math.max(1700 * k, w - x + 40), top = Math.max(m.y(2500), 560 * k), drop = top - m.y(2500), lit = night ? '#ffd98a' : '#9fc3cf';
    const wall = night ? '#27475a' : '#e9e1d2', side = night ? '#1c3646' : '#d7cdba';
    c.fillStyle = wall; c.fillRect(x, top, wide, g - top);
    c.fillStyle = side; c.fillRect(x - 60 * k, top - 90 * k, wide, 110 * k);
    // solar panels on the roof
    c.save(); for (let i = 0; i < 4; i++) { const a = x + (180 + i * 520) * k; if (a > w) break; c.fillStyle = night ? '#16334a' : '#23506b'; c.beginPath(); c.moveTo(a, top - 90 * k); c.lineTo(a + 170 * k, top - 480 * k); c.lineTo(a + 560 * k, top - 480 * k); c.lineTo(a + 430 * k, top - 90 * k); c.fill(); c.strokeStyle = night ? 'rgba(150,200,230,.35)' : 'rgba(255,255,255,.5)'; c.lineWidth = Math.max(0.7, 10 * k); c.beginPath(); c.moveTo(a + 85 * k, top - 285 * k); c.lineTo(a + 495 * k, top - 285 * k); c.moveTo(a + 215 * k, top - 90 * k); c.lineTo(a + 365 * k, top - 480 * k); c.stroke(); } c.restore();
    const win = 1950 - drop / k * 0.75; [[300, win, 620, 700], [1300, win, 620, 700]].forEach(q => {
      const wx = x + q[0] * k; if (wx > w) return;
      c.fillStyle = lit; c.fillRect(wx, m.y(q[1]), q[2] * k, q[3] * k); c.strokeStyle = side; c.lineWidth = 46 * k; c.strokeRect(wx, m.y(q[1]), q[2] * k, q[3] * k); c.beginPath(); c.moveTo(wx + q[2] * k / 2, m.y(q[1])); c.lineTo(wx + q[2] * k / 2, m.y(q[1] - q[3])); c.stroke();
      if (night) { const gy = m.y(win - 350), gl = c.createRadialGradient(wx + 310 * k, gy, 50 * k, wx + 310 * k, gy, 1100 * k); gl.addColorStop(0, 'rgba(255,217,138,.28)'); gl.addColorStop(1, 'rgba(255,217,138,0)'); c.fillStyle = gl; c.fillRect(wx - 900 * k, gy - 1100 * k, 2400 * k, 2200 * k); }
    });
    // boundary wall behind the car
    c.fillStyle = night ? '#1d3848' : '#ded5c5'; const l = Math.min(0, m.x(-2600)); c.fillRect(l, m.y(1050), x - l, g - m.y(1050)); c.fillStyle = night ? '#2a4c60' : '#efe8db'; c.fillRect(l, m.y(1110), x - l, 80 * k);
  }
  function charger(c, m, t, night) {
    const k = m.k, x = -560;
    c.fillStyle = night ? '#35586a' : '#5e7885'; m.box(c, x - 60, 700, x + 60, 0, 10); c.fill();
    c.fillStyle = shade(c, m.x(x - 190), 0, m.x(x + 190), 0, ['#f4fafc', '#c3d5dd']); m.box(c, x - 190, 1420, x + 190, 640, 70); c.fill();
    c.fillStyle = '#0b2733'; m.box(c, x - 130, 1350, x + 130, 1120, 30); c.fill();
    c.fillStyle = GREEN; const f = (t * 0.5) % 1; for (let i = 0; i < 4; i++) { c.globalAlpha = i / 4 <= f ? 1 : 0.25; m.box(c, x - 100 + i * 54, 1290, x - 62 + i * 54, 1180, 8); c.fill(); } c.globalAlpha = 1;
    c.strokeStyle = night ? '#08151c' : '#14232b'; c.lineCap = 'round'; c.lineWidth = 48 * k; c.stroke(m.path('M ' + (x + 60) + ' 860 C ' + (x + 330) + ' 760 ' + (x + 180) + ' 40 -120 200 Q 60 330 195 700'));
    c.fillStyle = '#14232b'; m.box(c, 150, 775, 285, 660, 30); c.fill();
    for (let i = 0; i < 6; i++) { const u = (t * 0.4 + i / 6) % 1, q = cubic([x + 60, 860], [x + 330, 760], [x + 180, 40], [-120, 200], u); c.fillStyle = '#97e33c'; m.ring(c, q[0], q[1], 19); c.fill(); }
  }

  class Scene {
    constructor(canvas, opt) {
      this.cv = canvas; this.c = canvas.getContext('2d'); this.cut = 0.5; this.t = 0; this.way = 0; this.v = 0; this.last = 0; this.raf = 0;
      this.o = Object.assign({ place: 'road', state: 'off', speed: 0, kw: 0, soc: 80, cells: null, weak: null, sky: null, split: false, still: false, scale: 1, shift: 0 }, opt);
      this.calm = matchMedia('(prefers-reduced-motion:reduce)').matches;
      this.seen = true;
      if (root.ResizeObserver) new ResizeObserver(() => this.size()).observe(canvas); else addEventListener('resize', () => this.size());
      if (root.IntersectionObserver) new IntersectionObserver(e => { this.seen = e[e.length - 1].isIntersecting; this.wake(); }).observe(canvas);
      document.addEventListener('visibilitychange', () => this.wake());
      this.size();
    }
    set(o) { const was = this.key(); Object.assign(this.o, o); if (this.o.state === 'driving' && !this.last) this.v = this.o.speed; if (was !== this.key()) this.art = null; this.draw(); this.wake(); }
    key() { const o = this.o; return [o.place, o.sky, o.state === 'off', o.split].join(); }
    sky() { return this.o.sky || skyAt(new Date()); }
    size() {
      const r = this.cv.getBoundingClientRect(); if (!r.width || !r.height) return;
      const d = Math.min(2.5, root.devicePixelRatio || 1), w = Math.round(r.width), h = Math.round(r.height);
      if (this.w === w && this.h === h && this.d === d) return;
      this.w = w; this.h = h; this.d = d; this.cv.width = Math.round(w * d); this.cv.height = Math.round(h * d); this.art = null; this.draw(); this.wake();
    }
    moving() { const o = this.o; return !this.calm && !o.still && (o.split || o.state === 'driving' || o.state === 'charging' || this.v > 0.5); }
    wake() { if (!this.raf && this.seen && !document.hidden && this.moving()) { this.last = 0; this.raf = requestAnimationFrame(x => this.tick(x)); } }
    tick(x) {
      this.raf = 0;
      const dt = (x - (this.last || x - 34)) / 1000;
      if (dt >= 0.031) { // 30 pictures a second: smooth, and half the work for a cheap phone
        this.last = x; const d = Math.min(dt, 0.1), want = this.o.state === 'driving' && this.o.place === 'road' ? this.o.speed : 0;
        this.v += (want - this.v) * Math.min(1, d * 2.2); this.t += d; this.way += this.v / 3.6 * d; this.draw();
      }
      if (this.seen && !document.hidden && this.moving()) this.raf = requestAnimationFrame(y => this.tick(y));
    }
    picture(w, h, f) { const cv = document.createElement('canvas'); cv.width = Math.max(1, Math.ceil(w * this.d)); cv.height = Math.max(1, Math.ceil(h * this.d)); const c = cv.getContext('2d'); c.scale(this.d, this.d); f(c); cv._w = w; cv._h = h; return cv; }
    // the still pictures of one place
    make(place) {
      const w = this.w, h = this.h, o = this.o, name = place === 'pump' ? 'haze' : place === 'home' && o.split ? 'night' : this.sky(), L = SKY[name], night = L[6];
      const road = h - Math.max(26, h * (o.split ? 0.13 : 0.115)), carW = Math.min(w * (place === 'road' ? 0.8 : 0.62), h * (o.split ? 1.12 : 1.5), 760) * o.scale;
      const m = new Mm((w - carW) / 2 + (place === 'road' ? 0 : w * 0.05) + o.shift * w, road, carW / 3300), a = { place, L, night, m, road, name };
      a.back = this.picture(w, h, c => {
        c.fillStyle = shade(c, 0, 0, 0, road, [[0, L[0]], [0.92, L[1]], [1, L[1]]]); c.fillRect(0, 0, w, h);
        if (name === 'night') { const r = dice(7); for (let i = 0; i < 90; i++) { const y = r() * road * 0.6; c.fillStyle = 'rgba(255,255,255,' + ((0.12 + r() * 0.5) * (1 - y / road)).toFixed(2) + ')'; c.beginPath(); c.arc(r() * w, y, 0.5 + r() * 0.8, 0, TAU); c.fill(); } }
        if (name === 'haze') { const s = c.createRadialGradient(w * 0.2, h * 0.2, 4, w * 0.2, h * 0.2, h * 0.5); s.addColorStop(0, 'rgba(255,246,224,.95)'); s.addColorStop(0.12, 'rgba(255,240,210,.55)'); s.addColorStop(1, 'rgba(255,240,210,0)'); c.fillStyle = s; c.fillRect(0, 0, w, h); }
        if (name === 'day' && place !== 'road') { c.fillStyle = 'rgba(255,255,255,.8)'; }
      });
      const fw = Math.round(w * 1.6), nw = Math.round(w * 1.9), hi = Math.min(h, w * 0.75);
      a.far = this.picture(fw, h, c => hills(c, fw, h, road - hi * 0.2, hi * 0.22, L[2], L[4], 5, 11, { mosque: name === 'haze' ? 0 : place === 'road' ? 0.63 : 0.2, tint: mix(L[2], L[1], 0.45) }));
      a.near = this.picture(nw, h, c => hills(c, nw, h, road - hi * 0.055, hi * 0.1, L[3], L[4], 23, 3, { trees: name === 'haze' ? 0 : Math.max(1, hi / 330), night }));
      a.ground = this.picture(w, h, c => {
        c.fillStyle = L[4]; c.fillRect(0, road - 7, w, h); c.fillStyle = L[5]; c.fillRect(0, road - 5, w, h); c.fillStyle = 'rgba(0,0,0,.08)'; c.fillRect(0, road - 5, w, 1);
        if (place === 'pump') station(c, m, w);
        if (place === 'home') { house(c, m, w, L, night); if (o.split) { tree(c, m.x(-2300), road, 1500 * m.k, night ? '#214a3c' : '#5b9a5f'); } c.fillStyle = L[5]; c.fillRect(0, road - 5, w, h); }
        if (place !== 'road') { c.fillStyle = 'rgba(255,255,255,' + (night ? 0.03 : 0.12) + ')'; c.fillRect(0, road + 10 * m.k, w, 14 * m.k); }
      });
      a.car = this.picture(w, h, c => drawBody(c, m, night, o.state !== 'off' || o.split, place === 'pump'));
      return a;
    }
    world(a, c) {
      const w = this.w, h = this.h, o = this.o, m = a.m, px = this.way * 1000 * m.k, put = (im, x) => c.drawImage(im, x || 0, 0, im._w, im._h);
      const strip = (im, off) => { for (let x = -((off % im._w) + im._w) % im._w; x < w; x += im._w) put(im, x); };
      put(a.back); strip(a.far, px * 0.015); strip(a.near, px * 0.09); put(a.ground);
      if (a.place === 'road') {
        c.strokeStyle = a.night ? 'rgba(241,248,251,.3)' : 'rgba(15,36,48,.26)'; c.lineWidth = 3; c.lineCap = 'round'; c.beginPath();
        for (let x = -((px * 0.55) % 92); x < w + 92; x += 92) { c.moveTo(x, a.road + 21); c.lineTo(x + 40, a.road + 21); } c.stroke();
      }
      const bob = this.v > 3 ? Math.sin(this.t * 9) * Math.min(0.6, this.v / 90) : a.place === 'pump' && !this.calm ? Math.sin(this.t * 38) * 0.35 : 0;
      if (a.place === 'pump') smoke(c, m, this.t + 9);
      c.save(); c.translate(0, bob); put(a.car);
      if (a.place === 'pump') petrolParts(c, m); else electricParts(c, m, o, this.t);
      if (a.night && o.state !== 'off' && a.place === 'road') [[900, 5, 0.1], [800, 140, 0.14], [720, 300, 0.18]].forEach(z => { c.fillStyle = shade(c, m.x(3245), 0, m.x(4900), 0, ['rgba(255,246,216,' + z[2] + ')', 'rgba(255,246,216,0)']); c.fill(m.path('M 3245 680 L 4900 ' + z[0] + ' L 4900 ' + z[1] + ' Z')); });
      c.restore();
      [REAR, FRONT].forEach(x => wheel(c, m, x, this.way / (WHEEL / 1000)));
      if (a.place === 'pump') pump(c, m, this.t); else if (a.place === 'home') charger(c, m, this.t, a.night);
    }
    draw() {
      if (!this.w) return;
      const c = this.c, o = this.o;
      if (!this.art) this.art = o.split ? [this.make('pump'), this.make('home')] : [this.make(o.place)];
      c.setTransform(this.d, 0, 0, this.d, 0, 0); c.clearRect(0, 0, this.w, this.h);
      if (!o.split) { this.world(this.art[0], c); return; }
      const x = Math.round(this.w * this.cut);
      [[this.art[0], 0, x], [this.art[1], x, this.w - x]].forEach(p => { if (p[2] <= 0) return; c.save(); c.beginPath(); c.rect(p[1], 0, p[2], this.h); c.clip(); this.world(p[0], c); c.restore(); });
    }
    get night() { return SKY[this.sky()][6]; }
  }
  root.EcoScene = Scene; root.EcoScene.skyAt = skyAt; root.EcoScene.socColour = socColour;
})(window);
