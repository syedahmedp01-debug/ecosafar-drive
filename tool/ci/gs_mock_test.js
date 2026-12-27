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

// ================= v5: several phones on one car, sync, remote commands =================
const tok3 = reg('dev-3-cccccccc', { reg: 'status' }).token;
assert.ok(tok3, 'phone 3 registered with the new key');
const up = (dev, tok, extra) => post({ key: K, dev, tok,
  z: zlib.gzipSync(Buffer.from(JSON.stringify(Object.assign({ key: K, v: 1, gps: [], samples: [], trips: [], charges: [], events: [], daily: [] }, extra)))).toString('base64') });

// phone 1 (with the car) shares the account's admin password hash; it reaches new phones
const pwd = { s: 'aabbcc', h: 'ddeeff00', i: 20000 };
let u = up('dev-1-aaaaaaaa', tok1, { device: { id: 'dev-1-aaaaaaaa', app: '2.7.0', phone_model: 'Infinix Hot', pwd },
  status: { t: t0 + 1300000, mode: 'Parked', bms: 'live', soc: 59, lat: 33.6, lon: 73.0, bms_t: Date.now(),
    battery: { cells: [3.301, 3.299], chg: true, dsg: true } } });
assert.strictEqual(u.ok, true, JSON.stringify(u));
assert.strictEqual(u.version, 10.1);
assert.strictEqual(u.admin, undefined, 'a phone with a password gets none');
const c1 = own('customers').customers[0];
assert.strictEqual(c1.admin, undefined, 'the hash is not sent to the owner list');
assert.strictEqual(c1.hasAdmin, true);
const r3 = reg('dev-3-cccccccc', { reg: 'status' });
assert.deepStrictEqual(r3.admin, pwd, 'a new phone of the same car gets the admin password hash');
u = up('dev-3-cccccccc', tok3, { device: { id: 'dev-3-cccccccc', app: '2.7.0', phone_model: 'Pixel 9' },
  status: { t: t0 + 1400000, mode: 'Parked', bms: 'offline', soc: null, lat: 31.5, lon: 74.3, phone: 'Notifications off' } });
assert.deepStrictEqual(u.admin, pwd, 'and with every upload until it has one');

// phone 3 is not with the car: the car stays where phone 1 saw it
let fl = own('fleet').vehicles[0];
assert.strictEqual(fl.status.lat, 33.6, 'a phone away from the car does not move it');
assert.strictEqual(fl.status.soc, 59);
assert.strictEqual(fl.device.id, 'dev-1-aaaaaaaa');
// phone 3 takes the car (its BMS link is up): now it reports the car
up('dev-3-cccccccc', tok3, { device: { id: 'dev-3-cccccccc', app: '2.7.0', phone_model: 'Pixel 9' },
  status: { t: t0 + 1500000, mode: 'Driving', bms: 'live', soc: 57, lat: 33.65, lon: 73.05 } });
fl = own('fleet').vehicles[0];
assert.deepStrictEqual([fl.status.lat, fl.status.soc, fl.device.id], [33.65, 57, 'dev-3-cccccccc']);
// the same phone, now away from the car: the car keeps its last place and battery
up('dev-3-cccccccc', tok3, { device: { id: 'dev-3-cccccccc', app: '2.7.0', phone_model: 'Pixel 9' },
  status: { t: t0 + 1600000, mode: 'Parked', bms: 'offline', soc: null, lat: 31.5, lon: 74.3 } });
fl = own('fleet').vehicles[0];
assert.deepStrictEqual([fl.status.lat, fl.status.soc, fl.status.bms], [33.65, 57, 'offline']);

// trips from phone 3, daily rows per phone add up
up('dev-3-cccccccc', tok3, { device: { id: 'dev-3-cccccccc', app: '2.7.0', phone_model: 'Pixel 9' }, status: { t: t0 + 1700000, bms: 'live', soc: 55 },
  gps: [[t0 + 3600000, 33.7, 73.1, 20, 5, 1], [t0 + 3602000, 33.7002, 73.1002, 22, 5, 1]],
  trips: [{ id: 1, start: t0 + 3600000, end: t0 + 3900000, km: 3, wh: 400, ah: 5, soc_start: 57, soc_end: 55 }],
  daily: [{ day: '2026-12-10', km: 3, kwh_out: 0.4, kwh_in: 0, kwh_regen: 0, drive_h: 0.1, charge_h: 0, on_h: 0.1, max_spd: 40, max_delta: 9, trips: 1 }] });
let vv = own('vehicle', { vehicle: 'ES-01' });
assert.strictEqual(vv.version, 10.1);
assert.strictEqual(vv.daily[0].km, 8.2, 'phone 1 (5.2 km) + phone 3 (3 km) on the same day');
assert.strictEqual(vv.daily[0].trips, 2);
assert.strictEqual(vv.trips.length, 2);
assert.ok(vv.phones.length >= 2 && vv.phones.every(p => p.token === undefined));
assert.strictEqual(vv.phones.filter(p => p.id === 'dev-3-cccccccc')[0].st.car, 1);
// a day row from server v4 (no phone) is taken over, not counted twice
sheets.Daily.forEach((r, i) => { if (i > 0 && r[13] === 'dev-1-aaaaaaaa') r[13] = ''; });
up('dev-1-aaaaaaaa', tok1, { device: { id: 'dev-1-aaaaaaaa', app: '2.7.0', pwd }, status: { t: t0 + 1800000, bms: 'offline' },
  daily: [{ day: '2026-12-10', km: 5.5, kwh_out: 0.9, kwh_in: 6.2, kwh_regen: 0.02, drive_h: 0.2, charge_h: 1, on_h: 0.2, max_spd: 62, max_delta: 14, trips: 1 }] });
assert.strictEqual(own('vehicle', { vehicle: 'ES-01' }).daily[0].km, 8.5);
assert.strictEqual(sheets.Daily.length, 3, 'header + one row per phone');

// sync: each phone sees its own car only, trips marked as its own or another phone's
const s1 = post({ key: K, dev: 'dev-1-aaaaaaaa', tok: tok1, sync: { trips: 0 } });
assert.strictEqual(s1.ok, true, JSON.stringify(s1));
assert.strictEqual(s1.vehicle.vehicle, 'ES-01');
assert.strictEqual(s1.vehicle.via, 'Pixel 9', 'the car is reported by phone 3');
assert.strictEqual(s1.vehicle.device.id, undefined, 'phone ids stay on the server');
assert.deepStrictEqual(s1.trips.map(t => [t.km, t.mine]).sort(), [[3, false], [5.2, true]]);
assert.strictEqual(s1.trips.filter(t => !t.mine)[0].via, 'Pixel 9');
assert.ok(s1.trips.every(t => t.dev === undefined));
assert.strictEqual(s1.phones.filter(p => p.me).length, 1);
assert.strictEqual(post({ key: K, dev: 'dev-1-aaaaaaaa', tok: tok1, sync: { trips: t0 + 3600000 } }).trips.length, 0, 'only newer trips');
assert.strictEqual(post({ key: K, dev: 'dev-1-aaaaaaaa', tok: 'bad', sync: {} }).reg, true, 'sync needs the phone token');
assert.strictEqual(post({ key: K, dev: 'dev-2-bbbbbbbb', tok: st2.token, sync: {} }).reg, true, 'blocked phone reads nothing');
const tp = post({ key: K, dev: 'dev-1-aaaaaaaa', tok: tok1, track: { start: t0 + 3600000, end: t0 + 3900000 } });
assert.strictEqual(tp.points.length, 2, 'route of phone 3\'s trip, by time');

// another customer's phone never sees ES-01
own('saveCustomer', { customer: { vehicle: 'ES-02', name: 'Bilal', phone: '03005555555' } });
const k2 = own('customers').customers.filter(c => c.vehicle === 'ES-02')[0].key;
const r5 = reg('dev-5-eeeeeeee', { reg: 'register', vehicle: 'ES-02', code: k2 });
assert.strictEqual(r5.admin, null, 'ES-02 has no admin password yet');
const s5 = post({ key: K, dev: 'dev-5-eeeeeeee', tok: r5.token, sync: {} });
assert.strictEqual(s5.vehicle, null); assert.strictEqual(s5.trips.length, 0); assert.strictEqual(s5.phones.length, 1);

// remote commands: the owner switches charging off and changes a setting
assert.strictEqual(own('command', { vehicle: 'ES-01', type: 'charge', value: 'no' }).ok, false, 'on/off must be true/false');
assert.strictEqual(own('command', { vehicle: 'ES-01', type: 'setting', key: 'scpdly', value: 100 }).ok, false, 'not remotely');
assert.strictEqual(own('command', { vehicle: 'ES-01', type: 'format', value: true }).ok, false);
assert.strictEqual(own('command', { vehicle: 'XX-99', type: 'charge', value: false }).ok, false);
let cm = own('command', { vehicle: 'ES-01', type: 'charge', value: false });
assert.strictEqual(cm.ok, true, JSON.stringify(cm));
assert.strictEqual(cm.commands[0].label, 'Charging OFF');
cm = own('command', { vehicle: 'ES-01', type: 'setting', key: 'maxchg', value: 120, label: 'Max charge current' });
cm = own('command', { vehicle: 'ES-01', type: 'discharge', value: false });
let pl = post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, poll: 1 });
assert.strictEqual(pl.ok, true, JSON.stringify(pl));
assert.deepStrictEqual(pl.commands.map(c => c.type), ['charge', 'setting', 'discharge']);
assert.strictEqual(post({ key: K, dev: 'dev-3-cccccccc', tok: 'bad', poll: 1 }).ok, false, 'poll needs the token');
assert.strictEqual(post({ key: K, dev: 'dev-5-eeeeeeee', tok: r5.token, poll: 1 }).commands.length, 0, 'other car: nothing');
// a newer command for the same setting replaces the old one
cm = own('command', { vehicle: 'ES-01', type: 'setting', key: 'maxchg', value: 100, label: 'Max charge current' });
assert.strictEqual(cm.commands.filter(c => c.key === 'maxchg' && c.status === 'cancelled').length, 1);
pl = post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, poll: 1 });
assert.deepStrictEqual(pl.commands.map(c => c.label), ['Charging OFF', 'Driving power (discharge) OFF', 'Max charge current = 100']);
const [cChg, cDsg, cSet] = pl.commands;
// the phone reports: charging done, discharge waiting (car moving), setting failed
let rr = post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, cmdres: [{ id: cChg.id, status: 'done', result: 'Charge MOSFET off' },
  { id: cDsg.id, status: 'waiting', result: 'Car is moving' }, { id: cSet.id, status: 'failed', result: 'BMS rejected' }] });
assert.strictEqual(rr.ok, true, JSON.stringify(rr));
assert.deepStrictEqual(rr.commands.map(c => [c.type, c.status]), [['discharge', 'waiting']]);
// results can also come with an upload
u = up('dev-3-cccccccc', tok3, { device: { id: 'dev-3-cccccccc', app: '2.7.0' }, status: { t: t0 + 1900000, bms: 'live', mode: 'Parked' },
  cmd_results: [{ id: cDsg.id, status: 'done', result: 'Discharge MOSFET off (car stopped)' }] });
assert.strictEqual(u.commands, undefined, 'nothing left to do');
const list = own('commands', { vehicle: 'ES-01' }).commands;
const st = id => list.filter(c => c.id === id)[0].status;
assert.deepStrictEqual([st(cChg.id), st(cDsg.id), st(cSet.id)], ['done', 'done', 'failed']);
assert.strictEqual(list.filter(c => c.id === cDsg.id)[0].phone, 'Pixel 9');
// cancel a pending one
cm = own('command', { vehicle: 'ES-01', type: 'charge', value: true });
const cOn = cm.commands.filter(c => c.status === 'pending')[0];
assert.strictEqual(own('cancelCommand', { vehicle: 'ES-01', id: cOn.id }).ok, true);
assert.strictEqual(own('cancelCommand', { vehicle: 'ES-01', id: cOn.id }).ok, false, 'already finished');
assert.strictEqual(post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, poll: 1 }).commands.length, 0);
// a late result for a cancelled command changes nothing
post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, cmdres: [{ id: cOn.id, status: 'done' }] });
assert.strictEqual(own('commands', { vehicle: 'ES-01' }).commands.filter(c => c.id === cOn.id)[0].status, 'cancelled');
// a command nobody picks up within a day expires
cm = own('command', { vehicle: 'ES-01', type: 'balancer', value: false });
const old = JSON.parse(srv.state.props['CMDS:ES01']);
old[0].created -= 25 * 3600000;
srv.state.props['CMDS:ES01'] = JSON.stringify(old);
sheets.Commands.forEach((r, i) => { if (i > 0 && r[0] === old[0].id) { const o = JSON.parse(r[8]); o.created -= 25 * 3600000; r[8] = JSON.stringify(o); } });
assert.strictEqual(post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, poll: 1 }).commands.length, 0);
assert.strictEqual(own('commands', { vehicle: 'ES-01' }).commands.filter(c => c.id === old[0].id)[0].status, 'expired');

// ================= v6: every switch, car shutdown, phone commands, messages, live map =================
assert.strictEqual(own('command', { vehicle: 'ES-01', type: 'switch', key: 'charge', value: true }).ok, false, 'not a "switch"');
cm = own('command', { vehicle: 'ES-01', type: 'switch', key: 'heating', value: true, label: 'Heating' });
assert.strictEqual(cm.ok, true, JSON.stringify(cm));
assert.strictEqual(cm.commands[0].label, 'Heating ON');
cm = own('command', { vehicle: 'ES-01', type: 'shutdown', value: true });
assert.strictEqual(cm.commands[0].label, 'Car shut down');
// discharge and shutdown set the same switch: the newer replaces the older
cm = own('command', { vehicle: 'ES-01', type: 'discharge', value: true });
assert.strictEqual(cm.commands.filter(c => c.type === 'shutdown')[0].status, 'cancelled');
// a command for one phone only
assert.strictEqual(own('command', { vehicle: 'ES-01', type: 'refresh', target: 'dev-5-eeeeeeee' }).ok, false, 'phone of another car');
cm = own('command', { vehicle: 'ES-01', type: 'log', target: 'dev-3-cccccccc' });
assert.strictEqual(cm.ok, true, JSON.stringify(cm));
assert.ok(cm.commands[0].label.startsWith('Send app log'));
let p3 = post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, poll: 1 });
let p1 = post({ key: K, dev: 'dev-1-aaaaaaaa', tok: tok1, poll: 1 });
assert.ok(p3.commands.some(c => c.type === 'log'), 'phone 3 gets its command');
assert.ok(!p1.commands.some(c => c.type === 'log'), 'phone 1 does not');
const cLog = p3.commands.filter(c => c.type === 'log')[0];
post({ key: K, dev: 'dev-1-aaaaaaaa', tok: tok1, cmdres: [{ id: cLog.id, status: 'done', log: 'not mine' }] });
assert.ok(post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, poll: 1 }).commands.some(c => c.id === cLog.id), 'another phone cannot finish it');
post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, cmdres: [{ id: cLog.id, status: 'done', result: 'sent', log: 'line 1\nAPP: started\nline 3' }] });
const lg = own('logs', { vehicle: 'ES-01' }).logs;
assert.strictEqual(lg.length, 1);
assert.ok(lg[0].text.includes('APP: started'));
assert.strictEqual(lg[0].phone, 'dev-3-cccccccc');
assert.strictEqual(own('vehicle', { vehicle: 'ES-01' }).logs[0].size, lg[0].text.length);

// messages to a car, read receipts, to all cars
assert.strictEqual(own('message', { vehicle: 'ES-01', text: '  ' }).ok, false);
assert.strictEqual(own('message', { vehicle: 'XX-99', text: 'hi' }).ok, false);
let ms = own('message', { vehicle: 'ES-01', text: 'Service due: please visit EcoSafar this week', level: 'warn' });
assert.strictEqual(ms.ok, true, JSON.stringify(ms));
assert.strictEqual(ms.messages.length, 1);
p1 = post({ key: K, dev: 'dev-1-aaaaaaaa', tok: tok1, poll: 1 });
assert.strictEqual(p1.messages[0].text, 'Service due: please visit EcoSafar this week');
assert.strictEqual(p1.messages[0].read, 0);
post({ key: K, dev: 'dev-1-aaaaaaaa', tok: tok1, poll: 1, read: [p1.messages[0].id] });
assert.ok(own('vehicle', { vehicle: 'ES-01' }).messages[0].read > 0, 'the owner sees it was read');
assert.strictEqual(post({ key: K, dev: 'dev-5-eeeeeeee', tok: r5.token, poll: 1 }).messages.length, 0, 'not for ES-02');
own('message', { all: true, text: 'Eid holiday: workshop closed on Monday' });
assert.strictEqual(post({ key: K, dev: 'dev-5-eeeeeeee', tok: r5.token, poll: 1 }).messages.length, 1, 'to all cars');
for (let i = 0; i < 15; i++) own('message', { vehicle: 'ES-01', text: 'm' + i });
assert.strictEqual(post({ key: K, dev: 'dev-1-aaaaaaaa', tok: tok1, poll: 1 }).messages.length, 12, 'kept small');
assert.ok(sheets.Messages.length >= 18, 'every message is in the Messages tab');

// live map: positions only while the owner watches (an open fleet or car page counts as watching)
own('fleet');
assert.ok(post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, poll: 1 }).live > 0, 'the open fleet page asks for fresh data');
Object.keys(srv.state.props).filter(k => /^LIVE/.test(k)).forEach(k => { srv.state.props[k] = '0'; });
let pg = post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, pos: { t: Date.now(), lat: 33.66, lon: 73.07, spd: 42, soc: 54, kw: 9.5, mode: 'Driving' } });
assert.deepStrictEqual([pg.ok, pg.live], [true, 0]);
assert.strictEqual(post({ key: K, dev: 'dev-3-cccccccc', tok: 'bad', pos: { lat: 1, lon: 2 } }).ok, false);
let lv = own('live', {});
assert.strictEqual(lv.live.length, 1);
assert.deepStrictEqual([lv.live[0].vehicle, lv.live[0].spd, lv.live[0].mode], ['ES01', 42, 'Driving']);
assert.ok(post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, poll: 1 }).live > 100, 'phones are told to send positions');
assert.ok(post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, pos: { lat: 33.661, lon: 73.071 } }).live > 100);
assert.strictEqual(own('live', {}).live[0].lat, 33.661);

// blocking a phone stops it at once, also for the quick requests
assert.strictEqual(own('block', { device: 'dev-3-cccccccc' }).ok, true);
assert.strictEqual(post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, poll: 1 }).ok, false, 'blocked: no commands');
assert.strictEqual(post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, pos: { lat: 1, lon: 2 } }).ok, false, 'blocked: no live');
assert.strictEqual(own('activate', { device: 'dev-3-cccccccc', vehicle: 'ES-01' }).ok, true);
assert.strictEqual(post({ key: K, dev: 'dev-3-cccccccc', tok: tok3, poll: 1 }).ok, true, 'allowed again');

for (let i = 0; i < 8; i++) post({ action: 'fleet', password: 'guess' + i });
assert.ok(/Too many/.test(post({ action: 'fleet', password: 'Owner-Pass-1' }).error), 'locked after 8 wrong tries');

// ---- web dashboard
assert.strictEqual(srv.doGet().version, 10.1);
const page = srv.page();
assert.ok(page.includes('<title>EcoSafar Fleet</title>') && page.includes('dashboardCall'), 'dashboard page served');
assert.ok(!page.includes('%%LOGO%%'), 'logo built in');
assert.strictEqual(srv.dashboardCall({ action: 'hello' }).hasPassword, true);

require('./gs_owner_test');
require('./gs_analysis_test');

console.log('Cloud server test: PASS (web dashboard, owner password, customers and keys, registration by key and by owner, uploads only from registered phones, no duplicates, settings, block, key reset, fleet, vehicle, GPS track, several phones per car, sync of own car only, admin password shared, remote commands, every switch, car shutdown, phone commands and logs, messages, live map, block, lock-outs)');
