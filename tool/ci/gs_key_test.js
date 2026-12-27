// Tests that the server remembers the upload key, so pasting a newer script with the placeholder
// key line left in does not lock the customer phones out.
//   node tool/ci/gs_key_test.js
const zlib = require('zlib');
const assert = require('assert');
const { load } = require('./gs_fake');

const REAL = 'Real-Upload-Key-1234567890';
const HOLDER = 'CHANGE-ME-to-a-long-secret';
const OW = 'Owner-Pass-1';

// 1. Script with the real key: works, and the key is remembered
const a = load(REAL);
assert.strictEqual(a.doGet().uploadKey, 'set');
assert.strictEqual(a.state.props.UPLOAD_KEY, REAL);
assert.strictEqual(a.doPost({ action: 'setup', password: OW }).ok, true);
const cs = a.doPost({ action: 'saveCustomer', password: OW, customer: { vehicle: 'BU-1', name: 'Test', phone: '0300', cells: 24, ah: 305 } });
const code = cs.customers[0].key;
const r = a.doPost({ key: REAL, reg: 'register', dev: { id: 'dev-old-app-1', app: '2.8.0' }, vehicle: 'BU-1', code });
assert.strictEqual(r.ok, true, JSON.stringify(r));
const tok = r.token;

// 2. Newer script pasted with the placeholder left in: the remembered key still works
const b = load(HOLDER, a.state.props);
Object.assign(b.state.sheets, a.state.sheets);
Object.assign(b.state.files, a.state.files);
assert.strictEqual(b.doGet().uploadKey, 'set');
assert.strictEqual(b.doPost({ key: HOLDER, dev: 'dev-old-app-1', tok, ping: true }).error, 'wrong key', 'the placeholder is never a key');
const t0 = Date.UTC(2026, 11, 27, 6, 0, 0);
const inner = {
  key: REAL, v: 1, device: { id: 'dev-old-app-1', vehicle: 'BU-1', app: '2.8.0' },
  status: { t: t0, mode: 'Driving', bms: 'live', soc: 60 },
  gps: [[t0, 33.6, 73.0, 30, 5, 1]], samples: [[t0, 78.4, -40.2, 60, 3.25, 3.27, 29, 33, 30, 33.6, 73.0]],
  trips: [], charges: [], events: [], daily: [],
};
const z = zlib.gzipSync(Buffer.from(JSON.stringify(inner))).toString('base64');
const up = b.doPost({ key: REAL, dev: 'dev-old-app-1', tok, z });
assert.strictEqual(up.ok, true, JSON.stringify(up));
assert.strictEqual(up.gps, 1);
assert.strictEqual(b.doPost({ key: 'wrong', dev: 'dev-old-app-1', tok, poll: 1 }).error, 'wrong key');

// 3. Placeholder and nothing remembered: a clear message, not a silent 'wrong key'
const c = load(HOLDER);
assert.strictEqual(c.doGet().uploadKey, 'MISSING');
assert.strictEqual(c.doPost({ key: HOLDER, ping: true }).error, 'upload key not set on the server');

// 4. The owner changes the key on purpose: the new one wins
const d = load('Brand-New-Key-0987654321', a.state.props);
assert.strictEqual(d.doPost({ key: REAL, ping: true }).error, 'wrong key');
assert.strictEqual(d.state.props.UPLOAD_KEY, 'Brand-New-Key-0987654321');



// 5. The owner pastes the key with find-and-replace on the placeholder text: still exactly one key line changes
{
  const fs = require('fs');
  const path = require('path');
  const src = fs.readFileSync(path.join(__dirname, '../../cloud/EcoSafarFleet.gs'), 'utf8');
  assert.strictEqual(src.split(HOLDER).length - 1, 1, 'the placeholder text appears only on the UPLOAD_KEY line');
}
console.log('Upload key test: PASS (key remembered across pastes, placeholder never accepted, clear message when missing, new key wins, find-and-replace safe)');
