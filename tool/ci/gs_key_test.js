// Tests that pasting a newer script never locks the customer phones out: the server remembers the
// upload key, and a registered phone gets in with its own token when the key line is missing or wrong.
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
assert.strictEqual(b.doPost({ key: HOLDER, ping: true }).error, 'wrong key', 'the placeholder is never a key');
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
assert.strictEqual(b.doPost({ key: 'wrong', dev: 'dev-old-app-1', tok: 'not-its-token', poll: 1 }).error, 'wrong key');
assert.strictEqual(b.doPost({ key: 'wrong', dev: 'dev-unknown-9', tok, z }).error, 'wrong key', 'a token belongs to one phone');

// 3. Placeholder and nothing remembered: a clear message, not a silent 'wrong key'
const c = load(HOLDER);
assert.strictEqual(c.doGet().uploadKey, 'MISSING');
assert.strictEqual(c.doPost({ key: HOLDER, ping: true }).error, 'upload key not set on the server');

// 4. The owner changes the key on purpose: the new one wins for new phones, registered phones go on
const next = (key, props) => { // the same sheet and files under a newly pasted script
  const n = load(key, props);
  Object.assign(n.state.sheets, a.state.sheets);
  Object.assign(n.state.files, a.state.files);
  return n;
};
const pack = (min) => zlib.gzipSync(Buffer.from(JSON.stringify({ ...inner, status: { ...inner.status, t: t0 + min * 60000 },
  gps: [[t0 + min * 60000, 33.6, 73.0, 30, 5, 1]], samples: [] }))).toString('base64');
const phone = { key: REAL, dev: 'dev-old-app-1', tok };
const d = next('Brand-New-Key-0987654321', a.state.props);
assert.strictEqual(d.doPost({ key: REAL, ping: true }).error, 'wrong key');
assert.strictEqual(d.state.props.UPLOAD_KEY, 'Brand-New-Key-0987654321');
assert.strictEqual(d.doPost({ ...phone, z: pack(1) }).gps, 1, 'registered phone, old key');
assert.strictEqual(d.doPost({ ...phone, poll: 1 }).ok, true);
assert.strictEqual(d.doPost({ ...phone, reg: 'register', vehicle: 'BU-1', code, dev: { id: 'dev-new-phone-2' } }).error, 'wrong key',
  'new phones need the key');
assert.strictEqual(d.state.props.UPLOAD_KEY, 'Brand-New-Key-0987654321', 'a phone never replaces the key of the script');

// 4b. As on 27 Dec 2026: an older script never remembered the key, and the placeholder is pasted over it
const bare = Object.assign({}, a.state.props);
delete bare.UPLOAD_KEY;
const f = next(HOLDER, bare);
assert.strictEqual(f.doGet().uploadKey, 'MISSING');
assert.strictEqual(f.doPost({ key: REAL, dev: 'dev-unknown-9', tok: 'x', z }).error, 'upload key not set on the server');
assert.strictEqual(f.state.props.UPLOAD_KEY, undefined, 'a stranger teaches the server nothing');
assert.strictEqual(f.doPost({ ...phone, z: pack(2) }).gps, 1, 'the registered phone goes on sending');
assert.strictEqual(f.doGet().uploadKey, 'set', 'and brings the key back');
assert.strictEqual(f.doPost({ key: REAL, reg: 'register', dev: { id: 'dev-new-phone-2', app: '3.0.0' }, vehicle: 'BU-1', code }).ok, true,
  'new phones register again');

// 4c. A blocked phone stays out, with and without the key
const own = (action, args) => f.doPost({ action, password: OW, ...args });
assert.strictEqual(own('block', { device: 'dev-old-app-1' }).ok, true);
assert.strictEqual(f.doPost({ ...phone, key: 'wrong', z: pack(3) }).error, 'wrong key');
assert.strictEqual(f.doPost({ ...phone, z: pack(3) }).ok, false);

// 5. The owner pastes the key with find-and-replace on the placeholder text: still exactly one key line changes
{
  const fs = require('fs');
  const path = require('path');
  const src = fs.readFileSync(path.join(__dirname, '../../cloud/EcoSafarFleet.gs'), 'utf8');
  assert.strictEqual(src.split(HOLDER).length - 1, 1, 'the placeholder text appears only on the UPLOAD_KEY line');
}
console.log('Upload key test: PASS (key remembered across pastes, registered phones go on without it and bring it back, new phones need it, blocked phones stay out, placeholder never accepted, find-and-replace safe)');
