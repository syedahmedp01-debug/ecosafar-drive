// ---------------------------------------------------------------- page: more
const MORE = () => `<header class="title"><h1>More</h1></header><div class="cols" id="more"></div>`;
const NET = {off: 'Not set up', waiting: 'Connecting', ok: 'Connected', connect: 'The box has no internet at the moment', notserver: 'The link does not lead to the server. In Google, "Who has access" must be "Anyone".', removed: 'This box was removed on the server. Connect it again.', code: 'The code was already used. Connect again.', address: 'The link is wrong.', busy: 'The server is busy, the box tries again', trouble: 'Google reports a problem with the server, the box tries again'};
const line = (icon, name, sub, act, end) => `<${act ? `button data-do="${act}"` : 'div'} class="row"><span class="badge">${ic(icon)}</span><span class="grow"><b>${esc(name)}</b>${sub ? `<small>${esc(sub)}</small>` : ''}</span>${end || (act ? ic('next') : '')}</${act ? 'button' : 'div'}>`;

function drawMore() {
  const box = $('#more'), s = S.state || {}, i = s.inverter || {}, far = S.link.far, demo = S.link.kind === 'demo';
  if (!box) return;
  const net = s.net || {}, bars = !ok(s.rssi) || !s.rssi ? '' : s.rssi > -60 ? 'strong signal' : s.rssi > -72 ? 'fair signal' : 'weak signal, move the box nearer to the router';
  const near = `<section class="panel list"><div class="grouphead"><h2>The box</h2></div>${line('tag', boxName(s.name), 'Name', 'name')}${line('wifi', s.wifi ? named(s.wifi) : 'No Wi-Fi yet', 'Wi-Fi' + (bars ? ', ' + bars : ''), 'wifi')}${line('key', 'PIN', 'Asked before every change', 'newpin')}${line('chip', 'Version ' + (s.fw || '?'), wentBack() ? `The box went back from version ${Phone.firmware()} by itself. Try again?` : canUpdate() ? 'Version ' + Phone.firmware() + ' is ready' : 'Update the box', 'update')}${s.memory ? line('down', 'Its own memory: ' + (s.memory.days > 60 ? 'about ' + Math.round(s.memory.days / 30) + ' months' : s.memory.days + ' days'), `A reading every ${s.memory.every < 90 ? 'minute' : Math.round(s.memory.every / 60) + ' minutes'}, also without internet` + (s.memory.since > 1e9 ? '. The oldest: ' + small(new Date(s.memory.since * 1000)) : '')) : ''}</section>`;
  const away = far
    ? `<section class="panel list"><div class="grouphead"><h2>Through the internet</h2></div>${(S.boxes || []).map(b => line('home', boxName(b.name), b.id === S.link.box ? 'shown now' : b.seen < 200 ? 'online' : 'last seen ' + ago(b.seen) + ' ago', b.id === S.link.box ? '' : 'usebox:' + b.id)).join('')}${line('plus', 'Add a box', 'Makes a code for another inverter', 'addbox')}${line('mail', 'E-mail alerts', 'Grid off, low battery, faults', 'mail')}${line('key', 'Server password', 'Change it', 'serverpw')}${line('close', 'Sign out', '', 'signout')}</section>`
    : `<section class="panel list"><div class="grouphead"><h2>Away from home</h2><p>${net.on ? 'Your readings go to your own Google account. Open the server link or this app from anywhere.' : 'Connect the box to your own free Google server, to see and control the inverter from anywhere.'}</p></div>${line('cloud', net.on ? (NET[net.state] || 'Problem: ' + named(net.state)) : 'Connect to the server', net.on ? (net.state === 'ok' ? 'last message ' + ago(net.ago) + ' ago' : 'tap to look at it') : 'about 10 minutes, once', 'server')}</section>`;
  const phone = Phone ? `<section class="panel list"><div class="grouphead"><h2>Notifications</h2><p>This phone looks about every 15 minutes, also when the app is closed</p></div>${[['gridOff', 'Grid goes off or comes back'], ['low', 'Battery is low'], ['fault', 'Faults and warnings'], ['lost', 'Inverter or box is silent'], ['units', 'Grid units near your limit']].map(([k, n]) => `<div class="row"><span class="grow"><b>${n}</b></span><button class="switch" role="switch" aria-checked="${!!alertsOn()[k]}" aria-label="${n}" data-do="notify:${k}"><i></i></button></div>`).join('')}${Phone.canPin() ? line('home', 'Numbers on the home screen', 'Puts a widget there: sun, home, battery and grid', 'widget') : ''}</section>` : '';
  const info = [['Model', named(i.model)], ['Serial number', named(i.serial)], ['Firmware', named(i.firmware)], ['Rated power', ok(i.ratedW) ? watt(i.ratedW) : ''], ['Battery', i.battNominal ? i.battNominal + ' V' : ''], ['Speaks', named(s.talks)], ['Solar so far', ok(i.solarTotal) ? i.solarTotal.toLocaleString('en-PK') + ' units' : ''], ['Used so far', ok(i.loadTotal) ? i.loadTotal.toLocaleString('en-PK') + ' units' : '']].filter(x => x[1]);
  const tongue = `<section class="panel list">${line('talk', urdu ? named('English') : 'اردو', urdu ? 'Show the app in English' : 'Show the app in Urdu', 'lang')}</section>`;
  paint(box, tongue + (demo ? `<section class="panel"><h2>This is a demo</h2><p class="dim">The numbers are made up. Try everything: the PIN is 1234.</p></section>` : '') + (far ? away : near + away) + phone
    + `<section class="panel list"><div class="grouphead"><h2>For your home</h2></div>${line('sun', home('place') ? named(home('place')) : 'Town not set', 'For the sun forecast', 'prefs')}${line('energy', home('kw') ? trim(home('kw'), 2) + ' kW of panels' : 'Size of the panels not set', home('az') == null ? 'The app finds out which way they face' : 'They face ' + wayOf(home('az')), 'prefs')}${line('batt', home('ah') ? home('ah') + ' Ah' : 'Battery size not set', 'For its health, and how long it lasts', 'prefs')}${line('tag', rupees(home('price') || 0) + ' a unit', 'Electricity price, for the savings', 'prefs')}${line('bell', home('limit') ? home('limit') + ' units a month' : 'No limit of units', 'Alert before the grid units pass it', 'prefs')}${far ? '' : line('bell', (s.low || 20) + ' %', 'Battery alert below', 'prefs')}</section>`
    + (info.length ? `<section class="panel"><h2>The inverter</h2><dl>${info.map(([k, v]) => `<div><dt>${k}</dt><dd>${esc(v)}</dd></div>`).join('')}</dl></section>` : '')
    + (far || demo ? '' : `<section class="panel list"><div class="grouphead"><h2>If something is wrong</h2></div>${line('copy', 'Copy the report', 'Everything the inverter said last, to send to whoever helps you', 'report')}</section>`)
    + (Phone ? `<section class="panel list">${line('search', 'Use another box', 'Search again, or sign in to a server', 'find')}</section>` : ''));
}
const newer = (a, b) => { const x = String(a).split('.').map(Number), y = String(b).split('.').map(Number); return x[0] > y[0] || (x[0] === y[0] && (x[1] || 0) > (y[1] || 0)); };
// the phone app carries the program for both kinds of board
const canUpdate = () => { const s = S.state || {}; return !!Phone && !!s.fw && ['esp32', 'esp32s3'].includes(s.chip || 'esp32') && newer(Phone.firmware(), s.fw); };
// It was sent and the box has started again, but with the version from before: the new one did not run there, or the power went too early
const wentBack = () => { const t = store.get('tried', {}), s = S.state || {}, ago = (Date.now() - t.at) / 1000; return canUpdate() && t.id === s.id && t.v === Phone.firmware() && ago > 60 && s.up < ago; };
const GOES_BACK = 'Leave it switched on for three minutes: if the new version does not run, it goes back to the old one by itself.';
const alertsOn = () => Object.assign({gridOff: 1, low: 1, fault: 1, lost: 1, units: 1}, store.get('alerts', {}));

// ---------- small forms in the sheet ----------

let formed = null;
// fields: [id, label, type, value, note]; done gets the values and returns an error text, or nothing when it worked
function openForm(title, text, fields, button, done, extra) {
  edit = tedit = null;
  formed = {title, text, fields, button, done, extra, error: '', busy: false};
  drawForm();
  openSheet();
}
function drawForm() {
  const f = formed;
  paint($('#sheet'), `<div class="sheethead"><h2 class="grow">${esc(f.title)}</h2><button class="round" data-do="close" aria-label="Close">${ic('close')}</button></div>${f.text ? `<div class="words">${f.text}</div>` : ''}
<form id="form">${f.fields.map(([id, label, type, value, note, list]) => `<label class="field"><span>${esc(label)}</span>${type === 'select' ? `<select id="f-${id}">${list.map(([v, n]) => `<option value="${esc(v)}"${String(v) === String(value) ? ' selected' : ''}>${esc(n)}</option>`).join('')}</select>` : `<input id="f-${id}" name="${id}" type="${type === 'pin' ? 'password' : type}" value="${esc(value == null ? '' : value)}"${type === 'pin' ? ' inputmode="numeric" maxlength="12"' : ''} ${type === 'number' ? ' inputmode="decimal" step="any"' : ''} autocomplete="${type === 'password' ? 'current-password' : 'off'}" autocapitalize="none">`}${note ? `<small>${esc(note)}</small>` : ''}</label>`).join('')}
<div id="f-note"></div>${f.button ? `<button class="btn main">${esc(f.button)}</button>` : ''}</form>${f.extra || ''}`);
}
function formNote(text, kind) { paint($('#f-note'), text ? `<div class="note ${kind || ''}">${kind === 'bad' ? ic('warn') : kind === 'good' ? ic('check') : '<span class="spin"></span>'}<div>${esc(text)}</div></div>` : ''); }
async function submitForm(e) {
  e.preventDefault();
  if (!formed || formed.busy || !formed.done) return;
  const mine = formed, v = {};
  mine.fields.forEach(([id]) => { v[id] = $('#f-' + id).value.trim(); });
  mine.busy = true;
  formNote('One moment');
  const error = await mine.done(v);
  mine.busy = false;
  if (formed !== mine) return;
  if (error) formNote(error === true ? '' : error, 'bad'); else closeSheet();
}
async function configure(o, said) {
  if (!(await havePin())) return true;
  const r = await S.link.config(o);
  if (r.code === 'pin') forgetPin();
  if (!r.ok) return answer(r);
  toast(said, true);
  tick();
}

const FORMS = {
  name: () => openForm('Name', '', [['name', 'Name of this inverter', 'text', (S.state || {}).name]], 'Save', v => v.name ? configure({name: v.name.slice(0, 40)}, 'Saved') : 'Enter a name.'),
  newpin: () => openForm('New PIN', '', [['a', 'New PIN, 4 to 12 digits', 'pin'], ['b', 'Once more', 'pin']], 'Change PIN', async v => {
    if (!/^\d{4,12}$/.test(v.a)) return ANSWER.badpin;
    if (v.a !== v.b) return 'The two are not the same.';
    const e = await configure({newpin: v.a}, 'The PIN is changed');
    if (!e) keepPin(v.a, store.get('pin') != null);
    return e;
  }),
  prefs: () => openForm('For your home', '<p>The box keeps this, so every phone of the family knows it.</p>', [
    ['place', 'Nearest town', 'select', home('place') || '', 'For the sun forecast. Only the place of this town goes to the weather service.', [['', 'Choose']].concat(CITIES.map(c => [c[0], named(c[0])]))],
    ['kw', 'All solar panels together, in watt', 'number', home('kw') ? Math.round(home('kw') * 1000) : '', '8 panels of 575 W are 4600.'],
    ['az', 'They face', 'select', home('az') == null ? '' : home('az'), 'Not sure? The app finds it out from your readings.', [['', 'Not sure'], ...WAYS.map((w, i) => [i * 45, w[0].toUpperCase() + w.slice(1)])]],
    ['ah', 'Battery size in Ah', 'number', home('ah') || '', 'Printed on the battery. Several in one row count once, a second row beside it counts double.'],
    ['price', 'Price of a unit in rupees', 'number', home('price') || '', 'Look at your bill: the average with taxes.'],
    ['limit', 'Alert before so many units from the grid in a month', 'number', home('limit') || '', 'For example 200, where the price goes up. Empty: no alert.'],
    ['bill', 'Day of the month when the meter is read', 'number', home('bill') || '', 'It stands on the bill. 1 to 28.']]
    .concat(S.link.far ? [] : [['low', 'Battery alert below, in percent', 'number', (S.state || {}).low || 20]]), 'Save', async v => {
    const n = (x, a, b) => { const y = parseFloat(x); return ok(y) && y > 0 ? Math.max(a, Math.min(b, y)) : null; }, c = CITIES.find(x => x[0] === v.place), low = Math.round(parseFloat(v.low));
    const kw = n(v.kw, 0, 60000), e = await saveHome({place: v.place, lat: c ? c[1] : null, lon: c ? c[2] : null, kw: kw && +(kw < 60 ? kw : kw / 1000).toFixed(2), az: v.az === '' ? null : v.az === '0' ? 360 : +v.az, ah: n(v.ah, 5, 3000), price: n(v.price, 0, 1000), limit: n(v.limit, 1, 9999), bill: n(v.bill, 1, 28)});
    if (e) return e;
    if (!S.link.far && ok(low) && low !== (S.state || {}).low) { const x = await configure({low: Math.max(0, Math.min(90, low))}, 'Saved'); if (x) return x; }
    toast('Saved', true);
    loadSky();
    draw();
  }),
  server: () => {
    const net = (S.state || {}).net || {};
    script = null;
    serverScript().then(t => { script = t; }, () => { script = ''; });
    openForm('Your server', net.on ? `<p>${esc(NET[net.state] || named(net.state))}</p>` : `<p>Free, in your own Google account. You do this once.</p><ol class="steps">
<li>${matchMedia('(pointer:coarse)').matches ? 'It is easiest on a computer in the same Wi-Fi: open <b>http://inverter.local</b> there, then this page.<br>' : ''}<button type="button" class="btn" data-do="script">${ic('copy')} Copy the script</button></li>
<li><a href="https://script.google.com" target="_blank" rel="noopener">${named('script.google.com')}</a>: sign in, and choose <b>New project</b>. Delete what is written there, paste the script, and save it.</li>
<li>Choose <b>Deploy</b>, <b>New deployment</b>, and with the gear <b>Web app</b>. Execute as: <b>Me</b>. Who has access: <b>Anyone</b>. Then <b>Deploy</b>.</li>
<li>Google asks for your permission and warns, as it does for every private script. This one is yours: <b>Advanced</b>, <b>Go to</b> the project, <b>Allow</b>.</li>
<li>Copy the web app link, paste it here, and choose a password.</li></ol>`, [['url', 'Link of the server', 'url', store.get('serverurl', ''), 'It begins with https://script.google.com and ends in /exec'], ['pw', 'Server password', 'password', '', 'New server? Then this becomes its password. At least 8 characters.']], net.on ? 'Connect again' : 'Connect', joinServer,
      net.on ? `<button class="btn quiet" data-do="script">Copy the server's script, to renew it</button><button class="btn quiet" data-do="unlink">Disconnect from the server</button>` : '');
  },
  wifi: () => { closeSheet(); S.screen = 'setup'; startSetup(); },
  update: () => {
    if (Phone && Phone.firmware()) {
      const v = Phone.firmware(), can = canUpdate();
      return openForm('Update the box', `<p>${can ? `Version ${esc(v)} is in this app. The box restarts and is back in half a minute. ${GOES_BACK}` : `The box has the newest version this app knows (${esc((S.state || {}).fw)}).`}</p>`, [], can ? 'Update to ' + v : '', async () => {
        if (!(await havePin())) return true;
        formNote('Sending the new version. Do not switch the box off.');
        const r = parse((await native('sendFirmware', S.link.base, S.pin, (S.state || {}).chip || 'esp32')).text) || {ok: false, code: 'nobox'};
        if (r.code === 'pin') forgetPin();
        if (!r.ok) return answer(r);
        store.set('tried', {id: (S.state || {}).id, v, at: Date.now()});
        toast('Updated. The box restarts.', true);
      });
    }
    openForm('Update the box', `<p>Choose the file <b>${named(`EcoInverter-${(S.state || {}).chip === 'esp32s3' ? 'S3-' : ''}update.bin`)}</b>. The box restarts and is back in half a minute. ${GOES_BACK}</p>`, [['file', 'File', 'file']], 'Update', async () => {
      const f = $('#f-file').files[0];
      if (!f) return 'Choose the file first.';
      if (!(await havePin())) return true;
      const r = await S.link.update(f);
      if (r.code === 'pin') forgetPin();
      if (!r.ok) return answer(r);
      toast('Updated. The box restarts.', true);
    });
  },
  addbox: async () => {
    openForm('Add a box', '<p>One moment</p>', [], '', null);
    const r = await S.link.ask({action: 'add'});
    openForm('Add a box', r.ok ? `<p>At the other inverter open the app on the box, then <b>More, Connect to the server</b>, with the same link and password. Or give this code to whoever sets it up. It works once, for one day.</p><p class="code">${esc(named(r.join))}</p>` : `<p>${esc(answer(r))}</p>`, [], '', null);
  },
  mail: async () => {
    openForm('E-mail alerts', '<p>One moment</p>', [], '', null);
    const r = await S.link.ask({action: 'mail'}), on = r.on || {};
    if (!r.ok) return openForm('E-mail alerts', `<p>${esc(answer(r))}</p>`, [], '', null);
    S.mail = on;
    openForm('E-mail alerts', `<p>Your server writes to <b>${esc(named(r.to))}</b> within a minute or two. At most 20 a day.</p>`, [], '', null, `<div class="list" id="mailrows">${mailRows()}</div>`);
  },
  serverpw: () => openForm('Server password', '', [['old', 'Password now', 'password'], ['a', 'New password, at least 8 characters', 'password'], ['b', 'Once more', 'password']], 'Change password', async v => {
    if (v.a !== v.b) return 'The two are not the same.';
    const r = await S.link.ask({action: 'password', old: v.old, password: v.a});
    if (!r.ok) return answer(r);
    toast('The password is changed', true);
  }),
  report: async () => {
    openForm('Report', '<p>Collecting</p>', [], '', null);
    let text = '';
    try { text = JSON.stringify(await S.link.report(), null, 1); } catch (e) { return openForm('Report', `<p>${ANSWER.nobox}</p>`, [], '', null); }
    openForm('Report', '<p>It holds the replies of the inverter and the state of the wires. No password and no PIN is in it.</p>', [], '', null, `<textarea id="reporttext" readonly rows="10">${esc(named(text))}</textarea><button class="btn main" data-do="copytext">Copy</button>`);
  }
};
const mailRows = () => [['grid', 'Grid goes off or comes back'], ['low', 'Battery is low'], ['fault', 'Faults and warnings'], ['silent', 'Box silent for 30 minutes']].map(([k, n]) => `<div class="row"><span class="grow"><b>${n}</b></span><button class="switch" role="switch" aria-checked="${!!S.mail[k]}" aria-label="${n}" data-do="mailon:${k}"><i></i></button></div>`).join('');

const SCRIPT = %%SCRIPT%%;
let script = null;  // ready to be copied: a browser copies only at the very moment of the tap
async function serverScript() {  // for the owner's Google account, with this very page inside
  const html = await (await fetch(location.pathname)).text();
  let page = JSON.stringify(html);
  if (window.CompressionStream) {
    const z = new Uint8Array(await new Response(new Blob([html]).stream().pipeThrough(new CompressionStream('gzip'))).arrayBuffer()), rows = [];
    for (let i = 0; i < z.length; i += 750) rows.push(btoa(String.fromCharCode(...z.subarray(i, i + 750))));
    page = `'${rows.join("' +\n  '")}'`;
  }
  return SCRIPT.replace("const PAGE = '';", () => `const PAGE = ${page};`);
}
function copyText(text) {
  if (Phone) { Phone.copy(text); return true; }
  const t = document.createElement('textarea');  // the old way: the box's page has no https, and browsers keep the new one for that
  t.value = text;
  t.className = 'offscreen';
  ($('#sheet').open ? $('#sheet') : document.body).append(t);
  t.select();
  t.setSelectionRange(0, text.length);
  const did = document.execCommand('copy');
  t.remove();
  return did;
}
async function serverHello(url, password) {  // signs in, or sets the first password; returns {token} or {error}
  if (!/^https:\/\/script\.google\.com\/.+\/exec$/.test(url)) return {error: ANSWER.address};
  const s = new Server(url, '', ''), h = await s.ask({action: 'hello'});
  if (!h.ok) return {error: h.code === 'noserver' ? 'No answer from this link. Is the script deployed with access for "Anyone"?' : answer(h)};
  if (!h.ready && password.length < 8) return {error: ANSWER.short};
  const r = await s.ask({action: h.ready ? 'login' : 'create', password});
  return r.ok ? {token: r.token} : {error: answer(r)};
}
async function joinServer(v) {
  if (S.link.kind === 'demo') return 'This is a demo.';
  const h = await serverHello(v.url, v.pw);
  if (h.error) return h.error;
  store.set('serverurl', v.url);
  const s = new Server(v.url, h.token, ''), a = await s.ask({action: 'add'});
  if (!a.ok) return answer(a);
  if (!(await havePin())) return true;
  const r = await S.link.config({server: v.url, join: a.join});
  if (r.code === 'pin') forgetPin();
  if (!r.ok) return answer(r);
  if (Phone) keepPhone({server: v.url, token: h.token, box: S.state.id});  // now: the box may take a while, and this phone may leave home meanwhile
  formNote('The box is calling the server');
  for (let i = 0; i < 24; i++) {
    await wait(2500);
    try { S.state = await S.link.state(); } catch (e) { continue; }
    const n = S.state.net || {};
    if (n.state === 'ok') {
      toast('Connected to your server', true);
      draw();
      return;
    }
    if (n.on && !['waiting', 'connect', 'busy', 'trouble'].includes(n.state)) return NET[n.state] || named(n.state);
  }
  return 'The box could not reach the server yet. Does your Wi-Fi have internet? The box goes on trying.';
}
