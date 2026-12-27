// The battery passport: what was measured on a car's battery, for a buyer or a workshop. The figures come from
// the server at the moment the page is opened; nothing about the owner, places or trips is in them.
(function () {
  'use strict';
  const A = window.App, { T, f, u, n, esc, el } = A, id = A.demo ? 'demo' : location.hash.slice(1).split('&')[0], mark = el.innerHTML;
  const date = t => A.date(t, { day: 'numeric', month: 'long', year: 'numeric' }), item = (l, v) => (v == null ? '' : '<div><dt>' + l + '</dt><dd>' + v + '</dd></div>'), val = (x, d, unit) => (n(x) == null ? null : u(x, d, unit));
  const bar = (l, x, col) => (n(x) == null ? '' : '<div class="hb"><span>' + l + '</span><i dir="ltr"><u style="width:' + Math.max(2, Math.min(100, (x - 50) * 2)) + '%;background:' + col + '"></u></i><b dir="ltr">' + f(x) + '%</b></div>');
  let P = null;
  function draw() {
    const p = P, k = p.pack, c = p.capacity, h = p.health || {}, s = p.use || {}, ce = p.cells || {}, fix = (p.corrected || []), ir = ce.ir_each || [], top = Math.max(...ir, 0.01);
    document.title = T('pp_title') + ' · EcoSafar';
    const conv = /^\d{4}-\d\d-\d\d/.test(p.car.converted) ? date(A.dayDate(p.car.converted.slice(0, 10))) : esc(p.car.converted || '');
    el.innerHTML = (A.demo ? '<div class="demo">' + T('demo_bar') + '<a href="../' + (A.lang === 'ur' ? 'ur/' : '') + '">' + T('website') + '</a></div>' : '') +
      '<main class="paper"><div class="head"><a class="word" dir="ltr" href="../' + (A.lang === 'ur' ? 'ur/' : '') + '"><b>Eco</b><i>Safar</i></a><div><button class="btn" id="lang">' + (A.lang === 'ur' ? 'English' : 'اردو') + '</button><button class="btn" id="print">' + A.ic('print') + T('pp_print') + '</button></div></div>' +
      '<h1>' + T('pp_title') + '</h1><p class="sub">' + esc(p.car.model) + (conv ? ' · ' + T('pp_when') + ': ' + conv : '') + '</p>' +
      '<section class="score"><div class="big" dir="ltr">' + (c ? f(c.soh) + '<small>%</small>' : '–') + '</div><p>' + (c ? T('pp_health') + '<br><span class="soft" style="font-size:16px">' + (c.sessions > 1 ? T('pp_how', { n: c.sessions, d: date(c.to) }) : T('pp_how1', { d: date(c.to) })) + '</span>' : T('not_yet') + '<br><span class="soft" style="font-size:16px">' + T('not_yet_p') + '</span>') + '</p><div class="qr">' + EcoQr.svg(A.link('passport', id), '#0f2430') + '<small>' + T('pp_scan') + '</small></div></section>' +
      bar(T('measured'), c && c.soh, 'var(--green)') + bar(T('bms'), h.bms, 'var(--blue)') + bar(T('expected'), h.expected, 'var(--violet)') +
      fix.map(x => '<p class="fix">' + T('corrected', { what: T(x.unit === 'Ah' ? 'capacity' : 'health'), v: f(x.value) + ' ' + esc(x.unit), m: x.measured == null ? '–' : f(x.measured) + ' ' + esc(x.unit), why: esc(x.reason) }) + '</p>').join('') +
      '<h2>' + T('pp_pack') + '</h2><dl>' + item(T('pp_real'), c ? u(c.ah, 0, 'Ah') + ' <small><bdi dir="ltr">' + f(c.kwh, 1) + ' kWh</bdi></small>' : null) + item(T('pp_new'), u(k.ah, 0, 'Ah') + ' <small><bdi dir="ltr">' + f(k.kwh, 1) + ' kWh</bdi></small>') + item(T('pp_chem'), T('pp_cells', { n: k.cells }) + ' <small><bdi dir="ltr">' + f(k.volts, 1) + ' V</bdi></small>') + (k.bms ? item('BMS', '<bdi dir="ltr" style="font-size:18px">' + esc(k.bms) + '</bdi>') : '') + '</dl>' +
      '<h2>' + T('pp_use') + '</h2><dl>' + item(T('cycles'), val(s.cycles, 0)) + item(T('out_total'), val(s.kwh_out, 0, T('kwh'))) + item(T('pp_km'), val(s.odo_km, 0, T('km'))) + item(T('pp_day'), val(s.daily_pct, 0, '%')) + item(T('pp_to'), val(s.charge_to, 0, '%')) + item(T('pp_hot'), val(s.charge_hot, 0, '°C')) + item(T('until80'), h.years_left == null ? null : u(h.years_left, 0, T('years'))) + '</dl>' +
      (ir.length ? '<h2>' + T('pp_each') + '</h2><p class="soft">' + T('pp_even') + '</p><div class="irs" dir="ltr">' + ir.map((x, i) => '<i style="height:' + Math.max(4, x / top * 100) + '%" title="' + (i + 1) + ': ' + f(x, 2) + ' mΩ"></i>').join('') + '</div><div class="nums" dir="ltr">' + ir.map((x, i) => '<span>' + (i + 1) + '</span>').join('') + '</div><dl style="margin-top:14px">' + item(T('resist'), '<bdi dir="ltr">' + f(ce.ir.min, 2) + ' – ' + f(ce.ir.max, 2) + ' <small>mΩ</small></bdi>') + item(T('pp_spread'), val(ce.spread_mv, 0, 'mV')) + '</dl>' : '') +
      '<p class="fine">' + (p.alarms ? T('pp_alarm', { t: esc(p.alarms) }) : T('pp_fine')) + ' ' + T('pp_made', { t: date(p.made) + ', ' + A.hm(p.made), s: A.ago(p.seen) }) + '</p></main>';
    document.getElementById('lang').onclick = () => { A.setLang(A.lang === 'ur' ? 'en' : 'ur', true); draw(); }; document.getElementById('print').onclick = () => print();
  }
  const gone = (t, more) => { el.innerHTML = '<div class="boot" style="color:#eaf4f8;text-align:center;padding:24px"><div>' + mark.replace(/^<div class="boot">|<\/div>$/g, '') + '<h1 style="font-size:28px;margin:20px 0 10px">' + t + '</h1><p>' + (more || '') + '</p><p style="margin-top:14px"><a style="color:#5fd0f2" href="../">EcoSafar</a></p></div></div>'; };
  if (!A.demo && !/^[0-9a-f]{24}$/.test(id)) gone(T('pp_gone')); else A.ready.then(() => A.api({ web: 'pass', id })).then(r => { P = r; draw(); }, e => gone(e.ended ? T('pp_gone') : e.setup ? T('in_setup') : esc(e.message)));
})();
