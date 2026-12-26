// ------------------------------------------------------------------ maps
// OpenStreetMap's own tiles: no key. (CARTO's dark tiles now need one and print "API KEY REQUIRED".)
// The dark look is a CSS filter on the tile layer. OpenStreetMap asks for a Referer and the credit line.
const TILES = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const MAX_KMH = 130; // faster than this car can go, so a GPS mistake (the server uses the same limit)
const BANDS = [[30, '#5aa800', '0–30 km/h'], [60, '#0090c8', '30–60'], [90, '#d98a00', '60–90'], [1e9, '#e5484d', '90+']];
const bandOf = v => BANDS.findIndex(b => v < b[0]);
const speedLegend = () => legend(BANDS.map(b => [b[2], b[1]]));
function hav(a, b) { const r = Math.PI / 180, dla = (b[1] - a[1]) * r, dlo = (b[2] - a[2]) * r, x = Math.pow(Math.sin(dla / 2), 2) + Math.cos(a[1] * r) * Math.cos(b[1] * r) * Math.pow(Math.sin(dlo / 2), 2); return 12742 * Math.asin(Math.sqrt(Math.min(1, x))); }

function killMaps() { Object.keys(S.maps).forEach(k => { try { S.maps[k].remove(); } catch (e) { return; } }); S.maps = {}; }
function baseMap(el, key) {
  if (!window.L) { el.innerHTML = emptyBox('map', 'The map could not load. Check the internet connection and reload the page.'); return null; }
  const m = L.map(el, {preferCanvas: true, zoomSnap: 0.5, wheelPxPerZoomLevel: 90}).setView([33.6844, 73.0479], 11);
  const layer = L.tileLayer(TILES, {maxZoom: 19, referrerPolicy: 'strict-origin-when-cross-origin', attribution: '&copy; <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">OpenStreetMap</a> contributors'}).addTo(m);
  let bad = 0, msg = null;
  layer.on('tileerror', () => { if (++bad === 4 && !msg) { msg = document.createElement('div'); msg.className = 'mapmsg'; msg.textContent = 'The street pictures are not loading. Cars and routes are still in the right place.'; el.appendChild(msg); } });
  layer.on('tileload', () => { bad = 0; if (msg) { msg.remove(); msg = null; } });
  // measured again whenever the box changes size: a map made in a 0 px box stays grey
  const ro = new ResizeObserver(() => { if (el.isConnected) m.invalidateSize(false); });
  ro.observe(el); m.on('unload', () => ro.disconnect());
  m.on('dragstart', () => { m._follow = null; });
  S.maps[key] = m;
  return m;
}
// Leaflet ignores a new view while a zoom is still gliding, so the fit waits for the end of it
function fitTo(m, pts, opt) {
  requestAnimationFrame(() => {
    if (!m.getContainer().isConnected) return;
    const fit = () => { m.invalidateSize(false); m.fitBounds(L.latLngBounds(pts), Object.assign({animate: false}, opt)); };
    if (m._animatingZoom) m.once('zoomend', fit); else fit();
  });
}
function pinIcon(c) {
  const s = n(st(c).soc);
  return L.divIcon({className: '', iconSize: [36, 36], iconAnchor: [18, 18], html: '<div class="carpin" style="background:' + STATES[stateKey(c)][2] + '">' + (s == null ? '' : Math.round(s)) + '</div>'});
}
// moves a marker smoothly to its new place
function glide(mk, to) {
  const a = mk.getLatLng(), t0 = performance.now(), far = hav([0, a.lat, a.lng], [0, to[0], to[1]]) > 1;
  cancelAnimationFrame(mk._raf);
  if (far || document.hidden || matchMedia('(prefers-reduced-motion:reduce)').matches) { mk.setLatLng(to); return; }
  const step = t => { const k = Math.min(1, (t - t0) / 1200); if (!mk._map) return; mk.setLatLng([a.lat + (to[0] - a.lat) * k, a.lng + (to[1] - a.lng) * k]); if (k < 1) mk._raf = requestAnimationFrame(step); };
  mk._raf = requestAnimationFrame(step);
}
function popupHtml(c) {
  const s = st(c);
  return '<b style="font-size:16px">' + esc(c.vehicle) + '</b> ' + pill(c) + '<br>' + esc(cust(c)) + '<br>Battery <b>' + f(s.soc) + '%</b>, range <b>' + f(rangeOf(c)) + ' km</b>' + (s.spd != null ? ', <b>' + f(s.spd) + ' km/h</b>' : '') +
    '<br><span class="muted">Location ' + ago(s.gps_t || c.seen) + '</span><br><a href="#" data-do="open" ' + arg(c.vehicle) + '>Open this car</a>';
}
function drawCars(m, cars, fit) {
  if (!m) return;
  m._cars = m._cars || {};
  const pts = [], seen = {};
  cars.filter(hasLoc).forEach(c => {
    const s = st(c), ll = [n(s.lat), n(s.lon)], k = c.vehicle, look = stateKey(c) + '|' + Math.round(n(s.soc));
    pts.push(ll); seen[k] = 1;
    let mk = m._cars[k];
    if (!mk) { mk = m._cars[k] = L.marker(ll, {icon: pinIcon(c), title: k, alt: k}).addTo(m).bindPopup(() => popupHtml(carBy(k))); }
    else { const o = mk.getLatLng(); if (o.lat !== ll[0] || o.lng !== ll[1]) glide(mk, ll); if (mk._look !== look) mk.setIcon(pinIcon(c)); }
    mk._look = look;
    const p = liveOf(c), tip = p && n(p.spd) > 2 ? k + ' · ' + Math.round(p.spd) + ' km/h' : k;
    if (mk._tip !== tip) { mk.unbindTooltip(); mk.bindTooltip(esc(tip), {permanent: true, direction: 'top', offset: [0, -18], className: 'lv'}); mk._tip = tip; }
    const tr = S.trail[norm(k)];
    if (tr && tr.length > 1) { if (mk._tr) mk._tr.remove(); mk._tr = L.layerGroup(runs(tr, []).map(line)).addTo(m); }
    if (m._follow === k) m.panTo(ll);
  });
  Object.keys(m._cars).forEach(k => { if (!seen[k]) { m._cars[k].remove(); if (m._cars[k]._tr) m._cars[k]._tr.remove(); delete m._cars[k]; } });
  if (fit && pts.length) fitTo(m, pts, {padding: [60, 60], maxZoom: 14});
}

// ------------------------------------------------------------------ routes
// Points no car could reach in the time are GPS mistakes ("teleporting"). A single one is dropped.
// If the next points agree with the new place, the car really is there (GPS came back): a break.
function cleanTrack(points, breaks) {
  const p = (points || []).filter(x => n(x[1]) && n(x[2])), br = {}, res = [];
  const kmh = (a, b) => hav(a, b) / Math.max(1, b[0] - a[0]) * 3600000;
  if (breaks) { breaks.forEach(i => { br[i] = 1; }); return {pts: p, br: br, dropped: 0}; }
  let dropped = 0;
  p.forEach((q, i) => {
    const z = res[res.length - 1];
    if (!z) { res.push(q); return; }
    if (q[0] <= z[0]) return;
    if (hav(z, q) > 0.08 && kmh(z, q) > MAX_KMH) {
      const nx = p[i + 1], nn = p[i + 2];
      if (nx && nn && kmh(q, nx) < MAX_KMH && kmh(nx, nn) < MAX_KMH && kmh(z, nx) > MAX_KMH) { br[res.length] = 1; res.push(q); } else dropped++;
      return;
    }
    if (q[0] - z[0] > 5 * 60000) br[res.length] = 1;
    res.push(q);
  });
  return {pts: res, br: br, dropped: dropped};
}
// neighbouring points in the same speed band become one line, so a day is a few dozen lines and not thousands
function runs(p, br) {
  const res = [];
  let cur = null;
  for (let i = 1; i < p.length; i++) {
    if (br[i]) { cur = null; continue; }
    const b = bandOf((p[i - 1][3] + p[i][3]) / 2 || 0);
    if (!cur || cur.b !== b) { cur = {b: b, ll: [[p[i - 1][1], p[i - 1][2]]]}; res.push(cur); }
    cur.ll.push([p[i][1], p[i][2]]);
  }
  return res;
}
const line = r => L.polyline(r.ll, {color: BANDS[r.b][1], weight: 5, opacity: 0.95, smoothFactor: 1.2, interactive: false});
function routeStats(t) {
  const p = t.pts, share = [0, 0, 0, 0];
  let km = 0, move = 0, top = 0;
  for (let i = 1; i < p.length; i++) {
    if (t.br[i]) continue;
    const d = hav(p[i - 1], p[i]), v = p[i][3] || 0;
    km += d; if (v > 2) move += p[i][0] - p[i - 1][0];
    if (v > 2) share[bandOf(v)] += d;
    top = Math.max(top, v);
  }
  return {km: km, move: move, top: top, share: share};
}
