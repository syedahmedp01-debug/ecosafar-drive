// The public pages: comparing the two cars, the savings, the range, the enquiry form.
(function () {
  'use strict';
  if (!window.ResizeObserver) window.ResizeObserver = class { constructor(f) { this.f = f; } observe() { addEventListener('resize', this.f); } disconnect() { removeEventListener('resize', this.f); } }; // before iOS 13.4
  const D = window.ES_SITE, T = D.text, ur = D.lang === 'ur', $ = id => document.getElementById(id), $$ = (s, e) => Array.from((e || document).querySelectorAll(s));
  // the same figures as the Drive app and the server (lib/logic/engine.dart, cloud/EcoSafarFleet.gs)
  const WH_KM = 110, LOSS = 0.92, KG = 900, CRR = 0.012, CDA = 0.65, KWH = 24 * 3.2 * 305 / 1000, CO2_L = 2.31, CO2_KWH = 0.45;
  const num = v => Math.round(v).toLocaleString('en-US'), rs = v => 'Rs ' + num(v), say = (k, v) => Object.keys(v || {}).reduce((s, x) => s.split('{' + x + '}').join(v[x]), T[k]);
  let petrol = D.petrol, unit = D.unit;
  const calm = matchMedia('(prefers-reduced-motion:reduce)').matches;

  // ---- petrol car and electric car, one line between them
  const stage = $('stage');
  if (stage) {
    const s = new EcoScene($('scene'), { split: true, state: 'charging', motor: true, soc: 18 }), wipe = $('wipe'), cut = $('cut'), pump = stage.querySelector('.pump'), home = stage.querySelector('.home');
    const place = v => { s.cut = v / 100; cut.style.left = v + '%'; pump.classList.toggle('dim', v < 22); home.classList.toggle('dim', v > 78); if (calm || !s.raf) s.draw(); };
    wipe.addEventListener('input', () => { stage.classList.add('moved'); auto = 0; place(+wipe.value); });
    let auto = calm ? 0 : 1;
    place(50);
    // the meters run while the battery fills; the line shows once that it can be moved
    const t0 = performance.now(), show = k => { const p = 200 / 14 * petrol, e = 200 * WH_KM / 1000 / LOSS * unit; $('mp').textContent = num(p * k); $('mh').textContent = num(e * k); };
    if (calm) { show(1); s.set({ soc: 92 }); } else (function run(x) {
      const k = Math.min(1, Math.max(0, x - t0) / 3200), q = 1 - Math.pow(1 - k, 3);
      show(q); s.o.soc = 18 + 74 * q;
      if (auto) { const u = Math.min(1, Math.max(0, x - t0 - 500) / 2600), v = 50 + Math.sin(u * Math.PI * 2) * 16 * (1 - u * 0.35); place(v); wipe.value = v; }
      if (k < 1) requestAnimationFrame(run); else auto = 0;
    })(t0);
    s.onprice = () => show(1);
    window.addEventListener('es-price', () => show(1));
  }

  // ---- savings
  const calc = $('calc');
  function save() {
    const val = (id, low) => Math.max(low, parseFloat($(id).value) || 0), km = +$('km').value, own = +calc.elements.solar.value;
    const p = km / val('kl', 1) * val('pl', 0), kwh = km * WH_KM / 1000 / LOSS, e = kwh * (1 - own) * val('un', 0), keep = p - e, top = Math.max(p, e, 1), q = val('quote', 0);
    $('okm').textContent = num(km) + ' km'; $('keep').textContent = num(Math.max(0, keep));
    $('vp').textContent = rs(p); $('ve').textContent = rs(e); $('bp').style.width = p / top * 100 + '%'; $('be').style.width = e / top * 100 + '%';
    $('y1').textContent = rs(Math.max(0, keep) * 12); $('y5').textContent = rs(Math.max(0, keep) * 60);
    $('co2').textContent = num(Math.max(0, 12 * (km / val('kl', 1) * CO2_L - kwh * (1 - own) * CO2_KWH)));
    let back = '';
    if (q > 0) { const m = keep > 0 ? Math.ceil(q / keep) : 999; back = m > 240 ? T.not_back : say('paid_back', { n: m < 24 ? say('months', { n: m }) : say('years', { n: (m / 12).toFixed(1).replace('.0', '') }) }); }
    $('back').textContent = back;
  }
  if (calc) { calc.addEventListener('input', save); calc.addEventListener('submit', e => e.preventDefault()); save(); }

  // ---- range on four roads, hills counted
  const roads = $('roads');
  function whKm(v, kg) { // at a steady speed, 8 % more for traffic and wind; in the city what the cars really use
    if (v === 'city') return WH_KM * (kg + 180) / (KG + 180);
    const s = v / 3.6; return ((CRR * kg * 9.81 + 0.6 * CDA * s * s) / 3.6 / 0.8 + 190 / v) * 1.08;
  }
  function reach(stops, use, kg) { // km until the battery is down to its reserve
    let left = KWH * 0.95 * 1000, at = 0, h = 534;
    const legs = stops.map(s => [s[2], s[3]]).concat([[600, null]]);
    for (const [km, up] of legs) {
      const d = km - at, rise = up == null ? 0 : up - h, climb = rise > 0 ? kg * 9.81 * rise / 3600 / 0.8 : kg * 9.81 * rise / 3600 * 0.45, need = d * use + climb;
      if (need >= left) return at + left / Math.max(1, need / d);
      left -= need; at = km; if (up != null) h = up;
    }
    return at;
  }
  function range() {
    const v = (document.querySelector('input[name=speed]:checked') || {}).value || 'city', crew = +(document.querySelector('input[name=crew]:checked') || { value: 1 }).value;
    const kg = KG + 70 * (crew - 1), use = whKm(v === 'city' ? v : +v, kg), flat = KWH * 950 / use;
    $('far').textContent = Math.round(flat / 5) * 5;
    let best = null;
    $$('.road', roads).forEach((el, i) => {
      const r = D.roads[i], far = reach(r.stops, use, kg), back = r.stops.slice().reverse().map(s => s);
      el.querySelector('u').style.width = Math.min(100 + 12, far / 300 * 100) + '%';
      $$('.town', el).forEach((t, j) => t.classList.toggle('in', r.stops[j][2] <= far));
      r.stops.forEach((s, j) => { // there and back: the same hills the other way round
        const down = s[3] - 534, kwh = 2 * s[2] * use + kg * 9.81 * Math.abs(down) / 3600 * (1 / 0.8 - 0.45);
        if (kwh <= KWH * 950 && (!best || s[2] > best[2])) best = s;
      });
    });
    $('round').textContent = best ? say('there_back', { town: ur ? best[1] : best[0] }) : '';
  }
  if (roads) { $$('.how input').forEach(x => x.addEventListener('change', range)); $$('.town').forEach(t => { t.querySelector('b').dataset.km = t.dataset.km; });
    // town names above and below the road, the far ones first; a name without room is left out
    const names = () => $$('.road', roads).forEach(el => {
      const used = { up: [], lo: [] };
      $$('.town', el).reverse().forEach(t => {
        t.classList.remove('lo', 'no'); const w = t.querySelector('b').offsetWidth / 2 + 5, x = t.offsetLeft, free = k => used[k].every(u => Math.abs(u[0] - x) > u[1] + w);
        const k = used.up.length > used.lo.length ? (free('lo') ? 'lo' : free('up') ? 'up' : '') : (free('up') ? 'up' : free('lo') ? 'lo' : '');
        if (k) used[k].push([x, w]); t.classList.toggle('lo', k === 'lo'); t.classList.toggle('no', !k);
      });
    });
    names(); new ResizeObserver(names).observe(roads); if (document.fonts) document.fonts.ready.then(names);
    range(); }

  // ---- the demo loads when it comes near
  const demo = $('demo');
  if (demo) new IntersectionObserver((e, o) => { if (e.some(x => x.isIntersecting)) { demo.src = demo.dataset.src; o.disconnect(); } }, { rootMargin: '600px' }).observe(demo);

  // ---- this page is 100 km long
  const trip = $('trip');
  if (trip) {
    const drive = () => { const h = document.documentElement, k = Math.min(1, scrollY / Math.max(1, h.scrollHeight - innerHeight)), km = k * 100; trip.classList.toggle('on', scrollY > 300); trip.querySelector('u').style.width = 100 - km * WH_KM / (KWH * 950) * 100 + '%'; trip.querySelector('b').textContent = Math.round(km) + ' km'; };
    addEventListener('scroll', drive, { passive: true }); drive();
    const odo = () => { $('odo').innerHTML = ''; $('odo').append(say('odo', { km: 100, p: num(100 / 14 * petrol), e: num(100 * WH_KM / 1000 / LOSS * unit) })); };
    odo(); addEventListener('es-price', odo);
  }

  // ---- enquiry
  const lead = $('lead');
  if (lead) {
    const said = $('said'), field = n => lead.elements[n], wa = $('wa');
    const words = () => [T.wa_text, field('name').value, field('city').value, field('car').value, field('text').value].filter(x => x.trim()).join('\n');
    const byWa = () => { const a = document.createElement('a'); a.href = wa.href.split('?')[0] + '?text=' + encodeURIComponent(words()); a.rel = 'noopener'; a.textContent = T.f_wa; return a; };
    lead.addEventListener('submit', async e => {
      e.preventDefault();
      const name = field('name').value.trim(), phone = field('phone').value.trim(), digits = phone.replace(/\D/g, '');
      ['name', 'phone'].forEach(n => field(n).removeAttribute('aria-invalid'));
      const bad = name.length < 2 ? ['name', T.f_bad_name] : digits.length < 10 || digits.length > 15 ? ['phone', T.f_bad_phone] : null;
      if (bad) { field(bad[0]).setAttribute('aria-invalid', 'true'); field(bad[0]).focus(); said.textContent = bad[1]; return; }
      const b = lead.querySelector('button'); b.disabled = true; b.textContent = T.f_sending; said.textContent = '';
      try {
        await EcoApi.call({ web: 'lead', name, phone, city: field('city').value, car: field('car').value, text: field('text').value, km: calc ? +$('km').value : null, lang: D.lang, hp: field('hp').value });
        said.textContent = say('f_ok', { name, phone }); lead.reset();
      } catch (err) { said.textContent = (err.limit ? err.message : T.f_fail) + ' '; said.append(byWa()); }
      b.disabled = false; b.textContent = T.f_send;
    });
  }

  // ---- the owner's own prices, when the server is connected (asked once a day)
  const use = r => { if (!r) return; petrol = +r.petrol || petrol; unit = +r.kwh || unit; if (petrol !== D.petrol && $('src')) $('src').textContent = ''; if (calc && !calc.dataset.touched) { $('pl').value = petrol; $('un').value = unit; save(); } dispatchEvent(new Event('es-price')); };
  if (calc) calc.addEventListener('input', e => { if (/^(pl|un)$/.test(e.target.id)) calc.dataset.touched = 1; });
  let kept = null; try { kept = JSON.parse(localStorage.getItem('es_prices')); } catch (e) { kept = null; }
  if (kept && Date.now() - kept.at < 864e5) use(kept);
  else if (/^https?:/.test(location.protocol) && D.live) EcoApi.call({ web: 'hello' }).then(r => { try { localStorage.setItem('es_prices', JSON.stringify({ at: Date.now(), petrol: r.petrol, kwh: r.kwh })); } catch (e) { return; } use(r); }, () => {});
})();
