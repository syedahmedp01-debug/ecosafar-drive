// A made-up fleet for tests, screenshots and the website's demo. Cars that don't exist are driven on
// real roads between public landmarks of Islamabad (road shapes: (c) OpenStreetMap contributors, ODbL),
// charged at night, and sent to the real server script exactly like EcoSafar Drive sends them.
//   const { build } = require('./sample_fleet');  const fleet = build({ days: 14 });
// build({ frozen: true, now }) stands still at that moment: the same input gives the same output, always.
//   node tool/ci/sample_fleet.js serve 8787     the owner's dashboard with this fleet (password below)
const zlib = require('zlib');
const path = require('path');
const { load } = require('./gs_fake');

const OW = 'Owner-Pass-1', KEY = 'test-key-123';
const MIN = 60000, H = 3600000, DAY = 24 * H;
const r = (x, d) => Math.round(x * 10 ** d) / 10 ** d;

// the same random numbers every time, so tests and pictures don't change by themselves
function dice(seed) {
  let a = seed >>> 0;
  return () => { a = (a + 0x6D2B79F5) >>> 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}
function polyline(s) {
  const out = []; let i = 0, la = 0, lo = 0;
  const num = () => { let b, sh = 0, x = 0; do { b = s.charCodeAt(i++) - 63; x |= (b & 31) << sh; sh += 5; } while (b >= 32); return x & 1 ? ~(x >> 1) : x >> 1; };
  while (i < s.length) { la += num(); lo += num(); out.push([la / 1e5, lo / 1e5]); }
  return out;
}
const metres = (a, b) => Math.hypot((b[0] - a[0]) * 111195, (b[1] - a[1]) * 111195 * Math.cos(a[0] * Math.PI / 180));
const ROUTES = {};
Object.entries(require(path.join(__dirname, 'sample_routes.json'))).forEach(([k, v]) => {
  const p = polyline(v.line), d = [0];
  for (let i = 1; i < p.length; i++) d.push(d[i - 1] + metres(p[i - 1], p[i]));
  ROUTES[k] = { p, d, len: d[d.length - 1], fast: v.km / v.min > 0.85 };
});
function at(route, m) {
  const { p, d } = route;
  let i = 1; while (i < d.length - 1 && d[i] < m) i++;
  const k = Math.max(0, Math.min(1, (m - d[i - 1]) / Math.max(1, d[i] - d[i - 1])));
  return [p[i - 1][0] + (p[i][0] - p[i - 1][0]) * k, p[i - 1][1] + (p[i][1] - p[i - 1][1]) * k];
}

// resting voltage of a LiFePO4 cell by true percent
const OCV = [[0, 2.95], [4, 3.1], [8, 3.18], [12, 3.21], [20, 3.24], [30, 3.262], [40, 3.284], [55, 3.292], [65, 3.31], [72, 3.328], [90, 3.334], [97, 3.342], [100, 3.38]];
function ocv(pc) {
  for (let i = 1; i < OCV.length; i++) if (pc <= OCV[i][0]) { const a = OCV[i - 1], b = OCV[i]; return a[1] + (b[1] - a[1]) * (pc - a[0]) / (b[0] - a[0]); }
  return OCV[OCV.length - 1][1];
}

const TAXI = ['i9-centaurus', 'centaurus-faisal', 'faisal-f9park', 'f9park-i9', 'i9-airport', 'airport-i9', 'i9-lakeview', 'lakeview-saidpur', 'saidpur-centaurus', 'centaurus-i9'];
const HOME = ['i9-centaurus', 'centaurus-i9'], OUT = ['i9-lakeview', 'lakeview-saidpur', 'saidpur-centaurus', 'centaurus-i9'];
const CARS = [
  { vehicle: 'ES-01', name: 'Bilal R.', phone: '0300 0000001', model: 'Suzuki Mehran 2016', date: '2026-08-20', cap: 285, seed: 11, now: 'drive', phoneModel: 'Redmi Note 13',
    plan: d => (d % 7 === 6 ? [[10, HOME]] : [[8.2, TAXI.slice(0, 4)], [11.5, TAXI.slice(4)], [17, d % 2 ? ['i9-taxila', 'taxila-i9'] : TAXI.slice(0, 4)]]) },
  { vehicle: 'ES-02', name: 'Sana K.', phone: '0300 0000002', model: 'Suzuki Mehran 2014', date: '2026-10-02', cap: 297, seed: 23, now: 'park', phoneModel: 'Samsung A55',
    plan: d => (d % 7 === 5 ? [[16, OUT]] : [[8.7, ['i9-monument']], [14.2, ['monument-i9']]]) },
  { vehicle: 'ES-03', name: 'Usman T.', phone: '0300 0000003', model: 'Suzuki Mehran 2012', date: '2026-05-11', cap: 268, seed: 37, now: 'charge', weak: 14, falseFull: true, phoneModel: 'Infinix Hot 50',
    plan: d => [[9, HOME], [18.5, d % 3 ? HOME : OUT]] },
  { vehicle: 'ES-04', name: 'Hamza A.', phone: '0300 0000004', model: 'Suzuki Mehran 2017', date: '2026-11-15', cap: 301, seed: 51, now: 'gone', phoneModel: 'Vivo Y29',
    plan: d => [[7.8, HOME], [13, ['i9-monument', 'monument-i9']]] },
];

/** One car's life: every reading of the battery and the GPS, made into trips, charges and days. */
function live(car, days, now) {
  const rnd = dice(car.seed), gauss = () => (rnd() + rnd() + rnd() + rnd() - 2) * 1.0;
  const off = Array.from({ length: 24 }, () => gauss() * 0.0028), ir = Array.from({ length: 24 }, () => 0.52 + gauss() * 0.05);
  if (car.weak) { off[car.weak - 1] = -0.021; ir[car.weak - 1] = 0.94; }
  const top = Array.from({ length: 24 }, () => rnd()); // which cell gets full first
  const S = { ah: car.cap * 0.97, jump: 0, temp: 24, mos: 27, efc: 12 + rnd() * 6, out: 0, odo: 0, id: { trip: 0, charge: 0, event: 0 } };
  const out = []; // one entry per day: what the phone would send that day
  let D = null, spot = ROUTES['i9-centaurus'].p[0], last = null;
  const pc = () => S.ah / car.cap * 100;
  const shown = () => Math.max(0, Math.min(100, Math.round(pc() + S.jump)));
  const pushDay = t => {
    const key = new Date(t).toISOString().slice(0, 10);
    if (D && D.key === key) return;
    D = { key, samples: [], gps: [], trips: [], charges: [], events: [], cells: [], sum: { km: 0, out: 0, in: 0, regen: 0, drive: 0, charge: 0, on: 0, max: 0, delta: 0, trips: 0 } };
    out.push(D);
  };
  const cells = amps => {
    const p = pc(), base = ocv(p);
    return off.map((o, i) => r(base + o * (p < 12 ? 2.4 : 1) + amps * ir[i] / 1000 * 1.35 + (amps > 5 && p > 96 ? (p - 96) * 0.014 * top[i] : 0), 3));
  };
  let mark = '';
  const read = (t, amps, spd, place) => {
    pushDay(t);
    const v = cells(amps), lo = Math.min(...v), hi = Math.max(...v), volts = r(v.reduce((a, x) => a + x, 0), 2);
    D.samples.push([t, volts, r(amps, 1), shown(), lo, hi, r(S.temp, 1), r(S.mos, 1), r(spd, 1), place ? r(place[0], 6) : null, place ? r(place[1], 6) : null]);
    D.sum.delta = Math.max(D.sum.delta, Math.abs(amps) < 3 ? (hi - lo) * 1000 : 0);
    const m = shown() + (amps > 1 ? 'c' : amps < -1 ? 'd' : 'r') + (Math.abs(amps) < 45);
    if (m !== mark) { mark = m; D.cells.push([t, shown(), r(amps, 1), r(S.temp, 1), v, ir.map(x => r(x * (1 + (30 - S.temp) * 0.004), 2))]); }
    last = { t, v, volts, amps, spd, place };
    return { volts, v };
  };
  const event = (t, type, detail) => { pushDay(t); D.events.push({ id: ++S.id.event, t, type, detail, lat: r(spot[0], 6), lon: r(spot[1], 6) }); };
  const flow = (amps, sec, volts) => {
    S.ah = Math.max(car.cap * 0.02, Math.min(car.cap, S.ah + amps * sec / 3600));
    const wh = amps * volts * sec / 3600;
    if (amps < 0) { S.out -= wh; S.efc -= amps * sec / 3600 / car.cap; D.sum.out -= wh; } else D.sum.in += wh;
    S.temp += (24 + Math.abs(amps) * 0.09 - S.temp) * sec / 5400; S.mos += (27 + Math.abs(amps) * 0.13 - S.mos) * sec / 900;
    return wh;
  };

  /** Drives a list of roads one after the other; [until]: stop in the middle (the car is driving now). */
  const drive = (t, roads, until) => {
    pushDay(t);
    const id = ++S.id.trip, T = { id, start: t, km: 0, wh: 0, ah: 0, regen_wh: 0, soc_start: shown(), max_a: 0, max_kw: 0, max_spd: 0, max_temp: 0, harsh: 0, brake_wh: 0, move: 0 };
    let v = 0, tick = 0;
    event(t, 'trip_start', 'SOC ' + shown() + '%');
    for (const name of roads) {
      const road = ROUTES[name];
      if (T.km === 0) { T.start_lat = r(road.p[0][0], 6); T.start_lon = r(road.p[0][1], 6); }
      let m = 0, stop = 500 + rnd() * 700, wait = 0, want = 0;
      while (m < road.len - 4) {
        const left = road.len - m, open = road.fast && m > 4500 && left > 3500;
        if (tick % 15 === 0) want = open ? 19 + rnd() * 5 : 9.5 + rnd() * 6.5; // m/s
        const toStop = Math.min(left, stop - m);
        const goal = wait > 0 ? 0 : Math.min(want, Math.sqrt(2 * 0.95 * Math.max(0, toStop - 3)));
        const was = v;
        v = goal > v ? Math.min(goal, v + (v < 8 ? 1.05 : 0.55) * 2) : Math.max(goal, v - 1.7 * 2);
        if (wait > 0) wait -= 2;
        else if (stop - m < 6 && !open) { wait = 8 + rnd() * 26; stop = m + 700 + rnd() * 1100; } else if (open && stop < m + 40) stop = m + 2500;
        const acc = (v - was) / 2, mean = (v + was) / 2, step = Math.max(mean * 2, wait > 0 ? 0 : 0.6);
        const force = 965 * acc + 965 * 9.81 * 0.012 + 0.6 * 0.65 * mean * mean, power = force * mean;
        const batt = power > 0 ? -(power / 0.8 + 190) : Math.min(3400, -power * 0.42) - 190;
        const x = read.quiet || cells(0), volts = x.reduce((a, q) => a + q, 0), amps = Math.max(-185, batt / volts);
        m += step; t += 2000; tick++;
        spot = at(road, m);
        const wh = flow(amps, 2, volts);
        T.km += step / 1000; T.max_a = Math.max(T.max_a, -amps); T.max_kw = Math.max(T.max_kw, -amps * volts / 1000); T.max_spd = Math.max(T.max_spd, v * 3.6);
        T.max_temp = Math.max(T.max_temp, S.temp);
        if (wh < 0) { T.wh -= wh; T.ah -= amps * 2 / 3600; } else T.regen_wh += wh;
        if (power < 0) T.brake_wh += Math.max(0, -power * 2 / 3600 - Math.max(0, wh));
        if (acc > 1) T.harsh += rnd() < 0.004 ? 1 : 0;
        if (v > 0.5) T.move += 2;
        D.gps.push([t, r(spot[0] + gauss() * 1.2e-5, 6), r(spot[1] + gauss() * 1.2e-5, 6), r(v * 3.6, 1), 4 + Math.round(rnd() * 3), id]);
        if (S.trace && tick % 2 === 0) S.trace.push([spot[0], spot[1], v * 3.6, -amps * volts / 1000]);
        if (tick % 5 === 0) read(t, amps, v * 3.6, spot);
        if (until && t >= until) return finish(t, T, true);
      }
      v = 0;
      if (name !== roads[roads.length - 1]) for (let q = 0; q < 8; q++) { t += 30000; flow(-1.6, 30, 78); read(t, -1.6, 0, spot); } // passengers get in and out
    }
    return finish(t, T, false);
  };
  const finish = (t, T, open) => {
    const hrs = (t - T.start) / H;
    S.odo += T.km; D.sum.km += T.km; D.sum.regen += T.regen_wh; D.sum.drive += T.move / 3600; D.sum.on += hrs; D.sum.max = Math.max(D.sum.max, T.max_spd);
    if (open) return { t, trip: T };
    D.sum.trips++;
    const x = { id: T.id, start: T.start, end: t, km: r(T.km, 2), wh: Math.round(T.wh), ah: r(T.ah, 2), regen_wh: Math.round(T.regen_wh), soc_start: T.soc_start, soc_end: shown(),
      max_a: Math.round(T.max_a), max_kw: r(T.max_kw, 1), max_spd: Math.round(T.max_spd), avg_spd: Math.round(T.km / Math.max(0.02, T.move / 3600)), max_temp: r(T.max_temp, 1), harsh: T.harsh,
      score: Math.max(60, Math.round(98 - T.harsh * 3 - rnd() * 6)), brake_wh: Math.round(T.brake_wh), start_lat: T.start_lat, start_lon: T.start_lon, end_lat: r(spot[0], 6), end_lon: r(spot[1], 6) };
    D.trips.push(x);
    event(t, 'trip_end', x.km + ' km');
    return { t };
  };
  /** Charges until full or [until]. gap: minutes the phone is away in the middle. */
  const charge = (t, until, gap) => {
    pushDay(t);
    const C = { id: ++S.id.charge, start: t, ah: 0, wh: 0, soc_start: shown(), max_a: 0, max_temp: 0 };
    event(t, 'charge_start', 'SOC ' + shown() + '%');
    let away = 0;
    while (t < until && S.ah < car.cap - 0.05) {
      const p = pc(), amps = p > 96.5 ? Math.max(6, 37 - (p - 96.5) * 9) : 37 + gauss() * 0.4;
      const step = 10, volts = cells(amps).reduce((a, x) => a + x, 0);
      t += step * 1000;
      const wh = flow(amps, step, volts);
      C.ah += amps * step / 3600; C.wh += wh; C.max_a = Math.max(C.max_a, amps); C.max_temp = Math.max(C.max_temp, S.temp); D.sum.charge += step / 3600;
      if (car.falseFull && p > 87) S.jump = Math.min(100 - p, S.jump + 0.12); // one high cell: the BMS runs ahead to 100 %
      if (gap && t > C.start + 70 * MIN && away < gap * 60) { away += step; continue; }
      read(t, amps, 0, spot);
    }
    if (S.ah >= car.cap - 0.05) S.jump = 0;
    const x = { id: C.id, start: C.start, end: t, ah: r(C.ah, 1), wh: Math.round(C.wh), soc_start: C.soc_start, soc_end: shown(), max_a: Math.round(C.max_a), max_temp: r(C.max_temp, 1),
      full: pc() > 99 ? 1 : 0, grid_wh: Math.round(C.wh / 0.92), cost: Math.round(C.wh / 0.92 / 1000 * 60) };
    if (t < until || pc() > 99) { pushDay(t); D.charges.push(x); event(t, 'charge_end', '+' + x.ah + ' Ah, ' + x.soc_end + '%'); }
    return t;
  };
  const rest = (t, to) => { for (t += 5 * MIN; t < to; t += 5 * MIN) { if (S.jump) S.jump = Math.max(0, S.jump - 0.02); flow(-0.35, 300, 79); S.temp += (22 - S.temp) * 0.05; read(t, 0, 0, spot); } return t; };

  const today = Math.floor(now / DAY) * DAY, first = today - days * DAY, end = car.now === 'gone' ? today - 3 * DAY + 14 * H : now;
  let t = first + 6 * H;
  read(t, 0, 0, spot);
  let status = 'Parked', open = null;
  for (let d = 0; d <= days && t < end; d++) {
    const base = first + d * DAY;
    for (const [hour, roads] of car.plan(d)) {
      const go = base + (hour + (rnd() - 0.5) * 0.4) * H;
      if (go > end || pc() < 14) break;
      if (go > t) t = rest(t, go);
      // the last hours of the story lead up to "now"
      if (d === days && go + 25 * MIN > end) break;
      t = drive(t, roads, d === days ? end : 0).t;
      if (t >= end) break;
    }
    const plug = base + (21 + rnd()) * H, need = pc() < (car.vehicle === 'ES-02' ? 45 : 82);
    if (t < end && need && plug < end) { t = rest(t, plug); t = charge(t, Math.min(end, base + DAY + 7 * H), d % 6 === 2 ? 38 : 0); }
  }
  if (car.now === 'park' || car.now === 'gone') t = rest(t, end);
  if (car.now === 'charge') { t = rest(t, Math.min(end, end - 95 * MIN)); if (pc() > 70) S.ah = car.cap * 0.44; t = charge(Math.max(t, end - 95 * MIN), end, 0); status = 'Charging'; }
  if (car.now === 'drive') {
    if (pc() < 14 && t + 20 * MIN < end - 20 * MIN) t = charge(t + 5 * MIN, end - 20 * MIN, 0); // nobody drives with an empty battery
    t = rest(t, end - 17 * MIN); open = drive(Math.max(t, end - 17 * MIN), ['i9-lakeview', 'lakeview-saidpur', 'saidpur-centaurus'], end); status = 'Driving';
  }
  const x = last, wkm = out.reduce((a, q) => a + q.sum.out, 0) / Math.max(1, out.reduce((a, q) => a + q.sum.km, 0));
  const soh = r(car.cap / 305 * 100, 1), left = S.ah / car.cap * car.cap * 78.5;
  const st = { t: x.t, mode: status, bms: status === 'Parked' ? 'offline' : 'live', soc: shown(), soc_real: Math.round(pc()), speed: Math.round(x.spd), range_km: r(left * 0.95 / wkm, 0), voltage: x.volts, current: r(x.amps, 1),
    cell_min: Math.min(...x.v), cell_max: Math.max(...x.v), delta_mv: Math.round((Math.max(...x.v) - Math.min(...x.v)) * 1000), batt_temp: r(S.temp, 1), mos_temp: r(S.mos, 1), alarms: '', cycles: Math.round(S.efc),
    soh, capacity_ah: car.cap, ir_mohm: r(ir.reduce((a, q) => a + q, 0) + 1.4, 1), odo_km: Math.round(S.odo), today_km: r(D.sum.km, 1), wh_km: Math.round(wkm), km_ah: r(78.5 / wkm, 2), energy_kwh: r(S.out / 1000, 1),
    lat: r(spot[0], 6), lon: r(spot[1], 6), gps_t: x.t, gps_src: 'gps', gps_acc: 5, gps_problem: '', phone: car.now === 'gone' ? 'Battery not "Unrestricted"' : '', ignition: status === 'Driving', bms_t: x.t,
    battery: { t: x.t, cells: x.v, res: ir.map(() => 0.05), temps: [r(S.temp, 1), r(S.temp - 0.6, 1)], mos: r(S.mos, 1), v: x.volts, i: r(x.amps, 1), soc: shown(), soh: 100, cycles: Math.round(S.efc), cycle_ah: Math.round(S.efc * 286),
      remain_ah: r(S.ah, 1), nominal_ah: car.cap, chg: true, dsg: true, bal: 0, bal_a: 0, heat: false, prechg: false, alarm_bits: 0, alarms: [], wire_warn: 0, runtime_s: 864000, layout: 's32',
      info: { model: 'JK-PB2A16S-20P', hw: '15A', sw: '15.38', serial: '0', name: 'JK', power_on: 12 }, settings: { ovp: 3.6, ovpr: 3.55, soc100: 3.45, uvp: 2.6, uvpr: 2.75, balstart: 3.4, baltrig: 0.005, maxchg: 60, maxdsg: 200 },
      switches: { charge: true, discharge: true, balancer: true }, cells_set: 24, set_t: x.t,
      health: { soh, capacity_ah: car.cap, rated_ah: 305, ir_mohm: r(ir.reduce((a, q) => a + q, 0) + 1.4, 1), cell_ir: ir.map(q => r(q, 2)), efc: r(S.efc, 1), cycles_left: Math.round(4500 - S.efc), out_kwh: r(S.out / 1000, 1), expected: r(100 - S.efc / 4500 * 20 - 0.6, 1), method: 2 } } };
  // where the car goes on driving after "now": [lat, lon, km/h, kW to the motor] every 4 seconds
  let tour = null;
  if (car.tour) { // on a page of its own: it is not in the books
    D = { key: D.key, samples: [], gps: [], trips: [], charges: [], events: [], cells: [], sum: Object.assign({}, D.sum) };
    S.trace = []; S.ah = car.cap * 0.9; drive(end, car.tour); tour = S.trace;
  }
  return { days: out, status: st, speed: x.spd, tour };
}

function build(opt) {
  const o = Object.assign({ days: 14, now: Date.now(), cars: CARS.map(c => c.vehicle), srv: null }, opt);
  const srv = o.srv || load(KEY, {}, o.frozen ? o.now : 0), post = srv.doPost;
  const owner = (action, args) => post(Object.assign({ action, password: OW }, args));
  if (!post({ action: 'hello' }).hasPassword) post({ action: 'setup', password: OW });
  owner('settings', { settings: { petrol: 305, kwh: 60, support: '0300 0000000' } });
  const list = CARS.filter(c => o.cars.indexOf(c.vehicle) >= 0).map((c, k) => {
    const saved = owner('saveCustomer', { customer: { vehicle: c.vehicle, name: c.name, phone: c.phone, model: c.model, cells: 24, ah: 305, date: c.date, cost: 900000 } });
    const key = saved.customers.find(x => x.vehicle === c.vehicle).key;
    const dev = 'dev-sample-' + (k + 1), info = { id: dev, app: '3.0.0', model: c.phoneModel };
    const reg = post({ key: KEY, dev: info, reg: 'register', vehicle: c.vehicle, code: key });
    const life = live(Object.assign({ tour: o.tour }, c), o.days, o.now);
    const device = { id: dev, vehicle: c.vehicle, model: c.model, customer: c.name, phone: c.phone, battery: '24S 305Ah', bms: 'JK-PB2A16S-20P', bms_id: 'C8:47:80:00:00:0' + k, app: '3.0.0', phone_model: c.phoneModel,
      pwd: { s: 'c2FsdA==', h: 'aGFzaA==', i: 20000 } };
    life.days.forEach((d, i) => {
      const s = d.sum, n = x => r(x, 2);
      const daily = [{ day: d.key, km: n(s.km), kwh_out: r(s.out / 1000, 3), kwh_in: r(s.in / 1000, 3), kwh_regen: r(s.regen / 1000, 3), drive_h: n(s.drive), charge_h: n(s.charge), on_h: n(s.on), max_spd: Math.round(s.max), max_delta: Math.round(s.delta), trips: s.trips }];
      const body = { key: KEY, v: 1, device, status: life.status, gps: d.gps, samples: d.samples, trips: d.trips, charges: d.charges, events: d.events, daily, cells: d.cells };
      const a = post({ key: KEY, dev, tok: reg.token, z: zlib.gzipSync(JSON.stringify(body)).toString('base64') });
      if (!a.ok) throw new Error(c.vehicle + ' day ' + i + ': ' + JSON.stringify(a));
    });
    const st = life.status;
    // the phone's live position, as it sends it while somebody watches
    const pos = () => post({ key: KEY, dev, tok: reg.token, pos: { t: o.frozen ? o.now : Date.now(), lat: st.lat, lon: st.lon, spd: st.speed, soc: st.soc, kw: r(st.voltage * st.current / 1000, 2), v: st.voltage, i: st.current, mode: st.mode } });
    if (c.now === 'drive' || c.now === 'charge') pos();
    return { vehicle: c.vehicle, name: c.name, key, dev, tok: reg.token, pos, life };
  });
  return { srv, post, owner, cars: list, OW, KEY };
}

module.exports = { build, CARS, ROUTES, at, dice, OW, KEY };

if (require.main === module && process.argv[2] === 'serve') {
  const t0 = Date.now(), f = build({ days: Number(process.argv[4] || 14) });
  console.log('sample fleet ready in', Date.now() - t0, 'ms:', f.cars.map(c => c.vehicle + ' key ' + c.key).join(', '), '· owner password', OW);
  require('./gs_fake').serve(Number(process.argv[3] || 8787), f.srv);
}
