// Tests cloud/EcoSafarFleet.gs: owner password, customers and keys, phone registration
// (key, or owner activation), uploads exactly like the customer app sends them
// (gzip + base64, sent twice: nothing may be stored twice), settings, fleet, vehicle,
// GPS track, blocking, wrong-password lock-outs.
//   node tool/ci/gs_mock_test.js
const zlib = require('zlib');
const assert = require('assert');
const { load } = require('./gs_fake');

const srv = load('test-key-123');
const post = srv.doPost;
const { files, sheets } = srv.state;

const t0 = Date.UTC(2026, 11, 10, 9, 0, 0);
const K = 'test-key-123';
const OW = 'Owner-Pass-1';
const own = (action, args = {}) => post({ action, password: OW, ...args });

// ---- owner password
assert.deepStrictEqual(post({ action: 'hello' }).hasPassword, false);
assert.strictEqual(post({ action: 'fleet', password: 'x' }).needSetup, true);
assert.strictEqual(post({ action: 'setup', password: 'short' }).ok, false);
assert.strictEqual(post({ action: 'setup', password: OW }).ok, true);
assert.strictEqual(post({ action: 'setup', password: 'another-pass' }).ok, false, 'password can be set only once');
assert.strictEqual(post({ action: 'hello' }).hasPassword, true);
assert.strictEqual(post({ action: 'fleet', password: 'wrong' }).error, 'wrong password');

// ---- customers and keys
let cs = own('saveCustomer', { customer: { vehicle: 'es-01', name: 'Ahmed', phone: '03001234567', cells: 24, ah: 305, cost: 450000 } });
assert.strictEqual(cs.ok, true, JSON.stringify(cs));
assert.strictEqual(cs.customers.length, 1);
const cust = cs.customers[0];
assert.strictEqual(cust.vehicle, 'ES-01');
assert.ok(/^[A-Z2-9]{4}-[A-Z2-9]{4}$/.test(cust.key), 'key looks like K7M4-Q2XP: ' + cust.key);
assert.strictEqual(own('saveCustomer', { customer: { vehicle: 'ES01', name: 'X' } }).ok, false, 'same car twice');
assert.strictEqual(own('saveCustomer', { customer: { vehicle: 'ES-01', name: 'Ahmed Khan', phone: '03001234567' }, edit: true }).customers[0].key,
  cust.key, 'editing keeps the key');
assert.strictEqual(post({ key: 'wrong', reg: 'register', dev: { id: 'dev-0000001' } }).error, 'wrong key');

// ---- phone 1 registers with the key
const reg = (dev, args) => post({ key: K, dev: { id: dev, app: '2.3.0', model: 'Infinix' }, ...args });
assert.strictEqual(reg('dev-1-aaaaaaaa', { reg: 'register', vehicle: 'ES-01', code: 'WRONG-KEY' }).ok, false);
const r = reg('dev-1-aaaaaaaa', { reg: 'register', vehicle: 'es 01', code: cust.key.toLowerCase().replace('-', '') });
assert.strictEqual(r.ok, true, JSON.stringify(r));
assert.strictEqual(r.state, 'active');
assert.strictEqual(r.profile.name, 'Ahmed Khan');
assert.strictEqual(r.profile.ah, 305);
assert.strictEqual(r.settings.esp, 'off');
const tok1 = r.token;
assert.ok(tok1);
assert.strictEqual(reg('dev-1-aaaaaaaa', { reg: 'status' }).state, 'active');

// ---- uploads
const payload = {
  key: K, v: 1,
  device: { id: 'dev-1-aaaaaaaa', vehicle: 'TYPO-99', model: 'Suzuki Mehran EV', customer: 'Ahmed', phone: '03001234567', battery: '24S 305Ah', app: '2.3.0' },
  status: { t: t0, mode: 'Driving', bms: 'live', soc: 64, range_km: 120, today_km: 12.3, odo_km: 1500, wh_km: 160, km_ah: 0.48, cycles: 12, alarms: '', lat: 33.6, lon: 73.0, voltage: 78.4 },
  gps: [[t0, 33.6, 73.0, 30, 5, 1], [t0 + 2000, 33.6001, 73.0001, 32, 5, 1], [t0 + 900000, 33.7, 73.1, 0, 5, null]],
  samples: [[t0, 78.4, -40.2, 64, 3.25, 3.27, 29, 33, 30, 33.6, 73.0]],
  trips: [{ id: 1, start: t0, end: t0 + 600000, km: 5.2, wh: 830, ah: 10.6, regen_wh: 20, soc_start: 66, soc_end: 64, max_a: 120, max_kw: 9.2, max_spd: 62, avg_spd: 31, max_temp: 31, harsh: 0, score: null, start_lat: 33.6, start_lon: 73.0, end_lat: 33.62, end_lon: 73.05 }],
  charges: [{ id: 1, start: t0 - 7200000, end: t0 - 3600000, ah: 80, wh: 6200, soc_start: 40, soc_end: 66, max_a: 85, max_temp: 33, full: 0, grid_wh: 6739, cost: 404 }],
  events: [{ id: 1, t: t0, type: 'trip_start', detail: 'SOC 66%', lat: 33.6, lon: 73.0 },
    { id: 2, t: t0 + 60000, type: 'alert', detail: 'Battery low: 18% left', lat: 33.61, lon: 73.01 }],
  daily: [{ day: '2026-12-10', km: 5.2, kwh_out: 0.83, kwh_in: 6.2, kwh_regen: 0.02, drive_h: 0.17, charge_h: 1, on_h: 0.2, max_spd: 62, max_delta: 14, trips: 1 }],
};
const z = zlib.gzipSync(Buffer.from(JSON.stringify(payload))).toString('base64');
assert.deepStrictEqual(post({ key: 'wrong', z }), { ok: false, error: 'wrong key' });
assert.strictEqual(post({ key: K, z }).reg, true, 'unregistered upload refused');
assert.strictEqual(post({ key: K, dev: 'dev-1-aaaaaaaa', tok: 'bad', z }).reg, true, 'wrong token refused');
assert.strictEqual(post({ key: K, ping: true, dev: 'dev-1-aaaaaaaa', tok: tok1 }).registered, true);
const r1 = post({ key: K, dev: 'dev-1-aaaaaaaa', tok: tok1, z });
assert.strictEqual(r1.ok, true, JSON.stringify(r1));
assert.strictEqual(r1.gps, 3); assert.strictEqual(r1.trips, 1); assert.strictEqual(r1.events, 2);
assert.strictEqual(r1.settings.esp, 'off');
const r2 = post({ key: K, dev: 'dev-1-aaaaaaaa', tok: tok1, z }); // phone retried: nothing stored twice
assert.strictEqual(r2.gps, 0); assert.strictEqual(r2.trips, 0); assert.strictEqual(r2.events, 0);
assert.strictEqual(files['root/EcoSafar Fleet/ES-01/gps_2026-12-10.csv'].trim().split('\n').length, 4,
  'stored under the registered car, not the one typed on the phone');
assert.strictEqual(sheets.Trips.length, 2);
assert.strictEqual(sheets.Daily.length, 2);
assert.strictEqual(sheets.Vehicles.length, 2);
assert.strictEqual(sheets.Trips[1][7], 160, 'Wh/km = 830/5.2');

// a later status without GPS keeps the last known location
const z2 = zlib.gzipSync(Buffer.from(JSON.stringify({ ...payload, gps: [], samples: [], trips: [], charges: [], events: [], daily: [],
  status: { ...payload.status, t: t0 + 1200000, lat: null, lon: null, soc: 60 } }))).toString('base64');
assert.strictEqual(post({ key: K, dev: 'dev-1-aaaaaaaa', tok: tok1, z: z2 }).ok, true);

// ---- phone 2 can't use the key: asks EcoSafar, the owner activates it
assert.strictEqual(reg('dev-2-bbbbbbbb', { reg: 'request', name: '', phone: '' }).ok, false);
const q = reg('dev-2-bbbbbbbb', { reg: 'request', name: 'Uncle', phone: '03110000000', vehicle: 'ES-01' });
assert.strictEqual(q.state, 'pending'); assert.ok(/^\d{4}$/.test(q.code));
assert.strictEqual(reg('dev-2-bbbbbbbb', { reg: 'status' }).state, 'pending');
cs = own('customers');
const pend = cs.phones.filter(p => p.status === 'pending');
assert.strictEqual(pend.length, 1); assert.strictEqual(pend[0].code, q.code);
assert.strictEqual(pend[0].token, undefined, 'tokens stay on the server');
assert.strictEqual(own('activate', { device: 'dev-2-bbbbbbbb', vehicle: 'NOPE' }).ok, false);
assert.strictEqual(own('activate', { device: 'dev-2-bbbbbbbb', vehicle: 'ES-01' }).ok, true);
const st2 = reg('dev-2-bbbbbbbb', { reg: 'status' });
assert.strictEqual(st2.state, 'active'); assert.strictEqual(st2.profile.vehicle, 'ES-01'); assert.ok(st2.token);

// ---- settings reach the phones
cs = own('settings', { settings: { esp: 'required', petrol: '270', kwh: 0 } });
assert.deepStrictEqual([cs.settings.esp, cs.settings.petrol, cs.settings.kwh], ['required', 270, null]);
assert.strictEqual(post({ key: K, dev: 'dev-2-bbbbbbbb', tok: st2.token, ping: true }).settings.petrol, 270);
own('settings', { settings: { esp: 'off' } });

// ---- block a phone, reset a key
assert.strictEqual(own('block', { device: 'dev-2-bbbbbbbb' }).ok, true);
assert.strictEqual(post({ key: K, dev: 'dev-2-bbbbbbbb', tok: st2.token, z: z2 }).reg, true, 'blocked phone refused');
assert.strictEqual(reg('dev-2-bbbbbbbb', { reg: 'register', vehicle: 'ES-01', code: cust.key }).ok, false, 'blocked phone cannot re-register');
const newKey = own('resetKey', { vehicle: 'ES-01' }).customers[0].key;
assert.notStrictEqual(newKey, cust.key);
assert.strictEqual(reg('dev-3-cccccccc', { reg: 'register', vehicle: 'ES-01', code: cust.key }).ok, false, 'old key no longer works');
assert.strictEqual(reg('dev-3-cccccccc', { reg: 'register', vehicle: 'ES-01', code: newKey }).ok, true);
for (let i = 0; i < 8; i++) reg('dev-4-dddddddd', { reg: 'register', vehicle: 'ES-01', code: 'GUESS' + i });
assert.ok(/Too many/.test(reg('dev-4-dddddddd', { reg: 'register', vehicle: 'ES-01', code: newKey }).error), 'key guessing locked');

const fleet = post({ action: 'fleet', password: 'Owner-Pass-1' });
assert.strictEqual(fleet.ok, true, JSON.stringify(fleet));
assert.strictEqual(fleet.vehicles.length, 1);
const v = fleet.vehicles[0];
assert.strictEqual(v.vehicle, 'ES-01'); assert.strictEqual(v.device.customer, 'Ahmed Khan');
assert.strictEqual(v.status.soc, 60); assert.strictEqual(v.status.lat, 33.6, 'last location kept');
assert.strictEqual(fleet.alerts.length, 1); assert.strictEqual(fleet.alerts[0].type, 'alert');

const veh = post({ action: 'vehicle', password: 'Owner-Pass-1', vehicle: 'ES-01' });
assert.strictEqual(veh.trips.length, 1); assert.strictEqual(veh.trips[0].km, 5.2);
assert.strictEqual(veh.charges.length, 1); assert.strictEqual(veh.daily.length, 1);
assert.strictEqual(veh.daily[0].km, 5.2); assert.strictEqual(veh.events.length, 2);

const tr = post({ action: 'track', password: 'Owner-Pass-1', vehicle: 'ES-01', trip: 1, start: t0, end: t0 + 600000 });
assert.strictEqual(tr.points.length, 2, 'only the trip\'s points'); assert.strictEqual(tr.points[0][0], t0);
const day = post({ action: 'track', password: 'Owner-Pass-1', vehicle: 'ES-01', day: '2026-12-10' });
assert.strictEqual(day.points.length, 3);

for (let i = 0; i < 8; i++) post({ action: 'fleet', password: 'guess' + i });
assert.ok(/Too many/.test(post({ action: 'fleet', password: 'Owner-Pass-1' }).error), 'locked after 8 wrong tries');

// ---- web dashboard
assert.strictEqual(srv.doGet().version, 4);
const page = srv.page();
assert.ok(page.includes('<title>EcoSafar Fleet</title>') && page.includes('dashboardCall'), 'dashboard page served');
assert.ok(!page.includes('%%LOGO%%'), 'logo built in');
assert.strictEqual(srv.dashboardCall({ action: 'hello' }).hasPassword, true);

console.log('Cloud server test: PASS (web dashboard, owner password, customers and keys, registration by key and by owner, uploads only from registered phones, no duplicates, settings, block, key reset, fleet, vehicle, GPS track, lock-outs)');
