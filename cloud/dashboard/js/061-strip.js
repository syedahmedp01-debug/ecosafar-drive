// ------------------------------------------------------------------ hour strips: when a car drove and charged
const stripKey = () => '<i class="key" style="background:var(--c1)"></i>driving <i class="key" style="background:var(--teal)"></i>charging';
function stripRow(name, from, trips, ses, side, go) {
  const end = from + 86400000, now = Date.now();
  const part = (s, e, col, t) => {
    const a = Math.max(s, from), b = Math.min(e, end);
    return b <= a ? '' : '<i style="left:' + ((a - from) / 864000).toFixed(2) + '%;width:' + Math.max(0.35, (b - a) / 864000).toFixed(2) + '%;background:' + col + '" title="' + esc(t) + '"></i>';
  };
  return '<div class="hs"' + (go ? ' data-do="open" ' + arg(go) + ' style="cursor:pointer"' : '') + '><b>' + name + '</b><div class="tr">' +
    ses.map(x => part(x.start, x.end, 'var(--teal)', 'Charging ' + hm(x.start) + ' to ' + hm(x.end) + ', ' + f(x.wh / 1000, 1) + ' units')).join('') +
    trips.map(x => part(x.start, x.end, 'var(--c1)', 'Driving ' + hm(x.start) + ' to ' + hm(x.end) + ', ' + f(x.km, 1) + ' km')).join('') +
    (now > from && now < end ? '<u style="left:' + ((now - from) / 864000).toFixed(1) + '%"></u>' : '') + '</div><span class="num">' + side + '</span></div>';
}
const stripAxis = '<div class="hs ax"><b></b><div class="tr">' + [0, 6, 12, 18, 24].map(h => '<span style="left:' + h / 24 * 100 + '%">' + pad(h) + '</span>').join('') + '</div><span></span></div>';
const midnight = back => { const d = new Date(); d.setHours(0, 0, 0, 0); d.setDate(d.getDate() - (back || 0)); return d.getTime(); };
const realKm = t => (t.clean ? (t.clean.ghost ? 0 : n(t.clean.km) != null ? t.clean.km : n(t.km) || 0) : n(t.km) || 0);
function stripDay(name, from, r, go) {
  const hit = x => x.end > from && x.start < from + 86400000, trips = (r.trips || []).filter(hit), ses = sessionsOf(r).filter(hit);
  const km = sum(trips.filter(t => t.start >= from), realKm);
  return stripRow(name, from, trips, ses, km ? f(km) + ' km' : '—', go);
}
function fleetStrip() {
  const l = S.cars.filter(c => hist(c.vehicle)); if (!l.length) return histCount() < S.cars.length ? loading() : emptyBox('car', 'No cars yet.');
  return l.map(c => stripDay(esc(c.vehicle), midnight(), hist(c.vehicle), c.vehicle + '|drive')).join('') + stripAxis;
}
function carStrip(r) {
  let h = ''; for (let i = 0; i < 14; i++) h += stripDay(dayLabel(ymd(new Date(midnight(i)))), midnight(i), r);
  return h + stripAxis;
}
