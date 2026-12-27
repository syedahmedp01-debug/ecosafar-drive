// Tests the website part of cloud/EcoSafarFleet.gs (server version 11): enquiries, a customer's browser,
// links to a live trip, battery passports, and that a stranger can neither read private data, nor fill
// the sheet or the script's memory, nor lock the owner out.
//   node tool/ci/gs_web_test.js
const assert = require('assert');
const { build, OW, KEY } = require('./sample_fleet');

const f = build({ days: 9 }), { srv, post, owner } = f, { sheets, props, cache } = srv.state;
const web = (what, args) => post(Object.assign({ web: what }, args));
const car = v => f.cars.find(c => c.vehicle === v);
const browser = n => ({ id: 'web-' + String(n).padStart(20, 'a'), model: 'Safari on iPhone' });
const memory = () => Object.keys(props).length;
// 0000001 is the end of the car's phone number (its 0300 alone would also be found in a time in milliseconds)
const none = (o, words, why) => words.forEach(w => assert.ok(JSON.stringify(o).indexOf(w) < 0, why + ': found "' + w + '"'));

// ---- the calculators' prices, nothing else
assert.deepStrictEqual(Object.keys(web('hello')).sort(), ['kwh', 'ok', 'petrol', 'support', 'version']);
assert.strictEqual(web('hello').petrol, 305);
assert.strictEqual(web('nonsense').ok, false);

// ---- enquiries
const ask = args => web('lead', Object.assign({ name: 'Ali Raza', phone: '0301 2345678', city: 'Lahore', car: 'Mehran 2015', km: 1800, text: 'When can you start?' }, args));
assert.strictEqual(ask({ name: ' ' }).field, 'name');
assert.strictEqual(ask({ phone: '12345' }).field, 'phone');
assert.strictEqual(ask({ hp: 'http://spam' }).ok, true, 'a robot is told all is well');
assert.ok(!sheets.Enquiries || sheets.Enquiries.length === 1, 'but nothing is stored');
assert.deepStrictEqual(ask(), { ok: true });
const row = sheets.Enquiries[1];
assert.strictEqual(row[2], 'Ali Raza'); assert.strictEqual(row[6], 1800); assert.strictEqual(row[8], 'new');
assert.strictEqual(ask({ phone: '0302 1111111', name: '=HYPERLINK("http://x")', text: 'line one\nline two\u0000' }).ok, true);
assert.strictEqual(sheets.Enquiries[2][2][0], "'", 'typed formulas stay text');
assert.strictEqual(sheets.Enquiries[2][7], 'line one line two');
ask(); ask();
assert.strictEqual(ask().limit, true, 'at most three from one number');
assert.strictEqual(sheets.Enquiries.length, 5);
assert.strictEqual(post({ action: 'leads', password: 'wrong' }).ok, false);
let l = owner('leads');
assert.strictEqual(l.new, 4); assert.strictEqual(l.leads.length, 4); assert.strictEqual(owner('fleet').leads_new, 4);
const lead = l.leads.find(x => x.phone === '0302 1111111');
l = owner('saveLead', { id: lead.id, status: 'contacted', note: 'Called, visits on Sunday' });
assert.strictEqual(l.new, 3); assert.strictEqual(l.leads.find(x => x.id === lead.id).note, 'Called, visits on Sunday');
assert.strictEqual(owner('saveLead', { id: lead.id, status: 'rich' }).ok, false);
assert.strictEqual(owner('deleteLead', { id: lead.id }).leads.length, 3);
assert.strictEqual(owner('deleteLead', { id: lead.id }).ok, false);
let sent = 0;
for (let i = 0; i < 90; i++) if (ask({ phone: '03330000' + String(100 + i) }).ok) sent++;
assert.ok(sent < 60, 'the day has a limit, the sheet cannot be flooded: ' + sent);

// ---- a customer's browser
const me = browser(1), c1 = car('ES-01'), c2 = car('ES-02');
assert.strictEqual(web('login', { dev: { id: 'x' }, vehicle: 'ES-01', code: c1.key }).ok, false);
assert.strictEqual(web('login', { dev: me, vehicle: 'ES-01', code: 'AAAA-AAAA' }).error, 'The car number or the key is wrong');
assert.strictEqual(web('login', { dev: me, vehicle: 'ES-99', code: c1.key }).error, 'The car number or the key is wrong', 'does not tell which cars exist');
assert.strictEqual(web('login', { dev: me, vehicle: 'ES-02', code: c1.key }).ok, false, 'the key of another car');
const s1 = web('login', { dev: me, vehicle: 'es 01', code: c1.key.toLowerCase().replace('-', ' ') });
assert.strictEqual(s1.ok, true, JSON.stringify(s1)); assert.strictEqual(s1.vehicle, 'ES-01');
assert.ok(!('admin' in s1), 'the app password hash never goes to a browser');
const as = { dev: me.id, tok: s1.token };
assert.strictEqual(web('car', { dev: me.id, tok: 'other' }).login, true);
assert.strictEqual(web('car', { dev: 'web-' + 'z'.repeat(20), tok: s1.token }).login, true);

const q = web('car', as);
assert.strictEqual(q.vehicle, 'ES-01'); assert.strictEqual(q.status.mode, 'Driving'); assert.strictEqual(q.fresh, 'live');
assert.ok(q.trips.length > 10 && q.charges.length > 3 && q.daily.length >= 9);
assert.strictEqual(q.analysis, undefined, 'the quick answer comes without the slow figures');
const deep = web('car', Object.assign({ more: true }, as));
assert.ok(deep.analysis.sessions.length > 3 && deep.analysis.capacity && deep.analysis.soc_daily.length > 5);
none(deep, ['dev-sample', 'C8:47:80', 'c2FsdA', c1.tok, c1.key, 'ES-02', 'Sana', '"dev"'], 'private data in the browser');
const trip = q.trips[0], way = web('track', Object.assign({ start: trip.start, end: trip.end }, as));
assert.ok(way.ok && way.points.length > 50);
assert.strictEqual(web('track', Object.assign({ start: 1, end: Date.now() }, as)).ok, false);
const ses = deep.analysis.sessions[0];
assert.ok(web('curve', Object.assign({ start: ses.start, end: ses.end }, as)).points.length > 20);
assert.strictEqual(web('live', as).live.length, 1);
assert.strictEqual(web('live', as).live[0].vehicle, 'ES01');
assert.strictEqual(post({ dev: me.id, tok: s1.token, z: 'x' }).ok, false, 'a browser cannot upload readings');
assert.ok(owner('vehicle', { vehicle: 'ES-01' }).phones.some(p => p.kind === 'web' && p.model === 'Safari on iPhone'), 'the owner sees the browser');
const other = post({ key: KEY, dev: c1.dev, tok: c1.tok, sync: {} });
assert.ok(other.ok && other.phones.length === 1, 'the car\'s phones list does not show browsers');

// the owner blocks it: shut out at once, also with the right key
owner('block', { device: me.id });
assert.strictEqual(web('live', as).login, true); assert.strictEqual(web('car', as).login, true);
assert.ok(/blocked/.test(web('login', { dev: me, vehicle: 'ES-01', code: c1.key }).error));

// more browsers than allowed: the oldest one goes
const all = [];
for (let i = 10; i < 21; i++) { const b = browser(i), s = web('login', { dev: b, vehicle: 'ES-02', code: c2.key }); assert.ok(s.ok, s.error); all.push({ dev: b.id, tok: s.token }); }
assert.strictEqual(all.filter(x => web('live', x).ok).length, 8);
assert.strictEqual(web('live', all[10]).ok, true, 'the newest stays');
assert.strictEqual(web('logout', all[10]).ok, true);
assert.strictEqual(web('live', all[10]).login, true);

// guessing keys: stopped after ten tries, whatever browser it comes from, and leaves nothing behind
const before = memory();
let stop = 0;
for (let i = 0; i < 40; i++) if (/Too many/.test(web('login', { dev: browser(1000 + i), vehicle: 'ES-03', code: 'BBBB-' + (1000 + i) }).error)) stop++;
assert.strictEqual(stop, 30);
assert.ok(/Too many/.test(web('login', { dev: browser(5), vehicle: 'ES-03', code: car('ES-03').key }).error));
assert.strictEqual(web('login', { dev: browser(6), vehicle: 'ES-04', code: car('ES-04').key }).ok, true, 'other cars are not affected');
assert.strictEqual(memory() - before, 1, 'wrong tries are not stored for good');

// ---- a link to the live trip, made in the app or in the browser
const app = { dev: c1.dev, tok: c1.tok };
assert.strictEqual(web('share', { dev: c1.dev, tok: 'no', hours: 1 }).ok, false);
assert.strictEqual(web('share', Object.assign({ hours: 99 }, app)).ok, false);
const sh = web('share', Object.assign({ hours: 2, name: 'Bilal on the way' }, app));
assert.ok(sh.ok && /^[0-9a-f]{24}$/.test(sh.share.id) && sh.shares.length === 1, JSON.stringify(sh));
c1.pos();
const see = web('view', { id: sh.share.id });
assert.ok(see.ok && Math.abs(see.pos.lat - 33.7) < 0.2 && see.pos.soc > 0 && see.pos.mode === 'Driving', JSON.stringify(see));
assert.strictEqual(see.name, 'Bilal on the way');
none(see, ['ES-01', 'ES01', '0000001', 'dev-sample'], 'on the public page');
delete cache['LIVE:ES01']; delete cache.LIVE_ALL;
web('view', { id: sh.share.id });
assert.ok(post({ key: KEY, dev: c1.dev, tok: c1.tok, poll: 1 }).live > 60, 'while somebody looks, the phone sends its position');
// without a live position: the last place the car reported
delete cache['LV:ES01'];
const late = web('view', { id: sh.share.id });
assert.ok(late.ok && late.pos.lat > 33 && late.pos.at > 0);
assert.strictEqual(web('view', { id: 'f'.repeat(24) }).ended, true);
assert.strictEqual(web('view', { id: '../../etc' }).ended, true);
assert.strictEqual(web('share', Object.assign({ stop: sh.share.id }, app)).shares.length, 0);
assert.strictEqual(web('view', { id: sh.share.id }).ended, true, 'stopped at once');
for (let i = 0; i < 7; i++) web('share', Object.assign({ hours: 1 }, app));
let list = web('share', app).shares;
assert.strictEqual(list.length, 5);
assert.strictEqual(Object.keys(props).filter(k => k.startsWith('SH:')).length, 5, 'old links are cleaned up');
// time is up
const key = 'SH:' + list[0].id, old = JSON.parse(props[key]);
props[key] = JSON.stringify(Object.assign(old, { until: Date.now() - 1000 }));
assert.strictEqual(web('view', { id: list[0].id }).ended, true);

// ---- battery passport
const p0 = web('passport', app);
assert.strictEqual(p0.passport, '', 'nothing is public until the customer switches it on');
const p1 = web('passport', Object.assign({ on: true }, app)).passport;
assert.ok(/^[0-9a-f]{24}$/.test(p1));
assert.strictEqual(web('passport', Object.assign({ on: true }, app)).passport, p1, 'the link stays the same (it may be printed)');
const pp = web('pass', { id: p1 });
assert.strictEqual(pp.ok, true, JSON.stringify(pp));
assert.strictEqual(pp.pack.kwh, 23.4); assert.strictEqual(pp.pack.chemistry, 'LiFePO4');
assert.ok(pp.capacity && Math.abs(pp.capacity.ah - 285) < 12, 'measured: ' + JSON.stringify(pp.capacity));
assert.ok(pp.use.kwh_out > 50 && pp.use.odo_km > 500 && pp.cells.ir_each.length === 24 && pp.cells.spread_mv >= 0);
none(pp, ['ES-01', 'ES01', 'Bilal', '0000001', 'dev-sample', 'C8:47', '"lat"'], 'in the public passport');
assert.strictEqual(web('car', Object.assign({}, all[5])).ok, true);
owner('calibrate', { vehicle: 'ES-01', field: 'soh', value: 97, reason: 'New busbars fitted' });
Object.keys(cache).filter(k => k.startsWith('PASSC:')).forEach(k => delete cache[k]);
const fixed = web('pass', { id: p1 }).corrected[0];
assert.deepStrictEqual([fixed.value, fixed.reason], [97, 'New busbars fitted'], 'a corrected value is shown as corrected');
assert.ok(fixed.measured !== undefined);
assert.strictEqual(owner('vehicle', { vehicle: 'ES-01' }).passport, p1);
assert.strictEqual(owner('passport', { vehicle: 'ES-01', on: false }).passport, '');
assert.strictEqual(web('pass', { id: p1 }).ended, true);
assert.notStrictEqual(owner('passport', { vehicle: 'ES-01', on: true }).passport, p1, 'a new one gets a new link');

// ---- a stranger who types wrong passwords locks out strangers, not the owner
const mine = post({ action: 'login', password: OW, device: 1 });
assert.ok(mine.trust.length > 40);
assert.ok(!JSON.stringify(props).includes(mine.trust), 'only its hash is kept');
assert.strictEqual(post({ action: 'login', password: OW }).trust, undefined, 'older apps get no new field');
assert.strictEqual(post({ action: 'login', password: OW, device: 1, trust: mine.trust }).trust, undefined, 'one secret per device');
for (let i = 0; i < 9; i++) post({ action: 'login', password: 'guess-' + i });
assert.ok(/Too many/.test(post({ action: 'fleet', password: OW }).error));
assert.strictEqual(post({ action: 'fleet', password: OW, trust: mine.trust }).ok, true, 'the owner goes on working');
assert.strictEqual(post({ action: 'fleet', password: 'wrong', trust: mine.trust }).error, 'wrong password', 'the password is still needed');
assert.strictEqual(post({ action: 'fleet', password: 'guess-1', trust: 'x'.repeat(50) }).ok, false);
delete props.ADMIN_LOCK_UNTIL;

// ---- the website's address
assert.strictEqual(owner('settings', { settings: { site: 'javascript:alert(1)' } }).ok, false);
assert.strictEqual(owner('settings', { settings: { site: 'https://ecosafar.pages.dev/' } }).settings.site, 'https://ecosafar.pages.dev');
assert.strictEqual(post({ key: KEY, dev: c1.dev, tok: c1.tok, ping: 1 }).settings.site, 'https://ecosafar.pages.dev', 'the apps learn it');

// ---- deleting the car ends its links
const s2 = web('share', Object.assign({ hours: 3 }, app)).share.id, pass2 = web('passport', app).passport;
assert.strictEqual(web('view', { id: s2 }).ok, true);
assert.strictEqual(owner('deleteCar', { vehicle: 'ES-01', confirm: 'ES-01' }).ok, true);
assert.strictEqual(web('view', { id: s2 }).ended, true); assert.strictEqual(web('pass', { id: pass2 }).ended, true);
assert.ok(!Object.keys(props).some(k => /^(SH|PASS|SHARES|PASSOF):/.test(k) && /ES01/.test(k + props[k])));
assert.strictEqual(srv.state.lock.held, false, 'every lock was given back');

// ---- a free Google account may use the settings store 50,000 times a day: what comes every few seconds costs
// nothing, everything else one look (and an upload its few marks), so about 28 cars fit into the free limit
{
  const fresh = f.owner('saveCustomer', { customer: { vehicle: 'ES-09', name: 'Quota', phone: '0', cells: 24, ah: 305 } }).customers.find(x => x.vehicle === 'ES-09');
  const phone = post({ key: KEY, reg: 'register', dev: { id: 'dev-quota-123', app: '3.1.0', model: 'x' }, vehicle: 'ES-09', code: fresh.key }), as = { key: KEY, dev: 'dev-quota-123', tok: phone.token };
  const tab = browser(77), me = { dev: tab.id, tok: web('login', { dev: tab, vehicle: 'ES-09', code: fresh.key }).token }, link = web('share', Object.assign({ hours: 1 }, me)).share.id;
  const cost = (n, fn) => { fn(); fn(); const a = srv.state.use.props; for (let i = 0; i < n; i++) { const r = fn(); assert.ok(r.ok, r.error); } return (srv.state.use.props - a) / n; };
  let t = Date.now();
  const upload = () => { t += 90000; return post(Object.assign({ v: 1, device: { id: as.dev, vehicle: 'ES-09' }, status: { t, mode: 'Driving', soc: 60 }, gps: [[t, 33.7, 73, 40, 5, 1]], samples: [[t, 79, -40, 60, 3.3, 3.31, 25, 30, 40, 33.7, 73]], trips: [], charges: [], events: [], daily: [] }, as)); };
  assert.strictEqual(cost(20, () => post(Object.assign({ pos: { lat: 33.7, lon: 73, spd: 40, soc: 60, mode: 'Driving' } }, as))), 0, 'live position');
  assert.strictEqual(cost(20, () => web('live', me)), 0, 'a customer watching');
  assert.strictEqual(cost(20, () => web('view', { id: link })), 0, 'the family watching');
  assert.ok(cost(20, () => post(Object.assign({ poll: 1 }, as))) <= 1, 'the question for messages, every minute');
  assert.ok(cost(20, () => owner('live', {})) <= 1, 'the owner watching');
  assert.ok(cost(5, () => owner('fleet', {})) <= 1.5 && cost(3, () => web('car', me)) <= 1.5, 'a page');
  assert.ok(cost(10, upload) <= 5, 'an upload with new rows');
  // what is kept in the cache never keeps a blocked phone or a signed-out browser in
  owner('block', { device: as.dev });
  assert.strictEqual(post(Object.assign({ poll: 1 }, as)).ok, false, 'blocked at once');
  assert.strictEqual(web('logout', me).ok, true);
  assert.strictEqual(web('live', me).login, true, 'signed out at once');
}

// a request that breaks something inside: a sentence instead of Google's error page, and the owner finds it in the script's log
{
  srv.state.logged.length = 0;
  const r = post({ web: { toString: 1 } });
  assert.ok(r.ok === false && /Try again in a minute/.test(r.error) && !/TypeError/.test(JSON.stringify(r)), JSON.stringify(r));
  assert.ok(/ERROR .*TypeError/.test(srv.state.logged.join('|')));
}

console.log('Website test: PASS (prices, enquiries and their limits, customer in a browser, own car only, blocking, key guessing, live links, battery passport, owner never locked out, website address)');
