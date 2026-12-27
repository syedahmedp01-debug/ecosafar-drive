// A live trip for anyone who has the link: where the car is, how fast, how full, until the time is over.
(function () {
  'use strict';
  const A = window.App, { T, f, el, esc } = A, id = A.demo ? 'demo' : location.hash.slice(1).split('&')[0], $ = s => document.querySelector(s), mark = el.innerHTML;
  let map = null, mk = null, last = null, trail = [], line = null, follow = true, timer = 0, fails = 0;
  document.title = T('lv_title') + ' · EcoSafar';
  function end(h, p) { clearTimeout(timer); if (map) { map.remove(); map = null; } el.innerHTML = '<div class="end"><div>' + mark.replace(/^<div class="boot">|<\/div>$/g, '') + '<h1>' + h + '</h1><p>' + p + '</p><p><a href="../' + (A.lang === 'ur' ? 'ur/' : '') + '">EcoSafar</a></p></div></div>'; }
  function open(r) {
    el.innerHTML = '<div class="wrap"><div style="position:relative"><div id="map" class="map"></div><div class="float"><span class="chip" id="st"><i></i><span></span></span><button class="chip" id="lang">' + (A.lang === 'ur' ? 'English' : 'اردو') + '</button></div></div><div class="panel"><div class="num"><bdi id="spd">–</bdi> <small>' + T('kmh') + '</small></div><div><h1 id="who"></h1><p class="soft" id="note"></p></div><div class="r"><b id="soc"></b><div class="batt" dir="ltr"><i id="bat"></i></div></div><div class="foot"><span class="soft" id="till"></span><a class="word" dir="ltr" href="../' + (A.lang === 'ur' ? 'ur/' : '') + '"><b>Eco</b><i>Safar</i></a></div></div></div>';
    map = A.map($('#map'), {}); L.control.zoom({ position: 'bottomleft' }).addTo(map); map.setView([33.69, 73.05], 12); line = L.polyline(trail, { color: '#0090c8', weight: 5, opacity: 0.85 }).addTo(map); mk = null;
    map.on('dragstart', () => { follow = false; $('#st').classList.add('btnlike'); });
    $('#lang').onclick = () => { A.setLang(A.lang === 'ur' ? 'en' : 'ur', true); map.remove(); open(r); show(r); };
    $('#st').onclick = () => { follow = true; if (last) map.setView(last, Math.max(15, map.getZoom())); };
  }
  function show(r) {
    const p = r.pos || {}, now = A.demo ? A.now() : r.now, age = now - (p.at || 0), on = p.at && age < 9e4;
    $('#who').textContent = r.name || T('lv_title'); $('#till').textContent = T('lv_until', { t: A.day(r.until) === T('today') ? A.hm(r.until) : A.day(r.until) + ' ' + A.hm(r.until) });
    $('#st').className = 'chip' + (on ? ' on' : ''); $('#st span').textContent = p.lat == null ? T('lv_wait') : on ? T('s_' + (p.mode || 'Parked')) : A.ago(A.demo ? p.at : p.at + Date.now() - r.now);
    $('#spd').textContent = on && p.spd != null ? f(p.spd) : '–'; $('#soc').textContent = p.soc == null ? '' : f(p.soc) + '%'; $('#bat').style.width = Math.max(4, p.soc || 0) + '%'; $('#bat').style.background = p.soc <= 20 ? 'var(--red)' : 'var(--green)';
    $('#note').textContent = p.lat == null ? '' : on ? T('live') : T('lv_old', { t: A.ago(A.demo ? p.at : p.at + Date.now() - r.now) });
    if (p.lat == null) return;
    const ll = [p.lat, p.lon];
    if (!mk) { mk = A.dot(ll, 'car' + (p.mode === 'Driving' ? ' go' : ''), A.ic('car')).addTo(map); map.setView(ll, 15); } else A.glide(mk, ll);
    if (!last || last[0] !== ll[0] || last[1] !== ll[1]) { if (last && A.metres(last, ll) > 3000) trail = []; trail.push(ll); if (trail.length > 1500) trail.shift(); line.setLatLngs(trail); last = ll; if (follow) map.panTo(ll, { animate: true, duration: 1 }); }
  }
  async function look() {
    clearTimeout(timer);
    if (document.hidden) { timer = setTimeout(look, 4000); return; }
    let wait = A.demo ? 2500 : 8000;
    try {
      const r = await A.api({ web: 'view', id }); fails = 0;
      if (!map) open(r); show(r);
      if (!(r.pos && r.pos.at && (A.demo ? 0 : r.now - r.pos.at) < 18e4)) wait = 15000; // standing still or no signal: ask less often
    } catch (e) {
      if (e.ended) { end(T('lv_end'), T('lv_end_p')); return; }
      if (e.setup) { end(T('in_setup'), ''); return; }
      wait = Math.min(60000, 8000 * Math.pow(2, fails++)); if (!map && fails > 2) { end(esc(e.message), ''); return; }
    }
    timer = setTimeout(look, wait);
  }
  document.addEventListener('visibilitychange', () => { if (!document.hidden) look(); });
  if (!A.demo && !/^[0-9a-f]{24}$/.test(id)) end(T('lv_end'), T('lv_end_p')); else A.ready.then(look);
})();
