// /fleet/?demo: Fleet Control with four cars that don't exist, for showing it to somebody. Nothing is sent anywhere.
(function () {
  if (!new URLSearchParams(location.search).has('demo')) return;
  window.ES_DEMO = true;
  let D = null, shift = 0; const t0 = Date.now();
  const got = fetch('%%DATA%%').then(r => r.json()).then(d => { D = d; shift = t0 - d.made; });
  const days = () => Math.round((new Date(new Date().toISOString().slice(0, 10)) - new Date(new Date(D.made).toISOString().slice(0, 10))) / 864e5);
  const move = (o, key) => {
    if (typeof o === 'number') return o > 1.6e12 && o < 2.2e12 ? o + shift : o;
    if (Array.isArray(o)) return o.map(v => move(v, key));
    if (o && typeof o === 'object') { const r = {}; Object.keys(o).forEach(k => { r[k] = (k === 'day' || k === 'from') && /^\d{4}-\d\d-\d\d$/.test(o[k]) ? new Date(Date.parse(o[k]) + days() * 864e5).toISOString().slice(0, 10) : move(o[k], k); }); return r; }
    return o;
  };
  const ok = {ok: true, version: 11};
  async function call(b) {
    await got; await new Promise(r => setTimeout(r, 80));
    switch (b.action) {
      case 'hello': return {ok: true, version: 11, hasPassword: true};
      case 'login': return Object.assign({sheet: '', folder: ''}, ok);
      case 'fleet': case 'customers': case 'leads': return move(D[b.action]);
      case 'live': { // the first car drives on along its last route, back and forth
        const p = D.track['ES-01|0'].points, k = Math.floor((Date.now() - t0) / 4000) % (2 * p.length), q = p[k < p.length ? p.length - 1 - k : k - p.length], l = move(D.live); l.now = Date.now();
        l.live.forEach(x => { x.at = Date.now(); if (x.vehicle === 'ES01' && q) { x.lat = q[1]; x.lon = q[2]; x.spd = q[3]; } }); return l; }
      case 'vehicle': return move(D.vehicle[b.vehicle]);
      case 'track': { const near = Object.keys(D.track).filter(k => k.indexOf(b.vehicle + '|') === 0), day = b.day ? Math.round((new Date(new Date().toISOString().slice(0, 10)) - new Date(b.day)) / 864e5) : 0; const t = move(D.track[b.vehicle + '|' + day] || {ok: true, points: [], breaks: [], dropped: 0}); if (!b.day && near.length) { const all = [].concat.apply([], near.reverse().map(k => move(D.track[k]).points)); t.points = all.filter(x => x[0] >= b.start - 6e4 && x[0] <= b.end + 6e4); } return t; }
      case 'chargeCurve': return move(D.curve[b.vehicle + '|' + (b.start - shift)] || {ok: true, points: [], gaps: []});
      case 'socMap': return D.map[b.vehicle] ? move(D.map[b.vehicle]) : {ok: true, rows: [], cells: [], days: 0, note: ''};
      case 'aiStatus': return {ok: true, set: false};
      case 'insights': return Object.assign({none: true}, ok);
      case 'commands': return Object.assign({commands: []}, ok);
      default: throw new Error('This is a demo: nothing can be changed here');
    }
  }
  window.EcoApi = {base: '', server: () => '', call: call};
})();
