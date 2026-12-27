// ------------------------------------------------------------------ one car
const TABS = [['now', 'Now'], ['drive', 'Driving'], ['battery', 'Battery'], ['charging', 'Charging'], ['control', 'Control'], ['history', 'History']];
VIEWS.car = () => {
  const c = carBy(S.car), r = hist(S.car), d = c.device || {};
  const defs = {now: nowTab, drive: driveTab, battery: batteryTab, charging: chargingTab, control: controlTab, history: historyTab}[S.tab] || nowTab;
  return {
    title: c.vehicle, sub: [cust(c), d.model].filter(Boolean).join(', '), key: 'car.' + S.tab,
    head: '<div class="toolbar" style="margin-bottom:8px">' + btn('go', ic('back') + ' All cars', 'sm link', arg('cars')) + pill(c) + '<span class="faint sm-t">last heard ' + ago(lastSeen(c)) + '</span><span class="grow"></span>' + (d.phone ? out('https://wa.me/' + waNum(d.phone), 'WhatsApp ' + esc(cust(c) || 'customer')) : '') + '</div>' +
      '<div class="tabs" role="tablist">' + TABS.map(t => '<button type="button" role="tab" aria-selected="' + (S.tab === t[0]) + '" class="' + (S.tab === t[0] ? 'on' : '') + '" data-do="tab" ' + arg(t[0]) + '>' + t[1] + '</button>').join('') + '</div>' + (S.tab === 'now' ? stageHtml(c) : ''),
    defs: defs(c, r)
  };
};
ACT.tab = t => { S.tab = t; render(); };
const wait = (r, h) => (r ? h() : loading());

// The car as the customer app draws it, with the real pack under the floor: one block per cell.
function carSvg(c) {
  const s = st(c), k = stateKey(c), b = packOf(c), cells = b && b.cells ? b.cells.map(n) : [], N = cells.length || seriesOf(c), col = STATES[k][2], cur = n(s.current) || 0;
  const px = x => 90 + x * 460, py = y => 214 - y * 156, P = (x, y) => px(x).toFixed(1) + ' ' + py(y).toFixed(1);
  const shell = 'M' + P(0.015, 0.06) + 'L' + P(0, 0.4) + 'Q' + P(0, 0.53) + ' ' + P(0.05, 0.56) + 'L' + P(0.16, 0.6) + 'Q' + P(0.19, 0.63) + ' ' + P(0.21, 0.72) + 'L' + P(0.25, 0.95) + 'Q' + P(0.26, 1) + ' ' + P(0.31, 1) + 'L' + P(0.6, 1) + 'Q' + P(0.645, 1) + ' ' + P(0.665, 0.95) + 'L' + P(0.765, 0.63) + 'Q' + P(0.78, 0.6) + ' ' + P(0.83, 0.59) + 'L' + P(0.965, 0.55) + 'Q' + P(1, 0.54) + ' ' + P(1, 0.44) + 'L' + P(0.99, 0.06) + 'Z';
  const win = 'M' + P(0.235, 0.66) + 'L' + P(0.27, 0.93) + 'L' + P(0.44, 0.93) + 'L' + P(0.44, 0.66) + 'ZM' + P(0.47, 0.66) + 'L' + P(0.47, 0.93) + 'L' + P(0.62, 0.93) + 'L' + P(0.725, 0.66) + 'Z';
  const lo = Math.min.apply(null, cells), hi = Math.max.apply(null, cells), full = n(s.soc) == null ? 0 : s.soc / 100;
  const bx = px(0.31), bw = px(0.69) - bx, cw = bw / N, by = py(0.35), bh = 34;
  let pack = '';
  for (let i = 0; i < N; i++) {
    const on = (i + 1) / N <= full + 0.5 / N, edge = cells.length && hi - lo > 0.05 && (cells[i] === lo || cells[i] === hi);
    pack += '<rect x="' + (bx + i * cw + 1).toFixed(1) + '" y="' + by + '" width="' + (cw - 2).toFixed(1) + '" height="' + bh + '" rx="1.5" fill="' + (on ? socCol(n(s.soc)) : 'var(--line2)') + '"' + (edge ? ' stroke="var(--warn)" stroke-width="2"' : '') + '><title>Cell ' + (i + 1) + (cells.length ? ': ' + cells[i].toFixed(3) + ' V' : '') + '</title></rect>';
  }
  const wheel = x => '<circle cx="' + px(x) + '" cy="215" r="31" fill="var(--ink)" stroke="var(--line2)" stroke-width="7"/><circle cx="' + px(x) + '" cy="215" r="13" fill="var(--body1)"/>';
  const flowing = Math.abs(cur) > 1 && k !== 'off', into = cur > 0;
  return '<svg viewBox="0 0 640 268" role="img" aria-label="' + esc(c.vehicle + ', ' + STATES[k][0] + ', battery ' + f(s.soc) + ' percent') + '"><defs><linearGradient id="cb" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="var(--body1)"/><stop offset="1" stop-color="var(--body2)"/></linearGradient>' +
    '<mask id="cm2"><rect width="640" height="268" fill="#fff"/><circle cx="' + px(0.205) + '" cy="215" r="41" fill="#000"/><circle cx="' + px(0.8) + '" cy="215" r="41" fill="#000"/></mask></defs>' +
    '<line x1="0" x2="640" y1="248" y2="248" stroke="var(--road)" stroke-width="3"/>' +
    (k === 'charge' ? '<rect x="22" y="112" width="30" height="136" rx="6" fill="var(--line2)"/><rect x="28" y="122" width="18" height="11" rx="2" fill="' + col + '"/><path d="M52 160C74 238 66 128 ' + P(0.005, 0.5) + '" fill="none" stroke="var(--line2)" stroke-width="6"/><path class="flow" d="M52 160C74 238 66 128 ' + P(0.005, 0.5) + '" fill="none" stroke="' + col + '" stroke-width="3" style="animation-direction:reverse"/>' : '') +
    '<g mask="url(#cm2)"><path d="' + shell + '" fill="url(#cb)" stroke="' + (k === 'off' ? 'var(--line2)' : col) + '" stroke-width="2"/></g><path d="' + win + '" fill="var(--glass)"/><path d="M' + P(0.455, 0.62) + 'L' + P(0.455, 0.41) + '" stroke="var(--line2)"/>' +
    '<rect x="' + (bx - 5) + '" y="' + (by - 5) + '" width="' + (bw + 10) + '" height="' + (bh + 10) + '" rx="6" fill="var(--bg)" stroke="var(--line2)"/>' + pack +
    (flowing ? '<path class="flow' + (into ? '' : ' back') + '" d="M' + px(0.7) + ' ' + (by + bh / 2) + 'L' + px(0.86) + ' ' + (by + bh / 2) + '" stroke="' + (into ? 'var(--teal)' : 'var(--warn)') + '" stroke-width="4" fill="none"/>' : '') +
    wheel(0.205) + wheel(0.8) + (k !== 'off' && k !== 'park' && k !== 'caroff' ? '<rect x="' + (px(1) - 9) + '" y="' + py(0.5) + '" width="8" height="15" rx="3" fill="#fff3c4"/>' : '') +
    '</svg>';
}
// kW: + into the battery, - out of it
const powerOf = s => (n(s.kw) != null ? n(s.kw) : n(s.voltage) != null && n(s.current) != null ? s.voltage * s.current / 1000 : null);
function stageHtml(c) {
  const s = st(c), p = liveOf(c), kw = powerOf(s), real = realSoc(c), pv = (l, v, u) => '<div><div class="l">' + l + '</div><div class="v">' + v + (u ? '<small>' + u + '</small>' : '') + '</div></div>';
  const word = kw == null || Math.abs(kw) < 0.1 ? 'Power' : kw > 0 ? (stateKey(c) === 'drive' ? 'Regaining' : 'Into battery') : 'Using';
  return '<div class="stage"><div class="pic">' + carSvg(c) + '<p class="note" style="margin:6px 0 8px">' + seriesOf(c) + ' cells under the floor, filled to the battery level.' + (packOf(c) ? ' Point at one for its voltage.' : '') + '</p></div><div class="side2">' +
    '<div><div class="big">' + f(s.soc) + '<small>%</small></div>' + (real != null && Math.abs(real - s.soc) >= 3 ? '<div style="color:var(--warn);font-weight:600">Really about ' + real + '%: the BMS figure is off</div>' : '') + '<div class="muted">about ' + f(rangeOf(c)) + ' km of range</div></div><div class="pair">' +
    pv('Speed', p ? f(p.spd) : '—', 'km/h') + pv(word, kw == null ? '—' : f(Math.abs(kw), 1), 'kW') + pv('Voltage', f(s.voltage, 1), 'V') + pv('Current', s.current == null ? '—' : f(Math.abs(s.current), 1), 'A') + pv('Battery', f(s.batt_temp, 1), '°C') + pv('Today', f(kmToday(c), 1), 'km') + '</div>' +
    '<div class="sm-t muted">' + (p ? '<span class="pill p-charge live"><span class="dot"></span>Live, ' + ago(p.at) + '</span>' : Date.now() - S.liveAsked < 70000 ? 'Asking the car for live data. It answers within about a minute when its phone is connected.' : 'Not live: the car is off, or no phone with EcoSafar Drive 2.8 is with it.') + '</div></div></div>';
}

function nowTab(c, r) {
  const s = st(c), d = c.device || {}, fs = findings(c), h = health(c, 'soh'), cap = health(c, 'capacity_ah');
  return twinDefs(c).concat([
    {id: 'find', title: 'Needs a look', w: 6, flush: true, html: () => (fs.length ? findingRows(fs) : r ? emptyBox('bolt', 'Nothing stands out in this car\'s data.') : loading())},
    aiDef(c),
    {id: 'days', title: 'Last 14 days, hour by hour', meta: () => stripKey(), html: () => wait(r, () => carStrip(r))},
    {id: 'where', title: 'Where it is', w: 6, flush: true, meta: () => (hasLoc(c) ? ago(s.gps_t || c.seen) : ''), right: hasLoc(c) ? out(mapUrl(s.lat, s.lon), 'Google Maps') + '&nbsp;&nbsp;' : '', html: () => '<div class="map" id="wm" style="height:330px"></div>', after: () => drawCars(baseMap($('#wm'), 'wm'), [carBy(S.car)], true), update: () => drawCars(S.maps.wm, [carBy(S.car)])},
    {id: 'facts', title: 'Figures', w: 6, html: () => '<div class="stats">' + stat('Odometer', f(s.odo_km), 'km') + stat('Energy use', f(s.wh_km), 'Wh/km') + stat('Per Ah', f(s.km_ah, 2), 'km') + stat('Energy used', f(s.energy_kwh, 1), 'kWh') + stat('Health', f(h.value) + adjTag(h), '%') + stat('Capacity', f(cap.value) + adjTag(cap), 'Ah') + stat('Pack resistance', f(s.ir_mohm, 1), 'mΩ') + stat('Charge cycles', f(s.cycles)) + '</div>' +
      '<div style="margin-top:14px">' + kv('Customer', esc(cust(c) || '—')) + kv('Phone', d.phone ? '<a href="tel:' + esc(d.phone) + '">' + esc(d.phone) + '</a>' : '—') + kv('Battery', esc(d.battery || '—')) + kv('BMS', esc(s.bms || '—') + (d.bms ? ', ' + esc(d.bms) : '')) + kv('App', esc(d.app || '—') + (d.phone_model ? ', ' + esc(d.phone_model) : '')) + '</div>'}
  ]);
}

// ------------------------------------------------------------------ driving
function driveTab(c, r) {
  const days = lastDays((r && r.daily) || [], 30), sig = sum(days, d => d.km + d.kwh_out).toFixed(2), trips = ((r && r.trips) || []).slice().sort(byStart);
  const R = S.route || (S.route = {sel: 'today', args: {day: ymd(new Date())}});
  return [
    {id: 'route', title: 'Route', w: 8, tall: true, flush: true, html: () => '<div class="toolbar pad"><div class="seg">' + [['today', 'Today'], ['yesterday', 'Yesterday']].map(x => '<button type="button" data-do="routeDay" ' + arg(x[0]) + '>' + x[1] + '</button>').join('') + '</div><input type="date" id="rd" aria-label="Day" value="' + ymd(new Date()) + '" max="' + ymd(new Date()) + '"><span id="ri" class="muted sm-t"></span><span class="grow"></span>' + speedLegend() + '</div>' +
      '<div class="map" id="cm" style="border-radius:0"></div><div style="padding:12px 18px 16px"><div class="toolbar" style="margin:0">' + btn('play', ic('play') + ' Play', 'sm', 'id="pb"') + '<input type="range" id="ps" min="0" max="1000" value="0" aria-label="Time along the route" style="flex:1"><b class="num" id="pt" style="min-width:150px;text-align:right"></b></div><div id="sp" style="margin-top:12px"></div></div>',
      after: () => { const m = baseMap($('#cm'), 'cm'); if (m && hasLoc(c)) { const s = st(c); m.setView([n(s.lat), n(s.lon)], 14, {animate: false}); } $('#rd').addEventListener('change', e => { if (e.target.value) loadRoute({day: e.target.value}, 'date'); }); $('#ps').addEventListener('input', e => { stopPlay(); routeAt(+e.target.value / 1000); }); loadRoute(R.args, R.sel); },
      update: () => { if (S.route.sel === 'today' && Date.now() - (S.route.at || 0) > 120000 && !PLAY.t) loadRoute({day: ymd(new Date())}, 'today', true); }},
    {id: 'mix', title: 'Speed on this route', w: 4, html: () => '<div id="mixb">' + (R.t ? mixHtml(R.t) : '') + '</div>', update: () => {}},
    {id: 'brake', title: 'Braking', w: 4, html: () => wait(r, () => brakeHtml(c, r))},
    {id: 'trips', title: 'Trips', flush: true, meta: () => (trips.length ? many(trips.length, 'trip') : ''), right: trips.length ? btn('csvTrips', ic('dl') + ' CSV', 'sm link') : '', html: () => wait(r, () => (trips.length ? tripTable(trips) : emptyBox('car', 'No trips yet.')))},
    {id: 'dkm', title: 'Distance per day', w: 6, html: () => wait(r, () => (days.some(d => d.km) ? '<div id="ckm" data-n="' + sig + '"></div>' : emptyBox('chart', 'No driving in the last 30 days.'))), after: () => dayChart('ckm', [['Distance', 'km', 'var(--c1)']], 'km', 1, days)},
    {id: 'dwh', title: 'Energy use per km', w: 6, html: () => wait(r, () => (days.some(d => d.km > 2) ? '<div id="cwh" data-n="' + sig + '"></div>' : emptyBox('chart', 'Too little driving for a figure.'))),
      after: () => { const el = $('#cwh'), d = days.filter(x => x.km > 2); if (el) chart(el, [{cap: 'Wh/km', unit: 'Wh/km', min: 0, series: [{name: 'Used', col: 'var(--c1)', pts: d.map((x, i) => [i, x.kwh_out * 1000 / x.km])}]}], {labels: d.map(x => dayLabel(x.day)), h: 190}); }}
  ];
}
function tripTable(trips) {
  return '<div class="tw" style="max-height:460px"><table><thead><tr><th>Start</th><th class="r">Time</th><th class="r">km</th><th class="r">Wh/km</th><th class="r">Average / top km/h</th><th class="r">Battery</th><th class="r">Regained</th><th class="r">Lost in brakes</th><th class="r">Top kW</th><th class="r">Saved Rs</th><th class="r">Carbon kg</th><th></th></tr></thead><tbody>' + trips.map(t => {
    const q = t.clean || {}, km = q.ghost ? 0 : n(q.km) != null ? q.km : n(t.km) || 0, top = n(q.max_spd) || t.max_spd, s = saving(km, (n(t.wh) || 0) / 1000), long = km > 0.2;
    return '<tr' + (S.route && S.route.sel === 'trip' && S.route.args.start === t.start ? ' class="sel"' : '') + '><td class="nw">' + dt(t.start) + '</td><td class="r num nw">' + dur(t.end - t.start) + '</td><td class="r num">' + (q.ghost ? '<span style="color:var(--warn)" title="' + esc(q.note) + '">GPS error</span>' : f(km, 1)) + '</td><td class="r num">' + (long ? f(t.wh / km) : '—') + '</td><td class="r num nw">' + f(t.avg_spd) + ' / ' + f(top) + '</td><td class="r num nw">' + f(t.soc_start) + ' → ' + f(t.soc_end) + '%</td>' +
      '<td class="r num">' + (n(t.wh) > 50 ? f((n(t.regen_wh) || 0) / t.wh * 100, 1) + '%' : '—') + '</td><td class="r num">' + (n(q.brake_wh) != null && !q.ghost && !q.partial ? f(q.brake_wh) + ' Wh' : '—') + '</td><td class="r num">' + f(t.max_kw, 1) + '</td><td class="r num">' + (long ? f(s.rs) : '—') + '</td><td class="r num">' + (long ? f(s.co2, 1) : '—') + '</td><td>' + btn('trip', ic('route') + ' Route', 'sm', arg(t.start)) + '</td></tr>';
  }).join('') + '</tbody></table></div>';
}
ACT.csvTrips = () => saveCsv(S.car + '-trips', ['Start', 'End', 'km', 'Wh', 'Regained Wh', 'Average km/h', 'Top km/h', 'Battery start %', 'Battery end %', 'Top kW'], (hist(S.car).trips || []).map(t => [new Date(t.start).toISOString(), new Date(t.end).toISOString(), t.km, t.wh, t.regen_wh, t.avg_spd, t.max_spd, t.soc_start, t.soc_end, t.max_kw]));
ACT.trip = start => {
  const t = hist(S.car).trips.find(x => String(x.start) === start);
  if (!$('#cm')) { S.route = {sel: 'trip', args: {trip: t.id, start: t.start, end: t.end}}; toast('Open the Route section to see it on the map'); return; }
  loadRoute({trip: t.id, start: t.start, end: t.end}, 'trip');
  $('#cm').scrollIntoView({behavior: 'smooth', block: 'center'});
};
ACT.routeDay = k => { const d = new Date(); if (k === 'yesterday') d.setDate(d.getDate() - 1); loadRoute({day: ymd(d)}, k); };
function loadRoute(args, sel, quiet) {
  const v = S.car, q = S.route = {sel: sel, args: args, at: Date.now(), t: quiet && S.route ? S.route.t : null};
  stopPlay();
  $$('[data-do=routeDay]').forEach(b => b.classList.toggle('on', b.dataset.arg === sel));
  if (args.day && $('#rd')) $('#rd').value = args.day;
  const info = $('#ri'); if (info && !quiet) info.innerHTML = '<span class="spin"></span>';
  api('track', Object.assign({vehicle: v}, args)).then(r => {
    const m = S.maps.cm;
    if (S.route !== q || S.car !== v || !m || !$('#ri')) return;
    q.t = cleanTrack(r.points, r.breaks);
    if (r.dropped != null) q.t.dropped = r.dropped;
    drawRoute(m, q.t, quiet);
    const p = q.t.pts, x = p.length ? routeStats(q.t) : null;
    $('#ri').innerHTML = !x ? 'No GPS points ' + (args.day ? 'on ' + dayLabel(args.day) : 'for this trip') : '<b style="color:var(--text)">' + f(x.km, 1) + ' km</b>, ' + hm(p[0][0]) + ' to ' + hm(p[p.length - 1][0]) + ', top ' + f(x.top) + ' km/h' + (q.t.dropped ? ', ' + many(q.t.dropped, 'GPS jump') + ' removed' : '');
    if ($('#mixb')) $('#mixb').innerHTML = mixHtml(q.t);
    const sp = $('#sp');
    if (!x) { sp.innerHTML = ''; return; }
    const step = Math.max(1, Math.floor(p.length / 700)), pts = p.filter((a, i) => i % step === 0).map(a => [a[0], a[3] || 0]), gaps = [];
    for (let i = 1; i < p.length; i++) if (q.t.br[i] && p[i][0] - p[i - 1][0] > 120000) gaps.push({from: p[i - 1][0], to: p[i][0], why: 'car parked or no GPS'});
    chart(sp, [{cap: 'Speed, km/h', unit: 'km/h', min: 0, series: [{name: 'Speed', col: 'var(--c1)', pts: pts}]}], {h: 120, gaps: gaps, hover: t => { if (t != null) { stopPlay(); routeMark(nearestPoint(t)); } }});
    routeAt(0);
  }, e => { const i = $('#ri'); if (i && S.route === q) i.textContent = e.message; });
}
function drawRoute(m, t, keep) {
  if (m._rt) m._rt.remove();
  m._mk = null;
  const p = t.pts, g = m._rt = L.layerGroup().addTo(m);
  if (!p.length) return;
  runs(p, t.br).forEach(r => line(r).addTo(g));
  const end = (q, col, tx) => L.circleMarker([q[1], q[2]], {radius: 8, color: '#061015', weight: 3, fillColor: col, fillOpacity: 1}).bindTooltip(tx).addTo(g);
  end(p[0], '#6abf00', 'Start ' + hm(p[0][0])); end(p[p.length - 1], '#ff5a5f', 'End ' + hm(p[p.length - 1][0]));
  m._mk = L.circleMarker([p[0][1], p[0][2]], {radius: 9, color: '#061015', weight: 3, fillColor: '#ffffff', fillOpacity: 1}).addTo(g);
  if (!keep) fitTo(m, p.map(x => [x[1], x[2]]), {padding: [30, 30]});
}
const nearestPoint = t => nearest(S.route.t.pts, t);
function routeMark(p) {
  const m = S.maps.cm; if (!p || !m || !m._mk) return;
  m._mk.setLatLng([p[1], p[2]]);
  $('#pt').textContent = hm(p[0]) + ', ' + Math.round(p[3] || 0) + ' km/h';
  const a = S.route.t.pts; $('#ps').value = Math.round((p[0] - a[0][0]) / Math.max(1, a[a.length - 1][0] - a[0][0]) * 1000);
}
function routeAt(k) { const a = S.route && S.route.t && S.route.t.pts; if (!a || !a.length) return; routeMark(nearestPoint(a[0][0] + k * (a[a.length - 1][0] - a[0][0]))); }
const PLAY = {t: 0};
function stopPlay() { cancelAnimationFrame(PLAY.t); PLAY.t = 0; const b = $('#pb'); if (b) b.innerHTML = ic('play') + ' Play'; }
ACT.play = () => {
  if (PLAY.t) { stopPlay(); return; }
  const q = S.route && S.route.t; if (!q || q.pts.length < 2) { toast('No route on this day'); return; }
  const p = q.pts; let i = +$('#ps').value >= 995 ? 0 : p.indexOf(nearestPoint(p[0][0] + $('#ps').value / 1000 * (p[p.length - 1][0] - p[0][0]))), at = p[i][0], last = performance.now();
  $('#pb').innerHTML = ic('pause') + ' Pause';
  // a whole route takes about 30 seconds; parked time is skipped
  let total = 0; for (let j = 1; j < p.length; j++) if (!q.br[j]) total += p[j][0] - p[j - 1][0];
  const rate = Math.max(10, total / 30000);
  const step = now => {
    if (!$('#pb')) { PLAY.t = 0; return; }
    at += (now - last) * rate; last = now;
    while (i < p.length - 1 && p[i + 1][0] <= at) { i++; if (q.br[i]) at = p[i][0]; }
    if (i < p.length - 1 && q.br[i + 1]) at = p[i + 1][0];
    routeMark(p[i]);
    if (i >= p.length - 1) { stopPlay(); return; }
    PLAY.t = requestAnimationFrame(step);
  };
  PLAY.t = requestAnimationFrame(step);
};
function mixHtml(t) {
  if (!t.pts.length) return emptyBox('route', 'No route to show.');
  const x = routeStats(t), all = sum(x.share) || 1;
  return '<div class="stats" style="margin-bottom:16px">' + stat('Distance', f(x.km, 1), 'km') + stat('Moving', dur(x.move)) + stat('Average, moving', x.move > 60000 ? f(x.km / (x.move / 3600000)) : '—', 'km/h') + stat('Top speed', f(x.top), 'km/h') + '</div>' + bars(BANDS.map((b, i) => [b[2] + (i ? ' km/h' : ''), x.share[i] / all, f(x.share[i], 1) + ' km', b[1]]));
}
function brakeHtml(c, r) {
  const e = r.analysis && r.analysis.energy;
  if (e && n(e.km) >= 1) {
    const lost = n(e.brake_loss_wh), lk = (lost || 0) / 1000, p = prices();
    return bars([['Used to drive', e.kwh_used, f(e.kwh_used, 1) + ' kWh', 'var(--c1)'], ['Regained', e.regen_wh / 1000, f(e.regen_wh / 1000, 2) + ' kWh', 'var(--teal)']].concat(lost == null ? [] : [['Lost in brakes', lk, f(lk, 2) + ' kWh', 'var(--c2)']])) +
      '<p class="note">' + (lost == null ? '' : 'The brakes turned about ' + f(lk, 1) + ' kWh into heat over ' + f(e.brake_km) + ' km, worth Rs ' + f(lk / REF.eff * p.kwh) + ' of charging' + (n(e.brake_pct) != null ? ' and ' + f(e.brake_pct) + '% of the energy of those trips' : '') + '. Slowing down earlier and letting the motor brake wins part of it back. ') + '</p><p class="note faint">Last ' + many(e.days, 'day') + ' with data. ' + esc(e.note || '') + (n(e.ghost_km) > 1 ? ' ' + f(e.ghost_km) + ' false GPS km are left out.' : '') + '</p>';
  }
  const d = lastDays(r.daily || [], 30), used = sum(d, x => x.kwh_out), back = sum(d, x => x.kwh_regen);
  if (sum(d, x => x.km) < 1) return emptyBox('car', 'No driving in the last 30 days.');
  return bars([['Used to drive', used, f(used, 1) + ' kWh', 'var(--c1)'], ['Regained', back, f(back, 2) + ' kWh', 'var(--teal)']]) + '<p class="note">Motor braking gave back ' + f(used ? back / used * 100 : 0, 1) + '% of the energy used in 30 days. The loss in the friction brakes appears here once your server script is updated.</p>';
}

// ------------------------------------------------------------------ battery
function batteryTab(c, r) {
  return [
    {id: 'cap', title: 'Is the capacity figure right?', w: 6, html: () => wait(r, () => capHtml(c, r))},
    {id: 'soc', title: 'Is 100% really full?', w: 6, html: () => wait(r, () => socHtml(c, r))},
    {id: 'map', title: 'Every cell at every battery level', right: socMapToggle(), html: () => wait(r, () => socMapHtml(c)), after: () => socMapDraw(c)},
    {id: 'use', title: 'Battery used per day', w: 6, html: () => wait(r, () => useHtml(r)), after: () => useDraw(r)},
    {id: 'health', title: 'Health: BMS, app and expected', w: 6, right: btn('calibrate', 'Correct a value', 'sm') + '&nbsp;&nbsp;', html: () => healthHtml(c, r)},
    passSection(c, r),
    {id: 'cells', title: 'Cells now', meta: () => { const b = packOf(c); return b ? 'read ' + ago(b.t) : ''; }, html: () => cellsHtml(packOf(c))},
    {id: 'bms', title: 'What the BMS reports', html: () => bmsHtml(packOf(c))}
  ];
}
function capHtml(c, r) {
  const k = capacityOf(c, r), rows = [['Cells are rated', k.rated, f(k.rated) + ' Ah', 'var(--muted)']];
  if (k.claimed) rows.push(['App says now', k.claimed, f(k.claimed) + ' Ah', 'var(--c1)']);
  if (k.most) rows.push(['Most in one charge', k.most.ah, f(k.most.ah) + ' Ah', 'var(--teal)']);
  if (k.min && !k.real) rows.push(['At least', k.min, f(k.min) + ' Ah', 'var(--c2)']);
  if (k.real) rows.push(['Worked out', k.real, f(k.real) + ' Ah', 'var(--c2)']);
  let t = '';
  if (k.wrong && k.real) t = '<b class="alarm">The app\'s ' + f(k.claimed) + ' Ah is wrong.</b> ' + esc(k.note ? k.note + '.' : '') + ' The battery really holds about <b>' + f(k.real) + ' Ah</b>' + (k.kwh ? ' and gave ' + f(k.kwh, 1) + ' units in one run' : '') + '.';
  else if (k.wrong && k.min > k.claimed) t = '<b class="alarm">The app\'s ' + f(k.claimed) + ' Ah is wrong.</b> ' + esc(k.note ? k.note + '.' : '') + ' What went in during charging, against the percent gained, shows a battery of at least <b>' + f(k.min) + ' Ah</b>.';
  else if (k.wrong && k.most && k.most.ah > k.claimed) t = '<b class="alarm">The app\'s ' + f(k.claimed) + ' Ah cannot be right.</b> On ' + day(k.most.start) + ' the battery took in ' + f(k.most.ah) + ' Ah, ' + f(k.most.wh / 1000, 1) + ' units, in one charge. A battery cannot take in more than it holds.';
  else if (k.wrong) t = '<b class="alarm">The app\'s ' + f(k.claimed) + ' Ah looks wrong.</b> ' + esc(k.note ? k.note + '.' : '');
  else if (k.claimed && k.real) t = Math.abs(k.claimed - k.real) / k.real < 0.08 ? 'The app\'s figure agrees with the charging data.' : 'The app\'s figure is ' + f(Math.abs(k.claimed - k.real)) + ' Ah ' + (k.claimed < k.real ? 'below' : 'above') + ' what the charging data shows.';
  else t = 'There is not enough data yet to check the app\'s figure.';
  return bars(rows) + '<p class="note">' + t + (k.basis ? ' <span class="faint">' + esc(k.basis) + (k.conf && k.conf !== 'none' ? '. Confidence: ' + esc(k.conf) : '') + '.</span>' : '') + '</p>';
}
function socHtml(c, r) {
  const a = r.analysis && r.analysis.soc, b = packOf(c);
  if (a && n(a.settled) != null) return bars([['BMS shows', a.shown, f(a.shown) + '%', 'var(--c1)'], ['Real level', a.settled, f(a.settled) + '%', 'var(--c2)']]) + '<p class="note">' + (a.note ? esc(a.note) + '.' : a.shown - a.settled >= 5 ? 'The BMS reads too high.' : 'The BMS level can be trusted.') + '</p>';
  const v = b && b.cells && b.cells.length ? b.cells.map(n) : null, set = (b && b.settings) || {}, full = n(set.soc100);
  if (!v) return emptyBox('info', 'Needs cell voltages. They arrive while the car\'s phone is connected to the BMS.');
  const hi = Math.max.apply(null, v), lo = Math.min.apply(null, v), avg = sum(v) / v.length, at = v.indexOf(hi) + 1;
  return '<div class="stats">' + stat('Shown', f(b.soc), '%') + stat('Highest cell, no. ' + at, f(hi, 3), 'V') + stat('Average cell', f(avg, 3), 'V') + stat('Lowest cell', f(lo, 3), 'V') + '</div><p class="note">' +
    (full ? 'This BMS jumps to 100% when a cell reaches ' + f(full, 2) + ' V. ' : '') + 'One or two quick cells can reach the top while the rest are still filling. The BMS then shows 100% too soon and drops back after resting. The pack is really full only when all ' + v.length + ' cells reach the top together' + (hi - lo > 0.05 && hi > 3.45 ? '. <b style="color:var(--warn)">Right now they are ' + Math.round((hi - lo) * 1000) + ' mV apart, so do not trust the figure.</b>' : hi > 3.4 ? ', and right now they are ' + Math.round((hi - lo) * 1000) + ' mV apart, which is good.' : '.') + '</p>';
}
function cellsHtml(b) {
  if (!b || !b.cells || !b.cells.length) return emptyBox('info', 'No cell details yet. They arrive from EcoSafar Drive 2.7 or newer while its phone is connected to the BMS.');
  const v = b.cells.map(n), lo = Math.min.apply(null, v), hi = Math.max.apply(null, v), span = Math.max(0.01, hi - lo), h = b.health || {}, mv = Math.round((hi - lo) * 1000);
  return '<div class="stats">' + stat('Highest', f(hi, 3), 'V') + stat('Lowest', f(lo, 3), 'V') + stat('Average', f(sum(v) / v.length, 3), 'V') + stat('Apart', f(mv), 'mV', mv > 50 ? 'var(--danger)' : mv > 20 ? 'var(--warn)' : '') + stat('Balancer', b.bal ? f(Math.abs(n(b.bal_a) || 0), 2) : 'Idle', b.bal ? 'A' : '') + '</div>' +
    (b.alarms && b.alarms.length ? '<p class="alarm" style="margin-top:12px">' + ic('warn') + ' ' + esc(b.alarms.join(', ')) + '</p>' : '') + '<div class="cells">' + v.map((x, i) => {
      const cls = x === hi ? ' hi' : x === lo ? ' lo' : '', w = ((n(b.wire_warn) || 0) >> i) & 1 ? ' warn' : '', ir = h.cell_ir && h.cell_ir[i] != null ? f(h.cell_ir[i], 2) + ' mΩ' : '';
      return '<div class="cell' + cls + w + '"><div class="n"><span>' + (i + 1) + '</span><span>' + ir + '</span></div><div class="v">' + x.toFixed(3) + '</div><div class="cbar"><i style="width:' + Math.max(5, Math.round((x - lo) / span * 100)) + '%;background:' + (x === hi ? 'var(--green)' : x === lo ? 'var(--blue)' : 'var(--faint)') + '"></i></div></div>';
    }).join('') + '</div><p class="note">Small number: resistance of the cell. Green border: highest. Blue: lowest. Orange: the BMS warns about that cell\'s wire.</p>';
}
function healthHtml(c, r) {
  const s = c.status || {}, h = health(c, 'soh'), b = packOf(c) || {}, bh = b.health || {}, x = (r && r.analysis && r.analysis.health) || {}, k = r ? capacityOf(c, r) : {}, cal = (r && r.cal_history) || [];
  const bms = n(x.bms) != null ? n(x.bms) : n(b.soh), real = n(x.measured) != null ? n(x.measured) : n(k.soh), rows = [];
  if (bms != null) rows.push(['BMS says', bms, f(bms) + '%', 'var(--c3)']);
  if (h.measured != null) rows.push(['App says', h.measured, f(h.measured) + '%', 'var(--c1)']);
  if (n(x.expected) != null) rows.push(['Expected by now', x.expected, f(x.expected) + '%', 'var(--muted)']);
  if (real != null) rows.push(['Measured', real, f(real) + '%', 'var(--c2)']);
  if (h.adjusted) rows.push(['You corrected', h.value, f(h.value) + '%', 'var(--teal)']);
  const cap = health(c, 'capacity_ah');
  return (rows.length ? bars(rows, 100) : emptyBox('info', 'No health figure yet.')) +
    (n(x.expected) != null ? '<p class="note">' + (real != null ? (real >= x.expected - 3 ? 'The battery is as healthy as expected for its use. ' : 'The battery is ' + f(x.expected - real) + ' points below what its use explains. ') : '') + esc((x.basis || '').replace(/ ?Years left: until \d+ ?%\.?/, '')) + (n(x.years_left) != null ? ' About ' + f(x.years_left) + ' years until 80% at this use.' : '') + '</p>' : '') +
    '<div class="stats" style="margin-top:14px">' + stat('Capacity', f(cap.value) + adjTag(cap), 'Ah') + stat('Pack resistance', f(s.ir_mohm, 1), 'mΩ') + stat('Charge cycles', f(s.cycles)) + stat('Cycles left', f(bh.cycles_left)) + '</div>' +
    (cal.length ? '<h3 class="h3">Corrections</h3>' + cal.slice(0, 6).map(q => '<div class="msg"><div class="t">' + (q.field === 'soh' ? 'Health' : 'Capacity') + ': ' + (q.value == null ? 'correction removed' : f(q.value, 1)) + ' <span class="faint">(measured ' + f(q.measured, 1) + ')</span></div><div class="w">' + dt(q.t) + ', ' + esc(q.reason) + '</div></div>').join('') : '');
}
function bmsHtml(b) {
  if (!b) return emptyBox('info', 'Nothing read from the BMS yet.');
  const i = b.info || {}, onoff = (v, y, z) => '<span class="pill ' + (v ? 'p-charge' : 'p-bad') + '"><span class="dot"></span>' + (v ? y : z) + '</span>';
  return '<div class="toolbar">' + onoff(b.chg !== false, 'Charging allowed', 'Charging off') + onoff(b.dsg !== false, 'Driving allowed', 'Driving power off') + (b.heat ? '<span class="pill p-warn">Heating</span>' : '') + '</div><div class="stats">' + stat('Level', f(b.soc), '%') + stat('Voltage', f(b.v, 2), 'V') + stat('Current', f(b.i, 1), 'A') + stat('Remaining', f(b.remain_ah, 1), 'Ah') + stat('Set capacity', f(b.nominal_ah), 'Ah') + stat('Its own health', f(b.soh), '%') + stat('MOSFET', f(b.mos, 1), '°C', n(b.mos) > 70 ? 'var(--danger)' : '') +
    (b.temps || []).map((t, k) => (t == null ? '' : stat('Battery T' + (k + 1), f(t, 1), '°C', n(t) >= 45 ? 'var(--danger)' : ''))).join('') + '</div><p class="note">' + esc([i.model, i.sw && 'software ' + i.sw, i.serial && 'serial ' + i.serial].filter(Boolean).join(', ')) + '</p>';
}
ACT.calibrate = () => {
  const c = carBy(S.car), F = {soh: ['Battery health', '%', 1, 100], capacity_ah: ['Battery capacity', 'Ah', 10, 1000]};
  modal('<h2>Correct a value</h2><p class="muted" style="margin-bottom:14px">For when the measurement is wrong. The customer gets a message with your value, the measured value and the reason, and the app marks it as adjusted.</p>' +
    '<label class="f"><span>Value</span><select id="cf">' + Object.keys(F).map(k => '<option value="' + k + '">' + F[k][0] + ', measured ' + f(health(c, k).measured, 1) + ' ' + F[k][1] + '</option>').join('') + '</select></label><label class="f"><span>Correct value (empty removes the correction)</span><input id="cv" type="number" step="any"></label><label class="f"><span>Reason, the customer reads this</span><input id="cw" maxlength="200" placeholder="e.g. Measured 278 Ah in a full discharge test"></label>' +
    '<div class="err" id="ce" role="alert"></div><div class="acts"><button class="btn" data-close>Cancel</button><button class="btn primary" id="cs">Save and tell the customer</button></div>', (d, close) => {
    $('#cs', d).addEventListener('click', () => {
      const k = $('#cf', d).value, raw = $('#cv', d).value.trim(), v = raw === '' ? null : parseFloat(raw), w = $('#cw', d).value.trim(), e = $('#ce', d);
      if (v !== null && !(v >= F[k][2] && v <= F[k][3])) { e.textContent = 'Enter ' + F[k][2] + ' to ' + F[k][3] + ' ' + F[k][1]; return; }
      if (w.length < 5) { e.textContent = 'Write the reason'; return; }
      $('#cs', d).disabled = true;
      api('calibrate', {vehicle: c.vehicle, field: k, value: v, reason: w}).then(x => { close(); toast(x.told ? 'Saved. The customer was told.' : 'Saved'); c.cal = x.cal; loadCar(c.vehicle).catch(oops); }, x => { $('#cs', d).disabled = false; e.textContent = needsUpdate(x); });
    });
  });
};
const needsUpdate = e => (/unknown action/i.test(e.message) ? 'Your server script is older than this feature. Paste the newest script once.' : e.message);

// ------------------------------------------------------------------ charging
function chargingTab(c, r) {
  const ss = sessionsOf(r), pl = placesOf(r);
  if (!S.curve && ss.length) S.curve = {start: ss[0].start};
  const q = ss.find(x => S.curve && x.start === S.curve.start) || ss[0];
  return [
    {id: 'curve', title: 'Charging curve', w: 8, meta: () => (q ? dt(q.start) + ', ' + dur(q.end - q.start) : ''), html: () => wait(r, () => (q ? '<div id="cv" data-n="' + q.start + '|' + q.end + '">' + loading() + '</div>' : emptyBox('bolt', 'No charging recorded yet.'))), after: () => { if (q) loadCurve(q); }},
    {id: 'sum', title: 'This charge', w: 4, html: () => wait(r, () => (q ? chargeFacts(c, q) : emptyBox('bolt', 'No charging recorded yet.')))},
    {id: 'list', title: 'All charges', flush: true, meta: () => (ss.length ? many(ss.length, 'charge') : ''), right: ss.length ? btn('csvCharges', ic('dl') + ' CSV', 'sm link') : '', html: () => wait(r, () => (ss.length ? '<div class="tw" style="max-height:420px"><table><thead><tr><th>Start</th><th class="r">Time</th><th class="r">Battery</th><th class="r">Units in</th><th class="r">Ah</th><th class="r">Top A</th><th>Data</th></tr></thead><tbody>' + ss.map(x =>
      '<tr class="click' + (q && x.start === q.start ? ' sel' : '') + '" tabindex="0" data-do="curve" ' + arg(x.start) + '><td class="nw">' + dt(x.start) + (x.false_full ? ' <span class="pill p-warn">false 100%</span>' : x.full ? ' <span class="pill p-charge">full</span>' : '') + '</td><td class="r num nw">' + dur(x.end - x.start) + '</td><td class="r num nw">' + f(x.soc_start) + ' → ' + f(x.soc_end) + '%' + (n(x.soc_real_end) != null && x.soc_end - x.soc_real_end >= 3 ? ' <span style="color:var(--warn)">(really ' + f(x.soc_real_end) + '%)</span>' : '') + '</td><td class="r num">' + f(x.wh / 1000, 1) + '</td><td class="r num">' + f(x.ah) + '</td><td class="r num">' + f(x.max_a) + '</td><td class="nw">' + (x.parts > 1 ? x.parts + ' pieces joined' : x.gap_ms > 60000 ? 'Partly estimated' : '<span class="faint">complete</span>') + (x.gap_ms > 60000 ? '<div class="faint sm-t">' + dur(x.gap_ms) + ' without data</div>' : '') + '</td></tr>').join('') + '</tbody></table></div>' : emptyBox('bolt', 'No charging recorded yet.')))},
    {id: 'where', title: 'Where charging starts', w: 6, flush: true, html: () => wait(r, () => (pl.length ? '<div class="map" id="pm" style="height:260px;border-radius:0"></div><div class="list">' + pl.slice(0, 5).map((p, i) => '<div class="row"><b>' + (i + 1) + '</b><div><div class="t">' + esc(p.label || (i ? 'Place ' + (i + 1) : 'Usual place')) + '</div><div class="d">' + many(p.n, 'charge') + ', ' + Math.round(p.n / sum(pl, x => x.n) * 100) + '% of all' + (p.last ? ', last ' + dt(p.last) : '') + '</div></div><div class="w">' + out(mapUrl(p.lat, p.lon), 'map') + '</div></div>').join('') + '</div>' : emptyBox('map', 'No charge with a location yet.'))),
      after: () => { const el = $('#pm'); if (!el) return; const m = baseMap(el, 'pm'); if (!m) return; pl.slice(0, 5).forEach((p, i) => L.circleMarker([p.lat, p.lon], {radius: 9 + 14 * p.n / pl[0].n, color: '#061015', weight: 2, fillColor: '#2ccb9a', fillOpacity: 0.85}).bindTooltip(String(i + 1), {permanent: true, direction: 'center', className: 'lv'}).addTo(m)); fitTo(m, pl.slice(0, 5).map(p => [p.lat, p.lon]), {padding: [40, 40], maxZoom: 15}); }},
    {id: 'when', title: 'When charging starts', w: 6, html: () => wait(r, () => nextHtml(r) + hoursHtml(ss) + '<h3 class="h3">Battery level at the start</h3>' + socStartHtml(ss))}
  ];
}
function nextHtml(r) {
  const x = r.analysis && r.analysis.next_charge; if (!x) return '';
  return '<p style="margin-bottom:14px">Next charge likely <b>' + (x.hours < 1 ? 'any time now' : x.hours < 36 ? 'in about ' + many(x.hours, 'hour') : 'in about ' + many(Math.round(x.hours / 24), 'day')) + '</b>' + (n(x.share) ? ', ' + f(x.share) + '% of the time at the main place' : '') + '. <span class="faint">' + esc(x.note || '') + '.</span></p>';
}
ACT.curve = s => { S.curve = {start: +s}; render(true); const e = $('#cv'); if (e) e.scrollIntoView({behavior: 'smooth', block: 'center'}); };
ACT.csvCharges = () => saveCsv(S.car + '-charges', ['Start', 'End', 'Battery start %', 'Battery end %', 'Ah', 'kWh', 'Pieces', 'Missing min'], sessionsOf(hist(S.car)).map(x => [new Date(x.start).toISOString(), new Date(x.end).toISOString(), x.soc_start, x.soc_end, x.ah, (x.wh / 1000).toFixed(2), x.parts, Math.round((x.gap_ms || 0) / 60000)]));
function chargeFacts(c, q) {
  // the amp hours can cover the gap too: then the whole time counts
  const all = (q.end - q.start) / 3600000, seen = all - (q.gap_ms || 0) / 3600000, h = q.est_ah > 0 || q.ah / Math.max(0.01, seen) > q.max_a * 1.05 ? all : seen, p = prices(), grid = q.wh / 1000 / REF.eff;
  return '<div class="stats">' + stat('Battery', f(q.soc_start) + ' → ' + f(q.soc_end), '%') + stat('Into the battery', f(q.wh / 1000, 1), 'units') + stat('From the grid', f(grid, 1), 'units') + stat('Cost', f(grid * p.kwh), 'Rs') + stat('Average power', h > 0.1 ? f(q.wh / 1000 / h, 1) : '—', 'kW') + stat('Gives about', n(st(c).wh_km) ? f(q.wh / st(c).wh_km) : '—', 'km') + '</div>' +
    (q.parts > 1 ? '<p class="note">The phone lost the BMS during this charge. The ' + q.parts + ' pieces are joined into one, with ' + dur(q.gap_ms || 0) + ' missing.</p>' : '') + (q.false_full ? '<p class="note"><b style="color:var(--warn)">False 100%.</b> The BMS jumped to 100% at ' + hm(q.false_full.t) + ' because one cell reached ' + f(q.false_full.cell_max, 3) + ' V while the lowest was at ' + f(q.false_full.cell_min, 3) + ' V. The counted level was about ' + f(q.false_full.real) + '%.</p>' : q.full ? '<p class="note">' + (n(q.soc_real_end) != null ? 'Really full at the end.' : 'The BMS said full at the end.') + '</p>' : '');
}
const CURVES = {};
function loadCurve(q) {
  const v = S.car, k = v + '|' + q.start + '|' + q.end, show = r => {
    const el = $('#cv'); if (!el || S.car !== v || el.dataset.n !== q.start + '|' + q.end) return;
    const p = r.points || [];
    if (p.length < 2) { el.innerHTML = emptyBox('chart', 'This charge has no stored measurements.'); return; }
    const s = (i, g) => p.map(x => [x[0], x[i] == null ? null : g ? g(x) : x[i]]);
    const gaps = r.gaps || [], has = i => p.some(x => x[i] != null), two = p.some(x => x[7] != null && Math.abs(x[7] - x[1]) >= 3);
    el.innerHTML = legend([['Counted level, power, lowest cell', 'var(--c1)'], ['Highest cell', 'var(--c2)']].concat(two ? [['BMS shows', 'var(--c3)']] : [])) + '<div id="cvc" style="margin-top:8px"></div>' + (gaps.length ? '<p class="note">Grey: ' + many(gaps.length, 'break') + ' without data (' + esc([...new Set(gaps.map(g => g.why || 'connection lost'))].join(', ')) + '). The battery kept charging; the line is not drawn through a guess.</p>' : '');
    const set = (packOf(carBy(v)) || {}).settings || {};
    chart($('#cvc'), [
      {cap: 'Battery level, %', unit: '%', min: 0, max: 100, series: (two ? [{name: 'BMS shows', col: 'var(--c3)', pts: s(7)}] : []).concat([{name: 'Counted level', col: 'var(--c1)', pts: s(1)}])},
      {cap: 'Charging power, kW', unit: 'kW', dec: 1, min: 0, series: [{name: 'Power', col: 'var(--c1)', pts: s(3, x => Math.max(0, x[2] * x[3] / 1000))}]}
    ].concat(has(4) && has(5) ? [{cap: 'Cell voltage, V', unit: 'V', dec: 3, series: [{name: 'Lowest', col: 'var(--c1)', pts: s(4)}, {name: 'Highest', col: 'var(--c2)', pts: s(5)}], marks: n(set.soc100) ? [{y: n(set.soc100), t: 'BMS says 100% here'}] : []}] : []), {gaps: gaps, h: 130, label: 'Charging curve'});
  };
  if (CURVES[k]) { show(CURVES[k]); return; }
  api('chargeCurve', {vehicle: v, start: q.start, end: q.end}).then(r => { if (Date.now() - q.end > 3600000) CURVES[k] = r; show(r); }, e => { const el = $('#cv'); if (el && S.car === v) el.innerHTML = emptyBox('info', needsUpdate(e)); });
}

// ------------------------------------------------------------------ history
function historyTab(c, r) {
  const evs = (r && r.events) || [], types = [...new Set(evs.map(e => e.type))], pick = S.evType && types.indexOf(S.evType) >= 0 ? S.evType : 'all';
  return [{id: 'ev', title: 'Events', flush: true, html: () => wait(r, () => '<div class="toolbar pad"><div class="seg">' + ['all'].concat(types).map(t => '<button type="button" class="' + (pick === t ? 'on' : '') + '" data-do="evType" ' + arg(t) + '>' + (t === 'all' ? 'All' : esc(evt(t)[2])) + '</button>').join('') + '</div></div>' + eventList(evs.filter(e => pick === 'all' || e.type === pick), false))}];
}
ACT.evType = t => { S.evType = t; render(true); };

// ------------------------------------------------------------------ AI analysis (runs on the server, with the owner's own key)
const AI = {data: {}, busy: {}, still: false};
// on the website the refusal itself carries the way to allow it (web/assets/api.js), here it is in e.net
const aiErr = e => ({err: needsUpdate(e), needKey: e.needKey, net: e.net || (e.needAllow ? e : null)});

// Google has not given the server its permission for the internet, which only the AI needs. net: the server's reply with
// allowUrl (Google's own page for it), account (the one the server works as) and script (its page in the editor).
function allowBox(net) {
  const who = net.account ? '<b>' + esc(net.account) + '</b>' : 'the Google account that holds the script';
  const steps = net.allowUrl ? ['Open Google\'s page and choose ' + who + '.', 'Tick every box it shows, then press Continue or Allow.', 'Come back to this page.']
    : ['Open the script with ' + who + '.', 'Choose <b>allowInternet</b> next to Run and press Run.', 'Tick every box Google shows, then come back to this page.'];
  return '<div class="allow"><p><b>Google must allow this once</b></p><p class="muted">Your server is not allowed to use the internet yet. Only the AI needs it: everything else works.</p><ol>' + steps.map(x => '<li>' + x + '</li>').join('') + '</ol>' +
    (AI.still ? '<p class="err">Still not allowed. Google\'s page must show ' + who + ', and every box must be ticked.' + (net.allowUrl && net.script ? ' If that does not help, ' + out(net.script, 'open the script') + ', choose allowInternet next to Run and press Run.' : '') + '</p>' : '') +
    '<div class="toolbar" style="margin:14px 0 0"><a class="btn primary" target="_blank" rel="noopener" href="' + esc(net.allowUrl || net.script || 'https://script.google.com/home') + '">' + (net.allowUrl ? 'Allow on Google' : 'Open the script') + '</a>' + btn('allowed', 'Check again') + '</div>' +
    '<p class="note">Google may warn that it has not verified the app. It is your own script: press Advanced, then Go to EcoSafar Fleet.</p></div>';
}
// asked again when the owner comes back from Google's page, then on with what they wanted
ACT.allowed = () => api('aiStatus').then(r => {
  const mine = AI.data[S.car], again = S.view === 'car' && mine && mine.net;
  S.ai = r; AI.still = r.internet === false;
  Object.keys(AI.data).forEach(v => { if (AI.data[v] && AI.data[v].net) { if (AI.still) AI.data[v].net = r; else delete AI.data[v]; } });
  if (!AI.still) toast('Google allows it now');
  if (again && !AI.still) ACT.ai(); else render(true);
}, oops);
document.addEventListener('visibilitychange', () => { if (!document.hidden && S.pw && $('.allow')) ACT.allowed(); });

function aiDef(c) {
  const v = c.vehicle;
  if (AI.data[v] === undefined && !AI.busy[v]) { AI.busy[v] = 1; api('insights', {vehicle: v, peek: true}).then(r => { AI.busy[v] = 0; AI.data[v] = r.none ? null : r; render(true); }, e => { AI.busy[v] = 0; AI.data[v] = aiErr(e); render(true); }); }
  const a = AI.data[v], busy = AI.busy[v] === 2;
  return {id: 'ai', title: 'AI analysis', w: 6, meta: () => (a && a.t ? ago(a.t) : ''), html: () => {
    const go1 = '<div class="toolbar" style="margin:14px 0 0">' + btn('ai', busy ? '<span class="spin"></span> Reading the data' : ic('spark') + (a && a.t ? ' Analyse again' : ' Analyse this car'), 'primary', busy ? 'disabled' : '') + '</div>';
    if (a && a.net) return allowBox(a.net);
    if (a && a.err) return '<p class="muted">' + esc(a.err) + '</p>' + (a.needKey ? '<div class="toolbar" style="margin:14px 0 0">' + btn('go', 'Add the key in Settings', 'primary', arg('settings')) + '</div>' : go1);
    if (!a) return '<p class="muted">Google\'s Gemini reads this car\'s battery, charging and driving figures and says what matters. Only numbers are sent: no name, phone number, location or trip time.</p>' + go1;
    const col = {good: 'var(--green)', watch: 'var(--warn)', act: 'var(--danger)'}, word = {good: 'Good', watch: 'Watch', act: 'Act'};
    return '<p style="font-size:16.5px">' + esc(a.summary) + '</p>' + (a.findings || []).map(x => '<div class="msg"><div class="t"><span class="pill" style="--c:' + (col[x.level] || col.watch) + '">' + (word[x.level] || 'Watch') + '</span> ' + esc(x.title) + '</div><div class="muted">' + esc(x.detail) + '</div>' + (x.action ? '<div style="margin-top:4px">' + esc(x.action) + '</div>' : '') + '</div>').join('') + go1 + '<p class="note">Written by AI (' + esc(a.model || 'Gemini') + ') from this car\'s data. Check it before you act on it.</p>';
  }};
}
ACT.ai = () => {
  const v = S.car; AI.busy[v] = 2; render(true);
  api('insights', {vehicle: v, fresh: true}).then(r => { AI.busy[v] = 0; AI.data[v] = r; render(true); }, e => { AI.busy[v] = 0; AI.data[v] = aiErr(e); render(true); });
};
