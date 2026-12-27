// My EcoSafar: a customer's own car in any browser, also on an iPhone. It reads what the phone in the car
// has sent to EcoSafar; it never talks to the car and changes nothing in it.
(function () {
  'use strict';
  const A = window.App, { T, f, u, rs, n, esc, ic, el } = A, $ = (s, e) => (e || document).querySelector(s), $$ = (s, e) => Array.from((e || document).querySelectorAll(s));
  let me = null, D = null, more = null, live = null, stale = '', view = 'car', arg = '', scene = null, map = null, mk = null, busy = false, at = 0, atMore = 0;
  const S = { days: 7, cells: 'diff', cell: null };

  // ---- sign-in, kept in this browser only
  const session = () => { try { return JSON.parse(A.keep('es_me')); } catch (e) { return null; } };
  const deviceId = () => { let i = A.keep('es_dev'); if (!i) { i = 'web-' + Array.from(crypto.getRandomValues(new Uint8Array(16)), b => b.toString(16).padStart(2, '0')).join(''); A.keep('es_dev', i); } return i; };
  const device = () => { const a = navigator.userAgent, on = /iPhone/.test(a) ? 'iPhone' : /iPad/.test(a) ? 'iPad' : /Android/.test(a) ? 'Android' : /Mac/.test(a) ? 'Mac' : /Windows/.test(a) ? 'Windows' : 'computer'; return (/Edg\//.test(a) ? 'Edge' : /Firefox/.test(a) ? 'Firefox' : /Chrome|CriOS/.test(a) ? 'Chrome' : /Safari/.test(a) ? 'Safari' : 'Browser') + ' on ' + on; };
  const ask = b => A.api(Object.assign({ dev: me && me.dev, tok: me && me.tok }, b));

  function login(msg) {
    stopMap(); document.title = 'My EcoSafar';
    const link = new URLSearchParams(location.hash.slice(1)); // a link from EcoSafar may bring the server and the car number
    if (link.get('s')) EcoApi.server(link.get('s'));
    el.innerHTML = '<div class="login"><div class="stage"><canvas id="sc"></canvas><div class="over"><div class="word" dir="ltr"><b>Eco</b><i>Safar</i></div><button class="langs state" data-a="lang">' + (A.lang === 'ur' ? 'English' : 'اردو') + '</button></div></div>' +
      '<form id="in" novalidate><h1>' + T('in_h') + '</h1><p class="soft">' + T('in_p') + '</p><label for="v">' + T('in_car') + '<input type="text" id="v" autocapitalize="characters" autocomplete="username" spellcheck="false" dir="ltr" value="' + esc(link.get('car') || '') + '" placeholder="ES-01"></label>' +
      '<label for="k">' + T('in_key') + '<input type="text" id="k" autocapitalize="characters" autocomplete="off" spellcheck="false" dir="ltr" placeholder="K7M4-Q2XP"></label><p class="err" id="e" role="alert">' + esc(msg || '') + '</p>' +
      '<button class="btn go" type="submit">' + T('in_go') + '</button><a class="btn" href="?demo&lang=' + A.lang + '">' + T('in_demo') + '</a><a class="soft" style="text-align:center" href="https://wa.me/' + el.dataset.phone.replace(/\D/g, '') + '">' + T('in_lost') + '</a></form></div>';
    scene = new EcoScene($('#sc'), { place: 'road', state: 'driving', speed: 46, kw: -9, soc: 82 }); tint();
    $('#in').addEventListener('submit', async ev => {
      ev.preventDefault(); const v = $('#v').value.trim(), k = $('#k').value.trim(), e = $('#e'), b = $('#in button');
      if (!v || !k) { e.textContent = T('in_empty'); (v ? $('#k') : $('#v')).focus(); return; }
      b.disabled = true; e.textContent = '';
      try {
        const id = deviceId(), r = await A.api({ web: 'login', vehicle: v, code: k, dev: { id, model: device() } });
        me = { dev: id, tok: r.token, vehicle: r.vehicle }; A.keep('es_me', JSON.stringify(me)); history.replaceState(null, '', location.pathname); start();
      } catch (x) { b.disabled = false; e.textContent = x.setup ? T('in_setup') : x.offline ? T('no_net', { t: '–' }).split('.')[0] + '.' : /wrong$|is wrong/.test(x.message) ? T('in_wrong') : /Too many/.test(x.message) ? T('in_wait') : x.message; }
    });
  }
  function leave(msg) { ['es_me', 'es_car'].forEach(k => A.keep(k, null)); me = D = more = live = null; login(msg); }

  // ---- loading: at once what is known, then the newest figures, then what is worked out from the logs
  async function load(deep) {
    if (busy) return; busy = true;
    try {
      const r = await ask({ web: 'car', more: !!deep });
      if (r.analysis) { more = r.analysis; atMore = Date.now(); } else if (r.analysis === null) atMore = Date.now();
      D = r; at = Date.now(); stale = '';
      if (!A.demo) A.keep('es_car', JSON.stringify({ D: r, more, at: A.now() }));
      paint(true);
    } catch (e) {
      if (e.login) { leave(T('in_again')); return; }
      if (D) { stale = A.hm(D.now); paint(true); } else el.innerHTML = '<div class="boot"><div class="card" style="max-width:320px;text-align:center"><p>' + esc(e.setup ? T('in_setup') : e.message) + '</p><button class="btn dark wide" style="margin-top:14px" data-a="again">' + T('retry') + '</button></div></div>';
    } finally { busy = false; }
  }
  async function start() {
    if (A.demo) { await A.ready; me = { dev: 'demo', tok: 'demo', vehicle: 'DEMO' }; } else {
      me = me || session(); if (!me) { login(); return; }
      try { const k = JSON.parse(A.keep('es_car')); if (k && k.D.vehicle === me.vehicle) { D = k.D; more = k.more; stale = A.hm(k.at); } } catch (e) { D = null; }
    }
    route(); if (D) paint(); else el.innerHTML = '<div class="boot">' + el.innerHTML.replace(/<div class="boot">|<\/div>$/g, '') + '</div>';
    await load(A.demo); if (D && !more && !A.demo) load(true);
  }
  // the live position costs little: often while the car moves, now and then while it stands
  async function tick() {
    if (!me || !D || document.hidden || busy) return;
    const on = /Driving|Charging|Car on/.test(mode()), age = Date.now() - at;
    if (Date.now() - atMore > 15 * 6e4 && age > 2e4) { load(true); return; }
    if (age > (on ? 18e4 : 6e5)) { load(); return; }
    if (tick.last && Date.now() - tick.last < (A.demo ? 2400 : view === 'car' ? (on ? 5000 : 2e4) : 3e4)) return;
    tick.last = Date.now();
    try { const r = await ask({ web: 'live' }), p = (r.live || [])[0]; if (p) { p.at += A.demo ? 0 : Date.now() - r.now; if (!live || p.at > live.at) { live = p; fresh(); } } } catch (e) { if (e.login) leave(T('in_again')); }
  }

  // ---- what is true now
  const st = () => { const s = Object.assign({}, D.status || {}); if (live && A.now() - live.at < 6e5 && live.at >= (D.seen || 0) - 6e4) { ['soc', 'lat', 'lon', 'mode'].forEach(k => { if (live[k] != null && live[k] !== '') s[k] = live[k]; }); s.speed = live.spd; s.kw = live.kw; if (live.v != null) s.voltage = live.v; if (live.i != null) s.current = live.i; s.gps_t = live.at; s.seen = live.at; } else s.seen = D.seen; return s; };
  const mode = () => { const s = st(); return A.now() - (s.seen || 0) > 20 * 6e4 ? (/Driving|Charging|Car on/.test(s.mode) ? 'Parked' : s.mode || 'Parked') : s.mode || 'Parked'; };
  const real = s => { const c = D.summary; if (s.soc == null) return null; const d = c && c.soc_settled != null && D.status && D.status.soc != null ? c.soc_settled - D.status.soc : 0; return Math.max(0, Math.min(100, Math.round(s.soc + d))); };
  const range = s => { const r = n(D.status && D.status.range_km), a = n(D.status && D.status.soc); return r == null || !a || s.soc == null ? r : r * Math.max(0, real(s) - 3) / Math.max(1, real(D.status) - 3); };
  const kw = s => (s.kw != null ? s.kw : s.voltage != null && s.current != null ? s.voltage * s.current / 1000 : 0);
  const days = k => { const from = A.ymd(A.now() - (k - 1) * 864e5); return (D.daily || []).filter(d => d.day >= from); };
  const total = l => { const km = A.sum(l, d => d.km), out = A.sum(l, d => d.kwh_out), c = A.saving(km, out, D.settings); return Object.assign({ km, out, trips: A.sum(l, d => d.trips) }, c); };
  const sessions = () => (more && more.sessions) || (D.charges || []).map(c => Object.assign({ gaps: [], parts: 1 }, c));

  const stat = (l, v, more) => '<div><span>' + l + '</span><b' + (more || '') + '>' + v + '</b></div>', plus = v => stat(T('saved'), rs(Math.max(0, v)), ' class="good"');
  const card = (h, inner, right, cls) => '<section class="card ' + (cls || '') + '">' + (h ? '<div class="head"><h2>' + h + '</h2>' + (right || '') + '</div>' : '') + inner + '</section>';
  const seg = (name, list, on) => '<div class="seg" role="group">' + list.map(x => '<button data-a="' + name + '" data-v="' + x[0] + '" aria-pressed="' + (x[0] === on) + '">' + x[1] + '</button>').join('') + '</div>';
  const title = (h, right, back) => '<div class="title full">' + (back ? '<div style="display:flex;gap:10px;align-items:center"><button class="i-b" data-a="go" data-v="' + back + '" aria-label="' + T('close') + '">' + ic('back') + '</button><h1>' + h + '</h1></div>' : '<h1>' + h + '</h1>') + (right || '') + '</div>';

  // ---- the pages
  const V = {
    car() {
      const s = st(), b = s.battery || {}, t = total(days(1)), used = n((more && more.soc_daily && more.soc_daily[0] && more.soc_daily[0].day === A.ymd(A.now()) ? more.soc_daily[0] : {}).used), nx = more && more.next_charge, msg = (D.messages || []).filter(m => !m.read).slice(-2).reverse(), k = real(s);
      const cap = n(D.summary && D.summary.real_ah) || n(b.nominal_ah) || 285, left = k == null ? null : k / 100 * cap * 77 / 1000;
      return '<div class="stage"><canvas id="sc"></canvas><div class="over" id="over"><div class="top"><div class="word" dir="ltr"><b>Eco</b><i>Safar</i><small role="heading" aria-level="1">' + esc(D.vehicle) + '</small></div><span class="state" id="state"></span></div>' +
        '<div class="main"><div><div class="soc"><bdi id="soc"></bdi><small>%</small></div><p id="rng"></p></div><div class="spd" id="spd"></div></div></div></div><div class="body">' + warn() +
        msg.map(m => '<section class="card full msg ' + esc(m.level) + '"><div class="head"><h2>' + T('msg_h') + '</h2><small>' + A.ago(m.t) + '</small></div><p dir="auto">' + esc(A.demo ? T('demo_msg') : m.text) + '</p><button class="btn" data-a="read" data-v="' + esc(m.id) + '">' + ic('ok') + T('got_it') + '</button></section>').join('') +
        '<div class="col">' + card('', '<div class="flow"><span>' + T('into') + '</span><b dir="ltr" id="kw"></b><span>' + T('out') + '</span><div class="bar" dir="ltr"><i id="bar"></i></div></div><div class="grid">' + stat(T('left'), u(left, 1, 'kWh')) + stat(T('volt'), u(s.voltage, 1, 'V'), ' id="volt"') + stat(T('temp'), u(s.batt_temp, 0, '°C')) + '</div>') +
        card(T('today'), '<div class="grid two">' + stat(T('driven'), u(t.km, 1, T('km'))) + stat(T('used'), used == null ? '–' : u(used, 0, '%')) + stat(T('cost'), rs(t.power)) + plus(t.rs) + '</div>') +
        (nx && mode() !== 'Charging' ? card(T('next_h'), '<p class="soft" style="margin-top:6px">' + (nx.hours > 0 ? T('next_p', { n: nx.hours, soc: nx.usual_soc }) : T('next_now', { soc: nx.usual_soc })) + '</p>') : '') + '</div>' +
        '<div class="col">' + card(T('where'), (s.lat == null ? '<p class="soft" style="margin-top:8px">' + T('no_place') + '</p>' : '<div class="map" id="map"></div>') + '<div class="row">' + (s.lat == null ? '' : '<a class="btn" target="_blank" rel="noopener" id="nav" href="' + nav(s) + '">' + ic('pin') + T('maps') + '</a>') + '<button class="btn go" data-a="share">' + ic('share') + T('share_trip') + '</button></div>', '<small id="ago"></small>') +
        card(T('week'), '<div id="c1"></div>') + '</div></div>';
    },
    trips() {
      const l = days(S.days), t = total(l), from = A.dayDate(A.ymd(A.now() - (S.days - 1) * 864e5)), list = (D.trips || []).filter(x => x.start >= from && !(x.clean && x.clean.ghost) && !x.ghost);
      let day = '', rows = '';
      list.slice(0, 80).forEach(x => { const d = A.day(x.start), km = kmOf(x); if (d !== day) { rows += '<div class="dayh">' + d + '</div>'; day = d; } rows += '<button class="item" data-a="go" data-v="trip/' + x.start + '"><b><bdi dir="ltr">' + A.hm(x.start) + ' – ' + A.hm(x.end) + '</bdi></b><em>' + u(km, 1, T('km')) + '<br><small>' + (km > 0.3 ? '<bdi dir="ltr">' + f(x.wh / km) + ' Wh/km</bdi>' : '') + '</small></em><span>' + A.dur(x.end - x.start) + ' · <bdi dir="ltr">' + f(x.soc_start - x.soc_end) + '%</bdi></span>' + ic('next') + '</button>'; });
      return '<div class="body">' + title(T('trips'), seg('days', [[7, T('d7')], [30, T('d30')], [400, T('all')]], S.days)) + warn() +
        '<div class="col">' + card('', '<div class="big">' + u(t.km, 0, T('km')) + '</div><div class="grid">' + stat(T('energy'), u(t.out, 1, T('kwh'))) + stat(T('avg'), u(t.km > 1 ? t.out * 1000 / t.km : null, 0, 'Wh/km')) + stat(T('per_km'), t.km > 1 ? rs(t.power / t.km) : '–') + stat(T('cost'), rs(t.power)) + plus(t.rs) + stat(T('trips'), f(t.trips)) + '</div>') + card(T('km_day'), '<div id="c1"></div>') + '</div>' +
        card(T('trips'), rows ? '<div class="list">' + rows + '</div>' : '<p class="soft" style="margin-top:8px">' + T('no_trips') + '</p>') + '</div>';
    },
    trip() {
      const x = (D.trips || []).find(t => t.start === +arg); if (!x) return V.trips();
      const km = kmOf(x);
      return '<div class="body trip">' + title(A.day(x.start) + ', <bdi dir="ltr">' + A.hm(x.start) + '</bdi>', '', 'trips') + '<div class="col">' + card('', '<div class="map" id="tmap" style="margin-top:0"></div><div id="leg"></div>') + card(T('speed'), '<div id="c2"><p class="soft">' + T('load_route') + '</p></div>') + '</div><div class="col">' +
        card('', '<div class="grid" style="margin-top:0">' + stat(T('driven'), u(km, 1, T('km'))) + stat(T('min'), f((x.end - x.start) / 6e4)) + stat(T('used'), u(x.soc_start - x.soc_end, 0, '%')) + stat(T('energy'), u(x.wh / 1000, 2, T('kwh'))) + stat(T('avg'), u(km > 0.3 ? x.wh / km : null, 0, 'Wh/km')) + stat(T('cost'), rs(x.wh / 1000 / 0.92 * (n(D.settings.kwh) || 60))) + stat(T('avg'), u(x.avg_spd, 0, T('kmh'))) + stat(T('top'), u((x.clean && x.clean.max_spd) || x.max_spd, 0, T('kmh'))) + stat('kW', f(x.max_kw, 1)) + '</div>') +
        card(T('went'), '<div id="went"><p class="soft">…</p></div>') + '</div></div>';
    },
    battery() {
      const s = st(), b = s.battery || {}, c = (more && more.capacity) || {}, h = (more && more.health) || {}, cal = D.cal || {}, v = b.cells || [], ff = more && more.soc && more.soc.false_full, sd = (more && more.soc_daily || []).slice(0, 14).reverse();
      const hb = (l, x, col) => (n(x) == null ? '' : '<div class="hbar"><span>' + l + '</span><i dir="ltr"><u style="width:' + Math.max(0, Math.min(100, (x - 50) * 2)) + '%;background:' + col + '"></u></i><b dir="ltr">' + f(x) + '%</b></div>');
      const hi = v.indexOf(Math.max(...v)), lo = v.indexOf(Math.min(...v)), mv = v.length ? Math.round((v[hi] - v[lo]) * 1000) : 0;
      return '<div class="body">' + title(T('battery')) + warn() + '<div class="col">' +
        card(T('health'), '<div class="big">' + (n(c.soh) == null ? '<small>' + T('not_yet') + '</small>' : u(c.soh, 0, '%')) + '</div>' + hb(T('measured'), c.soh, 'var(--green)') + hb(T('bms'), h.bms != null ? h.bms : b.soh, 'var(--blue)') + hb(T('expected'), h.expected, 'var(--violet)') + (n(c.soh) == null ? '<p class="soft" style="margin-top:12px">' + T('not_yet_p') + '</p>' : '') +
          ['soh', 'capacity_ah'].filter(k => cal[k]).map(k => '<p class="warn" style="margin-top:12px">' + T('corrected', { what: T(k === 'soh' ? 'health' : 'capacity'), v: f(cal[k].value) + (k === 'soh' ? '%' : ' Ah'), m: cal[k].measured == null ? '–' : f(cal[k].measured) + (k === 'soh' ? '%' : ' Ah'), why: esc(cal[k].reason) }) + '</p>').join('')) +
        card(T('capacity'), '<div class="big">' + (c.real_ah ? u(c.real_ah, 0, 'Ah') : '<small>' + T('not_yet') + '</small>') + '</div><p class="soft">' + T('of_new', { n: f(c.claimed_ah || (D.car && D.car.ah) || 305) }) + '</p>' + (ff ? '<p class="warn" style="margin-top:10px">' + T('false_full', { n: f(ff.real) }) + '</p>' : '')) +
        card(T('life'), '<div class="grid">' + stat(T('until80'), h.years_left == null ? '–' : u(h.years_left, 0, T('years'))) + stat(T('cycles'), f(h.cycles != null ? h.cycles : b.cycles)) + stat(T('out_total'), u(s.energy_kwh, 0, T('kwh'))) + '</div>') + '</div><div class="col">' +
        (v.length ? card(T('cells'), '<p class="soft" style="font-size:14px">' + T('cells_p', { n: mv, a: hi + 1, b: lo + 1 }) + '</p><div style="margin-top:12px">' + seg('cells', [['diff', T('diff')], ['volt', T('voltage')], ['ir', T('resist')]], S.cells) + '</div><div id="cells"></div>') : '') +
        (sd.length > 1 ? card(T('day_h'), '<div id="c3"></div>') : '') +
        card(T('ps_h'), D.passport ? '<p class="soft" style="margin-top:6px">' + T('ps_live') + '</p><div class="qr">' + EcoQr.svg(A.link('passport', D.passport), '#0f2430') + '</div><div class="row"><a class="btn" href="' + esc(A.link('passport', D.passport)) + '" target="_blank" rel="noopener">' + T('ps_open') + '</a><button class="btn" data-a="copy" data-v="' + esc(A.link('passport', D.passport)) + '">' + T('sh_copy') + '</button></div><button class="btn wide" style="margin-top:10px" data-a="passoff">' + T('ps_stop') + '</button>' : '<p class="soft" style="margin-top:6px">' + T('ps_off') + '</p><button class="btn dark wide" style="margin-top:12px" data-a="passon">' + T('ps_on') + '</button>') + '</div></div>';
    },
    charging() {
      const s = st(), on = mode() === 'Charging', l = sessions(), k = real(s), cap = n(D.summary && D.summary.real_ah) || 285, a = n(s.current), left = on && a > 1 ? (100 - k) / 100 * cap / a : null, m = l.filter(x => x.start > A.now() - 30 * 864e5), pl = (more && more.places || []).slice(0, 4);
      return '<div class="body">' + title(T('charging')) + warn() + '<div class="col">' +
        card(on ? T('s_Charging') : T('not_ch'), on ? '<div class="big">' + u(kw(s), 1, 'kW') + '</div><div class="grid">' + stat(T('level'), u(k, 0, '%')) + stat(T('amp'), u(a, 0, 'A')) + stat(T('to_full'), left == null ? '–' : A.dur(left * 36e5)) + '</div>' : '<div class="grid">' + stat(T('level'), u(k, 0, '%')) + stat(T('month_cost'), rs(A.sum(m, x => x.cost))) + stat(T('charging'), f(m.length)) + '</div>') +
        (pl.length ? card(T('places'), '<div class="map" id="pmap"></div><ul class="keys">' + pl.map(p => '<li><i style="background:var(--violet)"></i><a href="' + nav(p) + '" target="_blank" rel="noopener">' + T('times', { n: p.n }) + '</a><span class="soft">' + (p.night > p.n / 2 ? T('night') : '') + '</span><b>' + f(p.share) + '%</b></li>').join('') + '</ul>') : '') + '</div>' +
        card(T('sessions'), l.length ? '<div class="list">' + l.map(x => '<button class="item" data-a="go" data-v="charge/' + x.start + '"><b>' + A.day(x.start) + ', <bdi dir="ltr">' + A.hm(x.start) + '</bdi></b><em>' + T('added', { n: f(x.wh / 1000, 1) }) + '<br><small>' + rs(x.cost) + '</small></em><span><bdi dir="ltr">' + f(x.soc_start) + ' → ' + f(x.soc_real_end != null ? x.soc_real_end : x.soc_end) + '%</bdi> · ' + A.dur(x.end - x.start) + (x.gap_ms > 6e5 ? ' · ' + T('gaps', { n: A.dur(x.gap_ms) }) : '') + '</span>' + ic('next') + '</button>').join('') + '</div>' : '<p class="soft" style="margin-top:8px">' + T('no_ses') + '</p>') + '</div>';
    },
    charge() {
      const x = sessions().find(c => c.start === +arg); if (!x) return V.charging();
      return '<div class="body">' + title(A.day(x.start) + ', <bdi dir="ltr">' + A.hm(x.start) + '</bdi>', '', 'charging') + card(T('curve'), '<div id="c4"><p class="soft">…</p></div><p class="legend"><span><i style="background:var(--green)"></i>' + T('level') + ' %</span><span><i style="background:var(--blue)"></i>' + T('amp') + ' A</span></p>' + (x.gap_ms > 6e4 ? '<p class="soft" style="font-size:14px;margin-top:6px">' + T('gap_note') + '</p>' : '')) +
        card('', '<div class="grid" style="margin-top:0">' + stat(T('charged'), u(x.wh / 1000, 1, T('kwh'))) + stat(T('level'), '<bdi dir="ltr">' + f(x.soc_start) + '→' + f(x.soc_real_end != null ? x.soc_real_end : x.soc_end) + '%</bdi>') + stat(T('min'), f((x.end - x.start) / 6e4)) + stat(T('cost'), rs(x.cost)) + stat(T('amp'), u(x.max_a, 0, 'A')) + stat(T('temp'), u(x.max_temp, 0, '°C')) + '</div>' + (x.false_full ? '<p class="warn" style="margin-top:12px">' + T('false_full', { n: f(x.false_full.real) }) + '</p>' : '')) + '</div>';
    },
    more() {
      const l = D.daily || [], t = total(l), cost = n(D.car && D.car.cost), sh = (D.shares || []).filter(x => x.until > A.now()), p = el.dataset.phone;
      return '<div class="body">' + title(T('more')) + warn() + '<div class="col">' +
        card(T('money'), '<p class="soft" style="margin-top:4px">' + T('saved_all') + '</p><div class="big good">' + rs(Math.max(0, t.rs)) + '</div><p style="margin-top:6px">' + T('than_petrol', { km: f(t.km), e: f(t.power), p: f(t.petrol) }) + '</p>' + (cost > 0 ? '<div class="hbar"><span>' + T('paid') + '</span><i dir="ltr"><u style="width:' + Math.min(100, Math.max(0, t.rs) / cost * 100) + '%;background:var(--green)"></u></i><b>' + f(Math.max(0, t.rs) / cost * 100, 1) + '%</b></div>' : '') +
          '<div class="grid two">' + stat(T('co2'), u(Math.max(0, t.co2), 0, T('kg'))) + stat(T('petrol_not'), u(t.litres, 0, T('litres'))) + '</div><p class="soft" style="font-size:13.5px;margin-top:12px">' + T('basis', { p: f(t.p), e: f(t.e) }) + '</p>') +
        card(T('links'), (sh.length ? sh.map(x => '<div class="row" style="align-items:center"><div style="flex:1"><b>' + esc(x.name || T('lv_title')) + '</b><br><small>' + T('sh_until', { t: A.day(x.until) + ' ' + A.hm(x.until) }) + '</small></div><button class="btn" style="flex:none" data-a="send" data-v="' + esc(x.id) + '">' + T('sh_send') + '</button><button class="btn" style="flex:none" data-a="stop" data-v="' + esc(x.id) + '">' + T('sh_stop') + '</button></div>').join('') : '<p class="soft" style="margin-top:6px">' + T('sh_none') + '</p>') + '<button class="btn wide" style="margin-top:12px" data-a="share">' + ic('share') + T('share_trip') + '</button>') + '</div><div class="col">' +
        card(T('help'), '<div class="row"><a class="btn" href="tel:' + p + '">' + T('call') + '</a><a class="btn" href="https://wa.me/' + p.replace(/\D/g, '') + '" target="_blank" rel="noopener">' + T('wa') + '</a></div>') +
        card(T('lang_h'), '<div style="margin-top:12px">' + seg('lang', [['en', 'English'], ['ur', 'اردو']], A.lang) + '</div>') +
        card(T('install'), '<p class="soft" style="margin-top:6px">' + T('install_ios') + '</p>' + (S.install ? '<button class="btn wide" style="margin-top:12px" data-a="install">' + T('install_go') + '</button>' : '')) +
        card('', '<p class="soft">' + T('app_p') + '</p><p style="margin-top:8px"><a href="../' + (A.lang === 'ur' ? 'ur/' : '') + 'privacy.html">' + T('privacy') + '</a> · <a href="../' + (A.lang === 'ur' ? 'ur/' : '') + '">' + T('website') + '</a></p>' + (A.demo ? '' : '<button class="btn wide" style="margin-top:14px" data-a="out">' + T('out_h') + '</button><p class="soft" style="font-size:13.5px;margin-top:6px">' + T('out_p') + '</p>')) + '</div></div>';
    }
  };
  const kmOf = x => (x.clean && !x.clean.partial && n(x.clean.km) != null ? x.clean.km : n(x.km) || 0);
  const nav = s => 'https://www.google.com/maps/search/?api=1&query=' + s.lat + ',' + s.lon;
  const warn = () => (stale ? '<div class="note full"><span>' + T('no_net', { t: stale }) + '</span><button class="btn" data-a="again">' + T('retry') + '</button></div>' : '');

  // ---- drawing
  const TABS = ['car', 'trips', 'battery', 'charging', 'more'], HOME = { trip: 'trips', charge: 'charging' };
  function stopMap() { if (map) { map.remove(); map = null; mk = null; } }
  function paint(soft) {
    if (!D) return;
    const typing = soft && document.activeElement && document.activeElement.tagName === 'INPUT'; if (typing) return;
    const y = scrollY, tab = HOME[view] || view, unread = (D.messages || []).some(m => !m.read);
    stopMap(); document.title = T(tab) + ' · EcoSafar';
    el.innerHTML = (A.demo && !A.frame ? '<div class="demo">' + T('demo_bar') + '<a href="../' + (A.lang === 'ur' ? 'ur/' : '') + '">' + T('website') + '</a></div>' : '') + '<nav class="tabs">' + TABS.map(t => '<button data-a="go" data-v="' + t + '"' + (t === tab ? ' aria-current="page"' : '') + (t === 'car' && unread && tab !== 'car' ? ' class="new"' : '') + '><span>' + ic(t) + '</span>' + T(t) + '</button>').join('') + '</nav><main class="shell" id="view">' + V[view]() + '</main>';
    if (after[view]) after[view](); fresh();
    scrollTo(0, soft ? y : 0);
  }
  const tint = () => { const o = $('#over') || $('.over'); if (o && scene) o.classList.toggle('night', scene.night); };
  const after = {
    car() {
      const s = st(); scene = new EcoScene($('#sc'), look(s)); tint();
      if ($('#map')) { map = A.map($('#map'), { center: [s.lat, s.lon], zoom: 15, dragging: matchMedia('(pointer:fine)').matches }); mk = A.dot([s.lat, s.lon], 'car' + (mode() === 'Driving' ? ' go' : ''), ic('car')).addTo(map); }
      kmChart(7);
    },
    trips() { kmChart(Math.min(S.days, 30)); },
    async trip() {
      const x = (D.trips || []).find(t => t.start === +arg); if (!x) return;
      let r; try { r = await ask({ web: 'track', start: x.start, end: x.end }); } catch (e) { r = { points: [] }; }
      if (view !== 'trip' || !$('#tmap')) return;
      const p = r.points || [];
      if (p.length < 2) { $('#tmap').outerHTML = '<p class="soft">' + T('no_route') + '</p>'; $('#c2').innerHTML = ''; $('#went').innerHTML = '<p class="soft">–</p>'; return; }
      map = A.map($('#tmap'), { zoomControl: true }); const ll = A.route(map, p, r.breaks); map.fitBounds(ll, { padding: [26, 26] });
      A.dot(ll[0], 'a').addTo(map); A.dot(ll[ll.length - 1], 'b').addTo(map); $('#leg').innerHTML = A.legend();
      const cut = new Set(r.breaks || []); $('#c2').innerHTML = '';
      A.lines($('#c2'), [{ pts: p.map(q => [q[0], q[3] || 0]), colour: 'var(--blue)', area: true, breaks: (a, b) => b[0] - a[0] > 12e4 }], { h: 170, y0: 0, x: t => A.hm(t), title: T('speed'), tip: t => { const q = p.find(z => z[0] === t); return A.hm(t) + '<br><b>' + f(q[3]) + ' ' + T('kmh') + '</b>'; } });
      // the same physics as in the Drive app: tyres, air, what the brakes turned into heat; the rest is motor, gearbox and lights
      let ty = 0, ai = 0, br = 0;
      for (let i = 1; i < p.length; i++) { if (cut.has(i)) continue; const d = A.metres([p[i - 1][1], p[i - 1][2]], [p[i][1], p[i][2]]), v1 = (p[i - 1][3] || 0) / 3.6, v2 = (p[i][3] || 0) / 3.6, vm = (v1 + v2) / 2; ty += 900 * 9.81 * 0.012 * d / 3600; ai += 0.6 * 0.65 * vm * vm * d / 3600; if (v2 < v1) br += Math.max(0, 450 * (v1 * v1 - v2 * v2) - (900 * 9.81 * 0.012 + 0.39 * vm * vm) * d) / 3600; }
      br = Math.max(0, (x.brake_wh != null ? x.brake_wh : br)); const rest = Math.max(0, x.wh - ty - ai - br), all = Math.max(1, ty + ai + br + rest), ks = [[T('tyres'), ty, 'var(--blue)'], [T('air'), ai, '#6fc3de'], [T('brakes'), br, 'var(--red)'], [T('rest'), rest, 'var(--soft)']];
      $('#went').innerHTML = '<div class="stack" dir="ltr">' + ks.map(k => '<i style="width:' + k[1] / all * 100 + '%;background:' + k[2] + '"></i>').join('') + '</div><ul class="keys">' + ks.map(k => '<li><i style="background:' + k[2] + '"></i>' + k[0] + '<b><bdi dir="ltr">' + f(k[1]) + ' Wh · ' + f(k[1] / all * 100) + '%</bdi></b></li>').join('') + '</ul>' + (x.regen_wh > 0 ? '<p class="good" style="margin-top:10px;font-weight:600">' + T('back_in', { n: f(x.regen_wh) }) + '</p>' : '') + '<p class="soft" style="font-size:13.5px;margin-top:8px">' + T('went_note') + '</p>';
    },
    battery() {
      cells(); const sd = (more && more.soc_daily || []).slice(0, 14).reverse();
      if ($('#c3')) { A.bars($('#c3'), sd.map(d => ({ label: A.date(A.dayDate(d.day), { day: 'numeric' }), v: [d.used, d.charged], tip: A.date(A.dayDate(d.day)) + '<br>' + T('used') + ' <b>' + f(d.used) + '%</b><br>' + T('charged') + ' <b>' + f(d.charged) + '%</b>' })), { title: T('day_h') }); }
    },
    charging() { const pl = (more && more.places || []).slice(0, 4); if ($('#pmap')) { map = A.map($('#pmap'), {}); pl.forEach(p => A.dot([p.lat, p.lon], 'p').addTo(map)); if (pl.length > 1) map.fitBounds(pl.map(p => [p.lat, p.lon]), { padding: [30, 30], maxZoom: 14 }); else map.setView([pl[0].lat, pl[0].lon], 14); } },
    async charge() {
      const x = sessions().find(c => c.start === +arg); if (!x) return;
      let r; try { r = await ask({ web: 'curve', start: x.start, end: x.end }); } catch (e) { r = { points: [], gaps: [] }; }
      const box = $('#c4'); if (!box || view !== 'charge') return; const p = r.points || []; box.innerHTML = p.length > 1 ? '' : '<p class="soft">–</p>'; if (p.length < 2) return;
      A.lines(box, [{ pts: p.map(q => [q[0], q[1]]), colour: 'var(--green)', area: true }, { pts: p.map(q => [q[0], Math.max(0, q[3])]), colour: 'var(--blue)', axis: 1, breaks: (a, b) => (r.gaps || []).some(g => g.from >= a[0] && g.to <= b[0]) }], { h: 230, y0: 0, y1: 100, gaps: r.gaps, x: t => A.hm(t), title: T('curve'), tip: t => { const q = p.find(z => z[0] === t); return A.hm(t) + '<br><b>' + f(q[1]) + '%</b> · ' + f(q[3]) + ' A · ' + f(q[2], 1) + ' V'; } });
    }
  };
  function kmChart(k) { const by = {}; (D.daily || []).forEach(d => { by[d.day] = d; }); const l = []; for (let i = k - 1; i >= 0; i--) { const t = A.now() - i * 864e5, d = by[A.ymd(t)] || { km: 0, kwh_out: 0 }; l.push({ label: k > 10 ? new Date(t).getDate() : A.date(t, { weekday: 'short' }), v: d.km, tip: A.date(t) + '<br><b>' + f(d.km, 1) + ' ' + T('km') + '</b> · ' + f(d.kwh_out, 1) + ' ' + T('kwh') }); } A.bars($('#c1'), l, { h: 160, title: T('km_day') }); }
  function cells() {
    const box = $('#cells'), b = (D.status || {}).battery || {}, v = b.cells || []; if (!box || !v.length) return;
    const ir = (b.health && b.health.cell_ir) || [], src = S.cells === 'ir' ? ir : v; if (!src.length) { box.innerHTML = '<p class="soft" style="margin-top:12px">–</p>'; return; }
    const so = src.slice().sort((a, c) => a - c), mid = so[so.length >> 1], hi = src.indexOf(so[so.length - 1]), lo = src.indexOf(so[0]), span = Math.max(S.cells === 'diff' ? 0.005 : 1e-6, ...src.map(x => Math.abs(x - mid))), base = S.cells === 'ir' ? 0 : so[0] - (so[so.length - 1] - so[0]) * 0.6 - 0.002;
    const text = i => (i == null ? '' : '<b>' + (i + 1) + '</b>: ' + (S.cells === 'ir' ? f(ir[i], 2) + ' mΩ' : f(v[i], 3) + ' V (' + (v[i] >= mid ? '+' : '') + f((v[i] - mid) * 1000) + ' mV)'));
    box.innerHTML = '<div class="cells" dir="ltr">' + src.map((x, i) => { const s = S.cells === 'diff' ? (x >= mid ? 'bottom:50%;height:' + Math.max(1.5, (x - mid) / span * 48) + '%' : 'top:50%;height:' + Math.max(1.5, (mid - x) / span * 48) + '%') : 'bottom:0;height:' + Math.max(3, (x - base) / (so[so.length - 1] - base) * 96) + '%'; return '<button data-a="cell" data-v="' + i + '" aria-pressed="' + (S.cell === i) + '" aria-label="' + (i + 1) + ': ' + f(x, 3) + '" class="' + (i === hi ? 'hi' : i === lo ? 'lo' : '') + '"><i style="' + s + '"></i></button>'; }).join('') + '</div><div class="nums" dir="ltr">' + src.map((x, i) => '<span>' + (i % 4 === 0 || i === src.length - 1 ? i + 1 : '') + '</span>').join('') + '</div><p dir="ltr" style="margin-top:8px;min-height:1.5em;text-align:start">' + text(S.cell == null ? lo : S.cell) + '</p>';
  }
  const look = s => { const m = mode(), b = s.battery || {}, v = b.cells || [], lo = v.length ? v.indexOf(Math.min(...v)) : null, mv = v.length ? (Math.max(...v) - Math.min(...v)) * 1000 : 0; return { place: m === 'Charging' ? 'home' : 'road', state: m === 'Driving' ? 'driving' : m === 'Charging' ? 'charging' : m === 'Car on' ? 'on' : 'off', speed: s.speed || 0, kw: kw(s), soc: real(s), cells: v, weak: mv > 30 ? lo : null, sky: EcoScene.skyAt(new Date(A.now())) }; };
  // what changes every few seconds, without drawing the page again
  function fresh() {
    if (!D || view !== 'car' || !$('#soc')) return;
    const s = st(), m = mode(), k = real(s), p = kw(s), old = A.now() - (s.seen || 0) > 3 * 6e4, set = (id, h) => { const e = $(id); if (e && e._h !== h) { e.innerHTML = h; e._h = h; } };
    set('#soc', k == null ? '–' : k); set('#rng', T('range', { n: '<bdi>' + f(range(s)) + '</bdi>' })); set('#state', '<i></i>' + T('s_' + m)); $('#state').className = 'state ' + m.split(' ')[0] + (old ? '' : ' live');
    set('#spd', m === 'Driving' ? '<b class="v">' + f(s.speed) + '</b><span>' + T('kmh') + '</span>' : m === 'Charging' && s.current > 1 ? '<b class="v">' + f(p, 1) + '</b><span>kW</span>' : '');
    set('#kw', f(Math.abs(p), 1) + ' <small>kW</small>'); set('#volt', u(s.voltage, 1, 'V')); set('#ago', old ? A.ago(s.gps_t || s.seen) : T('live'));
    const b = $('#bar'), w = Math.min(75, Math.abs(p) / 15 * 75); if (b) { b.style.left = p > 0 ? 25 - Math.min(25, p / 5 * 25) + '%' : '25%'; b.style.width = (p > 0 ? Math.min(25, p / 5 * 25) : w) + '%'; b.style.background = p > 0 ? 'var(--green)' : 'var(--blue)'; }
    if (scene) scene.set(look(s)); if (mk && s.lat != null) { A.glide(mk, [s.lat, s.lon]); if (!map.getBounds().pad(-0.2).contains([s.lat, s.lon])) map.panTo([s.lat, s.lon]); const g = $('#nav'); if (g) g.href = nav(s); }
  }

  // ---- windows
  function sheet(html) { const d = document.createElement('div'); d.className = 'modal'; d.innerHTML = '<div class="sheet" role="dialog" aria-modal="true">' + html + '</div>'; d.addEventListener('click', e => { if (e.target === d) shut(); }); document.body.append(d); const g = $('button,input', d); if (g) g.focus(); return d; }
  const shut = () => $$('.modal').forEach(x => x.remove());
  function shareSheet() {
    let h = 3; const d = sheet('<div class="head" style="display:flex;justify-content:space-between"><h2 style="font-size:22px">' + T('sh_h') + '</h2><button data-a="shut" aria-label="' + T('close') + '">' + ic('x') + '</button></div><p class="soft">' + T('sh_p') + '</p><div><p style="font-weight:600;margin-bottom:6px">' + T('sh_for') + '</p><div class="seg" id="hrs">' + [1, 3, 8, 24].map(x => '<button data-h="' + x + '" aria-pressed="' + (x === h) + '">' + T('sh_' + x) + '</button>').join('') + '</div></div><label for="sn">' + T('sh_name') + '<input type="text" id="sn" maxlength="30" placeholder="' + T('sh_name_ph') + '"></label><button class="btn go" id="mk">' + ic('share') + T('sh_make') + '</button><p class="err" id="se"></p>');
    $('#hrs', d).addEventListener('click', e => { const b = e.target.closest('button'); if (!b) return; h = +b.dataset.h; $$('#hrs button', d).forEach(x => x.setAttribute('aria-pressed', x === b)); });
    $('#mk', d).addEventListener('click', async () => {
      $('#mk', d).disabled = true;
      try { const r = await ask({ web: 'share', hours: h, name: $('#sn', d).value }); D.shares = r.shares; const url = A.link('live', r.share.id); shut(); linkSheet(url, r.share); if (view === 'more') paint(true); } catch (e) { $('#mk', d).disabled = false; $('#se', d).textContent = e.message; }
    });
  }
  function linkSheet(url, s) { sheet('<div class="head" style="display:flex;justify-content:space-between"><h2 style="font-size:22px">' + T('sh_open') + '</h2><button data-a="shut" aria-label="' + T('close') + '">' + ic('x') + '</button></div><p class="soft">' + T('sh_until', { t: A.day(s.until) + ' ' + A.hm(s.until) }) + '</p><p dir="ltr" style="overflow-wrap:anywhere;font-weight:600"><a href="' + esc(url) + '" target="_blank" rel="noopener">' + esc(url) + '</a></p><div class="row"><button class="btn go" data-a="sendurl" data-v="' + esc(url) + '">' + T('sh_send') + '</button><button class="btn" data-a="copy" data-v="' + esc(url) + '">' + T('sh_copy') + '</button></div>'); }

  const ACT = {
    go: v => { location.hash = v; }, again: () => { stale = ''; load(true); }, shut, share: shareSheet, copy: v => A.copy(v), sendurl: v => A.send(T('sh_text', { url: v }), v), send: v => ACT.sendurl(A.link('live', v)),
    stop: async v => { const r = await ask({ web: 'share', stop: v }); D.shares = r.shares; paint(true); },
    days: v => { S.days = +v; paint(); }, cells: v => { S.cells = v; paint(true); }, cell: v => { S.cell = S.cell === +v ? null : +v; cells(); },
    lang: v => { A.setLang(v || (A.lang === 'ur' ? 'en' : 'ur'), true); if (me) paint(true); else login(); },
    read: async v => { (D.messages || []).forEach(m => { if (m.id === v) m.read = 1; }); paint(true); ask({ web: 'read', ids: [v] }).catch(() => {}); },
    passon: async () => { const r = await ask({ web: 'passport', on: true }); D.passport = r.passport; paint(true); },
    passoff: () => sheet('<p style="font-size:18px;font-weight:600">' + T('ps_sure') + '</p><div class="row"><button class="btn" data-a="shut">' + T('cancel') + '</button><button class="btn dark" data-a="passkill">' + T('ps_stop') + '</button></div>'),
    passkill: async () => { shut(); await ask({ web: 'passport', on: false }); D.passport = ''; paint(true); },
    out: () => { ask({ web: 'logout' }).catch(() => {}); leave(); }, install: () => { S.install.prompt(); S.install = null; paint(true); }
  };
  document.addEventListener('click', e => { const b = e.target.closest('[data-a]'); if (!b || b.disabled) return; const r = ACT[b.dataset.a](b.dataset.v); if (r && r.catch) r.catch(x => (x.login ? leave(T('in_again')) : A.toast(x.message))); });
  document.addEventListener('keydown', e => { if (e.key === 'Escape') shut(); });
  function route() { const h = location.hash.slice(1).split('/'); view = V[h[0]] ? h[0] : 'car'; arg = h[1] || ''; }
  addEventListener('hashchange', () => { if (!me) return; shut(); route(); paint(); });
  addEventListener('beforeinstallprompt', e => { e.preventDefault(); S.install = e; if (view === 'more' && D) paint(true); });
  document.addEventListener('visibilitychange', () => { if (!document.hidden && me && D && Date.now() - at > 6e4) load(); });
  setInterval(tick, 800); setInterval(() => { if (D && view === 'car') fresh(); }, 15000);
  if ('serviceWorker' in navigator && !A.frame && window.isSecureContext) navigator.serviceWorker.register('sw.js').catch(() => {});
  start();
})();
