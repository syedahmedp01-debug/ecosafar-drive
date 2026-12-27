// Tests the analysis part of cloud/EcoSafarFleet.gs (server v7) on made-up logs: measured capacity,
// false 100 %, charging sessions joined across gaps, GPS jumps, places, energy, fresh data.
// The raw log files must never change.
//   node tool/ci/gs_analysis_test.js
const zlib = require('zlib');
const assert = require('assert');
const { load } = require('./gs_fake');

const srv = load('test-key-123');
const { files } = srv.state;
const OW = 'Owner-Pass-1', V = 'ES-07', K = 'test-key-123';
const own = (action, args = {}) => srv.doPost({ action, password: OW, ...args });
const H = 3600000, MIN = 60000;
const D0 = Math.floor(Date.now() / 86400000) * 86400000 - 5 * 86400000; // five days ago, 00:00
const day = t => new Date(t).toISOString().slice(0, 10);
const stamp = t => new Date(t).toISOString().slice(0, 19).replace('T', ' ');
const HOME = [10, 20]; // nowhere real

srv.doPost({ action: 'setup', password: OW });
const cust = own('saveCustomer', { customer: { vehicle: V, name: 'Test', phone: '0', cells: 24, ah: 305 } }).customers[0];
const dev = { id: 'dev-1-aaaaaaaa', app: '2.8', model: 'Test' };
const tok = srv.doPost({ key: K, dev, reg: 'register', vehicle: V, code: cust.key }).token;
const send = body => srv.doPost({ key: K, dev: dev.id, tok, z: zlib.gzipSync(JSON.stringify(body)).toString('base64') });

// ---- one day of battery samples: 100 % down to 4 %, then a charge with a gap and a false 100 %
const samples = []; // [t, V, A, soc, cell min, cell max, temp, mos, km/h, lat, lon]
let ah = 0;
const put = (t, a, soc, lo, hi) => samples.push([t, r2(lo * 24), a, Math.round(soc), lo, hi, 25, 30, 0, HOME[0], HOME[1]]);
const r2 = x => Math.round(x * 100) / 100;
// an honest end of charge first (90 to 100 % as fast as 35 A can): a 100 % nobody saw arrive is not trusted
for (let x = 90, q = D0; q < D0 + H; q += 10000) {
  x = Math.min(100, x + 35 * 10 / 3600 / 275 * 100);
  put(q, x < 100 ? 35 : 0, x, 3.42, 3.44);
}
for (let q = D0 + H; q < D0 + H + 5 * MIN; q += 10000) put(q, 0, 100, 3.34, 3.35);
let t = D0 + H + 5 * MIN;
for (; ah < 264; t += 10000) { // 264 Ah out at 50 A
  ah += 50 * 10 / 3600;
  put(t, -50, 100 - ah / 275 * 100, 3.2, 3.22);
}
for (const e = t + 10 * MIN; t < e; t += 10000) put(t, 0, 4, 3.21, 3.22);
const c0 = D0 + 10 * H;
let soc = 4;
for (t = c0; soc < 84; t += 10000) {
  soc += 35 * 10 / 3600 / 275 * 100;
  if (t > c0 + 2 * H && t < c0 + 2.5 * H) continue; // Bluetooth lost for 30 minutes
  put(t, 35, soc, 3.35, 3.37);
}
const spike = t;
for (; soc < 100; t += 10000) { // one high cell: the BMS runs up to 100 % in 20 minutes
  soc += 16 / 120;
  put(t, 32, Math.min(100, soc), 3.411, 3.453);
}
const c1 = t;
for (; t < c1 + 20 * MIN; t += 10000) put(t, 0, 100, 3.34, 3.345);

// ---- a drive the next day: 10 m/s to the north for 20 minutes, with three GPS jumps, and a brake to a stop
const T1 = D0 + 86400000 + 9 * H, gps = [];
for (let i = 0; i <= 600; i++) {
  const x = [T1 + i * 2000, HOME[0] + i * 20 / 111195, HOME[1], i === 600 ? 0 : 36, 5, 1];
  if (i === 200 || i === 201 || i === 400) { x[1] += 0.05; x[3] = 700; } // 5.5 km away and back
  gps.push(x);
}
// a "drive" without energy: the phone's GPS wandered while the car stood
const T2 = T1 + 5 * H;
for (let i = 0; i <= 100; i++) gps.push([T2 + i * 10000, HOME[0] + i * 100 / 111195, HOME[1], 36, 8, 2]);
const trip = (id, start, end, km, wh, max) => ({ id, start, end, km, wh, ah: wh / 78, regen_wh: 5, soc_start: 90, soc_end: 88, max_a: 90,
  max_kw: 7, max_spd: max, avg_spd: 30, max_temp: 30, harsh: 0, score: null });
const daily = (d, km, kwh, max) => ({ day: d, km, kwh_out: kwh, kwh_in: 0, kwh_regen: 0.02, drive_h: 1, charge_h: 0, on_h: 1, max_spd: max });
const status = { t: Date.now(), mode: 'Parked', bms: 'live', soc: 88, capacity_ah: 185.5, lat: HOME[0], lon: HOME[1], voltage: 80,
  battery: { soh: 91, cycles: 450, nominal_ah: 275, health: { rated_ah: 305 }, settings: { soc100: 3.45 } } };
const up = extra => {
  const r = send({ key: K, v: 1, gps: [], samples: [], trips: [], charges: [], events: [], daily: [], device: { id: dev.id, vehicle: V, app: '2.8' }, status, ...extra });
  assert.strictEqual(r.ok, true, JSON.stringify(r));
};
for (let i = 0; i < samples.length; i += 1000) up({ samples: samples.slice(i, i + 1000) });
up({ gps, trips: [trip(1, T1, T1 + 1200000, 45, 1300, 705), trip(2, T2, T2 + 1000000, 10, 40, 36)],
  daily: [daily(day(T1), 55, 1.34, 705)] });

const raw = () => JSON.stringify(Object.keys(files).filter(k => k.endsWith('.csv')).sort().map(k => [k, files[k]]));
const before = raw();
const r = own('vehicle', { vehicle: V }), a = r.analysis;
assert.ok(a && !a.error, JSON.stringify(a));

// capacity: counted, not the app's voltage-dip figure
assert.ok(Math.abs(a.capacity.real_ah - 275) <= 4, JSON.stringify(a.capacity));
assert.ok(a.capacity.min_ah <= a.capacity.real_ah);
assert.deepStrictEqual([a.capacity.app_ah, a.capacity.claimed_ah, a.capacity.app_wrong, a.capacity.confidence], [185.5, 305, true, 'medium']);

// one charge, joined across the gap; its 100 % was false
assert.strictEqual(a.sessions.length, 2, JSON.stringify(a.sessions));
assert.deepStrictEqual([a.sessions[1].full, a.sessions[1].false_full], [true, null], 'the first one was really full');
const s = a.sessions[0];
assert.deepStrictEqual([s.start, s.soc_start, s.soc_end, s.parts, s.gaps.length, s.full], [c0, 4, 100, 2, 1, false]);
assert.ok(Math.abs(s.gap_ms - 30 * MIN) < MIN && s.gaps[0].why, JSON.stringify(s.gaps));
assert.ok(Math.abs(s.est_ah - 17.5) < 3, 'the gap is an estimate, kept apart: ' + s.est_ah);
assert.ok(s.false_full && s.false_full.t > spike && s.false_full.cell_max === 3.453);
assert.ok(s.soc_real_end >= 86 && s.soc_real_end <= 90, 'really about 88 %: ' + s.soc_real_end);
assert.ok(a.soc.false_full);

// charge curve: the gap stays a gap
const cv = own('chargeCurve', { vehicle: V, start: s.start, end: s.end });
assert.ok(cv.ok && cv.points.length > 50 && cv.gaps.length === 1, JSON.stringify(cv).slice(0, 300));
assert.ok(!cv.points.some(p => p[0] > c0 + 2 * H + MIN && p[0] < c0 + 2.5 * H - MIN), 'no invented points');
const lastP = cv.points[cv.points.length - 1];
assert.ok(lastP[7] === 100 && lastP[1] < 92, 'shown and corrected charge: ' + lastP);

// usual place
assert.strictEqual(a.places.length, 1);
assert.ok(Math.abs(a.places[0].lat - HOME[0]) < 0.001);

// GPS: jumps gone from the track, the trip and the day; the raw points can still be asked for
const tk = own('track', { vehicle: V, day: day(T1), trip: 1 }), rw = own('track', { vehicle: V, day: day(T1), trip: 1, raw: 1 });
assert.ok(tk.points.every(p => p[1] < HOME[0] + 0.1085 && p[3] <= 130), 'no point off the road');
assert.ok(tk.points.every((p, i) => !i || Math.abs(p[1] - tk.points[i - 1][1]) < 0.01), 'no jump left');
assert.ok(rw.points.some(p => p[3] === 700), 'raw points on request');
const byId = id => r.trips.find(x => String(x.id) === id);
const c = byId('1').clean;
assert.ok(Math.abs(c.km - 12) < 0.3 && c.max_spd === 36 && c.dropped >= 3 && !c.ghost && !c.partial, JSON.stringify(c));
assert.strictEqual(byId('1').km, 45, 'what the phone sent is still there');
assert.ok(c.brake_wh > 5 && c.brake_wh < 15, 'stopping 900 kg from 36 km/h is about 12 Wh: ' + c.brake_wh);
assert.strictEqual(byId('2').clean.ghost, true);
assert.ok(!r.daily.some(x => x.max_spd > 130), 'no 705 km/h day');

// energy: without the false kilometres
assert.ok(Math.abs(a.energy.km - 12) < 0.5 && Math.abs(a.energy.ghost_km - 43) < 0.5, JSON.stringify(a.energy));
assert.ok(a.energy.co2_kg > 0 && /Estimate/.test(a.energy.note));

// fleet: how fresh each car is, short battery summary
const f = own('fleet').vehicles.find(x => /ES-?07/.test(x.vehicle));
assert.deepStrictEqual([f.fresh, f.summary.app_wrong, f.summary.real_ah], ['live', true, a.capacity.real_ah]);

// percent used and charged each day, health next to the BMS's figure
const sd = a.soc_daily.find(x => x.day === day(D0));
assert.ok(Math.abs(sd.used - 96) <= 2 && Math.abs(sd.charged - 94) <= 4, 'the false part of 100 % is not counted as charge: ' + JSON.stringify(sd));
assert.strictEqual(sd.min, 4);
assert.deepStrictEqual([a.health.bms, a.health.measured, a.health.cycles], [91, a.capacity.soh, 450]);
assert.strictEqual(a.health.expected, 98, '450 of 4500 cycles are 2 points');
assert.ok(/4500/.test(a.health.basis) && /age is not known/.test(a.health.basis));
let sm = own('socMap', { vehicle: V });
assert.ok(sm.ok && sm.rows.length > 60 && sm.rows.every(x => x.cells === null && x.v_lo > 3), 'old logs: lowest and highest cell only');

// raw logs untouched; a day that gets more data is worked out again
assert.strictEqual(raw(), before, 'raw logs never change');
assert.ok(Object.keys(files).some(k => k.endsWith('/derived.json')));
const c2 = D0 + 86400000 + 20 * H, more = [];
for (let i = 0; i <= 360; i++) more.push([c2 + i * 10000, 80, 30, Math.min(99, 60 + Math.floor(i / 33)), 3.35, 3.36, 25, 30, 0, HOME[0], HOME[1]]);
up({ samples: more });
const a2 = own('vehicle', { vehicle: V }).analysis;
assert.strictEqual(a2.sessions.length, 3, 'late data is included');
assert.strictEqual(a2.sessions[0].start, c2);
// every cell once for each percent, from the snapshot in each upload
const cellFiles = () => Object.keys(files).filter(k => /cells_\d/.test(k)).map(k => files[k]).join('').trim().split('\n').filter(l => /^2/.test(l));
const c3 = Math.min(c2 + 2 * H, Date.now());
const snap = (k, soc, i, low) => {
  const cells = Array.from({ length: 24 }, (x, j) => (j === 4 ? low : 3.3));
  up({ status: { ...status, battery: { ...status.battery, t: c3 + k * 1000, soc, i, temps: [26], cells,
    health: { rated_ah: 305, cell_ir: cells.map((x, j) => (j === 4 ? 0.9 : 0.4)) } } } });
};
snap(1, 15, -80, 3.1);
snap(2, 15, -80, 3.1); // same percent again: not stored twice
snap(3, 15, -5, 3.2); // now at low current
snap(4, 14, -90, 3.05);
snap(4, 13, -90, 3.05); // the same reading sent again
assert.strictEqual(cellFiles().length, 3);
sm = own('socMap', { vehicle: V });
const at15 = sm.rows.find(x => x.shown === 15), at14 = sm.rows.find(x => x.shown === 14);
assert.deepStrictEqual([at15.cells.length, at15.cells[4], at15.ir[4], at15.i, at15.v_lo], [24, 3.2, 0.9, -5, 3.2], 'the reading at low current is shown');
assert.strictEqual(at14.cells[4], 3.05);
assert.deepStrictEqual([sm.cells[4].low_mv, sm.cells[4].ir, sm.cells[0].low_mv], [-100, 0.9, 0], 'cell 5 stands out');
// app 3.0 stores the cells itself (also offline) and sends its own rows: the snapshot is not stored as well
const own3 = (k, soc, low) => [c3 + k * 1000, soc, -5, 27, Array.from({ length: 24 }, (x, j) => (j === 4 ? low : 3.31)), Array.from({ length: 24 }, () => 0.45)];
const three = [own3(12, 20, 3.0), own3(11, 21, 3.04), own3(13, 19, 2.96), [c3 + 14000, 10, -5, 27, [9, 9], []]];
for (let k = 0; k < 2; k++) up({ cells: three, status: { ...status, battery: { ...status.battery, t: c3 + 20000, soc: 9, i: -5, cells: Array(24).fill(3.0) } } });
assert.strictEqual(cellFiles().length, 6, 'three new rows, once');
sm = own('socMap', { vehicle: V });
assert.deepStrictEqual([21, 20, 19].map(q => sm.rows.find(x => x.shown === q && x.cells).cells[4]), [3.04, 3.0, 2.96]);
assert.strictEqual(sm.rows.find(x => x.shown === 20 && x.cells).ir[7], 0.45);
// derived.json can be deleted: it is made again
Object.keys(files).filter(k => k.endsWith('/derived.json')).forEach(k => { delete files[k]; });
assert.strictEqual(own('vehicle', { vehicle: V }).analysis.sessions.length, 3);

// ---- one car registered twice: the old entry's history is copied, nothing doubled, the old entry unchanged
own('saveCustomer', { customer: { vehicle: 'ES-07 NEW', name: 'Test', phone: '0', cells: 24, ah: 305 } });
const N = 'ES-07 NEW', key2 = own('customers').customers.find(x => x.vehicle === N).key;
const dev2 = { id: 'dev-2-bbbbbbbb', app: '2.8', model: 'Test' };
const tok2 = srv.doPost({ key: K, dev: dev2, reg: 'register', vehicle: N, code: key2 }).token;
const T3 = D0 + 3 * 86400000 + 8 * H;
const up2 = srv.doPost({ key: K, dev: dev2.id, tok: tok2, z: zlib.gzipSync(JSON.stringify({ key: K, v: 1, charges: [], events: [],
  device: { id: dev2.id, vehicle: N, app: '2.8' }, status, trips: [trip(1, T3, T3 + 600000, 6, 600, 40)], daily: [daily(day(T3), 6, 0.6, 40)],
  gps: [[T1 + 1000, HOME[0], HOME[1], 0, 5, 9], [T3, HOME[0], HOME[1], 30, 5, 1], [T3 + 2000, HOME[0] + 0.0001, HOME[1], 30, 5, 1]],
  samples: [[T3, 80, -20, 80, 3.3, 3.31, 25, 30, 30, null, null], [T3 + 5000, 80, -20, 80, 3.3, 3.31, 25, 30, 30, null, null]] })).toString('base64') });
assert.strictEqual(up2.ok, true, JSON.stringify(up2));
const { sheets } = srv.state;
const snapAll = () => JSON.stringify([Object.keys(files).filter(k => k.endsWith('.csv')).sort().map(k => [k, files[k]]), sheets]);
const old = () => JSON.stringify([Object.keys(files).filter(k => k.includes('/' + V + '/') && k.endsWith('.csv')).map(k => files[k]),
  ['Trips', 'Charging', 'Events', 'Daily', 'Vehicles', 'Customers'].map(tab => (sheets[tab] || []).filter(x => x[0] === V))]);
const rawNew = () => JSON.stringify(Object.keys(files).filter(k => k.includes('/' + N + '/') && /\d\.csv$/.test(k)).map(k => files[k]));
own('vehicle', { vehicle: N });
sheets.Events.push([V, stamp(T1), 'alert', 'old', '', JSON.stringify({ id: 1, t: T1, type: 'alert', detail: 'old', dev: dev.id })],
  [N, stamp(T3), 'alert', 'new', '', JSON.stringify({ id: 1, t: T3, type: 'alert', detail: 'new', dev: dev2.id })]);
const s0 = snapAll(), old0 = old(), raw0 = rawNew();
const pv = own('copyCar', { from: V, to: N });
assert.deepStrictEqual([pv.ok, pv.done, pv.copied.trips, pv.copied.daily], [true, false, 2, 1], JSON.stringify(pv));
assert.strictEqual(snapAll(), s0, 'the preview changes nothing');
assert.strictEqual(own('copyCar', { from: V, to: V, confirm: true }).ok, false);
assert.strictEqual(own('copyCar', { from: V, to: 'XX', confirm: true }).ok, false);
const cp = own('copyCar', { from: V, to: N, confirm: true });
assert.deepStrictEqual([cp.done, cp.copied], [true, pv.copied]);
assert.strictEqual(old(), old0, 'the old entry is unchanged');
assert.strictEqual(rawNew(), raw0, 'the raw logs of the entry in use are unchanged');
const nw = own('vehicle', { vehicle: N });
assert.deepStrictEqual(nw.trips.map(x => x.start), [T3, T2, T1], 'newest first, also after the copy');
assert.ok(Math.abs(nw.trips[2].clean.km - 12) < 0.3 && nw.trips[1].clean.ghost, 'copied trips are corrected too');
assert.strictEqual(nw.analysis.capacity.real_ah, a.capacity.real_ah, 'the measured capacity comes along');
assert.strictEqual(nw.analysis.sessions.length, 3);
assert.deepStrictEqual(nw.events.filter(x => x.type === 'alert').map(x => x.detail), ['new', 'old'], 'old alerts do not look new');
assert.ok(own('track', { vehicle: N, day: day(T1), trip: 1 }).points.length > 100);
const s1 = snapAll(), again = own('copyCar', { from: V, to: N, confirm: true });
assert.ok(Object.keys(again.copied).every(k => again.copied[k] === 0), 'a second run copies nothing: ' + JSON.stringify(again));
assert.strictEqual(snapAll(), s1);

console.log('Analysis test: PASS (capacity, false 100 %, charging sessions and gaps, curve, places, GPS jumps, ghost trips, energy, fresh fleet, daily percent, health, cells at every percent, copy of a double entry, raw logs unchanged)');
