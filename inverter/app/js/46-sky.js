// ---------------------------------------------------------------- the sun, the weather, and what the panels make of it
// Only arithmetic here, tested in test/learn_test.js. Directions: 0 north, 90 east, 180 south, 270 west.
// The two long searches are function*: they stop for breath at every yield, so the page stays alive on a slow phone.
const RAD = Math.PI / 180, HOUR = 3600, turned = (a, b) => Math.abs((a - b + 540) % 360 - 180);

// Where the sun stands, as an arrow of length 1: [to the east, to the north, up]. Good to a tenth of a degree.
function sunAt(t, lat, lon) {
  const d = t / 86400 - 10957.5, g = (357.529 + .98560028 * d) * RAD, q = 280.459 + .98564736 * d, l = (q + 1.915 * Math.sin(g) + .02 * Math.sin(2 * g)) * RAD, e = 23.439 * RAD;
  const ra = Math.atan2(Math.cos(e) * Math.sin(l), Math.cos(l)), dec = Math.asin(Math.sin(e) * Math.sin(l)), h = ((18.697374558 + 24.06570982441908 * d) % 24) * 15 * RAD + lon * RAD - ra, f = lat * RAD;
  return [-Math.cos(dec) * Math.sin(h), Math.cos(f) * Math.sin(dec) - Math.sin(f) * Math.cos(dec) * Math.cos(h), Math.sin(f) * Math.sin(dec) + Math.cos(f) * Math.cos(dec) * Math.cos(h)];
}
// What the sky gives without a cloud, W per m²: [on level ground, straight from the sun, from the rest of the sky]
function clearSky(up) {
  if (up < .02) return [0, 0, 0];
  const all = 1098 * up * Math.exp(-.057 / up), beam = 1353 * Math.pow(.7, Math.pow(1 / (up + .50572 * Math.pow(Math.asin(up) / RAD + 6.07995, -1.6364)), .678));
  const direct = Math.min(beam, .92 * all / up);
  return [all, direct, all - direct * up];
}
const facing = (az, tilt) => [Math.sin(tilt * RAD) * Math.sin(az * RAD), Math.sin(tilt * RAD) * Math.cos(az * RAD), Math.cos(tilt * RAD)];
// One hour of weather, ready for any plane: three moments of the sun, and the light of the hour.
// w: [on level ground, straight from the sun, from the sky, °C, clouds %, rain mm]
function lightOf(t, w, lat, lon) {
  const s = [600, 1800, 3000].map(x => sunAt(t + x, lat, lon));
  return {t, s, all: w[0], beam: w[1], sky: w[2], warm: w[3], up: (Math.max(0, s[0][2]) + Math.max(0, s[1][2]) + Math.max(0, s[2][2])) / 3};
}
// The light on a plane with that arrow, already less what warm panels lose: 1 is the full sun of the laboratory.
function onPlane(l, n) {
  let beam = 0, ring = 0;
  for (const s of l.s) if (s[2] > 0) {
    const c = s[0] * n[0] + s[1] * n[1] + s[2] * n[2];
    if (c > .05) { beam += c * (1 - .05 * (1 / c - 1)); ring += c / Math.max(.1, s[2]); }  // glass throws light back when it comes flat
  }
  const near = Math.min(1, l.beam / 1950), m = l.s.length;  // so much of the light of the sky comes from around the sun
  const x = l.beam * beam / m + l.sky * (near * ring / m + (1 - near) * (1 + n[2]) / 2) + l.all * .1 * (1 - n[2]);
  return x / 1000 * (1 - .004 * (l.warm + .03 * x - 25));
}
const middle = (list, of) => {  // the value in the middle, by weight: a few wrong ones do no harm
  const a = list.slice().sort((x, y) => x[0] - y[0]), all = a.reduce((s, x) => s + x[1], 0) * (of || .5);
  let s = 0;
  for (const x of a) if ((s += x[1]) >= all) return x[0];
  return NaN;
};

// Finds out how the panels stand, from what they made and the weather of the same hours.
// rows: [watt, light]; hint: {kw, az} from the owner, both may be missing. Returns {az, tilt, k, miss, sure} or null; k: kW in full sun.
function* findPlane(rows, hint) {
  const use = rows.filter(r => r[1].up > .06), sunny = use.filter(r => r[1].beam > 350), bright = sunny.length;
  if (bright < 25 || new Set(sunny.map(r => Math.floor(r[1].t / 86400))).size < 6) return null;  // after three days it can still take south for north
  const most = middle(use.map(r => [r[0], r[0]]), .9), kw = hint && hint.kw;
  const care = use.map(r => .15 + Math.min(1, r[1].beam / 700));  // clouds are never where the forecast has them
  // every ten days get a strength of their own: dust that grows from week to week must not look like another direction
  const weeks = [];
  use.forEach((r, i) => { const w = Math.floor((r[1].t - use[0][1].t) / 864000); (weeks[w] = weeks[w] || []).push(i); });
  const tryIt = (az, tilt) => {
    const n = facing(az, tilt), x = use.map(r => onPlane(r[1], n)), part = i => [use[i][0] / Math.max(20, x[i] * 1000), x[i] * care[i]];
    const k = middle(use.map((r, i) => part(i))) * 1000;
    let off = 0, all = 0;
    for (const w of weeks) {
      if (!w) continue;
      const own = w.length < 12 ? k : middle(w.map(part)) * 1000;
      for (const i of w) { off += care[i] * Math.min(.5 * most, Math.abs(use[i][0] - own * x[i])); all += care[i] * use[i][0]; }
    }
    let miss = off / all + .0004 * Math.max(0, Math.abs(tilt - 25) - 10);
    if (kw) miss += .3 * Math.max(0, .55 - k / 1000 / kw, k / 1000 / kw - 1.05);
    if (hint && hint.az != null) miss += .00015 * turned(az, hint.az);
    return {az, tilt, k: k / 1000, miss};
  };
  const coarse = [];
  for (let az = 0; az < 360; az += 15) for (const tilt of [5, 15, 25, 35, 50]) { coarse.push(tryIt(az, tilt)); yield; }
  coarse.sort((a, b) => a.miss - b.miss);
  // from the best few on, step by step down into the valley
  let best = coarse[0];
  for (let p of coarse.slice(0, 4)) {
    for (const step of [8, 4, 2]) for (let from = null; from !== p;) {
      from = p;
      for (const [a, c] of [[-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [1, 1], [-1, 1], [1, -1]]) { const q = tryIt((from.az + a * step + 360) % 360, Math.max(0, Math.min(70, from.tilt + c * step / 2))); if (q.miss < p.miss) p = q; yield; }
    }
    if (p.miss < best.miss) best = p;
  }
  // how far another direction could stand and still explain the days nearly as well
  best.sure = best.tilt <= 5 ? 180 : 10;
  if (best.sure < 180) for (const side of [-1, 1]) for (let d = 10, tilt = best.tilt; d < 180; d += 10) {
    const p = [-6, -3, 0, 3, 6].map(c => tryIt((best.az + side * d + 360) % 360, Math.max(3, Math.min(70, tilt + c)))).reduce((a, b) => b.miss < a.miss ? b : a);
    yield;
    if (p.miss > best.miss + .007) break;
    tilt = p.tilt;
    best.sure = Math.max(best.sure, d + 5);
  }
  best.hours = use.length;
  best.bright = bright;
  return best;
}

const hourOf = t => new Date(t * 1000).getHours();
// All that can be learned from the hours: how the panels stand, what every hour of the day really gives, and how it changed from day to day.
// hours: rows of the box, sky: {t: weather row}, o: {lat, lon, kw, az}
function* learnSun(hours, sky, o, now) {
  const rows = [], n0 = now - 75 * 86400;
  for (const h of hours) if (h[0] > n0 && h[3] >= 15 && sky[h[0]]) rows.push([h[2] / h[3] * 60, lightOf(h[0], sky[h[0]], o.lat, o.lon)]);
  let p = yield* findPlane(rows, o);
  const learned = !!p;
  if (!p) {
    if (!o.kw) return null;
    p = {az: o.az == null ? 180 : o.az, tilt: 20, k: .78 * o.kw, miss: 1, sure: 180, hours: rows.length, bright: 0};
  }
  p.learned = learned;
  const n = facing(p.az, p.tilt), due = l => p.k * 1000 * onPlane(l, n);
  // by hour of the day: shade, and a second row of panels that stands another way
  const got = Array(24).fill(0), all = Array(24).fill(0);
  if (learned) for (const [w, l] of rows) { const h = hourOf(l.t), c = .1 + l.beam / 900; got[h] += w * c; all[h] += due(l) * c; }
  p.by = got.map((g, h) => Math.max(.05, Math.min(1.6, (g + 700) / (all[h] + 700))));
  // day by day, only from bright hours: how much came of what was due
  const days = {};
  if (learned) for (const [w, l] of rows) {
    const x = due(l) * p.by[hourOf(l.t)];
    if (l.beam < 420 || l.up < .2 || x < 250 * p.k) continue;
    const d = dayKey(new Date(l.t * 1000)), a = days[d] = days[d] || [0, 0, l.t];
    a[0] += w; a[1] += x;
  }
  p.days = Object.keys(days).filter(d => days[d][1] > 900 * p.k).map(d => [+d, days[d][0] / days[d][1], days[d][2]]);
  const last = p.days.slice(-6);
  p.lately = last.length > 2 ? Math.max(.5, Math.min(1.25, middle(last.map(d => [d[1], 1])))) : 1;
  // how much of the light of a perfect sky really arrives here on cloudless days of these weeks: dust and smog
  const thin = [[], []];
  for (const t in sky) if (t > now - 40 * 86400 && t < now + 4 * 86400 && sky[t][4] < 12) {
    const c = clearSky(sunAt(+t + 1800, o.lat, o.lon)[2]);
    if (c[0] > 250) { thin[0].push([sky[t][1] / c[1], 1]); thin[1].push([sky[t][2] / c[2], 1]); }
  }
  p.haze = thin[0].length > 5 ? thin.map(x => Math.max(.3, Math.min(3, middle(x)))) : [.8, 1.2];
  return p;
}

// Watt that the panels can make in an hour with that weather
const powerIn = (p, l) => Math.max(0, p.k * 1000 * onPlane(l, facing(p.az, p.tilt)) * p.by[hourOf(l.t)] * p.lately);
// and at this moment without a cloud
function clearPower(p, t, warm, lat, lon) {
  const s = sunAt(t, lat, lon), c = clearSky(s[2]), beam = c[1] * p.haze[0], sky = c[2] * p.haze[1];
  return s[2] < .02 ? 0 : powerIn(p, {t, s: [s], all: beam * s[2] + sky, beam, sky, warm: ok(warm) ? warm : 25, up: s[2]});
}

// Shade: hours that stay far behind on bright days, although the sun is on the panels. Returns [[from, to, share lost], ...]
function shadeOf(p, hours, sky, o) {
  if (!p.learned || p.bright < 25) return [];
  const n = facing(p.az, p.tilt), out = [], count = Array(24).fill(0), x = Array(24).fill(0);
  for (const h of hours) if (h[3] >= 15 && sky[h[0]] && sky[h[0]][1] > 420) { const at = hourOf(h[0]); count[at]++; x[at] += onPlane(lightOf(h[0], sky[h[0]], o.lat, o.lon), n); }
  for (let h = 5; h < 20; h++) {
    if (count[h] < 5 || x[h] / count[h] < .18 || p.by[h] > .72) continue;
    const l = out[out.length - 1];
    if (l && l[1] === h) { l[1]++; l[2] = Math.max(l[2], 1 - p.by[h]); } else out.push([h, h + 1, 1 - p.by[h]]);
  }
  return out;
}

// Dust: is the output on bright days falling behind what it was? washed: when the owner cleaned them; sky: for the rain.
// Returns {loss: share lost now, at: when they were at their best, rain: the last one, gain: what the washing brought} or null as long as nothing can be said.
function dustOf(p, sky, washed, now) {
  const mid = a => { const b = a.map(x => x[1]).sort((x, y) => x - y), n = b.length; return (b[n - 1 >> 1] + b[n >> 1]) / 2; };
  const d = p.days.filter(x => x[2] > now - 70 * 86400), since = washed ? d.filter(x => x[2] > washed) : d, last = since.slice(-5), before = d.slice(0, d.length - last.length);
  if (!p.learned || last.length < 3 || before.length < 7 || last[0][2] < now - 25 * 86400) return null;
  let best = 0, at = 0;  // the best seven bright days in a row
  for (let i = 0; i + 7 <= before.length; i++) { const m = mid(before.slice(i, i + 7)); if (m > best) { best = m; at = before[i + 3][2]; } }
  const rains = Object.keys(sky).map(Number).filter(t => sky[t][5] >= 2.5 && t < now), old = washed ? d.filter(x => x[2] < washed).slice(-5) : [];
  return {loss: Math.max(0, 1 - mid(last) / best), at, rain: rains.length ? Math.max(...rains) : 0, gain: old.length > 2 && since.length > 2 ? mid(since.slice(0, 5)) / mid(old) - 1 : null};
}

// The sun of an ordinary year at the nearest place of the atlas: 12 times [straight from the sun, from the sky (kWh per m² and month), °C]
function climateOf(lat, lon) {
  let best = null, at = 1e9;
  for (const [name, a, o] of CITIES) if (CLIMATE[name]) { const d = Math.hypot(a - lat, (o - lon) * .87); if (d < at) { at = d; best = name; } }
  const n = CLIMATE[best].match(/../g).map(Number);
  return Array.from({length: 12}, (_, m) => [n[m] * 3, n[12 + m] * 2, n[24 + m] - 20]);
}
// The same panels in any direction: units on an ordinary day of every month, and what of it comes after 2 pm. planes: [[share, az, tilt], ...]
function yearOf(k, planes, lat, lon, year) {
  return climateOf(lat, lon).map((c, m) => {
    const days = new Date(year, m + 1, 0).getDate(), hours = [];
    let b = 0, d = 0;
    for (let h = 5; h < 20; h++) {
      const t = new Date(year, m, 15, h, 30).getTime() / 1000, s = sunAt(t, lat, lon), x = clearSky(s[2]);
      if (s[2] > .03) { hours.push([h, s, x]); b += x[1] * days / 1000; d += x[2] * days / 1000; }
    }
    const out = [0, 0];
    for (const [h, s, x] of hours) {
      const beam = x[1] * c[0] / b, sky = x[2] * c[1] / d, l = {s: [s], all: beam * s[2] + sky, beam, sky, warm: c[2] + 3};
      let w = 0;
      for (const [part, az, tilt] of planes) w += part * k * onPlane(l, facing(az, tilt));
      out[0] += w;
      if (h >= 14) out[1] += w;
    }
    return out;
  });
}
const WAYS = ['north', 'north-east', 'east', 'south-east', 'south', 'south-west', 'west', 'north-west'];
const wayOf = az => WAYS[Math.round(az / 45) % 8];
