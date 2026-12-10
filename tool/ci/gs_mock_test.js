// Tests cloud/EcoSafarFleet.gs: uploads exactly like the customer app sends them
// (gzip + base64, sent twice: nothing may be stored twice), then the owner-app
// calls (password set once, wrong-password lock-out, fleet, vehicle, GPS track).
//   node tool/ci/gs_mock_test.js
const zlib = require('zlib');
const assert = require('assert');
const { load } = require('./gs_fake');

const srv = load('test-key-123');
const post = srv.doPost;
const { files, sheets } = srv.state;

const t0 = Date.UTC(2026, 11, 10, 9, 0, 0);
const payload = {
  key: 'test-key-123', v: 1,
  device: { id: 'dev-1', vehicle: 'ES-01', model: 'Suzuki Mehran EV', customer: 'Ahmed', phone: '03001234567', battery: '24S 305Ah', app: '2.2.0' },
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

// ---- uploads
assert.deepStrictEqual(post({ key: 'wrong', z }), { ok: false, error: 'wrong key' });
assert.strictEqual(post({ key: 'test-key-123', ping: true, device: payload.device }).ok, true);
const r1 = post({ key: 'test-key-123', z });
assert.strictEqual(r1.ok, true, JSON.stringify(r1));
assert.strictEqual(r1.gps, 3); assert.strictEqual(r1.trips, 1); assert.strictEqual(r1.events, 2);
const r2 = post({ key: 'test-key-123', z }); // phone retried: nothing stored twice
assert.strictEqual(r2.gps, 0); assert.strictEqual(r2.trips, 0); assert.strictEqual(r2.events, 0);
assert.strictEqual(files['root/EcoSafar Fleet/ES-01/gps_2026-12-10.csv'].trim().split('\n').length, 4);
assert.strictEqual(sheets.Trips.length, 2);
assert.strictEqual(sheets.Daily.length, 2);
assert.strictEqual(sheets.Vehicles.length, 2);
assert.strictEqual(sheets.Trips[1][7], 160, 'Wh/km = 830/5.2');

// a later status without GPS keeps the last known location
const z2 = zlib.gzipSync(Buffer.from(JSON.stringify({ ...payload, gps: [], samples: [], trips: [], charges: [], events: [], daily: [],
  status: { ...payload.status, t: t0 + 1200000, lat: null, lon: null, soc: 60 } }))).toString('base64');
assert.strictEqual(post({ key: 'test-key-123', z: z2 }).ok, true);

// ---- owner app
assert.deepStrictEqual(post({ action: 'hello' }).hasPassword, false);
assert.strictEqual(post({ action: 'fleet', password: 'x' }).needSetup, true);
assert.strictEqual(post({ action: 'setup', password: 'short' }).ok, false);
assert.strictEqual(post({ action: 'setup', password: 'Owner-Pass-1' }).ok, true);
assert.strictEqual(post({ action: 'setup', password: 'another-pass' }).ok, false, 'password can be set only once');
assert.strictEqual(post({ action: 'hello' }).hasPassword, true);
assert.strictEqual(post({ action: 'fleet', password: 'wrong' }).error, 'wrong password');

const fleet = post({ action: 'fleet', password: 'Owner-Pass-1' });
assert.strictEqual(fleet.ok, true, JSON.stringify(fleet));
assert.strictEqual(fleet.vehicles.length, 1);
const v = fleet.vehicles[0];
assert.strictEqual(v.vehicle, 'ES-01'); assert.strictEqual(v.device.customer, 'Ahmed');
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

console.log('Cloud server test: PASS (uploads, no duplicates, owner password, fleet, vehicle, GPS track, lock-out)');
