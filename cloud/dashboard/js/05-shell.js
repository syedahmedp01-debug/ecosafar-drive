// ------------------------------------------------------------------ sign in
function loginView(hasPw, err) {
  const creating = hasPw === false;
  $('#root').innerHTML =
    '<div class="login"><div class="login-card"><div class="brandrow"><img src="' + LOGO + '" alt=""><div><div class="wordmark" style="font-size:34px"><span class="e">Eco</span><span class="s">Safar</span></div>' +
    '<div class="muted sm-t" style="margin-top:4px">Fleet control, owner only</div></div></div>' +
    (hasPw == null ? loading() :
      '<h2>' + (creating ? 'Create the owner password' : 'Owner password') + '</h2>' +
      '<p>' + (creating ? 'Set once, it cannot be changed. 8+ characters. Write it down somewhere safe.' : 'The same password as the EcoSafar Admin app.') + '</p>' +
      '<form id="lf"><label class="f"><span>' + (creating ? 'New owner password' : 'Password') + '</span><input id="pw1" type="password" autocomplete="current-password"></label>' +
      (creating ? '<label class="f"><span>Repeat password</span><input id="pw2" type="password"></label>' : '') +
      '<label class="chk"><input id="rem" type="checkbox"' + (S.remember ? ' checked' : '') + '> Remember on this computer</label>' +
      '<button class="btn primary wide" id="lb" type="submit">' + (creating ? 'Create and open' : 'Open dashboard') + '</button>' +
      '<div class="err" id="le" role="alert">' + esc(err || '') + '</div></form>') + '</div></div>';
  if (hasPw == null) return;
  $('#pw1').focus();
  $('#lf').addEventListener('submit', ev => {
    ev.preventDefault();
    const p = $('#pw1').value, le = $('#le'), lb = $('#lb');
    if (creating) {
      if (p.length < 8) { le.textContent = 'Use at least 8 characters'; return; }
      if (p !== $('#pw2').value) { le.textContent = 'The two passwords are different'; return; }
    }
    lb.disabled = true; lb.innerHTML = '<span class="spin"></span>';
    S.pw = p; S.remember = $('#rem').checked;
    (creating ? api('setup') : Promise.resolve()).then(() => api('login', {device: 1})).then(r => {
      S.sheet = r.sheet || ''; S.folder = r.folder || ''; if (r.trust) store('es_trust', r.trust);
      store('es_pw', S.remember ? p : null);
      start();
    }, e => {
      S.pw = ''; lb.disabled = false; lb.textContent = creating ? 'Create and open' : 'Open dashboard';
      le.textContent = /wrong password/i.test(e.message) ? 'Wrong password' : e.message;
    });
  });
}
function logout(msg) {
  S.timers.forEach(clearInterval); S.timers = [];
  killMaps();
  S.pw = ''; S.cars = []; S.customers = []; S.phones = []; S.alerts = []; S.hist = {}; S.histAt = {}; S.live = {}; S.trail = {}; S.updated = 0; AI.data = {};
  store('es_pw', null);
  boot(msg);
}
function boot(msg) {
  loginView(null);
  api('hello').then(r => {
    S.ver = r.version || 0;
    if (S.pw && r.hasPassword) api('login', {device: 1}).then(x => { S.sheet = x.sheet || ''; S.folder = x.folder || ''; if (x.trust) store('es_trust', x.trust); start(); }, e => { if (/wrong password/i.test(e.message)) { S.pw = ''; store('es_pw', null); } loginView(true, msg || (/wrong/i.test(e.message) ? '' : e.message)); });
    else loginView(!!r.hasPassword, msg);
  }, e => (e.setup && window.EcoApi ? serverView(e.message) : loginView(true, 'Server: ' + e.message)));
}
function start() {
  shell();
  go(S.view);
  refresh();
  S.timers.push(setInterval(() => { if (!document.hidden) refresh(true); }, 60000), setInterval(liveTick, 1000));
}
// back on this tab after a while: new data at once
document.addEventListener('visibilitychange', () => { if (!document.hidden && S.pw && S.updated && Date.now() - S.updated > 45000) refresh(true); });

// ------------------------------------------------------------------ frame
const NAV = [['overview', 'Overview', 'home'], ['map', 'Live map', 'map'], ['cars', 'Cars', 'car'], ['insights', 'Insights', 'chart'], ['customers', 'Customers', 'people'], ['enquiries', 'Enquiries', 'chat'], ['alerts', 'Alerts', 'bell'], ['settings', 'Settings', 'gear']];
function shell() {
  const navs = small => NAV.filter(x => !small || (x[0] !== 'settings' && x[0] !== 'enquiries')).map(x => '<button type="button" class="nav" data-do="go" ' + arg(x[0]) + '>' + ic(x[2]) + '<span>' + (small && x[0] === 'map' ? 'Map' : x[1]) + '</span><span class="badge hidden" data-b="' + x[0] + '"></span></button>').join('');
  $('#root').innerHTML =
    '<div class="app"><aside class="side"><div class="brandrow"><img src="' + LOGO + '" alt=""><div><div class="wordmark" style="font-size:24px"><span class="e">Eco</span><span class="s">Safar</span></div><div class="faint sm-t">Fleet control</div></div></div>' +
    '<nav aria-label="Main">' + navs() + '</nav><div class="foot"><div id="upd"></div>' + btn('logout', ic('out') + ' Sign out', 'sm link') + '</div></aside>' +
    '<main><div class="top"><div><h1 id="tt"></h1><div class="sub" id="ts"></div></div><div class="grow"></div>' +
    '<button type="button" class="find" data-do="find" aria-label="Find a car, customer or page">' + ic('search') + '<span>Find</span><kbd>Ctrl K</kbd></button>' +
    '<button type="button" class="btn narrow-only" data-do="go" data-arg="settings" aria-label="Settings">' + ic('gear') + '</button><button type="button" class="btn" id="secb" data-do="sections" aria-label="Choose sections">' + ic('sliders') + '<span class="wide-only">Sections</span></button>' +
    '<button type="button" class="btn icon" data-do="theme" aria-label="Light or dark">' + ic('sun') + '</button>' +
    '<button type="button" class="btn icon" id="rf" data-do="refresh" aria-label="Refresh now">' + ic('refresh') + '</button></div>' +
    '<div id="bar"></div><div class="page"><div id="head"></div><div class="board" id="board"></div></div></main></div><nav class="mnav" aria-label="Main">' + navs(true) + '</nav>';
}
function spinning(on) { const e = $('#rf'); if (e) e.innerHTML = on ? '<span class="spin"></span>' : ic('refresh'); }
function liveChrome() {
  const u = $('#upd'); if (!u) return;
  const k = S.cars.filter(liveOf).length;
  const h = (k ? '<span class="pill p-charge live"><span class="dot"></span>' + many(k, 'car') + ' live</span><br>' : '') + (S.updated ? 'Updated ' + ago(S.updated) : 'Loading');
  if (u._h !== h) { u.innerHTML = h; u._h = h; }
}
function chrome() {
  $$('.nav').forEach(b => { const on = b.dataset.arg === (S.view === 'car' ? 'cars' : S.view); b.classList.toggle('on', on); if (on) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current'); });
  const set = (v, k) => $$('[data-b=' + v + ']').forEach(e => { e.textContent = k; e.classList.toggle('hidden', !k); });
  set('customers', pending().length); set('enquiries', S.leadsNew || 0); set('alerts', S.cars.filter(problem).length);
  const bar = $('#bar');
  if (bar) bar.innerHTML = S.failing ? '<div class="bar" role="status">' + ic('warn') + '<span>The server is not answering (' + esc(S.failing) + '). You see data from ' + (S.updated ? hm(S.updated) : 'before') + '; trying again by itself.</span></div>' : '';
  liveChrome();
}
function title(t, s) { const a = $('#tt'), b = $('#ts'); if (a.textContent !== t) a.textContent = t; if (b.textContent !== (s || '')) b.textContent = s || ''; }
function setHead(h) { const e = $('#head'); if (e._h !== h) { e.innerHTML = h; e._h = h; } }
const VIEWS = {};
function render(soft) {
  if (!$('#board')) return;
  chrome();
  if (!S.updated) { title(NAV.find(x => x[0] === S.view) ? NAV.find(x => x[0] === S.view)[1] : 'Loading', ''); setHead(loading()); return; }
  const v = (VIEWS[S.view] || VIEWS.overview)();
  title(v.title, v.sub); setHead(v.head || '');
  $('#secb').classList.toggle('hidden', v.defs.length < 2);
  drawBoard(v.key || S.view, v.defs, soft);
}
function go(v) { S.view = v; S.liveAsked = 0; liveLast = 0; render(); window.scrollTo(0, 0); }
function openCar(id, tab) { S.car = id; S.tab = tab || 'now'; S.route = null; S.curve = null; go('car'); loadCar(id).catch(oops); }
ACT.go = v => go(v);
ACT.open = a => { const p = a.split('|'); $$('.modal').forEach(m => m.remove()); openCar(p[0], p[1]); };
ACT.refresh = () => { nextTry = 0; refresh(); if (S.view === 'car') loadCar(S.car).catch(oops); };
ACT.logout = () => logout();
ACT.theme = () => { UI.theme = UI.theme === 'light' ? 'dark' : 'light'; saveUI(); applyTheme(); };

// ------------------------------------------------------------------ find anything (Ctrl K)
ACT.find = () => {
  if ($('.modal')) return;
  const all = NAV.map(x => [x[2], x[1], 'Page', () => go(x[0])])
    .concat(S.cars.map(c => ['car', c.vehicle + (cust(c) ? ' · ' + cust(c) : ''), 'Car', () => openCar(c.vehicle)]))
    .concat([].concat.apply([], S.cars.map(c => [['route', c.vehicle + ' routes and trips', 'Car', () => openCar(c.vehicle, 'drive')], ['bolt', c.vehicle + ' charging curve', 'Car', () => openCar(c.vehicle, 'charging')], ['chip', c.vehicle + ' control', 'Car', () => openCar(c.vehicle, 'control')]])))
    .concat(S.customers.map(c => ['people', c.name + ' · ' + c.phone, 'Customer', () => { S.custOpen = c.vehicle; S.custQuery = ''; go('customers'); }]))
    .concat([['plus', 'Add customer', 'Do', () => { go('customers'); custForm(null); }], ['send', 'Message all customers', 'Do', () => ACT.messageAll()], ['sun', 'Light or dark', 'Do', () => ACT.theme()]]);
  modal('<input id="pq" placeholder="Car, customer, page" aria-label="Find" autocomplete="off"><div class="pal" id="pl" style="margin-top:10px"></div>', (d, close) => {
    let hits = [], at = 0;
    const draw = () => {
      const text = $('#pq', d).value.trim().toLowerCase(), q = text.split(/\s+/), whole = x => (x[1].toLowerCase().indexOf(text) >= 0 ? 0 : 1);
      hits = all.filter(x => q.every(w => (x[1] + ' ' + x[2]).toLowerCase().indexOf(w) >= 0)).sort((a, b) => whole(a) - whole(b)).slice(0, 9); at = clamp(at, 0, Math.max(0, hits.length - 1));
      $('#pl', d).innerHTML = hits.map((x, i) => '<button type="button" class="hit' + (i === at ? ' on' : '') + '" data-i="' + i + '">' + ic(x[0]) + '<span>' + esc(x[1]) + '</span><span class="grow"></span><span class="faint sm-t">' + x[2] + '</span></button>').join('') || '<div class="empty">Nothing found</div>';
    };
    const pick = i => { if (hits[i]) { close(); hits[i][3](); } };
    $('#pq', d).addEventListener('input', () => { at = 0; draw(); });
    $('#pq', d).addEventListener('keydown', e => { if (e.key === 'ArrowDown') { at++; draw(); e.preventDefault(); } else if (e.key === 'ArrowUp') { at--; draw(); e.preventDefault(); } else if (e.key === 'Enter') { e.preventDefault(); pick(at); } });
    $('#pl', d).addEventListener('click', e => { const b = e.target.closest('[data-i]'); if (b) pick(+b.dataset.i); });
    draw();
  });
};
document.addEventListener('keydown', e => { if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k' && S.pw && $('#board')) { e.preventDefault(); ACT.find(); } });
