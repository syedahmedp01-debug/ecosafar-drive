// Opens every page, form and message of the app in Urdu and lists what has no Urdu yet (app/js/22-urdu.js).
// usage: node urdu_test.js [folder for pictures]     needs the page that build.py writes for the phone app
const {chromium} = require('playwright'), fs = require('fs'), http = require('http'), path = require('path');
const shots = process.argv[2], PAGE = path.join(__dirname, '../android/app/src/main/assets/index.html');
let good = 0, bad = 0;
const check = (ok, what) => { ok ? good++ : bad++; if (!ok) console.log('  FAIL  ' + what); return ok; };

(async () => {
  const html = fs.readFileSync(PAGE), server = http.createServer((q, r) => { r.setHeader('Content-Type', 'text/html; charset=utf-8'); r.end(html); }).listen(0);
  const url = `http://127.0.0.1:${server.address().port}/?demo`, browser = await chromium.launch(), errors = [];
  const open = async (at, options) => {
    const p = await (await browser.newContext(Object.assign({viewport: {width: 390, height: 844}, timezoneId: 'Asia/Karachi', locale: 'ur-PK'}, options))).newPage();
    p.on('pageerror', e => errors.push(e.message));
    await p.clock.install({time: new Date(at)});
    await p.goto(url);
    await p.clock.runFor(4000);
    await p.waitForFunction('KNOW && !thinking', null, {timeout: 60000});
    return p;
  };
  const left = async (p, where) => { const m = await p.evaluate(() => { const l = [...urdu.missing]; urdu.missing.clear(); return l; }); check(!m.length, `${where}: no Urdu for ${m.map(x => JSON.stringify(x)).join(', ')}`); await order(p, where); };
  // in a line from right to left a number still stands on the left of its unit, a sign on the left of its number, and a text in a chart begins on the right
  const order = async (p, where) => { const bad = await p.evaluate(() => {
    const out = new Set(), walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), r = document.createRange(), at = (n, i) => { r.setStart(n, i); r.setEnd(n, i + 1); return r.getBoundingClientRect(); };
    for (let n; (n = walk.nextNode());) {
      const chart = n.parentElement.closest('svg');
      if (!/\S/.test(n.data) || !chart && !n.parentElement.offsetParent || /^(SCRIPT|STYLE|OPTION)$/.test(n.parentElement.tagName)) continue;
      const plain = n.data.replace(/[\u2066-\u2069]/g, '').trim();
      for (const m of n.data.matchAll(/([+-]?)(\d[\d.,]*)\s?(kWh?|W|VA|V|Ah|A|[GM]?Hz|%|°C|°|mΩ)(?![A-Za-z])/g)) {
        const digit = at(n, m.index + m[1].length), unit = at(n, m.index + m[0].length - 1), sign = m[1] && at(n, m.index);
        if (digit.width && Math.abs(digit.top - unit.top) < 9 && digit.left > unit.left || sign && sign.left > digit.left) out.add(m[0] + ' in: ' + plain);
      }
      if (chart && /[\u0600-\u06ff]/.test(plain)) { const a = n.data.search(/[^\u2066-\u2069\s]/), b = n.data.replace(/[\u2066-\u2069\s]+$/, '').length - 1; if (at(n, a).left < at(n, b).left) out.add('chart: ' + plain); }
    }
    return [...out];
  }); check(!bad.length, `${where}: wrong order in ${bad.join(' | ')}`); };
  const shot = async (p, name) => { if (shots) { const h = await p.evaluate(() => document.documentElement.scrollHeight); await p.setViewportSize({width: 390, height: Math.max(844, Math.min(4000, h))}); await p.clock.runFor(700); await new Promise(r => setTimeout(r, 250)); await p.screenshot({path: path.join(shots, `urdu-${name}.png`)}); await p.setViewportSize({width: 390, height: 844}); } };

  // the tables of the app, whole
  const p = await open('2026-12-28T06:20:00Z');
  check(await p.evaluate(() => document.documentElement.lang + document.documentElement.dir) === 'urrtl', 'a phone in Urdu opens the app in Urdu, from right to left');
  await p.evaluate(() => {
    urdu.missing.clear();
    const say = t => t && dress(esc(t));
    GROUPS.forEach(g => g.slice(1).forEach(say));
    for (const id in SET) { const m = SET[id]; [m.n, m.h, m.act, m.off].forEach(say); for (const v in m.o || {}) m.o[v].forEach(say); }
    [ANSWER, WARN, FAULT, MODE, NET, KINDS].forEach(o => Object.values(o).forEach(say));
    Object.values(CABLE).concat(Object.values(CABLEBAD)).flat().forEach(t => dress(t));
    LOADS.forEach(x => say(x[0]));
    WAYS.concat(WEEK, ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']).forEach(say);
  });
  await left(p, 'the tables');
  check(await p.evaluate(() => TABS.filter(t => !t[4]).every(t => /[\u0600-\u06ff]/.test(words(t[1])))), 'the buttons below');

  // numbers, times and money
  const say = await p.evaluate(() => ['7:30 pm', '9:00 am to 11:00 am', '10:00 am to 1:00 pm', '20 Dec 11:00 pm to 21 Dec 1:05 am', '12 am', 'noon', '2 h 5 min', '1 h', '45 min', '14.2 units', '10 to 14 units', 'Rs 1,200', 'Mon 21 Dec', 'December 2026', '1.25 kW', '90 to 280 V', '-12.3 A', '3 days', '1 month', 'SUB → SBU', '30 A → 40 A', 'Solar first, then grid (SUB)', 'No grid for 1 h', 'Yes, on the battery', '7:00 pm for 1 h'].map(t => [t, words(t).replace(/[\u2066-\u2069]/g, '').replace(/\u00a0/g, ' ')]));
  const want = {'7:30 pm': 'شام 7:30', '9:00 am to 11:00 am': 'صبح 9:00 سے 11:00 تک', '10:00 am to 1:00 pm': 'صبح 10:00 سے دوپہر 1:00 تک', '20 Dec 11:00 pm to 21 Dec 1:05 am': '20 دسمبر رات 11:00 سے 21 دسمبر رات 1:05 تک', '12 am': 'رات 12', noon: 'دوپہر 12', '2 h 5 min': '2 گھنٹے 5 منٹ', '1 h': '1 گھنٹہ', '45 min': '45 منٹ',
    '14.2 units': '14.2 یونٹ', '10 to 14 units': '10 سے 14 یونٹ', 'Rs 1,200': '1,200 روپے', 'Mon 21 Dec': 'پیر 21 دسمبر', 'December 2026': 'دسمبر 2026', '1.25 kW': '1.25 kW', '90 to 280 V': '90 سے 280 V', '-12.3 A': '-12.3 A', '3 days': '3 دن', '1 month': '1 مہینہ', 'SUB → SBU': 'SUB سے SBU', '30 A → 40 A': '30 A سے 40 A',
    'Solar first, then grid (SUB)': 'پہلے سولر، پھر واپڈا (SUB)', 'No grid for 1 h': '1 گھنٹہ لائٹ بند رہی', 'Yes, on the battery': 'ہاں، بیٹری پر', '7:00 pm for 1 h': 'شام 7:00، 1 گھنٹے کے لیے'};
  for (const [t, u] of say) check(u === want[t], `${t}: ${u}`);
  check(await p.evaluate(() => dress('<b>' + esc(named('Home <1> & "Sun"')) + '</b>')).then(t => t.replace(/[\u2066-\u2069]/g, '')) === '<b>Home &lt;1&gt; &amp; &quot;Sun&quot;</b>', 'names from outside stay as they are, and harmless');
  await left(p, 'numbers');

  // every page, at different hours of the day
  const walk = async (p, at) => {
    await shot(p, 'now' + at);
    await left(p, 'now' + at);
    for (const id of ['sun', 'batt', 'energy', 'set', 'bell', 'more']) {
      await p.evaluate(x => showTab(x), id);
      await p.clock.runFor(1500);
      await shot(p, id + at);
      await left(p, id + at);
    }
    for (const [name, f] of [['tomorrow', () => { showTab('sun'); DO.sunday(1); }], ['later', () => { DO.sunday(3); DO.suntable(); }], ['month', () => { showTab('energy'); DO.span('month'); }], ['tables', () => { DO.table(); DO.span('day'); DO.step(-1); }], ['run', () => { showTab('now'); openRun(); }]]) {
      await p.evaluate(f);
      await p.clock.runFor(1500);
      await shot(p, name + at);
      await left(p, name + at);
    }
    await p.evaluate(() => { [...document.querySelectorAll('.plot')].forEach(b => b._show && b._show(null)); closeSheet(); });
  };
  await walk(p, '');

  // the finger on every chart
  for (const [tab, plots] of [['sun', ['#s-plot']], ['batt', ['#b-plot', '#b-dplot']], ['energy', ['#p1', '#p2']], ['bell', ['#darkplot']]]) {
    await p.evaluate(x => { showTab(x); if (x === 'energy') DO.step(1); }, tab);
    await p.clock.runFor(1500);
    for (const s of plots) for (const part of [.2, .5, .8]) { const b = await p.locator(s).boundingBox(); if (b) await p.locator(s).dispatchEvent('pointerdown', {clientX: b.x + b.width * part, clientY: b.y + 60, pointerType: 'touch'}); }
    await left(p, 'touched charts of ' + tab);
  }

  // every setting, open
  const ids = await p.evaluate(() => { showTab('set'); return S.settings.list.map(x => x.id); });
  for (const id of ids) await p.evaluate(id => { openSetting(id); if (edit.v != null && setting(id).k !== 'a') editTo(numbersOf ? edit.v : 0); edit.sure = true; edit.result = {ok: true, text: ANSWER.done}; drawEditor(); closeSheet(); }, id);
  await left(p, 'settings, opened');
  await p.evaluate(() => { ['new', 0].forEach(i => { openTimer(i); tedit.text = 'There is room for 10 timers. Delete one first.'; tedit.days = 21; drawTimer(); }); DO.peak(); closeSheet(); S.settings.timers = '1 31 1020 maxCharge 40;0 96 60 second 1;1 0 60 charger 3;1 5 720 maxGridCharge 30'; drawSettings(); S.query = 'فلوٹ'; drawSettings(); });
  check((await p.textContent('#groups')).includes('فلوٹ'), 'a setting is found by its Urdu name');
  await p.evaluate(() => { S.query = 'xyz'; drawSettings(); S.query = ''; drawSettings(); });
  await left(p, 'timers and search');

  // the forms
  for (const f of ['name', 'newpin', 'prefs', 'server', 'update', 'serverpw', 'report']) { await p.evaluate(f => { FORMS[f](); }, f); await p.clock.runFor(500); await shot(p, 'form-' + f); await p.evaluate(() => closeSheet()); }
  await p.evaluate(() => { DO.restore(); DO.keep(); closeSheet(); havePin(); pinDone(false); });
  await left(p, 'forms');

  // what happened, of every kind
  await p.evaluate(() => {
    const t = Math.floor(Date.now() / 1000) - 7200, all = [[0, 'start', ''], [t, 'gridOff', ''], [t + 1, 'gridOn', ''], [t + 2, 'gridOn', ''], [t + 3, 'gridOff', ''], [t, 'low', '20'], [t, 'warn', 'hot'], [t, 'warn', 'something'], [t, 'fault', '7'], [t, 'fault', '99'], [t, 'lost', ''], [t, 'found', ''], [t, 'start', 'crash'], [t, 'start', 'weak'], [t, 'start', 'update'],
      [t, 'off', `${t - 4000} ${t} battery`], [t, 'off', `${t - 90000} ${t} grid`], [t, 'off', `${t - 400} ${t} power`], [t, 'nonet', `${t - 4000} ${t} grid`], [t, 'nonet', `${t - 4000} ${t} wifi`], [t, 'nonet', `${t - 4000} ${t} net`], [t, 'full', ''], [t, 'units', '190 200'], [t, 'units', '210 200'], [t, 'use', `${t - 9000} 150 60.0 2900 46.00 20.0 45.80 12.0 48.00 20.0 15 80.0 90 40`], [t, 'use', `${t - 9000} 150 160.0 7900 44.00 20.0 43.80 12.0 48.00 20.0 15 160.0 90 0`],
      [t, 'timer', 'output 2 refused'], ...['app', 'net', 'timer', 'screen', 'copy'].map(w => [t, 'set', w + ' output 1 2']), [t, 'set', 'app maxCharge 30 40'], [t, 'set', 'app factory 0 1'], [t, 'set', 'app secondFrom 0 5'], [t, 'strange', 'x y']];
    S.events = all.map((e, i) => [i + 1, ...e]);
    showTab('bell');
  });
  await shot(p, 'events');
  check(await p.evaluate(() => { const m = [...urdu.missing]; urdu.missing.clear(); return m; }).then(m => m.length === 0 || m.join()) === true, 'every kind of event');

  // the first page in every mood
  const moods = await p.evaluate(() => {
    const l = S.state.live, out = new Set();
    showTab('now');
    for (const mode of ['B', 'L', 'Y', 'F']) for (const solar of [0, 900]) for (const batt of [-600, 0, 700]) for (const grid of [0, 800, -500]) for (const volt of [0, 230]) { Object.assign(l, {solarW: solar, battW: batt, gridW: grid, gridV: volt}); S.state.mode = mode; S.at = Date.now(); drawNow(); out.add($('#story').textContent); }
    S.state.fault = 7; S.state.warn = ['hot', 'battLow', 'x'];
    drawNow();
    S.at = Date.now() - 400000; drawNow(); S.bad = 5; drawNow(); S.state.linked = false; drawNow(); S.bad = 0; drawNow();
    const real = S.link;
    S.link = Object.assign(Object.create(Object.getPrototypeOf(real)), real, {kind: 'server', far: true});
    [0, 5].forEach(b => { S.bad = b; S.state.linked = true; [1000, 100000, 500000].forEach(a => { S.at = Date.now() - a; drawNow(); }); });
    S.boxes = [{id: 'DEMO01', name: 'My inverter', seen: 20}, {id: 'B', name: 'Ali Shop', seen: 60}, {id: 'C', name: 'Farm', seen: 90000}];
    S.bad = 0; showTab('more');
    PAST.old = 'server'; showTab('batt'); PAST.old = 'box'; showTab('sun'); showTab('batt'); PAST.old = '';
    S.link = real;
    return [...out];
  });
  await left(p, 'moods');
  if (shots) fs.writeFileSync(path.join(shots, 'urdu-moods.txt'), moods.join('\n'));

  // can it run now, in every situation; the battery and the sun without knowing much
  await p.evaluate(() => {
    const l = S.state.live;
    showTab('now');
    openRun();
    for (const out of [0, 1, 2]) for (const volt of [0, 230]) for (const solar of [0, 600, 3500]) for (const load of [300, 5500]) { setting('output').v = out; Object.assign(l, {solarW: solar, gridV: volt, loadW: load, battW: -200}); S.at = Date.now(); drawRun(); }
    S.at = 0; drawRun(); closeSheet();
  });
  await left(p, 'can I run it');
  await p.evaluate(() => {
    S.at = Date.now();
    const keep = KNOW, k = Object.assign({}, KNOW), show = o => { KNOW = Object.assign({}, k, o); ['sun', 'batt', 'bell', 'now'].forEach(showTab); };
    S.events = null;
    show({health: null, z: null}); show({health: null, uses: []}); show({guess: true});
    if (k.sun) { show({sun: Object.assign({}, k.sun, {learned: false, hours: 12})}); [[0, 20, 12], [180, 25, 10], [270, 3, 10], [95, 20, 60]].forEach(([az, tilt, sure]) => show({sun: Object.assign({}, k.sun, {learned: true, az, tilt, sure})})); }
    show({dust: null}); show({dust: {loss: .02, gain: .1, at: nowS() - 86400 * 20, rain: 0}}); show({dust: {loss: .09, gain: 0, at: nowS() - 86400 * 20, rain: 0}}); show({dust: {loss: .3, gain: 0, at: nowS() - 86400 * 20, rain: 0}}); show({shade: [[15, 17, .3]]});
    show({sun: null}); show({lat: null}); KNOW = null; ['sun', 'batt'].forEach(showTab); KNOW = keep;
    [30, 150, 230].forEach(limit => { S.settings.home = S.settings.home.replace(/limit=\d+/, 'limit=' + limit); showTab('energy'); });
    S.settings.home = ''; ['energy', 'more', 'sun', 'batt', 'now'].forEach(showTab);
  });
  await left(p, 'pages that know little');

  // more, with everything that can go wrong
  await p.evaluate(() => {
    S.settings.home = 'price=60;place=Lahore;lat=31.56;lon=74.35;az=90;kw=4.6;ah=220;limit=200';
    const n = S.state.net, m = S.state.memory;
    ['ok', 'waiting', 'connect', 'notserver', 'removed', 'code', 'address', 'busy', 'trouble', 'other'].forEach(state => { S.state.net = {on: true, state, ago: 300}; showTab('more'); });
    S.state.net = {on: false}; [-50, -65, -80].forEach(r => { S.state.rssi = r; drawMore(); }); S.state.wifi = ''; S.state.memory = {days: 20, every: 300, since: 0}; drawMore();
    S.state.net = n; S.state.memory = m;
    S.mail = {}; openForm('E-mail alerts', `<p>Your server writes to <b>${named('a@b.pk')}</b> within a minute or two. At most 20 a day.</p>`, [], '', null, mailRows());
    openForm('Add a box', `<p>At the other inverter open the app on the box, then <b>More, Connect to the server</b>, with the same link and password. Or give this code to whoever sets it up. It works once, for one day.</p>`, [], '', null);
    ['One moment', 'Sending the new version. Do not switch the box off.', 'The box is calling the server', 'Putting the settings back'].forEach(t => formNote(t)); closeSheet();
    for (const c of ['under', 'over']) toast(answer({code: c, ref: 'floatV'}), false);
    toast(nameOf('output') + ': ' + ANSWER.done, true); toast(nameOf('output') + ': on', true); toast(nameOf('battType') + ': ' + answer({code: 'refused', id: 'bulkV'}), false); toast(answer({code: 'refused', id: 'outMode'}), false); toast(answer({code: 'x9'}), false);
    toast('Not taken by the inverter: ' + ['output', 'charger', 'maxCharge'].map(nameOf).join(', ') + '. The rest is back.', false);
    ['Timers saved', 'Saved', 'The settings are back', 'Noted. After a few sunny days you see what it brought.', 'Noted. The app reminds you in two months.', 'Copied', 'Copied. Paste it wherever you like.', 'Copied. Now paste it at script.google.com', 'One moment, then tap again', 'This browser does not copy.', 'This browser does not copy. The script is also in the file EcoInverter.gs.', 'Choose EcoSafar-Inverter in the window that opens',
      'The Wi-Fi of the box was not found. Is the box switched on and near?', 'No box answers at this address. Is this phone in the same Wi-Fi?', 'Updated. The box restarts.', 'Choose the file first.', 'The password is changed', 'Disconnected', 'Connected to your server', 'The box could not reach the server yet. Does your Wi-Fi have internet? The box goes on trying.', 'No answer from this link. Is the script deployed with access for "Anyone"?', 'This is a demo.', 'Enter a name.', 'The two are not the same.', 'The PIN is changed'].forEach(t => toast(t, true));
  });
  await left(p, 'more and the messages');
  const month = await p.evaluate(async () => { S.span = 'month'; showTab('energy'); await wait(0); drawEnergy(); let t = ''; navigator.share = o => { t = o.text; return Promise.resolve(); }; shareMonth(); return t; });
  check(/میرا انورٹر، دسمبر 2026/.test(month) && !/[A-Za-z]{3}/.test(month), 'the month to share: ' + month);
  if (shots) fs.writeFileSync(path.join(shots, 'urdu-month.txt'), month);
  await left(p, 'the month to share');

  // the screens of the start, with a stand-in for the phone app
  await p.evaluate(() => {
    const s = S.state, wires = (a, b, heard) => { S.state = Object.assign({}, s, {ever: false, wires: {pins: [1, 3], a, b, heard}}); showTab('now'); };
    S.tab = 'more';
    [['n', 'n'], ['r', 'l'], ['l', 'r'], ['n', 'l'], ['l', 'n'], ['h', 'l'], ['l', 'h'], ['l', 'l'], ['l', 'l', true]].forEach(w => wires(...w));
    S.state = s;
  });
  await left(p, 'looking for the inverter');
  await p.evaluate(() => {
    window.__phone = 1;
    S.setup = {nets: null, ssid: '', other: false, text: '', done: null}; alone('setup'); drawSetup();
    Object.assign(S.setup, {nets: [['Home', -48, true], ['Ali & Sons', -70, false], ['Neighbour', -80, true]], other: true, text: 'The box is joining ' + named('Ali & Sons')}); drawSetup();
    [`This phone has lost the box, which is normal when it changes over. Go into the Wi-Fi ${named('Home')} and open http://inverter.local`, `The box could not join ${named('Home')}. Check the password and try again.`, `The box does not answer yet. Is this phone in the Wi-Fi ${named('Home')}? If the password was wrong, the box opens its own Wi-Fi again after a minute.`].forEach(t => { S.setup.text = t; drawSetup(); });
    S.state = Object.assign({}, S.state, {setup: false}); drawSetup(); S.setup.done = '192.168.1.77'; S.setup.ssid = 'Home'; drawSetup();
    S.login = {ready: false, text: ANSWER.password}; alone('login'); drawLogin(); S.login.ready = true; drawLogin();
    noBoxes(S.link);
  });
  await shot(p, 'noboxes');
  await left(p, 'the start');

  // one touch to English and back
  await p.evaluate(() => { S.state = null; S.screen = ''; showTab('more'); });
  await p.clock.runFor(3000);
  await p.click('[data-do="lang"]');
  check(await p.textContent('#nav button') === 'Now' && await p.evaluate(() => document.documentElement.dir) === 'ltr', 'one touch to English');
  await p.click('[data-do="lang"]');
  check((await p.textContent('#nav button')).trim() === 'ابھی', 'and back');
  await p.close();

  // other hours: evening on the battery, night
  for (const [at, name] of [['2026-12-28T14:30:00Z', '-evening'], ['2026-12-28T20:30:00Z', '-night']]) { const q = await open(at, {colorScheme: 'dark'}); await walk(q, name); await q.close(); }

  // a phone in English is asked once
  const e = await open('2026-12-28T06:20:00Z', {locale: 'en-US'});
  check(await e.isVisible('#ask [data-do="lang:ur"]') && await e.textContent('#nav button') === 'Now', 'a phone in English opens in English and offers Urdu');
  await e.click('#ask [data-do="lang:ur"]');
  check((await e.textContent('#nav button')).trim() === 'ابھی' && !await e.isVisible('#ask .btn'), 'chosen: Urdu, and it does not ask again');
  await e.reload();
  await e.clock.runFor(1000);
  check((await e.textContent('#nav button')).trim() === 'ابھی', 'it stays Urdu');

  check(!errors.length, 'no script errors: ' + errors.join(' | '));
  console.log(`${good} of ${good + bad} checks passed`);
  await browser.close();
  server.close();
  process.exit(bad ? 1 : 0);
})().catch(e => { console.log('  FAIL  ' + e.stack); process.exit(1); });
