// ---------------------------------------------------------------- screens around the app, and the start
const TABS = [['now', 'Now', NOW, drawNow], ['energy', 'Energy', ENERGY, drawEnergy], ['set', 'Settings', SETTINGS, drawSettings], ['bell', 'Alerts', ALERTS, drawAlerts], ['more', 'More', MORE, drawMore],
  ['sun', 'Sun', SUN, drawSun, 1], ['batt', 'Battery', BATT, drawBatt, 1]];  // the last two have no button below: they open from the first page
const draw = () => { if (S.screen) return; const t = TABS.find(x => x[0] === S.tab); if (t && $('#page')) { t[3](); finder(); topColour(); if (runs && $('#sheet').open) drawRun(); } };

function showTab(id) {
  const fresh = S.tab !== id || !$('#nav') || !$('#page').firstChild;
  S.tab = id;
  S.screen = '';
  if (!$('#nav')) $('#app').innerHTML = dress(`<main id="page"></main><nav id="nav">${TABS.filter(t => !t[4]).map(([k, n]) => `<button data-do="tab:${k}">${ic(k)}<span>${n}</span></button>`).join('')}</nav>`);
  document.querySelectorAll('#nav button').forEach(b => { if (b.dataset.do === 'tab:' + (id === 'sun' || id === 'batt' ? 'now' : id)) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current'); });
  if (fresh) { $('#page').className = 'tab-' + id; $('#page').innerHTML = dress(TABS.find(x => x[0] === id)[2]()); scrollTo(0, 0); }
  draw();
  if (id === 'energy') loadHistory();
}

// No inverter yet: says what the box feels on its two wires.
function finder() {
  const s = S.state, body = $('.tab-now .body');
  if (!body) return;
  let box = $('#finder');
  if (!s || s.ever) { if (box) box.remove(); return; }
  if (!box) { box = document.createElement('section'); box.id = 'finder'; body.prepend(box); }
  const w = s.wires || {}, pins = w.pins || [32, 33], felt = c => ({n: ['bad', 'nothing felt'], h: ['bad', 'positive voltage'], r: ['bad', 'no voltage on it']})[c] || ['good', 'wire felt'];
  const board = w.a === 'h' || w.b === 'h';  // a MAX3232, or a wrong wire
  const why = !board && (w.a === 'r' || w.b === 'r') ? `Pin ${w.a === 'r' ? pins[0] : pins[1]} feels a wire, but no voltage on it. Is the inverter switched on? If it is, the resistor is probably in the wrong wire: take both wires off the ESP32, put the resistor into the other one, and connect that one first. If that one has no voltage either, put the resistor back into wire 1 and connect both.`
    : w.a === 'n' && w.b === 'n' ? 'No wire is felt. Is the inverter switched on? Check its plug, and the wires on the ESP32.'
    : !board && (w.a === 'n' || w.b === 'n') ? `Pin ${w.a === 'n' ? pins[1] : pins[0]} feels its wire, pin ${w.a === 'n' ? pins[0] : pins[1]} feels nothing. Connect that wire too. Is it connected already? Then it is loose, or the inverter is switched off.`
    : w.heard ? 'Something answers, but not in a language this box knows. Copy the report under "More" and send it to whoever helps you.'
    : board ? `Pin ${w.a === 'h' ? pins[0] : pins[1]} has a positive voltage. That is right only for a MAX3232 board. If the wire comes straight from the inverter, it is on the wrong contact of the plug: take it off.`
    : 'Both wires are felt, but the inverter does not answer. Is it switched on? Is the plug in the port marked RS232 or COM, and not in the one for the battery (BMS)?';
  paint(box, `<div class="panel"><h2>Looking for the inverter</h2><p>${why}</p><div class="wires">${[w.a, w.b].map((c, i) => `<div class="${felt(c)[0]}"><i></i><b>Pin ${pins[i]}</b><span>${felt(c)[1]}</span></div>`).join('')}</div><p class="dim">The box tries every language and both ways round, again and again. Nothing is changed in the inverter while it looks.</p></div>`);
}

// A page of its own, without the bar below: setup, signing in, searching.
function alone(screen, html) {
  S.screen = screen;
  $('#app').innerHTML = dress(`<main id="page" class="alone"></main><button class="tongue" data-do="lang">${ic('talk')}${urdu ? named('English') : 'اردو'}</button>`);
  paint($('#page'), html || '<div class="center"><span class="spin"></span></div>');
  topColour();
}

// ---------- first start: Wi-Fi and PIN ----------

function startSetup() {
  S.setup = {nets: null, ssid: '', other: false, text: '', done: null};
  alone('setup');
  drawSetup();
  scan();
}
async function scan() {
  for (let i = 0; i < 12 && S.screen === 'setup'; i++) {
    try {
      const r = await S.link.scan();
      if (!r.busy) { const seen = {}; S.setup.nets = r.list.filter(n => n[0] && !seen[n[0]] && (seen[n[0]] = 1)).sort((a, b) => b[1] - a[1]); return drawSetup(); }
    } catch (e) { S.setup.text = ANSWER.nobox; }
    await wait(1200);
  }
}
function drawSetup() {
  const u = S.setup, has = S.state && S.state.setup;
  if (u.done && Phone) return paint($('#page'), `<div class="center"><span class="badge big good">${ic('check')}</span><h1>The box is in your Wi-Fi</h1>${u.text ? `<p>${esc(u.text)}</p><button class="btn main" data-do="setupdone">Look again</button>` : '<p><span class="spin"></span> This phone goes back to your Wi-Fi and looks for the box there</p>'}</div>`);
  if (u.done) return paint($('#page'), `<div class="center"><span class="badge big good">${ic('check')}</span><h1>The box is in your Wi-Fi</h1><p>Put this phone back into the Wi-Fi <b>${esc(named(u.ssid))}</b>. Then open</p><p class="code">http://inverter.local</p><p>or, if that does not open, <b>${esc(named('http://' + u.done))}</b></p><p class="dim">Tip: in Chrome choose "Add to Home screen", then it opens like an app.</p><button class="btn main" data-do="setupdone">Go on</button></div>`);
  const keep = {pass: $('#s-pass') && $('#s-pass').value, pin: $('#s-pin') && $('#s-pin').value, name: $('#s-name') && $('#s-name').value};
  paint($('#page'), `<div class="center"><h1>${has ? 'Change the Wi-Fi' : 'Put the box into your Wi-Fi'}</h1><p>Choose your home Wi-Fi. The box needs 2.4 GHz.</p>
<div class="choices">${u.nets ? u.nets.map((n, i) => `<button role="radio" aria-checked="${!u.other && u.ssid === n[0]}" data-do="net:${i}"><span class="grow"><b>${esc(named(n[0]))}</b><small>${n[1] > -60 ? 'strong' : n[1] > -75 ? 'fair' : 'weak'}${n[2] ? '' : ', open'}</small></span>${ic('wifi')}</button>`).join('') + `<button role="radio" aria-checked="${u.other}" data-do="net:other"><span class="grow"><b>Another name</b></span></button>` : '<div class="empty"><span class="spin"></span> Looking for networks</div>'}</div>
${u.other ? `<label class="field"><span>Name of the Wi-Fi</span><input id="s-name" autocapitalize="none" autocomplete="off" maxlength="32"></label>` : ''}
<label class="field"><span>Wi-Fi password</span><input id="s-pass" type="text" autocapitalize="none" autocomplete="off" maxlength="63"></label>
<label class="field"><span>${has ? 'PIN of the box' : 'Choose a PIN for the box'}</span><input id="s-pin" type="text" inputmode="numeric" autocomplete="off" maxlength="12"><small>${has ? '' : '4 to 12 digits. It is asked before every change.'}</small></label>
${u.text ? `<div class="note ${u.busy ? '' : 'bad'}">${u.busy ? '<span class="spin"></span>' : ic('warn')}<div>${esc(u.text)}</div></div>` : ''}<button class="btn main" data-do="setupsave"${u.busy ? ' disabled' : ''}>Connect</button>${has ? '<button class="btn quiet" data-do="setupdone">Back</button>' : ''}</div>`);
  for (const k in keep) if (keep[k] && $('#s-' + k)) $('#s-' + k).value = keep[k];
}
async function saveSetup() {
  const u = S.setup, pin = $('#s-pin').value.trim();
  u.ssid = u.other ? $('#s-name').value.trim() : u.ssid;
  if (!u.ssid) { u.text = ANSWER.ssid; return drawSetup(); }
  u.busy = true;
  u.text = 'The box is joining ' + named(u.ssid);
  const pass = $('#s-pass').value;
  drawSetup();
  const r = await S.link.setup({ssid: u.ssid, pass}, pin);
  if (!r.ok) { u.busy = false; u.text = answer(r); return drawSetup(); }
  keepPin(pin, false);
  u.id = (S.state || {}).id || '';
  let away = 0;
  for (let i = 0; i < 20; i++) {
    await wait(2000);
    try {
      const s = await S.link.state();
      u.id = s.id;
      if (s.online && s.ip) { S.state = s; u.done = s.ip; drawSetup(); return Phone && backHome(); }
      away = 0;
    } catch (e) { if (++away > 5) break; }
  }
  if (Phone && away > 5) { u.done = '?'; u.text = ''; drawSetup(); return backHome(); }  // the box has changed over and taken its own Wi-Fi to another channel
  u.busy = false;
  u.text = away > 5 ? `This phone has lost the box, which is normal when it changes over. Go into the Wi-Fi ${named(u.ssid)} and open http://inverter.local` : `The box could not join ${named(u.ssid)}. Check the password and try again.`;
  drawSetup();
}

async function backHome() {  // the phone app lets go of the box's own Wi-Fi and finds the box in the home Wi-Fi
  const u = S.setup;
  u.text = '';
  drawSetup();
  if (u.done !== '?') keepPhone({ip: u.done, id: u.id});
  Phone.leaveBox();
  for (let i = 0; i < 10 && S.setup === u && S.screen === 'setup'; i++) {
    await wait(2000);
    const f = (await search()).find(b => !u.id || b.id === u.id) || (u.done !== '?' && await atHome(u.done) && {id: u.id, ip: u.done});
    if (f) { keepPhone({ip: f.ip, id: f.id}); return use(new Box('http://' + f.ip)); }
  }
  u.text = `The box does not answer yet. Is this phone in the Wi-Fi ${named(u.ssid)}?${u.done === '?' ? ' If the password was wrong, the box opens its own Wi-Fi again after a minute.' : ''}`;
  drawSetup();
}

// ---------- server: signing in ----------

async function startLogin(url) {
  alone('login');
  const h = await new Server(url, '', '').ask({action: 'hello'});
  S.login = {url, ready: h.ready, text: h.ok ? '' : answer(h)};
  drawLogin();
}
function drawLogin() {
  const l = S.login;
  paint($('#page'), `<form class="center" id="login"><h1>${l.ready === false ? 'Create your password' : 'Sign in'}</h1><p>${l.ready === false ? 'It protects your inverter on the internet. At least 8 characters. You need it once on every phone.' : 'The password of your EcoSafar Inverter server.'}</p>
<label class="field"><span>Password</span><input id="l-pw" type="password" autocomplete="${l.ready === false ? 'new-password' : 'current-password'}"></label>${l.ready === false ? '<label class="field"><span>Once more</span><input id="l-pw2" type="password" autocomplete="new-password"></label>' : ''}
${l.text ? `<div class="note bad">${ic('warn')}<div>${esc(l.text)}</div></div>` : ''}<button class="btn main"${l.busy ? ' disabled' : ''}>${l.ready === false ? 'Create' : 'Sign in'}</button>${Phone ? '<button type="button" class="btn quiet" data-do="find">Back</button>' : ''}</form>`);
}
async function sendLogin() {
  const l = S.login, pw = $('#l-pw').value, two = $('#l-pw2');
  if (two && two.value !== pw) { l.text = 'The two are not the same.'; return drawLogin(); }
  l.busy = true; l.text = '';
  drawLogin();
  const r = await new Server(l.url, '', '').ask({action: l.ready === false ? 'create' : 'login', password: pw});
  l.busy = false;
  if (!r.ok) { l.text = answer(r); return drawLogin(); }
  store.set('token', r.token);
  startServer(l.url, r.token);
}
async function startServer(url, token, tab) {
  const l = new Server(url, token, store.get('box', Phone ? phone().box || '' : ''));
  const r = await l.ask({action: 'list'});
  if (!r.ok) { if (r.code !== 'login') { S.link = l; S.boxes = []; showTab(tab || 'now'); run(); } return; }
  S.boxes = r.boxes;
  if (!r.boxes.some(b => b.id === l.box)) l.box = r.boxes.length ? r.boxes[0].id : '';
  if (!l.box) return noBoxes(l);
  if (Phone) keepPhone({server: url, token, box: l.box});
  store.set('box', l.box);
  use(l, tab);
}
function noBoxes(l) {
  S.link = l;
  alone('none', `<div class="center"><h1>Your server is ready</h1><p>Now connect the box to it. At home open <b>http://inverter.local</b>, go to <b>More</b>, <b>Connect to the server</b>, and paste this server's link and your password.</p><button class="btn main" data-do="again">Look again</button><button class="btn quiet" data-do="signout">Sign out</button></div>`);
}
function signOut(server) {  // also when the server does not know this phone any more
  store.set('token', null);
  if (!Phone) return startLogin(server.url);
  keepPhone({server: '', token: ''});
  startFind();
}

// ---------- the phone app: at home or away ----------

const phone = () => store.get('phone', {});
function keepPhone(o) {
  const p = Object.assign(phone(), o);
  store.set('phone', p);
  if (Phone) Phone.remember(JSON.stringify(Object.assign({alerts: alertsOn(), words: phoneWords()}, p)));
}
// What the phone says by itself in notifications and on the widget, in the language of the app. Watch.kt and Widget.kt put in {at}, {n} and the like.
function phoneWords() {
  const all = o => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, words(v)]));
  return {
    warn: all(WARN), fault: all(FAULT),
    say: all({
      gridOff: 'The grid went off at {at}', gridOn: 'The grid came back at {at}', low: 'The battery was down to {n} % at {at}', fault: 'Fault {n} at {at}: {what}', warn: '{what}, at {at}',
      lost: 'The inverter stopped answering at {at}', found: 'The inverter answers again since {at}', empty: 'The battery was empty: everything was off from {from} to {at}',
      dark: 'No light: the box was off from {from} to {at}', off: 'The box had no power from {from} to {at}', near: '{n} units from the grid, your limit is {m}', over: 'Over your limit: {n} units from the grid',
      silent: 'The box has been silent for {n} minutes. No power there, or no internet.', again: 'The box answers again.'
    }),
    tile: all({solar: 'Solar', home: 'Home', batt: 'Battery', charging: 'Charging', giving: 'In use', grid: 'Grid', on: 'On', off: 'Off', today: 'Today {n} units from the sun', old: 'Last seen {at}', mine: 'My inverter', again: 'Look again'}),
    hours: urdu ? Array.from({length: 24}, (_, h) => partOfDay(h % 12 || 12, h < 12 ? 'am' : 'pm')) : undefined  // the part of the day, said before the time
  };
}
// The widget on the home screen shows what the page has seen last.
let told = 0;
function tellPhone(now) {
  const s = S.state;
  if (!Phone || !S.link || S.link.kind === 'demo' || !s || !s.live || (!now && Date.now() - told < 60000)) return;
  told = Date.now();
  Phone.live(JSON.stringify({live: s.live, today: s.today, name: s.name, age: (s.age || 0) + (Date.now() - S.at) / 1000}));
}
document.addEventListener('visibilitychange', () => { if (document.hidden) tellPhone(true); });
async function atHome(ip) {  // is our box answering at this address?
  if (!ip) return null;
  const b = new Box('http://' + ip);
  try { const s = await b.get('/api/state', 2500); return s.id ? {link: b, state: s} : null; } catch (e) { return null; }
}
async function startPhone() {
  const p = phone();
  keepPhone({});
  alone('start');
  const h = p.ip && await atHome(p.ip);
  if (h && (!p.id || h.state.id === p.id)) return use(h.link);
  if (p.server && p.token) return startServer(p.server, p.token);
  if (p.ip) { const found = (await search()).find(b => b.id === p.id); if (found) return openBox(found); }
  startFind(p.id);
}
const search = async () => parse((await native('find', 4000)).text) || [];
const openBox = b => { keepPhone({ip: b.ip === '192.168.4.1' ? '' : b.ip, id: b.id}); use(new Box('http://' + b.ip)); };
// Goes on until a box answers: the phone may reach its Wi-Fi only after the app was opened. The box this phone knows is opened at once.
async function startFind(known) {
  const turn = S.finding = {}, here = () => S.finding === turn && S.screen === 'find';
  S.link = null;
  S.found = null;
  alone('find');
  drawFind();
  while (here()) {
    const setup = await atHome('192.168.4.1'), list = setup ? [{ip: '192.168.4.1', name: 'New box', id: setup.state.id}] : await search();
    if (!here()) return;
    const typing = document.activeElement.tagName === 'INPUT', mine = known && list.find(b => b.id === known);
    if (mine && !typing) return openBox(mine);
    if (list.length || !S.found) { S.found = list; if (typing) paint($('.choices'), foundList()); else drawFind(); }
    if (list.length) return;
    do await wait(3000); while (document.hidden && here());
  }
}
const foundList = () => S.found === null ? '<div class="empty"><span class="spin"></span> Looking in this Wi-Fi</div>' : S.found.length ? S.found.map((b, i) => `<button data-do="found:${i}"><span class="grow"><b>${esc(boxName(b.name))}</b><small>${esc(b.ip)}</small></span>${ic('next')}</button>`).join('') : '<div class="empty">No box in this Wi-Fi yet. Still looking.</div>';
function drawFind() {
  paint($('#page'), `<div class="center"><h1>Find your inverter</h1>
<div class="choices">${foundList()}</div>
${S.found && !S.found.length ? (Phone.canJoin() ? '<button class="btn main" data-do="newbox">Set up a new box</button>' : '<p class="dim">Is the box new? Then choose the Wi-Fi <b>EcoSafar-Inverter</b> on this phone, password <b>solar12345</b>, and come back here.</p><button class="btn" data-do="wifisettings">Open the Wi-Fi settings</button>') : ''}
${S.found ? '<button class="btn" data-do="find">Search again</button>' : ''}${S.found && !S.found.length ? `<label class="field"><span>Or type the address of the box</span><input id="addr" inputmode="decimal" autocomplete="off" placeholder="192.168.1.50" value="${esc(phone().ip || '')}"></label><button class="btn" data-do="byaddress">Open</button>` : ''}${Phone.hasUsb() ? '<button class="btn quiet" data-do="cable">Program a new ESP32 with this phone</button>' : ''}<hr><p>Not at home? Sign in to your server.</p><label class="field"><span>Link of the server</span><input id="srv" type="url" autocapitalize="none" value="${esc(store.get('serverurl', phone().server || ''))}" placeholder="https://script.google.com/…/exec"></label><button class="btn" data-do="away">Sign in</button><button class="btn quiet" data-do="demo">Try the app without an inverter</button></div>`);
}

// ---------- a new ESP32 on the phone's USB cable ----------

const CABLE = {
  look: ['Looking for the ESP32', ''], ask: ['Allow the app to use the USB device', 'Tap OK in the window that opened.'],
  boot: ['The ESP32 needs your help', '<b>Hold the BOOT button. Press RESET (RST, EN) once. Then let go of BOOT.</b> It goes on by itself.'],
  write: ['Writing the program', 'Leave the cable alone. This takes about a minute.']
};
const CABLEBAD = {
  none: 'This phone sees no ESP32. Is it a cable for data, and not only for charging? Try the other USB port of the board. Oppo, Realme, Vivo and OnePlus phones: switch on "OTG connection" in the settings.',
  permission: 'The app may not use the USB port. Try again and tap OK.',
  boot: 'The ESP32 does not answer. Try the other USB port of the board, or another cable.',
  chip: 'This is another kind of ESP32. This app has the program for the plain ESP32 and for the ESP32-S3.',
  write: 'The connection broke while writing. Plug the cable in again and try once more. Nothing is damaged.'
};
function startCable() {
  S.finding = null;
  S.cable = {step: '', percent: 0, bad: '', done: ''};
  alone('cable');
  drawCable();
}
window.cableSays = (step, percent) => { if (S.screen !== 'cable') return; Object.assign(S.cable, {step, percent}); drawCable(); };
function drawCable() {
  const c = S.cable, now = CABLE[c.step];
  if (c.done) return paint($('#page'), `<div class="center"><span class="badge big good">${ic('check')}</span><h1>The ESP32 is ready</h1><ol class="steps"><li>Pull the cable out of the phone.</li><li>Plug the ESP32 into a USB phone charger, still without any wire of the inverter. Wait 10 seconds.</li><li>Tap the button below and choose your home Wi-Fi.</li></ol><p>Your board is the <b>${c.done === 'esp32s3' ? 'ESP32-S3' : 'plain ESP32'}</b>. Its pins for the inverter are <b>GPIO ${c.done === 'esp32s3' ? '1 and 3' : '32 and 33'}</b>.</p><button class="btn main" data-do="${Phone.canJoin() ? 'newbox' : 'find'}">Set up the box</button><button class="btn quiet" data-do="find">Later</button></div>`);
  if (now) return paint($('#page'), `<div class="center"><h1>${now[0]}</h1>${c.step === 'write' ? `<p class="code">${c.percent} %</p><progress max="100" value="${c.percent}"></progress>` : '<p><span class="spin"></span></p>'}<p>${now[1]}</p></div>`);
  paint($('#page'), `<div class="center"><h1>Program a new ESP32</h1><ol class="steps"><li>No wire of the inverter may be on the ESP32.</li><li>Connect it to this phone: USB-C to USB-C, or with an OTG adapter.</li><li>Does it have two USB ports? Take the one marked <b>UART</b> or <b>COM</b>.</li></ol>
${c.bad ? `<div class="note bad">${ic('warn')}<div>${CABLEBAD[c.bad] || CABLEBAD.boot}</div></div>` : ''}<button class="btn main" data-do="program">${c.bad ? 'Try again' : 'Program it'}</button><button class="btn quiet" data-do="find">Back</button></div>`);
}
async function programCable() {
  const c = S.cable;
  Object.assign(c, {step: 'look', percent: 0, bad: ''});
  drawCable();
  const r = await native('program');
  Object.assign(c, {step: '', bad: r.status === 200 ? '' : r.text, done: r.status === 200 ? r.text : ''});
  if (S.cable === c && S.screen === 'cable') drawCable();
}

// While away the app looks now and then whether it is home again, and the other way round.
let lookedAt = 0;
async function changeOver(bad) {
  if (!Phone || !S.link || S.screen || S.busy || Date.now() - lookedAt < 25000 || $('#sheet').open) return;
  const p = phone(), was = S.link, ip = (S.state || {}).ip || p.ip;  // the server knows the box's newest address
  lookedAt = Date.now();
  if (was.far) {
    const h = await atHome(ip);
    if (h && h.state.id === was.box && S.link === was && !S.busy && !$('#sheet').open) { keepPhone({ip, id: was.box}); use(h.link, S.tab); }
  } else if (was.kind === 'box' && S.bad >= (bad || 3)) {
    const f = (await search()).find(b => b.id === p.id);
    if (f && 'http://' + f.ip !== S.link.base) { keepPhone({ip: f.ip}); use(new Box('http://' + f.ip), S.tab); }
    else if (p.server && p.token) startServer(p.server, p.token, S.tab);
  }
}

// ---------- PIN ----------

function keepPin(pin, always) { S.pin = pin; store.set('pin', always ? pin : null); }
function forgetPin() { S.pin = ''; store.set('pin', null); }
let pinAnswer = null;
function havePin() {
  if (S.link.far || S.pin) return Promise.resolve(true);
  return new Promise(r => {
    pinAnswer = r;
    const b = $('#pinbox');
    paint(b, `<form id="pinform"><h2>PIN of the box</h2>${S.link.kind === 'demo' ? '<p class="dim">In this demo it is 1234.</p>' : ''}<input class="big" id="pin" type="password" inputmode="numeric" maxlength="12" autocomplete="off" aria-label="PIN" required><label class="check"><input type="checkbox" id="pinkeep"${store.get('keeppin', true) ? ' checked' : ''}> Remember it on this phone</label><div class="two"><button type="button" class="btn" data-do="pinno">Cancel</button><button class="btn main">OK</button></div></form>`);
    $('#pin').value = '';
    b.showModal();
    $('#pin').focus();
  });
}
function pinDone(v) {
  const f = pinAnswer;
  pinAnswer = null;
  if (v) { const k = $('#pinkeep').checked; store.set('keeppin', k); keepPin($('#pin').value.trim(), k); }
  if ($('#pinbox').open) $('#pinbox').close();
  if (f) f(!!v);
}

async function noted(key, text) {  // the owner did something today: washed the panels, filled up water
  const e = await saveHome({[key]: Math.floor(nowS())});
  if (e) { if (e !== true) toast(e, false); return; }
  toast(text, true);
  draw();
}

// ---------- sheet and toast ----------

function openSheet() { const d = $('#sheet'); if (!d.open) d.showModal(); d.scrollTop = 0; }
let closedAt = 0;  // a sheet also closes by itself when it is done: a press of "back" at that moment must not leave the app
function closeSheet(byBack) { edit = tedit = formed = runs = null; if (!$('#sheet').open) return; $('#sheet').close(); if (byBack !== true) closedAt = Date.now(); }
let toastTimer = 0;
function toast(text, good) {
  const t = $('#toast');
  t.innerHTML = dress(`<div class="${good ? 'good' : 'bad'}">${ic(good ? 'check' : 'warn')}<span>${esc(text)}</span></div>`);
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { t.innerHTML = ''; }, good ? 3200 : 7000);
}

function changeLang(to) {
  store.set('lang', to || (urdu ? 'en' : 'ur'));
  speak(chosenLang());
  ['#sheet', '#pinbox'].forEach(s => { $(s)._html = null; });
  if (Phone) keepPhone({});  // the notifications speak it too
  const again = {setup: drawSetup, login: drawLogin, find: drawFind, cable: drawCable}[S.screen];
  if (S.screen === 'none') noBoxes(S.link); else if (S.screen) { alone(S.screen); if (again) again(); } else { $('#app').innerHTML = ''; showTab(S.tab); }
}

// ---------- every button ----------

const DO = {
  lang: changeLang, tab: showTab, close: closeSheet, open: openSetting, flip, save: saveSetting, choose: v => editTo(+v),
  nudge: n => { const x = setting(edit.id), l = numbersOf(x), at = nearest(l, edit.v); editTo(l[Math.max(0, Math.min(l.length - 1, at + +n))]); },
  timer: openTimer, tsave: () => { const t = tedit, l = readTimers(), n = {on: t.on, days: t.days, minute: minutesOf('#t-time'), id: t.id, v: +$('#t-v').value}; if (t.at < 0) l.push(n); else l[t.at] = n; sendTimers(l, e => { if (tedit) { tedit.text = e; drawTimer(); } }); },
  tdrop: () => { const l = readTimers(); l.splice(tedit.at, 1); sendTimers(l, e => { if (tedit) { tedit.text = e; drawTimer(); } }); },
  tday: i => { tedit.minute = minutesOf('#t-time'); tedit.v = +$('#t-v').value; tedit.days ^= 1 << +i; drawTimer(); },
  timeron: i => { const l = readTimers(); l[+i].on = !l[+i].on; sendTimers(l, e => toast(e, false)); },
  peak: () => { edit = null; tedit = {peak: true}; drawPeak(); openSheet(); },
  peaksave: () => { const a = minutesOf('#p-from'), b = minutesOf('#p-to'); sendTimers(readTimers().concat([{on: 1, days: 127, minute: a, id: 'output', v: 2}, {on: 1, days: 127, minute: b, id: 'output', v: 1}]), e => { if (tedit) { tedit.text = e; drawPeak(); } }); },
  restore: () => openForm('Put the saved settings back?', '<p>Every setting that is different now goes back to the saved value. The home may move between grid and battery while this runs. It takes about a minute.</p>', [], 'Yes, put them back', async () => {
    if (!(await havePin())) return true;
    const r = await S.link.copy('restore');
    if (r.code === 'pin') forgetPin();
    if (!r.ok) return answer(r);
    formNote('Putting the settings back');
    for (let i = 0; i < 60; i++) { await wait(2000); await tick(); if (!S.state || S.state.restore !== 'busy') break; }
    const left = String((S.state || {}).restore || '').split(' ').slice(1);
    await freshSettings();
    draw();
    if (left.length) return 'Not taken by the inverter: ' + left.map(nameOf).join(', ') + '. The rest is back.';
    toast('The settings are back', true);
  }),
  keep: () => openForm('Save a new copy?', '<p>It replaces the copy from before with the settings as they are now.</p>', [], 'Save', async () => {
    if (!(await havePin())) return true;
    const r = await S.link.copy('save');
    if (r.code === 'pin') forgetPin();
    if (!r.ok) return answer(r);
    await freshSettings();
    draw();
    toast('Saved', true);
  }),
  span: v => { S.span = v; if (v === 'month') S.month = new Date(S.day.getFullYear(), S.day.getMonth(), 1); drawEnergy(); loadHistory(); },
  step: n => { if (S.span === 'month') S.month = new Date(S.month.getFullYear(), S.month.getMonth() + +n, 1); else S.day = addDays(S.day, +n); drawEnergy(); loadHistory(); },
  pick: k => { S.day = dayOf(+k); S.span = 'day'; drawEnergy(); loadHistory(); }, table: () => { S.table = !S.table; drawEnergy(); },
  kind: k => { S.kind = k; drawAlerts(); }, pinno: () => pinDone(false),
  run: openRun, sunday: i => { S.sunDay = +i; S.pickedS = null; drawSun(); }, suntable: () => { S.sunTable = !S.sunTable; drawSun(); },
  washed: () => noted('washed', 'Noted. After a few sunny days you see what it brought.'), water: () => noted('water', 'Noted. The app reminds you in two months.'), share: shareMonth,
  net: i => { const u = S.setup; u.other = i === 'other'; u.ssid = u.other ? '' : u.nets[+i][0]; u.text = ''; drawSetup(); }, setupsave: saveSetup, setupdone: () => { S.screen = ''; if (Phone && S.setup.done) return startPhone(); showTab('now'); },
  signout: () => { closeSheet(); const l = S.link; l.ask({action: 'logout'}); signOut(l); }, again: () => startServer(S.link.url, S.link.token),
  usebox: id => { store.set('box', id); if (Phone) keepPhone({box: id}); use(new Server(S.link.url, S.link.token, id)); }, boxes: () => { if (S.boxes && S.boxes.length > 1) showTab('more'); },
  unlink: async () => { const e = await configure({server: '', join: ''}, 'Disconnected'); if (e) return e !== true && formNote(e, 'bad'); if (Phone) keepPhone({server: '', token: ''}); closeSheet(); },
  mailon: async k => { S.mail[k] = !S.mail[k]; paint($('#mailrows'), mailRows()); const r = await S.link.ask({action: 'mail', set: S.mail}); if (!r.ok) toast(answer(r), false); },
  notify: k => { const a = alertsOn(); a[k] = a[k] ? 0 : 1; store.set('alerts', a); keepPhone({}); if (a[k]) Phone.askNotify(); drawMore(); }, widget: () => Phone.pinWidget(),
  copytext: () => { const t = $('#reporttext').value; if (Phone) return Phone.share(t); if (copyText(t)) toast('Copied', true); else $('#reporttext').select(); },
  script: () => { if (script === null) return toast('One moment, then tap again', false); if (script && copyText(script)) toast('Copied. Now paste it at script.google.com', true); else toast('This browser does not copy. The script is also in the file EcoInverter.gs.', false); },
  find: () => { closeSheet(); startFind(); }, found: i => openBox(S.found[+i]),
  newbox: async () => {
    toast('Choose EcoSafar-Inverter in the window that opens', true);
    const r = await native('joinBox');
    if (r.status !== 200) return toast('The Wi-Fi of the box was not found. Is the box switched on and near?', false);
    const h = await atHome('192.168.4.1');
    if (h) { $('#toast').innerHTML = ''; use(h.link); } else toast(ANSWER.nobox, false);
  },
  cable: startCable, program: programCable,
  byaddress: async () => {
    const ip = $('#addr').value.trim().replace(/^https?:\/\//, '').replace(/\/.*/, ''), h = /^[\d.:]+$/.test(ip) && await atHome(ip);
    if (!h) return toast('No box answers at this address. Is this phone in the same Wi-Fi?', false);
    keepPhone({ip, id: h.state.id});
    use(h.link);
  },
  wifisettings: () => Phone.wifiSettings(), away: () => { const u = $('#srv').value.trim(); if (!/^https:\/\/script\.google\.com\/.+\/exec$/.test(u)) return toast(ANSWER.address, false); store.set('serverurl', u); startLogin(u); }, demo: () => use(new Demo())
};
document.addEventListener('click', e => {
  const b = e.target.closest('[data-do]');
  if (!b) { if (e.target.id === 'sheet') closeSheet(); return; }
  if (b.disabled) return;
  const [name, arg] = b.dataset.do.split(/:(.*)/);
  if (FORMS[name]) FORMS[name](); else if (DO[name]) DO[name](arg);
});
document.addEventListener('keydown', e => { if ((e.key === 'Enter' || e.key === ' ') && e.target.matches && e.target.matches('g[data-do]')) { e.preventDefault(); DO.pick(e.target.dataset.do.split(':')[1]); } });
document.addEventListener('submit', e => { e.preventDefault(); if (e.target.id === 'pinform') pinDone(true); else if (e.target.id === 'login') sendLogin(); else if (e.target.id === 'form') submitForm(e); });
document.addEventListener('input', e => {
  const t = e.target;
  if (t.id === 'query') { S.query = t.value; drawSettings(); }
  if (t.id === 'r-w' || t.id === 'r-min') { runs = {w: +$('#r-w').value, min: +$('#r-min').value}; store.set('own', runs); drawRun(); }
  if (t.id === 'slide') { t.style.setProperty('--f', t.value / Math.max(1, t.max) * 100 + '%'); edit.v = numbersOf(setting(edit.id))[+t.value]; edit.sure = false; edit.result = null; drawDial(); }
  if (t.id === 'time') { edit.v = minutesOf('#time'); edit.sure = false; drawDial(); }
  if (t.id === 't-id') { tedit.minute = minutesOf('#t-time'); tedit.id = t.value; tedit.v = (setting(t.value) || {}).v; drawTimer(); }
});
document.addEventListener('change', e => { if (e.target.id === 'slide' || e.target.id === 'time') drawEditor(); });
// while the finger is on the slider only the numbers change, not the slider itself
function drawDial() {
  const o = $('.dial output'), x = setting(edit.id), b = $('[data-do=save]');
  if (o) o.innerHTML = dress(big(said(edit.id, edit.v)[1]));
  const same = ok(x.v) && Math.abs(edit.v - x.v) < .001;
  b.disabled = same;
  b.classList.remove('sure');
  b.innerHTML = dress(same ? 'No change' : 'Save');
}

// ---------- keeping up to date ----------

async function freshSettings() {
  try {
    if (S.link.far) { S.state = await S.link.state(); S.at = Date.now(); }
    S.settings = await S.link.settings();
    S.events = await S.link.events();
  } catch (e) { return; }
}
let ticking = false;
async function tick() {
  if (ticking || !S.link) return;
  ticking = true;
  const l = S.link;
  try {
    const s = await l.state();
    if (S.link !== l) return;
    S.state = s;
    S.at = Date.now();
    S.bad = 0;
    tellPhone();
    if (l.far && S.boxes && !S.boxes.length) { const r = await l.ask({action: 'list'}); if (r.ok) S.boxes = r.boxes; }  // it was without internet at first
    if (s.setup === false && l.kind === 'box') { if (S.screen !== 'setup') { S.screen = 'setup'; startSetup(); } return; }
    if (!S.settings || S.settings.rev !== s.rev || (s.linked && !S.settings.list.length)) {
      const n = await l.settings();
      if (S.link !== l) return;  // another box by now
      S.settings = n;
    }
    if (S.sawEvents !== s.events) {
      const n = await l.events();
      if (S.link !== l) return;
      S.events = n;
      S.sawEvents = s.events;
    }
    if (Phone && l.kind !== 'demo' && S.events && S.events.length) Phone.saw(Math.max(...S.events.map(e => e[1])));  // no notification for what is on the screen. Said at every look: the app does not listen while it is not on the screen
  } catch (e) {
    if (S.link === l) S.bad++;
  } finally {
    ticking = false;
  }
  if (S.link === l && !(edit && S.busy)) draw();
}
let running = 0;
async function run() {
  const mine = ++running;
  while (mine === running) {
    if (!document.hidden && S.link && !S.busy && S.screen !== 'setup') {
      await tick();
      if (S.tab === 'energy' && !S.screen) loadHistory();
      if (!S.screen && S.bad < 1) { loadPast(); loadSky(); }
      changeOver();
    }
    await wait(S.link ? (S.bad > 2 ? 5000 : S.link.every) : 1000);
  }
}
function use(link, tab) {  // tab: stays there when only the way to the box has changed
  S.link = link;
  S.state = S.settings = S.events = null;
  S.log = [];
  S.days = [];
  S.bad = 0;
  S.sawEvents = -1;
  S.historyFor = '';
  S.pin = store.get('pin', '') || '';
  if (Phone && link.kind !== 'demo') setTimeout(() => {
    if (S.link !== link || !S.state || S.screen) return;
    if (link.kind === 'box') keepPhone({id: S.state.id, ip: link.base.slice(7)});
    if (!store.get('asked')) { store.set('asked', 1); Phone.askNotify(); }
  }, 8000);
  showTab(location.hash === '#bell' ? 'bell' : tab || 'now');  // #bell: from a notification
  if (location.hash) history.replaceState(null, '', location.pathname);
  run();
}
document.addEventListener('visibilitychange', async () => {
  if (document.hidden) return;
  await tick();
  lookedAt = 0;  // the phone may have come home, or left
  changeOver(1);
});
addEventListener('resize', () => { if (!S.screen && $('.plot')) { document.querySelectorAll('.plot').forEach(p => { p._html = ''; }); draw(); } });
// The phone's clock and signs on top are dark on a light page, and on the sky by day.
let topIs = null;
function topColour() {
  if (!Phone) return;
  const h = $('#hero'), sky = h && innerWidth < 860 && h.getBoundingClientRect().bottom > 30;
  const light = sky ? h.classList.contains('day') : !matchMedia('(prefers-color-scheme:dark)').matches;
  if (light !== topIs) Phone.bars(topIs = light);
}
addEventListener('scroll', topColour, {passive: true});
// The back button of the phone: true when the app used it.
window.goBack = () => { if ($('#pinbox').open) { pinDone(false); return true; } if ($('#sheet').open) { closeSheet(true); return true; } if (Date.now() - closedAt < 900) return true; if (S.screen === 'cable') { if (!S.cable.step) startFind(); return true; } if (!S.screen && S.tab !== 'now' && $('#nav')) { showTab('now'); return true; } return false; };

document.addEventListener('DOMContentLoaded', () => {
  speak(chosenLang());
  const box = document.createElement('dialog');
  box.id = 'pinbox';
  document.body.append(box);
  box.addEventListener('cancel', e => { e.preventDefault(); pinDone(false); });
  $('#sheet').addEventListener('close', () => { edit = tedit = formed = runs = null; });
  if (window.DEMO || /[?&]demo/.test(location.search)) return use(new Demo());
  if (Phone) return startPhone();
  if (window.google && window.google.script) { const t = store.get('token', ''); return t ? startServer('', t) : startLogin(''); }
  use(new Box(''));
});
