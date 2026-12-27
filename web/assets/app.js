// Shared by the app-like pages (My EcoSafar, live trip, battery passport): words, numbers and dates in both
// languages, the server or the demo car behind it, charts, maps.
(function (root) {
  'use strict';
  if (!window.ResizeObserver) window.ResizeObserver = class { constructor(f) { this.f = f; } observe() { addEventListener('resize', this.f); } disconnect() { removeEventListener('resize', this.f); } }; // before iOS 13.4
  const el = document.getElementById('app'), q = new URLSearchParams(location.search), W = root.ES_WORDS;
  const keep = (k, v) => { try { if (v === undefined) return localStorage.getItem(k); if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch (e) { return null; } return v; };
  const esc = v => String(v == null ? '' : v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const A = root.App = { el, esc, keep, demo: q.has('demo'), frame: q.has('frame'), lang: 'en' };

  // ---- language
  A.setLang = (l, save) => { A.lang = l === 'ur' ? 'ur' : 'en'; if (save) keep('es_lang', A.lang); const h = document.documentElement; h.lang = A.lang; h.dir = A.lang === 'ur' ? 'rtl' : 'ltr'; };
  A.setLang(q.get('lang') || keep('es_lang') || 'en');
  const T = A.T = (k, v) => { let s = W[k] ? W[k][A.lang === 'ur' ? 1 : 0] : k; Object.keys(v || {}).forEach(x => { s = s.split('{' + x + '}').join(v[x]); }); return s; };

  // ---- numbers and dates. n(): a number or null, whatever comes in
  const n = A.n = v => { const x = typeof v === 'number' ? v : v == null || v === '' ? NaN : Number(v); return isFinite(x) ? x : null; };
  A.f = (v, d) => { const x = n(v); return x == null ? '–' : x.toLocaleString('en-US', { minimumFractionDigits: d || 0, maximumFractionDigits: d || 0 }); };
  // a figure and its unit: "27 °C" stays in this order in Urdu as well, "5 سال" is read from the right
  A.u = (v, d, unit) => { const x = '<bdi class="v">' + A.f(v, d) + '</bdi>' + (unit ? ' <small>' + unit + '</small>' : ''); return unit && !/[\u0600-\u06ff]/.test(unit) ? '<bdi dir="ltr">' + x + '</bdi>' : x; };
  A.rs = v => '<bdi dir="ltr">Rs ' + A.f(v) + '</bdi>';
  let shift = 0, t0 = Date.now();
  A.now = () => (A.demo ? A.demoNow + Date.now() - t0 : Date.now());
  const pad = x => (x < 10 ? '0' : '') + x, loc = () => (A.lang === 'ur' ? 'ur-PK-u-nu-latn' : 'en-GB');
  A.hm = t => { const d = new Date(t); return pad(d.getHours()) + ':' + pad(d.getMinutes()); };
  A.ymd = t => { const d = new Date(t); return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); };
  A.date = (t, o) => new Date(t).toLocaleDateString(loc(), o || { day: 'numeric', month: 'short' });
  A.dayDate = s => { const p = String(s).split('-'); return new Date(+p[0], p[1] - 1, +p[2]).getTime(); };
  A.day = t => { const a = A.ymd(A.now()), b = A.ymd(t); return a === b ? T('today') : A.ymd(A.now() - 864e5) === b ? T('yesterday') : A.date(t, { weekday: 'short', day: 'numeric', month: 'short' }); };
  A.ago = t => { if (!t) return T('never'); const m = Math.floor((A.now() - t) / 60000); return m < 1 ? T('now') : m < 60 ? T('ago_m', { n: m }) : m < 1440 ? T('ago_h', { n: Math.floor(m / 60) }) : T('ago_d', { n: Math.floor(m / 1440) }); };
  A.dur = ms => { const m = Math.max(0, Math.round(ms / 60000)); return m < 60 ? m + ' ' + T('min') : '<bdi dir="ltr">' + Math.floor(m / 60) + ':' + pad(m % 60) + '</bdi> ' + T('h'); };
  A.sum = (a, g) => a.reduce((s, x) => s + (n(g ? g(x) : x) || 0), 0);

  // ---- the same sums as the Drive app and the server
  A.SUM = { kmL: 14, eff: 0.92, co2L: 2.31, co2Kwh: 0.45 };
  A.saving = (km, kwh, s) => { const g = kwh / 0.92, p = n(s && s.petrol) || 305, e = n(s && s.kwh) || 60; return { petrol: km / 14 * p, power: g * e, rs: km / 14 * p - g * e, litres: km / 14, co2: km / 14 * 2.31 - g * 0.45, p, e }; };

  const P = { back: '<path d="M15 5l-7 7 7 7"/>', car: '<path d="M4 16v-4l2.4-5.2A2 2 0 018.2 5.6h7.6a2 2 0 011.8 1.2L20 12v4M3 16h18v2.5H3zM4 12h16"/><circle cx="7.5" cy="15" r=".8"/><circle cx="16.5" cy="15" r=".8"/>', trips: '<circle cx="6" cy="18.5" r="2.2"/><circle cx="18" cy="5.5" r="2.2"/><path d="M8.2 18.5H15a3.2 3.2 0 000-6.4H9a3.2 3.2 0 010-6.6h6.8"/>', battery: '<rect x="3" y="7" width="16" height="10" rx="2"/><path d="M21.5 10.5v3M6.5 10v4M10 10v4M13.5 10v4"/>', charging: '<path d="M13 2.5L5 13.5h6l-1 8 8-11h-6z"/>', more: '<path d="M4 7h16M4 12h16M4 17h16"/>',
    pin: '<path d="M12 21s7-6.4 7-11.5A7 7 0 005 9.500C5 14.600 12 21 12 21z"/><circle cx="12" cy="9.700" r="2.500"/>', share: '<path d="M12 15V4M8 7.500L12 3.500l4 4M5 12v7.500h14V12"/>', x: '<path d="M6 6l12 12M18 6L6 18"/>', next: '<path d="M9 5l7 7-7 7"/>', ok: '<path d="M5 12.500l4.500 4.500L19 7.500"/>', msg: '<path d="M4 5h16v11H9l-5 4z"/>', print: '<path d="M7 9V4h10v5M7 17H4v-7h16v7h-3M7 14h10v6H7z"/>' };
  A.ic = k => '<svg class="i" viewBox="0 0 24 24" aria-hidden="true">' + P[k] + '</svg>';

  // ---- server, or the demo car
  const TIMES = { t: 1, start: 1, end: 1, from: 1, to: 1, at: 1, seen: 1, made: 1, until: 1, last: 1, gps_t: 1, bms_t: 1, set_t: 1, now: 1 };
  let data = null, loading = null, days = 0;
  function moved(o, key) {
    if (Array.isArray(o)) return o.map(v => (key === 'points' && Array.isArray(v) ? [v[0] + shift].concat(v.slice(1)) : moved(v, key)));
    if (o && typeof o === 'object') { const r = {}; Object.keys(o).forEach(k => { const v = o[k]; r[k] = typeof v === 'number' && TIMES[k] && v > 1e12 ? v + shift : k === 'day' && typeof v === 'string' ? A.ymd(A.dayDate(v) + days * 864e5 + 432e5) : moved(v, k); }); return r; }
    return o;
  }
  async function demoData() {
    if (data) return data;
    loading = loading || fetch(new URL('../my/demo.json?v=' + el.dataset.demo, location.href)).then(r => r.json());
    const d = await loading; if (data) return data;
    const m = new Date(d.made), h = new Date(); // the demo's clock shows the time of day at which it was made, today
    A.demoNow = new Date(h.getFullYear(), h.getMonth(), h.getDate(), m.getUTCHours(), m.getUTCMinutes()).getTime(); t0 = Date.now(); shift = A.demoNow - d.made; data = d;
    days = Math.round((A.dayDate(A.ymd(A.demoNow)) - A.dayDate(m.toISOString().slice(0, 10))) / 864e5);
    data.shares = []; data.passport = '';
    return data;
  }
  function tour() { const i = Math.floor((Date.now() - t0) / 4000 * 1.6) % data.tour.length, p = data.tour[i]; return { vehicle: 'DEMO', at: A.now(), lat: p[0] / 1e5, lon: p[1] / 1e5, spd: p[2], kw: -p[3], soc: Math.max(20, Math.round(data.car.status.soc - i / data.tour.length * 20)), mode: 'Driving' }; }
  async function demoCall(b) {
    const d = await demoData(); await new Promise(r => setTimeout(r, 60));
    switch (b.web) {
      case 'car': { const c = moved(d.car); const p = tour(); Object.assign(c.status, { soc: p.soc, lat: p.lat, lon: p.lon, gps_t: p.at }); c.shares = d.shares; c.passport = d.passport; c.messages = d.read ? c.messages.map(m => Object.assign(m, { read: 1 })) : c.messages; return c; }
      case 'live': return { ok: true, now: A.now(), live: [tour()] };
      case 'track': return moved(d.tracks[b.start - shift] || { ok: true, points: [], breaks: [] });
      case 'curve': return moved(d.curves[b.start - shift] || { ok: true, points: [], gaps: [] });
      case 'share': if (b.stop) d.shares = d.shares.filter(s => s.id !== b.stop); else if (b.hours) d.shares = d.shares.concat([{ id: 'demo', until: A.now() + b.hours * 36e5, made: A.now(), name: b.name || '' }]).slice(-1); return { ok: true, share: d.shares[0] || null, shares: d.shares };
      case 'passport': if (b.on != null) d.passport = b.on ? 'demo' : ''; return { ok: true, passport: d.passport };
      case 'view': return { ok: true, now: A.now(), until: A.now() + 5e6, made: A.now() - 6e5, name: '', pos: tour() };
      case 'pass': return moved(d.pass);
      case 'read': d.read = 1; return { ok: true };
      default: return { ok: true };
    }
  }
  A.api = b => (A.demo ? demoCall(b) : EcoApi.call(b));
  /** A refusal or an error in the reader's language. What is not known here stays as the server said it. */
  A.why = e => {
    const m = String(e.message || ''), is = r => r.test(m);
    const w = e.setup ? 'in_setup' : e.offline ? 'offline' : is(/key is wrong/) ? 'in_wrong' : is(/Too many wrong/) ? 'in_wait' : is(/switched off|is blocked/) ? 'in_off' : is(/busy|requests|does not answer|did not work/) ? 'busy' : '';
    return w ? A.T(w) : m;
  };
  A.link = (page, id) => { const s = id === 'demo' ? '?demo' : '#' + id, base = /^https?:/.test(location.protocol) ? new URL('../' + page + '/', location.href).href.split('?')[0].split('#')[0] : el.dataset.site + '/' + page + '/'; return base + s; };

  A.toast = t => { document.querySelectorAll('.toast').forEach(x => x.remove()); const d = document.createElement('div'); d.className = 'toast'; d.setAttribute('role', 'status'); d.textContent = t; document.body.append(d); setTimeout(() => d.remove(), 2600); };
  A.copy = async t => { try { await navigator.clipboard.writeText(t); } catch (e) { const a = document.createElement('textarea'); a.value = t; document.body.append(a); a.select(); document.execCommand('copy'); a.remove(); } A.toast(T('copied')); };
  A.send = async (text, url) => { if (navigator.share) { try { await navigator.share({ text: text.replace(url, '').trim(), url }); return; } catch (e) { if (e.name === 'AbortError') return; } } root.open('https://wa.me/?text=' + encodeURIComponent(text), '_blank', 'noopener'); };

  // ---- charts, drawn as SVG at the width they have. Touch or move over them to read a value.
  const nice = (max, k) => { const s = Math.pow(10, Math.floor(Math.log10(max / k))), m = [1, 2, 2.5, 5, 10].find(x => x * s * k >= max) * s; return m; };
  A.draw = (box, f) => { // draws now and again when the width changes
    let w = 0; const go = () => { const x = Math.round(box.clientWidth); if (x && x !== w) { w = x; f(x); } };
    go(); const o = new ResizeObserver(() => { if (!box.isConnected) o.disconnect(); else go(); }); o.observe(box);
  };
  /** bars: [{ label, v (or [v1, v2]), tip }]; opt: { h, colours, unit, every } */
  A.bars = (box, list, opt) => A.draw(box, w => {
    const o = Object.assign({ h: 170, colours: ['var(--blue)', 'var(--green)'] }, opt), L = 34, B = 24, H = o.h, two = list.some(x => Array.isArray(x.v)), max = Math.max(1e-9, ...list.map(x => (two ? Math.max(...x.v) : x.v))), step = nice(max, 3), top = Math.ceil(max / step) * step;
    const slot = (w - L) / list.length, bw = Math.min(two ? 13 : 26, slot * (two ? 0.36 : 0.64)), y = v => H - B - v / top * (H - B - 10), every = Math.max(1, Math.ceil(38 / slot));
    let s = ''; for (let v = 0; v <= top + 1e-9; v += step) s += '<path class="grid" d="M' + L + ' ' + y(v).toFixed(1) + 'H' + w + '"/><text class="ax" x="' + (L - 6) + '" y="' + (y(v) + 4).toFixed(1) + '" text-anchor="end">' + A.f(v, step < 1 ? 1 : 0) + '</text>';
    list.forEach((b, i) => { const c = L + slot * (i + 0.5), vs = two ? b.v : [b.v]; vs.forEach((v, j) => { if (!(v > 0)) return; const x = c - (vs.length * bw + (vs.length - 1) * 2) / 2 + j * (bw + 2), t = y(v), r = Math.min(4, bw / 2, H - B - t); s += '<path fill="' + (b.colour || o.colours[j]) + '" d="M' + x.toFixed(1) + ' ' + (H - B) + 'V' + (t + r).toFixed(1) + 'q0-' + r + ' ' + r + '-' + r + 'h' + (bw - 2 * r).toFixed(1) + 'q' + r + ' 0 ' + r + ' ' + r + 'V' + (H - B) + 'z"/>'; });
      if ((list.length - 1 - i) % every === 0) s += '<text class="ax" x="' + c.toFixed(1) + '" y="' + (H - 6) + '" text-anchor="middle">' + esc(b.label) + '</text>'; });
    paint(box, w, H, s, o.title); point(box, w, x => { const i = Math.max(0, Math.min(list.length - 1, Math.floor((x - L) / slot))); return { x: L + slot * (i + 0.5), html: list[i].tip }; }, H - B);
  });
  /** lines: [{ pts: [[x, y]], colour, area, axis: 1 }]; opt: { h, x: v => text, y0, y1, gaps, tip: x => html } */
  A.lines = (box, sets, opt) => A.draw(box, w => {
    const o = Object.assign({ h: 190 }, opt), L = 34, R = sets.some(s => s.axis) ? 34 : 6, B = 24, H = o.h, xs = sets[0].pts, x0 = xs[0][0], x1 = xs[xs.length - 1][0] || 1, X = v => L + (v - x0) / Math.max(1e-9, x1 - x0) * (w - L - R);
    const scale = ax => { const ys = sets.filter(s => (s.axis || 0) === ax).flatMap(s => s.pts.map(p => p[1])), lo = ax || o.y0 != null ? (ax ? 0 : o.y0) : Math.min(0, ...ys), hi = !ax && o.y1 != null ? o.y1 : Math.max(1e-9, ...ys), st = nice(hi - lo, 4), top = o.y1 != null && !ax ? hi : lo + Math.ceil((hi - lo) / st) * st; return { lo, top, st, y: v => H - B - (v - lo) / (top - lo) * (H - B - 10) }; };
    const S = [scale(0), R > 10 ? scale(1) : null]; let s = '';
    (o.gaps || []).forEach(g => { s += '<rect class="gap" x="' + X(g.from).toFixed(1) + '" y="10" width="' + Math.max(1, X(g.to) - X(g.from)).toFixed(1) + '" height="' + (H - B - 10) + '"/>'; });
    for (let v = S[0].lo; v <= S[0].top + 1e-9; v += S[0].st) s += '<path class="grid" d="M' + L + ' ' + S[0].y(v).toFixed(1) + 'H' + (w - R) + '"/><text class="ax" x="' + (L - 6) + '" y="' + (S[0].y(v) + 4).toFixed(1) + '" text-anchor="end">' + A.f(v) + '</text>';
    if (S[1]) for (let v = 0; v <= S[1].top + 1e-9; v += S[1].st) s += '<text class="ax" x="' + (w - R + 6) + '" y="' + (S[1].y(v) + 4).toFixed(1) + '">' + A.f(v) + '</text>';
    const k = Math.max(2, Math.floor((w - L - R) / 74)); for (let i = 0; i <= k; i++) { const v = x0 + (x1 - x0) * i / k; s += '<text class="ax" x="' + X(v).toFixed(1) + '" y="' + (H - 6) + '" text-anchor="' + (i === 0 ? 'start' : i === k ? 'end' : 'middle') + '">' + esc(o.x(v)) + '</text>'; }
    sets.forEach(t => { const y = S[t.axis || 0].y; let d = ''; t.pts.forEach((p, i) => { d += (i && !(t.breaks && t.breaks(t.pts[i - 1], p)) ? 'L' : 'M') + X(p[0]).toFixed(1) + ' ' + y(p[1]).toFixed(1); }); if (t.area) s += '<path fill="' + t.colour + '" opacity=".16" d="' + d + 'L' + X(x1).toFixed(1) + ' ' + (H - B) + 'L' + X(x0).toFixed(1) + ' ' + (H - B) + 'z"/>'; s += '<path fill="none" stroke="' + t.colour + '" stroke-width="2.4" stroke-linejoin="round" d="' + d + '"/>'; });
    paint(box, w, H, s, o.title); if (o.tip) point(box, w, x => { const v = x0 + (x - L) / (w - L - R) * (x1 - x0); let b = xs[0]; xs.forEach(p => { if (Math.abs(p[0] - v) < Math.abs(b[0] - v)) b = p; }); return { x: X(b[0]), html: o.tip(b[0]) }; }, H - B);
  });
  function paint(box, w, h, s, title) { box.classList.add('chart'); box.innerHTML = '<svg style="direction:ltr" width="' + w + '" height="' + h + '" viewBox="0 0 ' + w + ' ' + h + '" role="img" aria-label="' + esc(title || '') + '">' + s + '<path class="at" d=""/></svg><div class="tip" hidden></div>'; }
  function point(box, w, f, low) {
    const tip = box.querySelector('.tip'), at = box.querySelector('.at');
    const go = e => { const r = box.getBoundingClientRect(), p = f(Math.max(0, Math.min(w, e.clientX - r.left))); if (!p.html) return; tip.innerHTML = p.html; tip.hidden = false; at.setAttribute('d', 'M' + p.x.toFixed(1) + ' 8V' + low); const tw = tip.offsetWidth; tip.style.left = Math.max(0, Math.min(w - tw, p.x - tw / 2)) + 'px'; };
    const off = () => { tip.hidden = true; at.setAttribute('d', ''); };
    box.onpointermove = go; box.onpointerdown = go; box.onpointerleave = off;
  }

  // ---- maps: OpenStreetMap, the route in the colours of its speed (the same bands as in the apps)
  A.BANDS = [[30, '#5aa800', '0–30'], [60, '#0090c8', '30–60'], [90, '#d98a00', '60–90'], [1e9, '#e5484d', '90+']];
  A.legend = () => '<p class="legend" dir="ltr">' + A.BANDS.map(b => '<span><i style="background:' + b[1] + '"></i>' + b[2] + '</span>').join('') + '<span>' + T('kmh') + '</span></p>';
  A.map = (box, o) => {
    const m = L.map(box, Object.assign({ preferCanvas: true, zoomSnap: 0.5, attributionControl: true, zoomControl: false }, o));
    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', { maxZoom: 19, referrerPolicy: 'strict-origin-when-cross-origin', attribution: '© <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">OpenStreetMap</a>' }).addTo(m);
    m.attributionControl.setPrefix(false); const r = new ResizeObserver(() => { if (box.isConnected) m.invalidateSize(false); else r.disconnect(); }); r.observe(box);
    return m;
  };
  A.route = (m, points, breaks) => {
    const cut = new Set(breaks || []), band = v => A.BANDS.findIndex(b => v < b[0]); let cur = null, all = [];
    points.forEach((p, i) => { all.push([p[1], p[2]]); if (!i || cut.has(i)) { cur = null; return; } const b = band(((points[i - 1][3] || 0) + (p[3] || 0)) / 2); if (!cur || cur.b !== b) { cur = { b, ll: [[points[i - 1][1], points[i - 1][2]]] }; cur.l = L.polyline(cur.ll, { color: A.BANDS[b][1], weight: 5, opacity: 0.95, interactive: false }).addTo(m); } cur.l.addLatLng([p[1], p[2]]); });
    return all;
  };
  A.dot = (ll, cls, html) => L.marker(ll, { interactive: false, keyboard: false, icon: L.divIcon({ className: '', iconSize: [0, 0], html: '<div class="pin ' + cls + '">' + (html || '') + '</div>' }) });
  A.glide = (mk, to) => { const a = mk.getLatLng(), s = performance.now(); cancelAnimationFrame(mk._r); if (document.hidden || Math.hypot(a.lat - to[0], a.lng - to[1]) > 0.02) { mk.setLatLng(to); return; } const go = t => { const k = Math.min(1, (t - s) / 1500); mk.setLatLng([a.lat + (to[0] - a.lat) * k, a.lng + (to[1] - a.lng) * k]); if (k < 1 && mk._map) mk._r = requestAnimationFrame(go); }; mk._r = requestAnimationFrame(go); };
  A.metres = (a, b) => { const r = Math.PI / 180, x = Math.sin((b[0] - a[0]) * r / 2) ** 2 + Math.cos(a[0] * r) * Math.cos(b[0] * r) * Math.sin((b[1] - a[1]) * r / 2) ** 2; return 12742000 * Math.asin(Math.min(1, Math.sqrt(x))); };
  A.ready = A.demo ? demoData() : Promise.resolve();
})(window);
