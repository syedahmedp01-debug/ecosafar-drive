// The driver app works out its battery figures with the same method as the server. This writes
// test/fixtures/parity.json: made-up logs and what cloud/EcoSafarFleet.gs makes of them. The Dart
// test (test/battery_analysis_test.dart) must come to the same figures.
// Run again whenever the "derived figures" part of the server changes:
//   node tool/ci/parity_fixture.js
process.env.TZ = 'UTC';
const fs = require('fs'), vm = require('vm'), path = require('path');
const root = path.join(__dirname, '..', '..');
const iso = d => d.toISOString().slice(0, 19).replace('T', ' ');
const ctx = vm.createContext({ console, Utilities: { formatDate: (d, tz, f) => iso(d).slice(0, f.length), parseDate: s => new Date(s.replace(' ', 'T') + 'Z') } });
vm.runInContext(fs.readFileSync(path.join(root, 'cloud', 'EcoSafarFleet.gs'), 'utf8'), ctx);

const D = 86400000, H = 3600000, T0 = Date.UTC(2026, 0, 5);
const HOME = [10, 20], SHOP = [10.05, 20.02]; // nowhere real
// [start ms, seconds, step s, A, SOC from, SOC to, lowest cell, highest cell, km/h, place]
const seg = [];
const add = (t, s, a, s0, s1, lo, hi, spd = 0, at = HOME, step = 30) => { seg.push([t, s, step, a, s0, s1, lo, hi, spd, at[0], at[1]]); return t + s * 1000; };
// day 1: honest charge to 100 %, then empty to 6 % and rested; charged at night with a gap
let t = add(T0 + H, 3 * 3600, 36, 62, 100, 3.40, 3.45);
t = add(t + 30000, 600, 0, 100, 100, 3.34, 3.35);
t = add(t + 30000, 5 * 3600, -52, 100, 6, 3.18, 3.21, 42, SHOP);
t = add(t + 30000, 1200, -0.5, 6, 6, 3.20, 3.22, 0, SHOP);
t = add(T0 + 17 * H, 2 * 3600, 37, 6, 30, 3.33, 3.35);
t = add(t + 40 * 60000, 2 * 3600, 37, 38, 62, 3.34, 3.36); // 40 min without data in between
// day 2: BMS jumps from 78 to 100 % when one cell is high; keeps charging a little; then a drive
t = add(T0 + D + 2 * H, 2 * 3600, 30, 58, 78, 3.35, 3.41);
t = add(t + 10000, 900, 28, 100, 100, 3.36, 3.60);
t = add(T0 + D + 8 * H, 3 * 3600, -40, 100, 60, 3.24, 3.27, 38, SHOP);
t = add(t + 30000, 2 * 3600, -0.4, 60, 60, 3.27, 3.28, 0, SHOP);
// charge nobody saw (phone at home, car at the charger): 60 -> 85 %
t = add(T0 + D + 20 * H, 1800, -0.3, 85, 85, 3.31, 3.32);
// day 3: slow false rise 80 -> 100 % in 25 min, then honest counting later
t = add(T0 + 2 * D + 6 * H, 1500, 31, 85, 100, 3.40, 3.52);
t = add(T0 + 2 * D + 9 * H, 4 * 3600, -45, 100, 42, 3.22, 3.25, 50, SHOP);
t = add(T0 + 2 * D + 19 * H, 4.5 * 3600, 38, 42, 98, 3.36, 3.42);
t = add(t + 30000, 1200, 38, 98, 100, 3.38, 3.44);
// day 4 to 6: ordinary days
for (let d = 3; d < 6; d++) {
  add(T0 + d * D + 8 * H, 2 * 3600, -48, 96, 66, 3.25, 3.28, 45, SHOP);
  add(T0 + d * D + 12 * H, 600, 12, 66, 66, 3.29, 3.30, 20, SHOP); // rolling downhill: regen, not charging
  add(T0 + d * D + 15 * H, 1.5 * 3600, -44, 66, 45, 3.22, 3.26, 45, HOME);
  add(T0 + d * D + 20 * H, (d === 4 ? 4.6 : 3.6) * 3600, 37, 45, 95, 3.35, 3.40, 0, d === 5 ? SHOP : HOME); // one goes on after midnight
}

const pad = x => String(x).padStart(2, '0');
const files = {};
seg.forEach(([s, secs, step, a, s0, s1, lo, hi, spd, lat, lon]) => {
  const n = Math.floor(secs / step);
  for (let k = 0; k <= n; k++) {
    const q = s + k * step * 1000, soc = Math.floor(s0 + (s1 - s0) * k / n + 0.5);
    const line = [iso(new Date(q)), ((lo + hi) * 12).toFixed(2), a, soc, lo, hi, 25, 30, spd, lat, lon].join(',');
    const day = iso(new Date(q)).slice(0, 10);
    (files[day] = files[day] || []).push(line);
  }
});
const NOM = 305, d = { days: {} };
Object.keys(files).sort().forEach(k => { d.days[k] = ctx.deriveBattery_(ctx.csvRows_(files[k].join('\n'), 'UTC')); });
const rows = ctx.joinRows_(d), chk = ctx.socCheck_(rows, NOM), sessions = ctx.sessions_(d, rows, chk, NOM, [], [], 60);
const cap = ctx.capacity_(rows, chk, NOM, 305, {}), places = ctx.places_(sessions, 'UTC');
const next = ctx.nextCharge_(sessions, places, rows, 60, false), daily = Object.values(ctx.socDaily_(d, chk));

// a drive with GPS jumps, a tunnel and a stop
const gps = [];
for (let i = 0, lat = 10, v = 0; i < 900; i++) {
  v = i > 860 ? Math.max(0, v - 2.5) : i > 300 && i < 360 ? 0 : Math.min(70, v + 1.6);
  lat += v / 3.6 * 2 / 111195;
  if (i > 500 && i < 540) continue;
  const jump = (i >= 100 && i < 103) || (i >= 400 && i < 430);
  gps.push([T0 + 9 * H + i * 2000, Number((lat + (jump ? 0.09 : 0)).toFixed(6)), 20, Number(v.toFixed(1)), 5]);
}
const c = ctx.cleanTrack_(gps, []), st = ctx.trackStats_(c);

const out = {
  segments: seg, nominal: NOM, rows: rows.length, off: chk.off, now: chk.now,
  false_full: chk.falseFull.map(x => [x.t, x.shown, x.real]), fulls: chk.fulls.length,
  capacity: [cap.real_ah, cap.min_ah, cap.confidence, cap.sessions],
  sessions: sessions.map(s => [s.start, s.end, s.soc_start, s.soc_end, s.soc_real_end, s.ah, s.wh, s.est_ah, s.parts, s.gap_ms, s.full, !!s.false_full]),
  places: places.map(p => [p.n, p.share, p.label]),
  next: next && [next.usual_soc, next.soc_per_day, next.hours],
  daily: daily.map(x => [x.day, x.used, x.charged, x.start, x.end, x.min, x.max]),
  track: { points: gps, km: st.km, brake_wh: st.brake_wh, max_spd: st.max_spd, dropped: st.dropped, breaks: c.breaks.length },
};
fs.mkdirSync(path.join(root, 'test', 'fixtures'), { recursive: true });
fs.writeFileSync(path.join(root, 'test', 'fixtures', 'parity.json'), JSON.stringify(out));
console.log('rows', out.rows, 'false full', out.false_full, 'capacity', out.capacity, 'sessions', out.sessions.length, 'track', { ...out.track, points: gps.length });
if (process.argv.includes('-v')) console.log(out.sessions, out.daily, out.places, out.next, out.off);
