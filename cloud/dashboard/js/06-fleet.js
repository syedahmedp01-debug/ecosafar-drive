// ------------------------------------------------------------------ overview
const fig = (l, v, u, d) => '<div class="fig"><div class="l">' + l + '</div><div class="v">' + v + (u ? '<small>' + u + '</small>' : '') + '</div>' + (d ? '<div class="d">' + d + '</div>' : '') + '</div>';
function fleetDays(k) {
  const by = {};
  S.cars.forEach(c => { const r = hist(c.vehicle); (r && r.daily || []).forEach(d => { const o = by[d.day] = by[d.day] || {day: d.day, km: 0, kwh_out: 0, kwh_in: 0, kwh_regen: 0}; ['km', 'kwh_out', 'kwh_in', 'kwh_regen'].forEach(x => { o[x] += n(d[x]) || 0; }); }); });
  return lastDays(Object.keys(by).map(x => by[x]), k);
}
const histCount = () => S.cars.filter(c => hist(c.vehicle)).length;
const allFindings = () => [].concat.apply([], S.cars.map(findings)).sort((a, b) => b.lvl - a.lvl);
const kmToday = c => { const t = ymd(new Date()); return c.seen && ymd(new Date(c.seen)) === t ? n((c.status || {}).today_km) || 0 : 0; };

VIEWS.overview = () => {
  const cars = S.cars, p = pending(), by = k => cars.filter(c => stateKey(c) === k).length, on = cars.filter(online).length;
  const m = saving(sum(fleetDays(30), d => d.km), sum(fleetDays(30), d => d.kwh_out)), ready = histCount() > 0, fs = allFindings();
  return {
    title: 'Overview', sub: many(cars.length, 'car') + ', ' + many(S.customers.length, 'customer'),
    head: (p.length ? '<div class="card" style="margin-bottom:16px;display:flex;align-items:center;gap:12px;flex-wrap:wrap"><span style="color:var(--warn)">' + ic('phone') + '</span><b>' + many(p.length, 'phone is', 'phones are') + ' waiting for you to activate</b><span class="grow"></span>' + btn('go', 'Open Customers', 'sm', arg('customers')) + '</div>' : '') +
      '<div class="figs" style="margin-bottom:16px">' + fig('Online now', on, 'of ' + cars.length, '') + fig('Driving', by('drive')) + fig('Charging', by('charge')) + fig('Driven today', f(sum(cars, kmToday), 1), 'km') +
      fig('Saved, 30 days', ready ? f(m.rs) : '—', 'Rs', 'against petrol') + fig('Carbon avoided', ready ? f(m.co2) : '—', 'kg', '30 days') + '</div>',
    defs: [
      {id: 'map', title: 'Where the cars are', w: 8, flush: true, right: btn('go', 'Full map', 'sm link', arg('map')), html: () => '<div class="map" id="om"></div>',
        after: () => drawCars(baseMap($('#om'), 'om'), S.cars, true), update: () => drawCars(S.maps.om, S.cars)},
      {id: 'find', title: 'Needs a look', w: 4, flush: true, meta: () => (fs.length ? many(fs.length, 'point') : ''), html: () => (fs.length ? '<div class="scroll" style="max-height:440px">' + findingRows(fs.slice(0, 20), true) + '</div>' : emptyBox('bolt', 'Nothing stands out. All cars look fine.'))},
      {id: 'fleet', title: 'Fleet', flush: true, html: () => fleetTable()},
      {id: 'day', title: 'Today, hour by hour', meta: () => stripKey(), html: () => fleetStrip()},
      {id: 'km', title: 'Distance per day', w: 6, meta: histMeta, html: () => dayChartHtml('dkm', 30), after: () => dayChart('dkm', [['Distance', 'km', 'var(--c1)']], 'km', 1)},
      {id: 'kwh', title: 'Energy per day', w: 6, meta: histMeta, html: () => dayChartHtml('dkwh', 30, [['Used', 'var(--c1)'], ['Charged', 'var(--c2)']]), after: () => dayChart('dkwh', [['Used', 'kwh_out', 'var(--c1)'], ['Charged', 'kwh_in', 'var(--c2)']], 'kWh', 1)},
      {id: 'alerts', title: 'Latest alerts', flush: true, right: btn('go', 'All alerts', 'sm link', arg('alerts')), html: () => '<div class="scroll">' + eventList(S.alerts.slice(0, 12), true) + '</div>'}
    ]
  };
};
const histMeta = () => { const k = histCount(), t = Math.min(S.cars.length, HIST_MAX); return k < t ? 'reading car ' + (k + 1) + ' of ' + t : S.cars.length > HIST_MAX ? 'the ' + HIST_MAX + ' most recent cars' : ''; };
// the numbers are part of the html, so the chart is drawn again only when they change
function dayChartHtml(id, k, lg) { const d = fleetDays(k); return d.some(x => x.km || x.kwh_in) ? (lg ? legend(lg) : '') + '<div id="' + id + '" data-n="' + sum(d, x => x.km + x.kwh_in + x.kwh_out).toFixed(2) + '"></div>' : emptyBox('chart', histCount() ? 'No driving in the last 30 days.' : 'Reading the history of each car.'); }
function dayChart(id, ss, unit, dec, rows) {
  const el = $('#' + id); if (!el) return;
  const d = rows || fleetDays(30);
  chart(el, [{cap: unit, unit: unit, dec: dec, bars: true, min: 0, series: ss.map(s => ({name: s[0], col: s[2], pts: d.map((x, i) => [i, n(x[s[1]]) || 0])}))}], {labels: d.map(x => dayLabel(x.day)), h: 190});
}

const COLS = [['vehicle', 'Car', c => c.vehicle], ['state', 'State', c => Object.keys(STATES).indexOf(stateKey(c))], ['soc', 'Battery', c => n(st(c).soc)], ['range', 'Range km', rangeOf], ['today', 'Today km', kmToday],
  ['odo', 'Odometer', c => n(st(c).odo_km)], ['wh', 'Wh/km', c => n(st(c).wh_km)], ['soh', 'Health %', c => health(c, 'soh').value], ['delta', 'Cells apart mV', c => n(st(c).delta_mv)], ['temp', 'Temp °C', c => n(st(c).batt_temp)], ['seen', 'Last heard', lastSeen]];
function sortedCars(list) {
  const col = COLS.find(x => x[0] === S.sort[0]) || COLS[10], g = col[2];
  return list.slice().sort((a, b) => { const x = g(a), y = g(b); if (x == null) return 1; if (y == null) return -1; return (typeof x === 'string' ? x.localeCompare(y, undefined, {numeric: true}) : x - y) * S.sort[1]; });
}
function fleetTable(list) {
  if (!S.cars.length) return emptyBox('car', 'No cars yet. A car appears a few minutes after its customer registers in EcoSafar Drive.');
  return '<div class="tw"><table><thead><tr>' + COLS.map((h, i) => '<th class="s' + (i > 2 && i < 10 ? ' r' : '') + '" tabindex="0" data-do="sort" ' + arg(h[0]) + (S.sort[0] === h[0] ? ' aria-sort="' + (S.sort[1] > 0 ? 'ascending' : 'descending') + '"' : '') + '>' + h[1] + (S.sort[0] === h[0] ? (S.sort[1] > 0 ? ' ↑' : ' ↓') : '') + '</th>').join('') + '</tr></thead><tbody>' +
    sortedCars(list || S.cars).map(c => {
      const s = st(c), h = health(c, 'soh'), warn = (v, t) => (n(v) > t ? ' style="color:var(--warn)"' : '');
      return '<tr class="click" tabindex="0" data-do="open" ' + arg(c.vehicle) + '><td class="nw"><b>' + esc(c.vehicle) + '</b><div class="faint sm-t">' + esc(cust(c)) + '</div></td><td>' + pill(c) + (s.alarms ? '<div class="alarm sm-t">' + esc(s.alarms) + '</div>' : '') + '</td><td>' + socBar(s.soc) + realNote(c) + '</td>' +
        '<td class="r num">' + f(rangeOf(c)) + '</td><td class="r num">' + f(kmToday(c), 1) + '</td><td class="r num">' + f(s.odo_km) + '</td><td class="r num">' + f(s.wh_km) + '</td><td class="r num">' + f(h.value) + adjTag(h) + '</td>' +
        '<td class="r num"' + warn(s.delta_mv, 50) + '>' + f(s.delta_mv) + '</td><td class="r num"' + warn(s.batt_temp, 45) + '>' + f(s.batt_temp, 1) + '</td><td class="faint nw">' + ago(lastSeen(c)) + '</td></tr>';
    }).join('') + '</tbody></table></div>';
}
ACT.sort = k => { S.sort = [k, S.sort[0] === k ? -S.sort[1] : (k === 'vehicle' ? 1 : -1)]; render(true); };

// ------------------------------------------------------------------ live map
VIEWS.map = () => {
  const lv = S.cars.filter(liveOf).length;
  return {
    title: 'Live map', sub: many(S.cars.filter(hasLoc).length, 'car') + ' with a location',
    defs: [
      {id: 'big', title: 'Map', w: 8, flush: true, meta: () => (lv ? '<span class="pill p-charge live"><span class="dot"></span>' + many(lv, 'car') + ' sending now</span>' : Date.now() - S.liveAsked < 70000 ? 'asking the cars' : 'no car is sending right now'),
        right: btn('fit', 'Show all cars', 'sm'), html: () => '<div class="map xl" id="bm"></div>', after: () => drawCars(baseMap($('#bm'), 'big'), S.cars, true), update: () => drawCars(S.maps.big, S.cars)},
      {id: 'list', title: 'Cars', w: 4, flush: true, meta: () => 'click to follow', html: () => (S.cars.length ? '<div class="scroll" style="max-height:calc(100vh - 190px)"><div class="list">' + S.cars.map(c => {
        const s = st(c), p = liveOf(c);
        return '<button type="button" class="row" data-do="follow" ' + arg(c.vehicle) + ' style="flex-wrap:wrap"><span class="t" style="font-size:17px">' + esc(c.vehicle) + '</span>' + pill(c) + (p ? '<span class="w num" style="color:var(--text)">' + f(p.spd) + ' km/h</span>' : '<span class="w">' + (hasLoc(c) ? ago(s.gps_t || c.seen) : 'no location yet') + '</span>') +
          '<span style="flex-basis:100%">' + socBar(s.soc) + '</span><span class="d">' + esc(cust(c)) + (rangeOf(c) != null ? ' · ' + f(rangeOf(c)) + ' km range' : '') + '</span></button>';
      }).join('') + '</div></div>' : emptyBox('map', 'No cars yet.'))}
    ]
  };
};
ACT.follow = v => {
  const m = S.maps.big, c = carBy(v);
  if (!m || !hasLoc(c)) { openCar(v); return; }
  m._follow = v; const s = st(c);
  m.setView([n(s.lat), n(s.lon)], Math.max(15, m.getZoom()));
  if (m._cars[v]) m._cars[v].openPopup();
};
ACT.fit = () => { const m = S.maps.big; if (m) { m._follow = null; drawCars(m, S.cars, true); } };

// ------------------------------------------------------------------ cars
VIEWS.cars = () => {
  const modes = [['all', 'All'], ['drive', 'Driving'], ['charge', 'Charging'], ['park', 'Parked'], ['off', 'Offline'], ['bad', 'Needs a look']];
  const is = (c, k) => k === 'all' || (k === 'bad' ? findings(c).some(x => x.lvl > 1) : k === 'park' ? ['park', 'on', 'caroff'].indexOf(stateKey(c)) >= 0 : stateKey(c) === k);
  const list = S.cars.filter(c => is(c, S.carMode));
  return {
    title: 'Cars', sub: many(S.cars.length, 'car'), key: 'cars' + (UI.cards ? 'c' : ''),
    head: '<div class="toolbar"><div class="seg">' + modes.map(m => '<button type="button" class="' + (S.carMode === m[0] ? 'on' : '') + '" data-do="carMode" ' + arg(m[0]) + '>' + m[1] + ' ' + S.cars.filter(c => is(c, m[0])).length + '</button>').join('') + '</div><span class="grow"></span><div class="seg">' +
      '<button type="button" class="' + (UI.cards ? '' : 'on') + '" data-do="cards" data-arg="0">Table</button><button type="button" class="' + (UI.cards ? 'on' : '') + '" data-do="cards" data-arg="1">Cards</button></div></div>',
    defs: [
      {id: 'list', title: UI.cards ? 'Cards' : 'All figures', flush: true, right: btn('csvCars', ic('dl') + ' CSV', 'sm link'), html: () => (!list.length ? emptyBox('car', 'No car in this group.') : UI.cards ? '<div class="carcards" style="padding:0 18px 18px">' + sortedCars(list).map(carCard).join('') + '</div>' : fleetTable(list))},
      {id: 'cmp', title: 'Side by side', meta: () => (S.cars.length > 1 ? 'best figure in each row is marked' : ''), html: () => compareHtml(sortedCars(list).slice(0, 5))}
    ]
  };
};
ACT.carMode = k => { S.carMode = k; render(); };
ACT.cards = k => { UI.cards = +k; saveUI(); render(); };
ACT.csvCars = () => saveCsv('ecosafar-cars-' + ymd(new Date()), ['Car', 'Customer', 'State', 'Battery %', 'Range km', 'Odometer km', 'Wh/km', 'Health %', 'Health measured %', 'Capacity Ah', 'Cells apart mV', 'Battery C', 'Cycles', 'Last heard'],
  S.cars.map(c => { const s = st(c), h = health(c, 'soh'); return [c.vehicle, cust(c), STATES[stateKey(c)][0], s.soc, rangeOf(c), s.odo_km, s.wh_km, h.value, h.measured, health(c, 'capacity_ah').value, s.delta_mv, s.batt_temp, s.cycles, lastSeen(c) ? new Date(lastSeen(c)).toISOString() : '']; }));
function carCard(c) {
  const s = st(c), h = health(c, 'soh');
  return '<button type="button" class="carcard" data-do="open" ' + arg(c.vehicle) + '><div class="h"><span class="id">' + esc(c.vehicle) + '</span>' + pill(c) + '<span class="grow"></span><span class="faint sm-t">' + ago(lastSeen(c)) + '</span></div>' +
    '<div class="muted" style="margin:2px 0 10px">' + esc(cust(c)) + '</div>' + socBar(s.soc) + realNote(c) + '<div class="trio"><div>Range<b>' + f(rangeOf(c)) + ' km</b></div><div>Today<b>' + f(kmToday(c), 1) + ' km</b></div><div>Odometer<b>' + f(s.odo_km) + '</b></div>' +
    '<div>Health<b>' + f(h.value) + '%</b></div><div>Wh/km<b>' + f(s.wh_km) + '</b></div><div>Cells apart<b>' + f(s.delta_mv) + ' mV</b></div></div>' + (s.alarms ? '<div class="alarm" style="margin-top:10px">' + esc(s.alarms) + '</div>' : '') + '</button>';
}
function compareHtml(cars) {
  if (cars.length < 2) return emptyBox('car', 'Two or more cars are needed to compare.');
  const w = c => { const r = hist(c.vehicle), d = lastDays((r && r.daily) || [], 30); return {km: sum(d, x => x.km), out: sum(d, x => x.kwh_out), re: sum(d, x => x.kwh_regen)}; };
  const rows = [['Energy use, 30 days', c => { const x = w(c); return x.km > 5 ? x.out * 1000 / x.km : null; }, 0, 'Wh/km', -1], ['Distance, 30 days', c => w(c).km || null, 0, 'km', 1], ['Regained when slowing', c => { const x = w(c); return x.out > 0.5 ? x.re / x.out * 100 : null; }, 1, '%', 1],
    ['Battery health', c => health(c, 'soh').value, 1, '%', 1], ['Cells apart', c => n(st(c).delta_mv), 0, 'mV', -1], ['Pack resistance', c => n(st(c).ir_mohm), 1, 'mΩ', -1], ['Battery temperature', c => n(st(c).batt_temp), 1, '°C', 0], ['Charge cycles', c => n(st(c).cycles), 0, '', 0]];
  return '<div class="tw"><table><thead><tr><th></th>' + cars.map(c => '<th class="r">' + esc(c.vehicle) + '</th>').join('') + '</tr></thead><tbody>' + rows.map(r => {
    const v = cars.map(r[1]), ok = v.filter(x => x != null), best = r[4] && ok.length > 1 && Math.max.apply(null, ok) > Math.min.apply(null, ok) ? (r[4] > 0 ? Math.max.apply(null, ok) : Math.min.apply(null, ok)) : null;
    return '<tr><td class="muted">' + r[0] + '</td>' + v.map(x => '<td class="r num"' + (x != null && x === best ? ' style="color:var(--green)"' : '') + '>' + (x != null && x === best ? '✓ ' : '') + f(x, r[2]) + (x == null ? '' : ' <span class="faint">' + r[3] + '</span>') + '</td>').join('') + '</tr>';
  }).join('') + '</tbody></table></div>';
}

// ------------------------------------------------------------------ insights: money, carbon, habits over the whole fleet
VIEWS.insights = () => {
  const life = S.cars.map(c => ({km: n(st(c).odo_km) || 0, out: n(st(c).energy_kwh) || 0})), t = saving(sum(life, x => x.km), sum(life, x => x.out)), d30 = fleetDays(30), m = saving(sum(d30, d => d.km), sum(d30, d => d.kwh_out));
  return {
    title: 'Insights', sub: 'Money, carbon and energy for all cars',
    head: '<div class="figs" style="margin-bottom:16px">' + fig('Saved so far', f(t.rs), 'Rs') + fig('Saved, 30 days', f(m.rs), 'Rs') + fig('Petrol not burnt', f(t.litres), 'L') + fig('Carbon avoided', f(t.co2), 'kg') + fig('Driven on electricity', f(sum(life, x => x.km)), 'km') + fig('Regained, 30 days', f(sum(d30, d => d.kwh_regen), 1), 'kWh', 'by motor braking') + '</div>',
    defs: [
      {id: 'cost', title: 'Running cost, last 30 days', w: 5, html: () => (m.petrol < 1 ? emptyBox('chart', 'No driving in the last 30 days.') : bars([['Petrol would cost', m.petrol, 'Rs ' + f(m.petrol), 'var(--muted)'], ['Electricity cost', m.power, 'Rs ' + f(m.power), 'var(--c1)']]) + '<p class="note">' + basis() + '</p>')},
      {id: 'cum', title: 'Savings adding up', w: 7, meta: () => 'Rs, last 30 days', html: () => (d30.some(d => d.km) ? '<div id="cum" data-n="' + m.rs.toFixed(0) + '"></div>' : emptyBox('chart', 'No driving in the last 30 days.')),
        after: () => { let a = 0; const el = $('#cum'); if (el) chart(el, [{cap: 'Rs', unit: 'Rs', min: 0, series: [{name: 'Saved', col: 'var(--c1)', pts: d30.map((d, i) => [i, a += saving(d.km, d.kwh_out).rs])}]}], {labels: d30.map(d => dayLabel(d.day)), h: 200}); }},
      {id: 'cars', title: 'Each car, last 30 days', flush: true, html: () => '<div class="tw"><table><thead><tr><th>Car</th><th class="r">km</th><th class="r">Wh/km</th><th class="r">Regained</th><th class="r">Electricity Rs</th><th class="r">Petrol Rs</th><th class="r">Saved Rs</th><th class="r">Carbon kg</th></tr></thead><tbody>' + S.cars.map(c => {
        const r = hist(c.vehicle), d = lastDays((r && r.daily) || [], 30), km = sum(d, x => x.km), o = sum(d, x => x.kwh_out), re = sum(d, x => x.kwh_regen), s = saving(km, o);
        return '<tr class="click" tabindex="0" data-do="open" ' + arg(c.vehicle + '|drive') + '><td><b>' + esc(c.vehicle) + '</b></td><td class="r num">' + f(km) + '</td><td class="r num">' + (km > 5 ? f(o * 1000 / km) : '—') + '</td><td class="r num">' + (o > 0.5 ? f(re / o * 100, 1) + '%' : '—') + '</td><td class="r num">' + f(s.power) + '</td><td class="r num">' + f(s.petrol) + '</td><td class="r num ok">' + f(s.rs) + '</td><td class="r num">' + f(s.co2, 1) + '</td></tr>';
      }).join('') + '</tbody></table></div>'},
      {id: 'hours', title: 'When charging starts', w: 6, meta: () => 'all cars, by hour of the day', html: () => hoursHtml([].concat.apply([], S.cars.map(c => sessionsOf(hist(c.vehicle)))))},
      {id: 'soc', title: 'Battery level when charging starts', w: 6, html: () => socStartHtml([].concat.apply([], S.cars.map(c => sessionsOf(hist(c.vehicle)))))},
      {id: 'find', title: 'Everything that needs a look', flush: true, html: () => { const l = allFindings(); return l.length ? findingRows(l, true) : emptyBox('bolt', 'Nothing stands out.'); }}
    ]
  };
};
function bars(rows, max) { const top = max || Math.max.apply(null, rows.map(r => r[1] || 0)) || 1; return '<div class="truth">' + rows.map(r => '<div class="ln"><span class="muted">' + r[0] + '</span><div class="trk"><i style="width:' + (r[1] ? clamp(r[1] / top * 100, 1, 100) : 0) + '%;background:' + r[3] + '"></i></div><b class="num r">' + r[2] + '</b></div>').join('') + '</div>'; }
function hoursHtml(ss) {
  if (!ss.length) return emptyBox('bolt', 'No charging recorded yet.');
  const h = new Array(24).fill(0); ss.forEach(s => { h[new Date(s.start).getHours()]++; });
  const top = Math.max.apply(null, h); let at = 0, best = -1;
  for (let i = 0; i < 24; i++) { const v = h[i] + h[(i + 1) % 24] + h[(i + 2) % 24]; if (v > best) { best = v; at = i; } }
  return '<div class="hours">' + h.map((v, i) => '<div title="' + pad(i) + ':00, ' + many(v, 'charge') + '"' + (v ? ' style="background:color-mix(in srgb,var(--c1) ' + Math.round(25 + v / top * 75) + '%,var(--card2))"' : '') + '></div>').join('') + '</div><div class="hours lab">' + h.map((v, i) => '<div>' + (i % 6 ? '' : pad(i)) + '</div>').join('') + '</div>' +
    '<p class="note">' + (ss.length >= 4 ? 'Most likely between <b>' + pad(at) + ':00 and ' + pad((at + 3) % 24) + ':00</b>: ' + best + ' of ' + ss.length + ' charges started then.' : 'Only ' + many(ss.length, 'charge') + ' so far, too few to see a habit.') + '</p>';
}
function socStartHtml(ss) {
  const l = ss.filter(s => n(s.soc_start) != null); if (!l.length) return emptyBox('bolt', 'No charging recorded yet.');
  const g = [['Below 20%', 0, 20], ['20 to 40%', 20, 40], ['40 to 60%', 40, 60], ['60 to 80%', 60, 80], ['Above 80%', 80, 101]].map(b => { const k = l.filter(s => s.soc_start >= b[1] && s.soc_start < b[2]).length; return [b[0], k, many(k, 'charge'), 'var(--c1)']; });
  return bars(g) + '<p class="note">Usually plugged in at about <b>' + f(median(l.map(s => n(s.soc_start)))) + '%</b>.</p>';
}

// ------------------------------------------------------------------ alerts
const EVT = {
  alert: ['warn', 'var(--danger)', 'Alert'], app_crash: ['warn', 'var(--danger)', 'App crashed'], app_error: ['warn', 'var(--warn)', 'App error'], bms_setting: ['chip', 'var(--violet)', 'BMS setting changed'], bms_disconnected: ['chip', 'var(--warn)', 'BMS disconnected'],
  trip_start: ['play', 'var(--blue)', 'Trip started'], trip_end: ['stop', 'var(--blue)', 'Trip ended'], charge_start: ['bolt', 'var(--teal)', 'Charging started'], charge_end: ['bolt', 'var(--teal)', 'Charging finished'],
  ignition_on: ['car', 'var(--violet)', 'Car switched on'], ignition_off: ['car', 'var(--muted)', 'Car switched off'], app_start: ['phone', 'var(--muted)', 'App started'], capacity: ['info', 'var(--green)', 'Capacity measured'], app_stopped: ['warn', 'var(--warn)', 'App stopped by the phone'],
  phone_setup: ['phone', 'var(--warn)', 'Phone settings'], gps_problem: ['map', 'var(--warn)', 'Location problem'], remote_command: ['send', 'var(--blue)', 'Remote command'], car_off: ['car', 'var(--muted)', 'Car off']
};
const evt = t => EVT[t] || ['info', 'var(--muted)', t];
// the same event several times in a row (a flapping link) becomes one row with a count
function squeeze(evs) { const res = []; evs.forEach(e => { const p = res[res.length - 1]; if (p && p.e.type === e.type && p.e.vehicle === e.vehicle && (p.e.detail || '') === (e.detail || '')) p.k++; else res.push({e: e, k: 1}); }); return res; }
function eventList(evs, withCar) {
  if (!evs.length) return emptyBox('bell', withCar ? 'No alerts. All cars are fine.' : 'No events yet.');
  return '<div class="list">' + squeeze(evs).map(q => {
    const e = q.e, k = evt(e.type);
    return '<div class="row"><span class="ic" style="--c:' + k[1] + '">' + ic(k[0]) + '</span><div><div class="t">' + (withCar ? '<a href="#" data-do="open" ' + arg(e.vehicle) + '>' + esc(e.vehicle) + '</a> · ' : '') + esc(k[2]) + (q.k > 1 ? ' <span class="faint">' + q.k + ' times</span>' : '') + '</div><div class="d">' + esc(e.detail || '') + (n(e.lat) ? ' ' + out(mapUrl(e.lat, e.lon), 'map') : '') + '</div></div><div class="w">' + dt(e.t) + '</div></div>';
  }).join('') + '</div>';
}
VIEWS.alerts = () => {
  const now = S.cars.filter(problem), types = [...new Set(S.alerts.map(e => e.type))], list = S.alerts.filter(e => S.alertType === 'all' || e.type === S.alertType);
  return {
    title: 'Alerts', sub: now.length ? many(now.length, 'car needs', 'cars need') + ' attention' : 'All cars are fine',
    head: types.length > 1 ? '<div class="toolbar"><div class="seg">' + ['all'].concat(types).map(t => '<button type="button" class="' + (S.alertType === t ? 'on' : '') + '" data-do="alertType" ' + arg(t) + '>' + (t === 'all' ? 'All' : esc(evt(t)[2])) + '</button>').join('') + '</div></div>' : '',
    defs: [
      {id: 'now', title: 'Right now', w: 5, flush: true, html: () => { const l = allFindings().filter(x => x.lvl > 1); return l.length ? findingRows(l, true) : emptyBox('bolt', 'No BMS alarm and no low battery.'); }},
      {id: 'log', title: 'History', w: 7, flush: true, html: () => eventList(list, true)}
    ]
  };
};
ACT.alertType = t => { S.alertType = t; render(); };
