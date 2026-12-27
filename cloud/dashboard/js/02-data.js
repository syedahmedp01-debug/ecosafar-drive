// ------------------------------------------------------------------ what a car is doing
const LIVE_FRESH = 120000;
function liveOf(c) { const p = S.live[norm(c.vehicle)]; return p && Date.now() - p.at < LIVE_FRESH ? p : null; }
// the last upload, with the live position and battery on top while the car is sending them
function st(c) {
  const s = Object.assign({}, c.status || {}), p = liveOf(c);
  if (p && p.at > (c.seen || 0) - 60000) {
    [['soc', 'soc'], ['voltage', 'v'], ['current', 'i'], ['lat', 'lat'], ['lon', 'lon'], ['mode', 'mode']].forEach(k => { if (p[k[1]] != null && p[k[1]] !== '') s[k[0]] = p[k[1]]; });
    if (p.lat != null) s.gps_t = p.at;
    s.spd = p.spd; s.kw = p.kw;
  }
  return s;
}
const lastSeen = c => { const p = liveOf(c); return Math.max(c.seen || 0, p ? p.at : 0); };
const online = c => Date.now() - lastSeen(c) < 20 * 60000;
const STATES = {
  drive: ['Driving', 'p-drive live', '#00b5e2'], charge: ['Charging', 'p-charge live', '#2ccb9a'], on: ['Car on', 'p-on', '#a394ff'],
  caroff: ['Car off', 'p-off', '#8ba1ab'], park: ['Parked', 'p-park', '#6abf00'], off: ['Offline', 'p-off', '#8ba1ab']
};
function stateKey(c) {
  if (!online(c)) return 'off';
  return {Driving: 'drive', Charging: 'charge', 'Car on': 'on', 'Car off': 'caroff'}[st(c).mode] || 'park';
}
function pill(c) { const k = stateKey(c), x = STATES[k]; return '<span class="pill ' + x[1] + '"><span class="dot"></span>' + (k === 'off' && !c.seen ? 'Never seen' : x[0]) + '</span>'; }
const socCol = s => (s == null ? 'var(--faint)' : s <= 20 ? 'var(--danger)' : s <= 40 ? 'var(--warn)' : 'var(--green)');
function socBar(v) {
  const x = n(v);
  return '<div class="socbar"><div class="b"><i style="width:' + (x == null ? 0 : clamp(x, 2, 100)) + '%;background:' + socCol(x) + '"></i></div><span class="n">' + (x == null ? '—' : Math.round(x) + '%') + '</span></div>';
}
// what the battery really holds when the BMS figure is known to be off (server version 7)
function realSoc(c) {
  const r = hist(c.vehicle), a = r && r.analysis && r.analysis.soc, u = c.summary, s = n(st(c).soc);
  const off = a && n(a.settled) != null && n(a.shown) != null ? a.settled - a.shown : u && n(u.soc_settled) != null && n((c.status || {}).soc) != null ? u.soc_settled - c.status.soc : 0;
  return s == null ? null : clamp(Math.round(s + off), 0, 100);
}
// kilometres left, scaled down with the battery level when the BMS reads too high
function rangeOf(c) {
  const s = st(c), km = n(s.range_km), real = realSoc(c), shown = n(s.soc);
  return km == null ? null : real != null && shown > 0 && shown - real >= 3 ? km * real / shown : km;
}
const realNote = c => { const r = realSoc(c), s = n(st(c).soc); return r != null && s - r >= 3 ? '<div class="sm-t" style="color:var(--warn)">really about ' + r + '%</div>' : ''; };
const problem = c => { const s = st(c); return !!s.alarms || (n(s.soc) != null && n(s.soc) <= 20); };
const hasLoc = c => { const s = st(c); return n(s.lat) != null && n(s.lon) != null && n(s.lat) !== 0; };
const custOf = c => S.customers.find(x => norm(x.vehicle) === norm(c.vehicle)) || {};
const cust = c => (c.device && c.device.customer) || custOf(c).name || '';
const carBy = v => S.cars.find(c => c.vehicle === v) || {vehicle: v || '', status: {}, device: {}};
const packOf = c => st(c).battery || null;
const seriesOf = c => { const b = packOf(c); return (b && b.cells && b.cells.length) || n(custOf(c).cells) || 24; };

// Health the owner corrected is always shown as corrected, next to what was measured.
function health(c, key) {
  const s = c.status || {}, cal = (c.cal || {})[key], m = n(s[key]);
  return cal && n(cal.value) != null ? {value: n(cal.value), measured: n(cal.measured) != null ? n(cal.measured) : m, adjusted: true, reason: cal.reason || '', t: cal.t} : {value: m, measured: m, adjusted: false};
}
const adjTag = h => (h.adjusted ? ' <span class="pill p-on" title="' + esc('Measured ' + f(h.measured) + (h.reason ? '. ' + h.reason : '')) + '">adjusted</span>' : '');

// ------------------------------------------------------------------ money and carbon
// The same figures as the customer app (lib/data/config.dart, lib/logic/engine.dart).
const REF = {petrol: 305, kwh: 60, kmL: 14, eff: 0.92, co2L: 2.31, co2Kwh: 0.45};
const prices = () => ({petrol: n(S.settings.petrol) || REF.petrol, kwh: n(S.settings.kwh) || REF.kwh, own: n(S.settings.petrol) != null && n(S.settings.kwh) != null});
function saving(km, kwhOut) {
  const p = prices(), grid = kwhOut / REF.eff;
  return {petrol: km / REF.kmL * p.petrol, power: grid * p.kwh, rs: km / REF.kmL * p.petrol - grid * p.kwh, litres: km / REF.kmL, co2: km / REF.kmL * REF.co2L - grid * REF.co2Kwh};
}
const basis = () => { const p = prices(); return 'Compared with a petrol Mehran at ' + REF.kmL + ' km per litre, petrol Rs ' + f(p.petrol) + ', electricity Rs ' + f(p.kwh) + ' per unit' + (p.own ? '' : ' (app defaults, set yours in Settings)') + '. Carbon: ' + REF.co2L + ' kg per litre burnt, ' + REF.co2Kwh + ' kg per grid unit.'; };

// ------------------------------------------------------------------ loading
let fails = 0, nextTry = 0;
function refresh(quiet) {
  if (S.busy || (quiet && Date.now() < nextTry)) return Promise.resolve();
  S.busy = true; spinning(true);
  return Promise.all([api('fleet'), api('customers')]).then(r => {
    S.cars = (r[0].vehicles || []).sort((a, b) => (b.seen || 0) - (a.seen || 0));
    S.alerts = r[0].alerts || []; S.ver = r[0].version || S.ver; leadsSeen(r[0].leads_new);
    takeBook(r[1]);
    S.updated = Date.now(); S.failing = ''; fails = 0; nextTry = 0;
    S.busy = false; spinning(false);
    render(true);
    if (S.view === 'car' && quiet) loadCar(S.car);
    loadHistories();
  }, e => {
    S.busy = false; spinning(false);
    if (/wrong password|Too many/i.test(e.message)) { logout(e.message); return; }
    fails++; nextTry = Date.now() + Math.min(300000, 20000 * Math.pow(2, fails));
    S.failing = e.message; chrome();
    if (!quiet) oops(e);
  });
}
function takeBook(r) {
  S.customers = (r.customers || []).sort((a, b) => String(a.vehicle).localeCompare(String(b.vehicle)));
  S.phones = (r.phones || []).sort((a, b) => (b.requested || 0) - (a.requested || 0));
  S.settings = r.settings || {esp: 'off'};
}
const pending = () => S.phones.filter(p => p.status === 'pending');

function loadCar(v) {
  return api('vehicle', {vehicle: v}).then(r => {
    S.ver = r.version || S.ver;
    S.hist[v] = r; S.histAt[v] = Date.now();
    if (r.vehicle) { const i = S.cars.findIndex(c => c.vehicle === v); if (i >= 0 && (r.vehicle.seen || 0) >= (S.cars[i].seen || 0)) S.cars[i] = Object.assign({}, S.cars[i], r.vehicle); }
    if (S.view === 'car' && S.car === v) render(true);
    return r;
  });
}
// Days, trips and charges of every car, one after the other, for the fleet totals.
let filling = false;
const HIST_MAX = 25, HIST_AGE = 10 * 60000;
function loadHistories() {
  if (filling) return;
  const todo = S.cars.slice(0, HIST_MAX).filter(c => Date.now() - (S.histAt[c.vehicle] || 0) > HIST_AGE).map(c => c.vehicle);
  if (!todo.length) return;
  filling = true;
  const next = () => {
    const v = todo.shift();
    if (!v || !S.pw) { filling = false; if (S.view !== 'car') render(true); return; }
    loadCar(v).then(next, () => { S.histAt[v] = Date.now() - HIST_AGE + 60000; next(); });
  };
  next();
}
const hist = v => S.hist[v] || null;

// ------------------------------------------------------------------ live: position and battery without waiting for an upload
// Asking keeps the phones in live mode for two minutes, so it only runs while this page is on screen.
let liveBusy = false, liveLast = 0;
function liveTick() {
  if (document.hidden || !S.pw || liveBusy) return;
  const close = S.view === 'map' || S.view === 'car';
  if (Date.now() - liveLast < (close ? 4500 : 14500)) return;
  liveBusy = true; liveLast = Date.now();
  if (!S.liveAsked) S.liveAsked = liveLast;
  api('live', S.view === 'car' ? {vehicle: S.car} : {}).then(r => {
    liveBusy = false;
    const skew = Date.now() - (n(r.now) || Date.now());
    let changed = false;
    (r.live || []).forEach(p => {
      p.at = n(p.at) + skew;
      const old = S.live[p.vehicle];
      if (old && Math.abs(old.at - p.at) < 1500) return;
      S.live[p.vehicle] = p; changed = true;
      if (n(p.lat) != null) {
        const tr = S.trail[p.vehicle] = S.trail[p.vehicle] || [], z = tr[tr.length - 1];
        // a jump no car can make is a GPS mistake: it does not join the trail
        if (z && hav(z, [p.at, p.lat, p.lon]) / Math.max(1, p.at - z[0]) * 3600000 > MAX_KMH) tr.length = 0;
        tr.push([p.at, n(p.lat), n(p.lon), n(p.spd) || 0]);
        if (tr.length > 240) tr.shift();
      }
    });
    if (changed) render(true); else liveChrome();
  }, () => { liveBusy = false; });
}

// ------------------------------------------------------------------ charging and capacity, worked out from what was recorded
const byStart = (a, b) => (b.start || 0) - (a.start || 0);
// Pieces of one charge (phone out of reach, BMS link lost) belong together: joined when the gap is
// under 45 minutes and the battery did not go down meanwhile. The server does this from version 7.
function sessionsOf(r) {
  if (!r) return [];
  if (r.analysis && r.analysis.sessions) return r.analysis.sessions.slice().sort(byStart);
  const res = [];
  (r.charges || []).slice().sort((a, b) => a.start - b.start).forEach(c => {
    const p = res[res.length - 1];
    if (p && c.start - p.end < 45 * 60000 && n(c.soc_start) >= n(p.soc_end) - 1) {
      if (c.end <= p.end) return; // the same charge seen by a second phone
      p.gap_ms += Math.max(0, c.start - p.end); p.end = c.end; p.soc_end = c.soc_end; p.ah += n(c.ah) || 0; p.wh += n(c.wh) || 0;
      p.max_a = Math.max(p.max_a, n(c.max_a) || 0); p.full = p.full || c.full; p.cost += n(c.cost) || 0; p.parts++;
    } else {
      res.push({start: c.start, end: c.end, soc_start: c.soc_start, soc_end: c.soc_end, ah: n(c.ah) || 0, wh: n(c.wh) || 0, max_a: n(c.max_a) || 0, cost: n(c.cost) || 0, full: c.full, parts: 1, gap_ms: 0});
    }
  });
  return res.sort(byStart);
}
function capacityOf(c, r) {
  const rated = n(custOf(c).ah) || 305, claimed = n((c.status || {}).capacity_ah), a = r && r.analysis && r.analysis.capacity;
  const ss = sessionsOf(r), most = ss.reduce((m, s) => (s.ah > (m ? m.ah : 0) ? s : m), null);
  const o = {rated: rated, claimed: claimed, most: most, real: null, basis: '', n: 0, server: !!a, wrong: !!(claimed && most && most.ah > claimed * 1.03), note: ''};
  if (a) {
    o.rated = n(a.claimed_ah) || rated; o.claimed = n(a.app_ah) != null ? n(a.app_ah) : claimed; o.real = n(a.real_ah); o.basis = a.basis || ''; o.n = n(a.sessions) || 0;
    o.conf = a.confidence; o.kwh = n(a.kwh); o.soh = n(a.soh); o.wrong = o.wrong || !!a.app_wrong; o.note = a.app_note || ''; o.min = n(a.min_ah);
    return o;
  }
  const est = ss.filter(s => s.soc_end - s.soc_start >= 30 && s.soc_end < 97).map(s => s.ah / (s.soc_end - s.soc_start) * 100);
  if (est.length >= 2) { o.real = median(est); o.n = est.length; o.basis = 'charge put in per percent gained, middle of ' + est.length + ' long charges'; }
  return o;
}
function placesOf(r) {
  if (!r) return [];
  if (r.analysis && r.analysis.places) return r.analysis.places;
  const res = [];
  (r.events || []).filter(e => e.type === 'charge_start' && n(e.lat)).forEach(e => {
    const p = res.find(x => hav([0, x.lat, x.lon], [0, e.lat, e.lon]) < 0.15);
    if (p) { p.n++; p.last = Math.max(p.last, e.t); } else res.push({lat: n(e.lat), lon: n(e.lon), n: 1, last: e.t});
  });
  return res.sort((a, b) => b.n - a.n);
}

// ------------------------------------------------------------------ findings: plain rules over the data, no AI
function findings(c) {
  const s = st(c), b = packOf(c), r = hist(c.vehicle), res = [];
  const add = (lvl, t, d, tab) => res.push({lvl: lvl, t: t, d: d, tab: tab, car: c.vehicle});
  if (s.alarms) add(3, 'BMS alarm', s.alarms, 'battery');
  if (n(s.soc) != null && s.soc <= 20) add(2, 'Battery low', Math.round(s.soc) + '% left, about ' + f(rangeOf(c)) + ' km', 'now');
  if (n(s.batt_temp) >= 50) add(3, 'Battery hot', f(s.batt_temp, 1) + ' °C', 'battery');
  if (b && b.cells && b.cells.length) {
    const v = b.cells.map(n), hi = Math.max.apply(null, v), lo = Math.min.apply(null, v), mv = Math.round((hi - lo) * 1000), at = v.indexOf(hi) + 1, low = v.indexOf(lo) + 1;
    if (hi >= 3.55 && mv > 50) add(2, 'Full too early', 'Cell ' + at + ' is already at ' + hi.toFixed(3) + ' V while cell ' + low + ' is at ' + lo.toFixed(3) + ' V. The charge can stop here before the other cells are full, so 100% is not a true 100% until the pack balances.', 'battery');
    else if (mv > 50) add(2, 'Cells are apart', mv + ' mV between cell ' + low + ' (lowest) and cell ' + at + ' (highest)', 'battery');
    if (n(b.wire_warn)) add(2, 'Balance wire warning', 'The BMS reports a bad connection on ' + many(v.filter((x, i) => (b.wire_warn >> i) & 1).length, 'cell wire'), 'battery');
  }
  if (r) {
    const k = capacityOf(c, r);
    if (k.wrong) add(2, 'Capacity figure is wrong', 'The app says ' + f(k.claimed) + ' Ah. ' + (k.real ? 'Measured: ' + f(k.real) + ' Ah.' : k.min > k.claimed ? 'The charging data shows at least ' + f(k.min) + ' Ah.' : !(k.most && k.most.ah > k.claimed) ? k.note + '.' : 'It took in ' + f(k.most.ah) + ' Ah (' + f(k.most.wh / 1000, 1) + ' units) in one charge on ' + day(k.most.start) + '.'), 'battery');
    const q = r.analysis && r.analysis.soc;
    if (q && n(q.shown) != null && n(q.settled) != null && q.shown - q.settled >= 5) add(2, 'Battery % reads too high', 'Shows ' + f(q.shown) + '%, but settles at about ' + f(q.settled) + '%.' + (q.note ? ' ' + q.note : ''), 'battery');
    const broken = sessionsOf(r).slice(0, 10).filter(x => x.parts > 1 || x.gap_ms > 600000).length;
    if (broken >= 3) add(1, 'Charging data keeps breaking off', broken + ' of the last 10 charges have gaps. The phone probably goes out of Bluetooth reach while the car charges.', 'charging');
    const ds = (r.daily || []).filter(d => d.km > 5), wk = ds.slice(0, 7), old = ds.slice(7, 37), e = l => sum(l, d => d.kwh_out) * 1000 / sum(l, d => d.km);
    if (wk.length >= 3 && old.length >= 7 && e(wk) > e(old) * 1.2) add(1, 'Using more energy than before', Math.round(e(wk)) + ' Wh/km lately against ' + Math.round(e(old)) + ' before. Check tyre pressure and brakes first.', 'drive');
    (r.phones || []).filter(p => p.status === 'active' && p.st && (p.st.phone || p.st.gps)).slice(0, 2).forEach(p => add(1, 'Phone needs a fix', (p.model || 'Phone') + ': ' + (p.st.phone || p.st.gps), 'control'));
  }
  const lk = r && r.analysis && r.analysis.link;
  if (lk && n(lk.missing_h_7d) >= 12) add(1, 'The phone keeps switching the app off', f(lk.missing_h_7d) + ' hours without recording in the last 7 days, ' + many(n(lk.stops_7d) || 0, 'stop') + '. Check battery saving on that phone.', 'control');
  if (c.seen && Date.now() - lastSeen(c) > 2 * 86400000) add(1, 'No data', 'Last heard from this car ' + agoText(lastSeen(c)), 'control');
  return res.sort((x, y) => y.lvl - x.lvl);
}
const LVL = {3: ['var(--danger)', 'warn'], 2: ['var(--warn)', 'warn'], 1: ['var(--blue)', 'info']};
function findingRows(list, withCar) {
  return '<div class="list">' + list.map(x => '<button type="button" class="row" data-do="open" ' + arg(x.car + '|' + x.tab) + '><span class="ic" style="--c:' + LVL[x.lvl][0] + '">' + ic(LVL[x.lvl][1]) + '</span><span><span class="t">' + (withCar ? esc(x.car) + ' · ' : '') + esc(x.t) + '</span><br><span class="d">' + esc(x.d) + '</span></span></button>').join('') + '</div>';
}
