// node inverter/test/server_test.js
const assert = require('assert'), {load} = require('./google');
let n = 0;
const same = (a, b, m) => { n++; assert.deepStrictEqual(a, b, m); }, yes = (a, m) => { n++; assert.ok(a, m); };
const s = load({quiet: true}), t0 = Math.floor(Date.UTC(2026, 11, 27, 5, 0) / 1000);  // 10 am in Pakistan
s.clock.shift = t0 * 1000 - Date.now();
const lines = text => text.trim().split('\n'), word = (text, w) => (lines(text).find(l => l.startsWith(w + ' ')) || '').slice(w.length + 1);

// ---- the first password belongs to whoever opens the server first, then never again
same(s.alive(), {ok: true, service: 'EcoSafar Inverter', version: 2, ready: false});
same(s.post({action: 'hello'}).ready, false);
same(s.post({action: 'state', box: 'A1B2C3'}).code, 'login');
same(s.post({action: 'login', password: 'anything'}).code, 'password');
same(s.post({action: 'create', password: 'short'}).code, 'short');
const token = s.post({action: 'create', password: 'Solar-2026'}).token;
yes(/^[0-9a-f]{64}$/.test(token));
same(s.post({action: 'create', password: 'Thief-2026'}).code, 'login');
yes(!JSON.stringify(s.state.props).includes('Solar-2026') && !JSON.stringify(s.state.props).includes(token), 'neither password nor key is stored');
const ask = (action, more) => s.post(Object.assign({action, token, box: 'A1B2C3'}, more));
for (const a of ['list', 'history', 'hours', 'diary', 'order', 'result', 'add', 'remove', 'mail', 'password', 'logout']) same(s.post({action: a, token: 'x'}).code, 'login', a);
for (const a of ['constructor', '__proto__', 'toString', 'box_', '', null]) same(s.post({action: a, token}).code, 'badrequest', String(a));
for (const b of ['', 'null', '[]', '{', '"x"', '5']) yes(!JSON.parse(s.raw(b)).ok, b);

// ---- a box joins with a code, once
const live = {gridV: 227, loadW: 751, soc: 83}, day = (d, ...r) => [d, ...r.concat(Array(12).fill(0)).slice(0, 12)];
const state = (more) => Object.assign({id: 'A1B2C3', name: 'Ghar', linked: true, age: 2, rev: 7, events: 3, live, today: day(20261227, 3000, 1000, 1500, 0, 0, 0, 60, 60, 3000, 1000, 80, 85)}, more);
const settings = {rev: 7, list: [{id: 'output', p: 1, k: 'c', v: 0, o: [0, 1, 2]}], copyAt: 0, copy: {}, timers: '', pad: 'x'.repeat(20000)};
same(s.box({esp: 'A1B2C3', join: 'AAAAA-BBBBB', state: state()}), 'no code\n');
same(s.box({esp: 'A1B2C3', tok: 'x', state: state()}), 'no removed\n');
const code = ask('add').join;
yes(/^[A-Z2-9]{5}-[A-Z2-9]{5}$/.test(code));
let r = s.box({esp: 'a1b2c3', join: code.toLowerCase(), state: state(), settings, log: [], days: [day(20261226, 9000, 8000)], events: [[1, t0 - 90000, 'start', ''], [2, t0 - 60, 'gridOff', '']]});
const first = word(r, 'tok');
same([lines(r)[0], first.length, word(r, 'have'), word(r, 'seen'), word(r, 'next'), word(r, 'now')], ['ok', 64, '0', String(t0 - 60), '60', String(t0)]);
yes(!r.includes('want'));
same(s.box({esp: 'BBBBBB', join: code, state: {}}), 'no code\n', 'a code works for one box');
// our answer got lost on the way: the box comes again with the same code, and with the same events
const again = s.box({esp: 'A1B2C3', join: code, state: state(), settings, log: [], days: [], events: [[1, t0 - 90000, 'start', ''], [2, t0 - 60, 'gridOff', '']]}), tok = word(again, 'tok');
yes(tok.length === 64 && tok !== first, 'and gets a new key');
same(s.box({esp: 'A1B2C3', tok: first, state: state()}), 'no removed\n');
const box = more => s.box(Object.assign({esp: 'A1B2C3', tok, state: state()}, more));
yes(box().startsWith('ok\n'));
same(s.box({esp: 'A1B2C3', join: code, state: {}}), 'no code\n', 'once the key has arrived the code is used up');
yes(!s.box({esp: 'B0B0B0', tok, state: state()}).startsWith('ok'), 'the key of one box does not open another');

// ---- the app sees it, and the box is asked to hurry while someone looks
same(ask('list').boxes, [{id: 'A1B2C3', name: 'Ghar', seen: 0}]);
s.clock.shift += 30000;
let a = ask('state', {rev: -1, events: -1});
same([a.seen, a.state.live.loadW, a.state.rev, a.settings.rev - 1, a.settings.list[0].id, a.settings.pad.length], [30, 751, 2, 1, 'output', 20000]);
same(a.events.map(e => e[2]), ['start', 'gridOff']);
a = ask('state', {rev: 2, events: 2});
yes(!a.settings && !a.events, 'only what is new is sent');
same(word(box(), 'next'), '4');
s.clock.shift += 61000;
same(word(box(), 'next'), '60');
box({settings: Object.assign({}, settings, {rev: 1, list: [{id: 'output', v: 2}]})});  // the box counts from 1 again after a power cut
a = ask('state', {rev: 1, events: 2});
same([a.settings.rev, a.settings.list[0].v, a.state.rev], [3, 2, 3]);

// ---- a change goes to the box once and comes back
same(ask('order', {do: 'set', id: 'output', value: ''}).code, 'range');
same(ask('order', {do: 'set', id: 'output', value: 'x'}).code, 'range');
same(ask('order', {do: 'rm'}).code, 'badrequest');
same(ask('order', {do: 'timers', value: '1 127 1020 output 2\nset 9 factory 1'}).code, 'range', 'nothing can be smuggled into the line');
same(ask('order', {box: 'FFFFFF', do: 'set', id: 'output', value: 1}).code, 'unknown');
const o1 = ask('order', {do: 'set', id: 'output', value: 2}).order, o2 = ask('order', {do: 'timers', value: '1 127 1020 output 2;0 31 60 charger 1'}).order;
same(ask('result', {order: o1}), {ok: true, done: false});
r = box();
same(lines(r).filter(l => /^(set|timers)/.test(l)), [`set ${o1} output 2`, `timers ${o2} 1 127 1020 output 2;0 31 60 charger 1`]);
same(word(r, 'next'), '4');
yes(!/^(set|timers)/m.test(box({done: [[o1, 'under', 'floatV'], [o2, 'done', '']]})), 'handed out once');
same(ask('result', {order: o1}), {ok: true, done: true, code: 'under', ref: 'floatV'});
same(ask('result', {order: o2}).code, 'done');
ask('order', {do: 'set', id: 'output', value: 1});
s.clock.shift += 155000;
yes(!/^set/m.test(box()), 'an old change is dropped, not carried out later');
same(ask('order', {do: 'home', value: 'price=60\nset 9 output 1'}).code, 'range');
const o4 = ask('order', {do: 'home', value: 'price=60;ah=200;place=Lahore;lat=31.55'}).order;
yes(box().includes(`home ${o4} price=60;ah=200;place=Lahore;lat=31.55\n`));
const o3 = ask('order', {do: 'restore'}).order;
yes(box().includes(`restore ${o3}\n`));

// ---- somebody else holds the lock for long: nothing is lost
s.use.busy = true;
same(box({events: [[4, t0, 'start', '']]}), 'no busy\n');
same(ask('order', {do: 'copy'}).code, 'busy');
s.use.busy = false;
same(ask('state', {events: 0}).events.length, 2);

// ---- readings and days in the sheet, nothing twice
const at = i => Math.floor((t0 + 600) / 300) * 300 + i * 300, sample = i => [at(i), 1000 + i, 500, 480, 0, 80, 5, 53.2];
r = box({log: [0, 1, 2].map(sample), days: [day(20261226, 9100, 8000)]});
same(word(r, 'have'), String(at(2)));
r = box({log: [1, 2, 3].map(sample)});
same(word(r, 'have'), String(at(3)));
const sheet = k => s.state.sheets[k].rows;
same(sheet('Readings 2026-12').length, 5);
same(sheet('Readings 2026-12')[1].slice(0, 5), ['2026-12-27 10:10', 'A1B2C3', 1000, 500, 480]);
same(sheet('Days').length, 3, 'yesterday and today, each once');
same(sheet('Days')[1].slice(0, 4), ['2026-12-26', 'A1B2C3', 9.1, 8]);
same(sheet('Days')[2].slice(0, 4), ['2026-12-27', 'A1B2C3', 3, 1]);
const midnight = Date.UTC(2026, 11, 26, 19) / 1000;
a = ask('history', {from: midnight, to: midnight + 86400});
same([a.log.length, a.log[3], a.days.length, a.days[0].slice(0, 4)], [4, [at(3), 1003, 500, 480, 0, 80, 5, 53.2], 1, [20261227, 3000, 1000, 1500]]);
// rows of a box from version 3 on say for how much of the time the panels gave all they could
box({log: [4, 5, 6].map(i => sample(i).concat([100, 60, 0][i - 4]))});
same(sheet('Readings 2026-12')[5].slice(9), [at(4), 100]);
a = ask('history', {from: midnight, to: midnight + 86400});
same([a.log.length, a.log[3].length, a.log[4]], [7, 8, [at(4), 1004, 500, 480, 0, 80, 5, 53.2, 100]]);
same(ask('hours', {from: midnight}).hours, [[t0, 585, 134, 8, 292, 280, 0, 0, 0, 35, 35]]);
same(ask('hours', {from: at(5)}).hours[0].slice(0, 2), [t0, 168]);
same(ask('hours', {from: midnight, box: 'FFFFFF'}).code, 'unknown');
same(ask('diary', {from: 0}).events, [[1, t0 - 90000, 'start', ''], [2, t0 - 60, 'gridOff', '']]);
same(ask('diary', {from: t0 - 100}).events.length, 1);
a = ask('history', {from: midnight - 26 * 86400, to: midnight + 5 * 86400});
same([a.log.length, a.days.length], [0, 2]);
// a sheet made by version 1 of the script has one column less: it is added when the first reading comes, and the old rows stay readable
{
  const old = load({quiet: true, props: Object.assign({}, s.state.props), sheets: JSON.parse(JSON.stringify(s.state.sheets))}), k = 'Readings 2026-12';
  old.clock.shift = s.clock.shift;
  old.state.sheets[k].columns = 10;
  old.state.sheets[k].rows.forEach(r => { r.length = 10; });
  old.state.props['B:A1B2C3'] = JSON.stringify(Object.assign(JSON.parse(old.state.props['B:A1B2C3']), {seen: undefined}));
  same(old.post({action: 'history', token, box: 'A1B2C3', from: midnight, to: midnight + 86400}).log.length, 7);
  same(word(old.box({esp: 'A1B2C3', tok, state: state(), log: [sample(7).concat(50)]}), 'seen'), String(t0 - 60), 'counted from the events it has');
  same([old.state.sheets[k].columns, old.state.sheets[k].rows[0][10], old.state.sheets[k].rows[8].slice(9)], [11, 'Panels free %', [at(7), 50]]);
  same(old.post({action: 'hours', token, box: 'A1B2C3', from: midnight}).hours, [[t0, 669, 42, 3, 333, 320, 0, 0, 0, 40, 40]]);
}
same(ask('history', {from: 5, to: 1}).code, 'range');
box({log: [[at(3) + 40 * 86400, 1, 1, 1, 0, 1, 1, 1]]});
same(sheet('Readings 2026-12').length, 8, 'a clock that runs 40 days ahead is not believed');
s.clock.shift += 10 * 864e5;
for (let k = 0; k < 4; k++) box({log: Array.from({length: 600}, (_, i) => sample(k * 600 + i + 7))});  // days without internet, sent later
s.clock.shift += 61000;
same([word(box({log: Array.from({length: 60}, (_, i) => sample(i + 2407))}), 'next'), word(box(), 'next')], ['4', '60'], 'a box with more waiting is asked to hurry');
yes(sheet('Readings 2026-12').length > 1300 && sheet('Readings 2027-01').length > 1000 && sheet('Readings 2026-12').length + sheet('Readings 2027-01').length === 8 + 2460 + 1, 'over the turn of the year, and past the first 1000 rows');
for (const bad of [{log: 'x'}, {log: [[1, 2]]}, {log: [null]}, {days: [[1]]}, {events: 'x'}, {events: [[1, 2, 'gridOff\nset 1 output 1', '<b>']]}, {state: null}, {settings: {list: 5}}, {done: 7}]) yes(box(bad).startsWith('ok\n'), JSON.stringify(bad));
yes(!JSON.stringify(ask('state', {rev: 0, events: 0}).events).includes('\\n'));
const known = ask('state', {events: 0}).events.length, twice = {events: [[7, t0 + 999, 'low', '19'], [8, t0 + 999, 'set', 'app output 0 2']]};
box(twice);
box(twice);
same(ask('state', {events: 0}).events.length, known + 2, 'events sent again are written once');

// ---- e-mails
same(ask('mail'), {ok: true, on: {}, to: 'owner@example.com'});
const now = () => Math.floor((Date.now() + s.clock.shift) / 1000);
box({events: [[9, now(), 'gridOff', '']]});
same(s.state.mails.length, 0, 'only when switched on');
same(ask('mail', {set: {grid: true, low: 1, silent: 1, evil: 1}}).on, {grid: 1, low: 1, fault: 0, silent: 1, units: 0});
same(s.state.triggers.length, 1);
ask('mail', {set: {grid: 1, low: 1, silent: 1}});
same(s.state.triggers.length, 1);
box({events: [[10, now() + 1, 'gridOff', ''], [11, now() - 9000, 'gridOn', ''], [12, now(), 'warn', 'overload'], [13, now(), 'low', '18']]});
same(s.state.mails.map(m => m.subject), ['Ghar: the grid went off', 'Ghar: the battery is down to 18 %']);
yes(s.state.mails[0].text.includes('Battery: 83 %') && s.state.mails[0].text.includes('https://script.google.com'));
s.silence();
s.clock.shift += 31 * 60000;
s.silence();
s.silence();
same(s.state.mails.length, 3);
box();
same(s.state.mails[3].subject, 'Ghar: the box answers again');
for (let i = 0; i < 40; i++) box({events: [[20 + i, now() + i, 'gridOff', '']]});
same(s.state.mails.length, 20, 'never more than 20 a day');
ask('mail', {set: {}});
same(s.state.triggers.length, 0);

// ---- Google empties its cache, or somebody else holds the lock
Object.keys(s.state.cache).forEach(k => delete s.state.cache[k]);
same(ask('state', {rev: -1, events: -1}).state.live.loadW, 751);

// ---- passwords
const t2 = s.post({action: 'login', password: 'Solar-2026'}).token;
yes(t2 && t2 !== token);
same(ask('password', {old: 'wrong', password: 'New-pass-1'}).code, 'password');
same(ask('password', {old: 'Solar-2026', password: 'x'}).code, 'short');
same(ask('password', {old: 'Solar-2026', password: 'New-pass-1'}).ok, true);
same([s.post({action: 'list', token: t2}).code, ask('list').ok], ['login', true], 'other phones sign in again');
for (let i = 0; i < 8; i++) same(s.post({action: 'login', password: 'guess' + i}).code, 'password');
same(s.post({action: 'login', password: 'New-pass-1'}).code, 'wait');
s.clock.shift += 16 * 60000;
yes(s.post({action: 'login', password: 'New-pass-1'}).ok);
for (let i = 0; i < 30; i++) s.post({action: 'login', password: 'New-pass-1'});
same(ask('list').code, 'login', 'the oldest of more than 25 devices signs in again');

// ---- a box whose name looks like a number, watched the whole day
const s3 = load({quiet: true});
s3.clock.shift = s.clock.shift;
const k3 = s3.post({action: 'create', password: 'Solar-2026'}).token, c3 = s3.post({action: 'add', token: k3}).join, t3 = word(s3.box({esp: '305419', join: c3, state: state({id: '305419'})}), 'tok');
let count = 0;
for (const end = s3.clock.shift + 864e5; s3.clock.shift < end; s3.clock.shift += 4000) {
  const t = Math.floor((Date.now() + s3.clock.shift) / 1000), sample = t % 300 < 4 ? [[t - t % 300, 100, 100, 0, 0, 50, 5, 53]] : [];
  if (!s3.box({esp: '305419', tok: t3, state: state({id: '305419'}), log: sample}).startsWith('ok')) throw new Error('box');
  if (!s3.post({action: 'state', token: k3, box: '305419', rev: 0, events: 0}).ok) throw new Error('app');
  count += sample.length;
}
yes(s3.use.most < 20000, 'a day costs ' + s3.use.most + ' of the 50000 property calls Google allows');
const n3 = Math.floor((Date.now() + s3.clock.shift) / 1000);
yes(count > 280 && s3.post({action: 'history', token: k3, box: '305419', from: n3 - 86400, to: n3}).log.length >= count - 1, 'and its readings are found again');

// ---- a newer script pasted over the same data goes on, and a removed box is out
const s2 = load({quiet: true, props: s.state.props, sheets: s.state.sheets});
s2.clock.shift = s.clock.shift;
const k2 = s2.post({action: 'login', password: 'New-pass-1'}).token;
yes(s2.box({esp: 'A1B2C3', tok, state: state()}).startsWith('ok'));
same(s2.post({action: 'remove', token: k2, box: 'A1B2C3'}).ok, true);
same(s2.box({esp: 'A1B2C3', tok, state: state()}), 'no removed\n');
same(s2.post({action: 'list', token: k2}).boxes, []);
yes(s2.state.sheets.Days.rows.length > 2, 'its readings stay');

// ---- the owner has forgotten the password and deletes it by hand, see SETUP.md
same(s2.post({action: 'hello'}).ready, true);
delete s2.state.props.PW;
same([s2.post({action: 'hello'}).ready, s2.alive().ready], [false, false], 'seen at once');
same(s2.post({action: 'create', password: 'Another-1'}).ok, true);
same(s2.post({action: 'login', password: 'New-pass-1'}).code, 'password');
yes(s2.post({action: 'login', password: 'Another-1'}).ok && s2.post({action: 'list', token: k2}).ok, 'phones that are signed in stay signed in');
yes(s.page().includes('<title>EcoSafar Inverter</title>') && s.page().includes('google.script.run'));
console.log(`server: ${n} checks passed`);
