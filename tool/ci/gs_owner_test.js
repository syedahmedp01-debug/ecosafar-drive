// Tests the owner tools of cloud/EcoSafarFleet.gs: corrected health values, AI insights,
// deleting a phone and a car. Run by gs_mock_test.js, or alone: node tool/ci/gs_owner_test.js
const zlib = require('zlib');
const assert = require('assert');
const { load } = require('./gs_fake');

const K = 'test-key-123', OW = 'Owner-Pass-1';
const srv = load(K);
const { files, sheets, props, web, auth, logged } = srv.state;
const post = srv.doPost;
const own = (action, args = {}) => post({ action, password: OW, ...args });
own('setup');

const phone = (vehicle, dev) => {
  if (!(own('customers').customers || []).some(c => c.vehicle === vehicle)) {
    own('saveCustomer', { customer: { vehicle, name: 'Ahmed Khan', phone: '03001234567' } });
  }
  const key = own('customers').customers.filter(c => c.vehicle === vehicle)[0].key;
  return post({ key: K, reg: 'register', vehicle, code: key, dev: { id: dev, app: '2.8.0', model: 'Pixel' } }).token;
};
const t0 = Date.UTC(2026, 11, 10, 9);
const up = (dev, tok, extra) => post({ key: K, dev, tok, z: zlib.gzipSync(JSON.stringify({
  device: { id: dev, app: '2.8.0' }, status: { t: t0, bms: 'live', soc: 60, soh: 61, capacity_ah: 185, lat: 33.6, lon: 73 },
  gps: [[t0, 33.6, 73, 30, 5, 1]], trips: [{ id: 1, start: t0, end: t0 + 6e5, km: 5, wh: 800 }],
  events: [{ id: 1, t: t0, type: 'alert', detail: 'x' }], ...extra })).toString('base64') });
const t1 = phone('ES-01', 'dev-1-aaaaaaaa'), t1b = phone('ES-01', 'dev-1-bbbbbbbb'), t2 = phone('ES-02', 'dev-2-cccccccc');
[['dev-1-aaaaaaaa', t1], ['dev-2-cccccccc', t2]].forEach(([d, t]) => assert.strictEqual(up(d, t).ok, true));
const car = id => own('fleet').vehicles.filter(v => v.vehicle === id)[0];

// ---- corrected values: measured value kept, reason needed, customer told
['calibrate', 'deletePhone', 'deleteCar', 'aiKey', 'aiStatus', 'insights'].forEach(action =>
  assert.strictEqual(post({ action, password: 'nope', vehicle: 'ES-01' }).error, 'wrong password'));
own('fleet'); // the right password clears the wrong tries
assert.ok(/reason/.test(own('calibrate', { vehicle: 'ES-01', field: 'soh', value: 90 }).error));
assert.strictEqual(own('calibrate', { vehicle: 'ES-01', field: 'soc', value: 90, reason: 'test bench' }).ok, false);
assert.strictEqual(own('calibrate', { vehicle: 'ES-01', field: 'soh', value: 140, reason: 'test bench' }).ok, false);
let r = own('calibrate', { vehicle: 'ES-01', field: 'soh', value: 90, reason: 'Capacity test at the workshop' });
assert.strictEqual(r.ok, true, JSON.stringify(r));
assert.deepStrictEqual([r.cal.soh.value, r.cal.soh.measured, r.told], [90, 61, true]);
assert.strictEqual(car('ES-01').status.soh, 61, 'the measured value is not changed');
assert.strictEqual(car('ES-01').cal.soh.value, 90);
assert.strictEqual(car('ES-02').cal, undefined, 'only this car');
let sync = post({ key: K, dev: 'dev-1-aaaaaaaa', tok: t1, sync: {} });
assert.strictEqual(sync.vehicle.cal.soh.measured, 61, 'the customer\'s app gets both values');
assert.ok(/corrected it to 90 % \(measured by the app: 61 %\).*workshop/.test(sync.messages[0].text), sync.messages[0].text);
r = own('calibrate', { vehicle: 'ES-01', field: 'soh', value: null, reason: 'Entered by mistake' });
assert.strictEqual(r.cal, null);
assert.strictEqual(r.history.length, 2, 'the history keeps both steps');
assert.strictEqual(car('ES-01').cal, undefined);
own('calibrate', { vehicle: 'ES-01', field: 'capacity_ah', value: 270, reason: '=1+1 capacity test' });
assert.ok(sheets.Calibration[3][5].startsWith("'="), 'a reason is never a formula');

// ---- AI insights
assert.strictEqual(own('insights', { vehicle: 'ES-01' }).needKey, true);
assert.strictEqual(own('aiKey', { key: 'hello' }).ok, false);
assert.ok(/Google AI Studio/.test(own('aiKey', { key: 'sk-ant-api03-' + 'x'.repeat(40) }).error), 'a Claude key is not taken');
props.AI_KEY = 'sk-ant-api03-old';
assert.strictEqual(own('aiStatus').set, false, 'a Claude key of an earlier version does not count');
const secret = 'AQ.Ab8' + 'x'.repeat(40);
r = own('aiKey', { key: secret });
assert.deepStrictEqual([r.ok, r.set], [true, true]);
const answer = { summary: 'Fine.', findings: [{ title: 'A', detail: 'B', action: 'C', level: 'watch' }] };
const reply = (over) => ({ code: 200, body: JSON.stringify({ modelVersion: 'gemini-test',
  candidates: [{ finishReason: 'STOP', content: { parts: [{ text: 'hm', thought: true }, { text: JSON.stringify(answer) }] }, ...over }] }) });
web.reply = () => reply({ finishReason: 'SAFETY', content: {} });
assert.strictEqual(own('insights', { vehicle: 'ES-01' }).ok, false);
web.reply = () => ({ code: 400, body: JSON.stringify({ error: { message: 'API key not valid.', details: [{ reason: 'API_KEY_INVALID' }] } }) });
assert.strictEqual(own('insights', { vehicle: 'ES-01' }).needKey, true);
// no free requests left on any model: each is tried once
let n0 = web.calls.length;
web.reply = () => ({ code: 429, body: '{}' });
r = own('insights', { vehicle: 'ES-01' });
assert.ok(!r.ok && /used up/.test(r.error) && !r.needKey);
assert.strictEqual(new Set(web.calls.slice(n0).map(x => x.url)).size, 3);
web.reply = () => { throw new Error('timeout'); };
assert.ok(/in time/.test(own('insights', { vehicle: 'ES-01' }).error));
// the first model is busy: the second one answers
web.reply = (url) => (url.includes('3.8') ? { code: 503, body: '' } : reply());
r = own('insights', { vehicle: 'ES-01' });
assert.deepStrictEqual([r.ok, r.summary, r.findings.length], [true, 'Fine.', 1], JSON.stringify(r));
const sent = web.calls[web.calls.length - 1];
assert.strictEqual(sent.headers['x-goog-api-key'], secret);
['Ahmed', '03001234567', 'ES-01', '33.6', 'dev-1', 'capacity test', secret].forEach(x => assert.ok(!sent.payload.includes(x), 'not sent to the AI: ' + x));
assert.ok(!/"(start|end|t|from|to|lat|lon|reason)":/.test(JSON.parse(sent.payload).contents[0].parts[0].text), 'no exact times or places sent');
const calls = web.calls.length;
own('insights', { vehicle: 'ES-01' });
assert.strictEqual(web.calls.length, calls, 'reused for 6 hours');
web.reply = () => reply();
own('insights', { vehicle: 'ES-01', fresh: true });
assert.strictEqual(web.calls.length, calls + 1);
assert.strictEqual(own('insights', { vehicle: 'ES-02', peek: true }).none, true);
assert.strictEqual(web.calls.length, calls + 1, 'a peek never calls the AI');
// a question in the owner's words: names, numbers and car numbers are replaced on the way out, and back
assert.strictEqual(post({ action: 'ask', password: 'nope', question: 'x' }).error, 'wrong password');
own('fleet');
assert.strictEqual(own('ask', { question: ' ' }).ok, false);
assert.strictEqual(own('aiStatus').left, 20);
let q;
web.reply = (url, o) => { q = JSON.parse(o ? o.payload : web.calls[web.calls.length - 1].payload); return { code: 200, body: JSON.stringify({ candidates: [{ finishReason: 'STOP',
  content: { parts: [{ text: 'Car B is fine, Car A needs a charge.' }] } }] }) }; };
r = own('ask', { question: 'Ahmed Khan (0300 1234567) asks: is es 01 better than ES-02?', history: [{ q: 'ES-02?', a: 'ES-02 is fine' }] });
assert.deepStrictEqual([r.ok, r.answer, r.cars], [true, 'ES-02 is fine, ES-01 needs a charge.', 2], JSON.stringify(r));
const last = q.contents[q.contents.length - 1].parts[0].text;
assert.strictEqual(last, 'the customer ((number)) asks: is Car A better than Car B?');
['Ahmed', '1234567', 'ES-0', '33.6'].forEach(x => assert.ok(!JSON.stringify(q).includes(x), 'not sent to the AI: ' + x));
assert.strictEqual(q.contents.length, 5);
r = own('ask', { question: 'How is it?', vehicle: 'ES-02' });
assert.ok(r.ok && r.cars === 1 && !q.contents[0].parts[0].text.includes('Car A"'));
assert.strictEqual(own('ask', { question: 'x', vehicle: 'ES-99' }).ok, false);
own('ask', { question: 'Call ۰۳۰۰ ۱۲۳۴۵۶۷' });
assert.strictEqual(q.contents[q.contents.length - 1].parts[0].text, 'Call (number)');
// ---- Google has not allowed the internet (its box was left empty): the reason, and the way to allow it
const answers = web.reply;
const help = [auth.page, 'owner@example.com', 'https://script.google.com/d/SCRIPT-1/edit'];
const helpOf = x => [x.allowUrl, x.account, x.script];
assert.deepStrictEqual([own('aiStatus').internet, own('aiStatus').allowUrl, srv.doGet().internet], [true, undefined, 'allowed']);
auth.internet = false;
n0 = web.calls.length;
r = own('ask', { question: 'How is it?' });
assert.deepStrictEqual([r.ok, r.needAllow, !!r.needKey, r.left, ...helpOf(r)], [false, true, false, 17, ...help], JSON.stringify(r));
assert.strictEqual(r.error, 'Google has not allowed the script to use the internet yet. Open the script as owner@example.com, choose allowInternet ' +
  'next to Run, press Run, and tick every box Google shows.', 'complete by itself: older apps show only this');
r = own('insights', { vehicle: 'ES-01', fresh: true });
assert.deepStrictEqual([r.ok, r.needAllow, ...helpOf(r)], [false, true, ...help]);
assert.strictEqual(own('insights', { vehicle: 'ES-01' }).summary, 'Fine.', 'what the AI said before is still shown');
[own('aiStatus'), own('aiKey', { key: secret })].forEach(x => assert.deepStrictEqual([x.ok, x.set, x.internet, ...helpOf(x)], [true, true, false, ...help]));
// the public check says it too, but not whose account it is
assert.strictEqual(srv.doGet().internet, 'NOT ALLOWED');
assert.ok(!JSON.stringify([srv.doGet(), post({ action: 'hello' }), post({ action: 'aiStatus', password: 'nope' })]).includes('owner@'));
own('fleet');
// Google's list says yes, but the request is refused, in the owner's language: the question is given back, the editor's way is shown
auth.says = true;
auth.refusal = 'Exception: No cuentas con el permiso para llamar a UrlFetchApp.fetch. Permisos necesarios: https://www.googleapis.com/auth/script.external_request';
r = own('ask', { question: 'x' });
assert.deepStrictEqual([r.ok, r.needAllow, r.left, ...helpOf(r)], [false, true, 17, '', help[1], help[2]], JSON.stringify(r));
// Google's list can't be asked: a real request decides
auth.says = null;
assert.deepStrictEqual([own('aiStatus').internet, own('aiStatus').allowUrl], [false, '']);
assert.strictEqual(web.calls.length, n0, 'nothing reached the internet');
auth.internet = true;
assert.strictEqual(own('aiStatus').internet, true);
// Google's list says no, but requests get through: the AI goes on
auth.says = false;
r = own('ask', { question: 'x' });
assert.deepStrictEqual([r.ok, r.left], [true, 16], JSON.stringify(r));
auth.says = undefined;

// allowInternet, run by hand in the editor: Google's box while the permission is missing, then a clear last line
const say = () => { logged.length = 0; srv.run('allowInternet'); return logged.join('|'); };
auth.internet = false;
assert.throws(say, /Authorization is required/);
auth.internet = true;
assert.strictEqual(say(), 'DONE. Google allows the internet for owner@example.com. Ask your question again in EcoSafar Admin.');
auth.me = 'second@example.com';
assert.strictEqual(say(), 'NOT DONE: you are signed in as second@example.com, but the server works as owner@example.com. ' +
  'Open the script with owner@example.com and run allowInternet again.');
auth.me = 'owner@example.com';
delete props.AI_KEY;
assert.ok(/^DONE.*Now save your Google AI Studio key/.test(say()));
own('aiKey', { key: secret });

// Every Google service the script uses needs a permission the owner has already given. One more permission is refused until the
// owner allows it, as the internet was: before adding one here, ask for it in allowInternet and tell the owner to run it.
{
  const code = require('fs').readFileSync(require('path').join(__dirname, '../../cloud/EcoSafarFleet.gs'), 'utf8')
    .replace(/\/\/ ==== DASHBOARD PAGE[\s\S]*?END OF DASHBOARD PAGE ====/, '').replace(/\/\*[\s\S]*?\*\/|\/\/ .*/g, '');
  const used = [...new Set([...code.matchAll(/\b([A-Z]\w*(?:App|Service)|Session|Utilities|Maps|Jdbc|Drive|Sheets|Gmail|Calendar|People)\.(\w+)/g)]
    .map(m => (['Session', 'ScriptApp'].includes(m[1]) ? m[0] : m[1])))].sort();
  assert.deepStrictEqual(used, ['CacheService', 'ContentService', 'DriveApp', 'HtmlService', 'LockService', 'PropertiesService',
    'ScriptApp.AuthMode', 'ScriptApp.AuthorizationStatus', 'ScriptApp.getAuthorizationInfo', 'ScriptApp.getScriptId', 'ScriptApp.requireScopes',
    'Session.getScriptTimeZone', 'SpreadsheetApp', 'UrlFetchApp', 'Utilities']);
}

// a daily limit: a failed question is given back, and past the limit Google is not called
web.reply = () => ({ code: 429, body: '{}' });
r = own('ask', { question: 'x' });
assert.deepStrictEqual([r.ok, r.limit, r.left], [false, 20, 16]);
web.reply = answers;
for (let i = 15; i >= 0; i--) assert.strictEqual(own('ask', { question: 'x' }).left, i);
n0 = web.calls.length;
r = own('ask', { question: 'x' });
assert.ok(!r.ok && r.left === 0 && /20 questions/.test(r.error));
assert.strictEqual(web.calls.length, n0);
own('vehicle', { vehicle: 'ES-02' });
sync = post({ key: K, dev: 'dev-2-cccccccc', tok: t2, sync: {} });
assert.ok('soc_settled' in sync.vehicle.summary, 'the customer\'s app gets the measured figures');
assert.ok(!JSON.stringify([own('customers'), own('fleet'), own('aiStatus'), sheets]).includes(secret), 'the key never leaves the server');

// ---- delete a phone: refused until it registers again
assert.strictEqual(own('deletePhone', { device: 'nope' }).ok, false);
r = own('deletePhone', { device: 'dev-1-bbbbbbbb' });
assert.deepStrictEqual(r.phones.map(p => p.id).sort(), ['dev-1-aaaaaaaa', 'dev-2-cccccccc']);
assert.strictEqual(up('dev-1-bbbbbbbb', t1b).reg, true);
assert.strictEqual(post({ key: K, dev: 'dev-1-bbbbbbbb', tok: t1b, poll: 1 }).ok, false);

// ---- delete a car: the number must be typed; the other car stays untouched
const gps = 'root/EcoSafar Fleet/ES-01/gps_2026-12-10.csv';
assert.strictEqual(own('deleteCar', { vehicle: 'ES-01', confirm: 'ES-02' }).ok, false);
assert.strictEqual(own('deleteCar', { vehicle: 'ES-01' }).ok, false);
assert.ok(car('ES-01'));
r = own('deleteCar', { vehicle: 'ES-01', confirm: 'es 01' });
assert.deepStrictEqual([r.ok, r.customers.length, r.phones.length], [true, 1, 1], JSON.stringify(r));
assert.strictEqual(car('ES-01'), undefined);
assert.ok(files[gps] && sheets.Trips.length === 3, 'recorded data kept');
assert.strictEqual(up('dev-1-aaaaaaaa', t1).reg, true);
assert.ok(!Object.keys(props).some(k => /^(CAL|MSG|CMDS|AI):ES01/.test(k)));
up('dev-1-aaaaaaaa', phone('ES-01', 'dev-1-aaaaaaaa'));
r = own('deleteCar', { vehicle: 'ES-01', confirm: 'ES-01', data: true });
assert.strictEqual(r.ok, true, JSON.stringify(r));
assert.strictEqual(files[gps], undefined, 'files moved to the trash');
assert.deepStrictEqual(sheets.Trips.slice(1).map(x => x[0]), ['ES-02']);
assert.ok(files['root/EcoSafar Fleet/ES-02/gps_2026-12-10.csv'] && car('ES-02'), 'the other car is untouched');
assert.strictEqual(sheets.Deleted.length, 4, 'every deletion is written down');

console.log('Owner tools test: PASS (corrected values with history and customer message, AI key kept on the server, no personal data sent to the AI, Google\'s permission for the internet, no new permission needed, delete phone, delete car)');
