// Runs cloud/EcoSafarFleet.gs in Node with small fakes of the Google services,
// sends it the same kind of payload the app sends (gzip + base64), twice, and
// checks what lands in "Drive" and "Sheets" (and that nothing is stored twice).
//   node tool/ci/gs_mock_test.js
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const vm = require('vm');
const assert = require('assert');

const files = {}; // "folder/name" -> text
const sheets = {}; // tab -> rows (array of arrays), row 0 = header
const props = {};

function folder(p) {
  return {
    getFoldersByName: (n) => iter([folder(p + '/' + n)]),
    createFolder: (n) => folder(p + '/' + n),
    getFilesByName: (n) => iter(files[p + '/' + n] !== undefined ? [file(p + '/' + n)] : []),
    createFile: (n, text) => { files[p + '/' + n] = text; return file(p + '/' + n); },
    getUrl: () => 'https://drive/' + p,
  };
}
function file(k) {
  return { getBlob: () => ({ getDataAsString: () => files[k] }), setContent: (t) => { files[k] = t; } };
}
function iter(a) { let i = 0; return { hasNext: () => i < a.length, next: () => a[i++] }; }

function range(tab, row, col, nr, nc) {
  return {
    setValues(v) {
      const rows = sheets[tab];
      for (let r = 0; r < v.length; r++) {
        rows[row - 1 + r] = rows[row - 1 + r] || [];
        for (let c = 0; c < v[r].length; c++) rows[row - 1 + r][col - 1 + c] = v[r][c];
      }
      return this;
    },
    getValues() {
      const out = [];
      for (let r = 0; r < nr; r++) out.push((sheets[tab][row - 1 + r] || []).slice(col - 1, col - 1 + nc));
      return out;
    },
    setFontWeight() { return this; }, setBackground() { return this; }, setFontColor() { return this; },
    setNumberFormat() { return this; },
  };
}
function sheet(tab) {
  return {
    getLastRow: () => sheets[tab].length,
    getRange: (a, b, c, d) => (typeof a === 'string' ? range(tab, 1, 1, 0, 0) : range(tab, a, b, c || 1, d || 1)),
    appendRow: (r) => sheets[tab].push(r),
    setFrozenRows() {},
    getConditionalFormatRules: () => [],
    setConditionalFormatRules() {},
  };
}
const ss = {
  getSheetByName: (n) => (sheets[n] ? sheet(n) : null),
  insertSheet: (n) => { sheets[n] = []; return sheet(n); },
  getSheets: () => [{ name: 'Sheet1' }],
  deleteSheet() {},
  getId: () => 'SS1',
  getUrl: () => 'https://sheet/SS1',
};
const rule = () => {
  const b = { whenNumberLessThan: () => b, whenFormulaSatisfied: () => b, setBackground: () => b, setFontColor: () => b,
    setBold: () => b, setRanges: () => b, build: () => ({}) };
  return b;
};

const ctx = {
  console,
  Utilities: {
    base64Decode: (s) => Buffer.from(s, 'base64'),
    newBlob: (bytes) => ({ bytes }),
    ungzip: (blob) => ({ getDataAsString: () => zlib.gunzipSync(blob.bytes).toString('utf8') }),
    formatDate: (d, tz, f) => {
      const p = (x) => String(x).padStart(2, '0');
      const s = `${d.getUTCFullYear()}-${p(d.getUTCMonth() + 1)}-${p(d.getUTCDate())}`;
      return f === 'yyyy-MM-dd' ? s : `${s} ${p(d.getUTCHours())}:${p(d.getUTCMinutes())}:${p(d.getUTCSeconds())}`;
    },
  },
  LockService: { getScriptLock: () => ({ tryLock: () => true, releaseLock() {} }) },
  DriveApp: { getRootFolder: () => folder('root'), getFileById: () => ({ moveTo() {} }) },
  SpreadsheetApp: { create: () => ss, openById: () => ss, newConditionalFormatRule: rule },
  PropertiesService: { getScriptProperties: () => ({ getProperty: (k) => props[k] ?? null, setProperty: (k, v) => { props[k] = v; } }) },
  Session: { getScriptTimeZone: () => 'Asia/Karachi' },
  MimeType: { CSV: 'text/csv' },
  ContentService: { createTextOutput: (t) => ({ text: t, setMimeType() { return this; } }), MimeType: { JSON: 'json' } },
};
vm.createContext(ctx);
let src = fs.readFileSync(path.join(__dirname, '../../cloud/EcoSafarFleet.gs'), 'utf8');
src = src.replace(/const API_KEY = '[^']*';/, "const API_KEY = 'test-key-123';");
vm.runInContext(src + '\nthis.doPost = doPost;', ctx);

const t0 = Date.UTC(2026, 11, 10, 9, 0, 0);
const payload = {
  key: 'test-key-123', v: 1,
  device: { id: 'dev-1', vehicle: 'ES-01', model: 'Suzuki Mehran EV', customer: 'Ahmed', phone: '03001234567', battery: '24S 305Ah', app: '2.1.0' },
  status: { t: t0, mode: 'Driving', bms: 'live', soc: 64, range_km: 120, today_km: 12.3, odo_km: 1500, wh_km: 160, km_ah: 0.48, cycles: 12, alarms: '', lat: 33.6, lon: 73.0 },
  gps: [[t0, 33.6, 73.0, 30, 5, 1], [t0 + 2000, 33.6001, 73.0001, 32, 5, 1]],
  samples: [[t0, 78.4, -40.2, 64, 3.25, 3.27, 29, 33, 30, 33.6, 73.0]],
  trips: [{ id: 1, start: t0, end: t0 + 600000, km: 5.2, wh: 830, ah: 10.6, regen_wh: 20, soc_start: 66, soc_end: 64, max_a: 120, max_kw: 9.2, max_spd: 62, avg_spd: 31, max_temp: 31, harsh: 0, score: null, start_lat: 33.6, start_lon: 73.0, end_lat: 33.62, end_lon: 73.05 }],
  charges: [{ id: 1, start: t0 - 7200000, end: t0 - 3600000, ah: 80, wh: 6200, soc_start: 40, soc_end: 66, max_a: 85, max_temp: 33, full: 0, grid_wh: 6739, cost: 404 }],
  events: [{ id: 1, t: t0, type: 'trip_start', detail: 'SOC 66%', lat: 33.6, lon: 73.0 }],
  daily: [{ day: '2026-12-10', km: 5.2, kwh_out: 0.83, kwh_in: 6.2, kwh_regen: 0.02, drive_h: 0.17, charge_h: 1, on_h: 0.2, max_spd: 62, max_delta: 14, trips: 1 }],
};
const post = (body) => JSON.parse(ctx.doPost({ postData: { contents: JSON.stringify(body) } }).text);
const z = zlib.gzipSync(Buffer.from(JSON.stringify(payload))).toString('base64');

assert.deepStrictEqual(post({ key: 'wrong', z }), { ok: false, error: 'wrong key' });
const ping = post({ key: 'test-key-123', ping: true, device: payload.device });
assert.strictEqual(ping.ok, true, JSON.stringify(ping));

const r1 = post({ key: 'test-key-123', z });
assert.strictEqual(r1.ok, true, JSON.stringify(r1));
assert.strictEqual(r1.gps, 2); assert.strictEqual(r1.samples, 1); assert.strictEqual(r1.trips, 1);
assert.strictEqual(r1.charges, 1); assert.strictEqual(r1.events, 1);
const r2 = post({ key: 'test-key-123', z }); // same data again (phone retried): nothing stored twice
assert.strictEqual(r2.gps, 0); assert.strictEqual(r2.trips, 0); assert.strictEqual(r2.events, 0);

const gps = files['root/EcoSafar Fleet/ES-01/gps_2026-12-10.csv'];
assert.ok(gps && gps.split('\n').filter(Boolean).length === 3, 'gps csv: header + 2 rows\n' + gps);
assert.ok(files['root/EcoSafar Fleet/ES-01/battery_2026-12-10.csv'], 'battery csv');
assert.strictEqual(sheets.Trips.length, 2, 'trips: header + 1');
assert.strictEqual(sheets.Charging.length, 2);
assert.strictEqual(sheets.Events.length, 2);
assert.strictEqual(sheets.Daily.length, 2, 'daily upserted once');
assert.strictEqual(sheets.Vehicles.length, 2, 'one vehicle row');
const v = sheets.Vehicles[1];
assert.strictEqual(v[0], 'ES-01'); assert.strictEqual(v[6], 64); assert.strictEqual(v[9], 1500);
const trip = sheets.Trips[1];
assert.strictEqual(trip[7], 160, 'Wh/km = 830/5.2');
console.log('Apps Script mock test: PASS');
console.log('  vehicles row:', JSON.stringify(v.slice(0, 12)));
console.log('  trip row:', JSON.stringify(trip.slice(0, 12)));
