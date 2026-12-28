// What the app works out about the sun, the panels and the battery, against pretend homes of which the truth is known.
//   node inverter/test/learn_test.js [word]
process.env.TZ = 'Asia/Karachi';
const fs = require('fs'), path = require('path'), vm = require('vm');
const APP = path.join(__dirname, '../app/js'), code = ['12-places.js', '46-sky.js', '47-lead.js'].map(f => fs.readFileSync(path.join(APP, f), 'utf8')).join('\n');
const names = ['sunAt', 'clearSky', 'facing', 'lightOf', 'onPlane', 'findPlane', 'learnSun', 'powerIn', 'clearPower', 'shadeOf', 'dustOf', 'yearOf', 'climateOf', 'CITIES', 'CLIMATE', 'wayOf', 'cellV', 'roomAt', 'usesOf', 'findSize', 'labelAh', 'sizeOf', 'sizeNow', 'missingBy', 'runOn'];
const A = vm.runInNewContext(`const ok = v => typeof v === 'number' && isFinite(v), pad = n => String(n).padStart(2, '0'), dayKey = d => d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate();\n${code}\n;({${names.join()}})`, {Math, Date, Array, Object, Number, String, Infinity, NaN, isFinite, console});
for (const f of ['findPlane', 'learnSun', 'findSize']) { const g = A[f]; A[f] = (...a) => { for (const k = g(...a); ;) { const r = k.next(); if (r.done) return r.value; } }; }  // without a stop for breath
let good = 0, bad = 0;
const check = (ok, what) => { ok ? good++ : bad++; if (!ok) console.log('  FAIL  ' + what); return ok; };
const near = (a, b, by, what) => check(Math.abs(a - b) <= by, `${what}: ${(+a).toFixed(2)}, not ${b} ± ${by}`);
const turn = (a, b) => Math.abs((a - b + 540) % 360 - 180);
const LAT = 31.55, LON = 74.34, deg = 180 / Math.PI, only = process.argv[2] || '';
let seed = 7;
const rnd = () => { seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648; }, bell = () => Math.sqrt(-2 * Math.log(rnd() + 1e-9)) * Math.cos(2 * Math.PI * rnd());
const part = (name, f) => { if (!name.includes(only)) return; const b = bad, g = good, t = Date.now(); f(); console.log(`${name.padEnd(34)} ${String(good - g).padStart(3)} checks${bad > b ? '  FAILED' : ''}  ${Date.now() - t} ms`); };

part('where the sun stands', () => {
  // the highest point of the day at the solstices and the equinox, from the tilt of the earth alone
  for (const [m, d, high] of [[5, 21, 90 - LAT + 23.43], [11, 21, 90 - LAT - 23.43], [2, 20, 90 - LAT]]) {
    let top = -9, at = 0;
    for (let t = new Date(2026, m, d, 10).getTime() / 1000; t < new Date(2026, m, d, 14).getTime() / 1000; t += 60) { const s = A.sunAt(t, LAT, LON); if (s[2] > top) { top = s[2]; at = t; } }
    near(Math.asin(top) * deg, high, .15, 'height at noon');
    const s = A.sunAt(at, LAT, LON);
    near(Math.atan2(s[0], s[1]) * deg % 360, 180 * Math.sign(s[0] || 1), 1, 'which is in the south');
    near(Math.hypot(...s), 1, 1e-9, 'an arrow of length 1');
  }
  const clock = (y, m, d) => { let t = new Date(y, m, d, 4).getTime() / 1000; while (A.sunAt(t, LAT, LON)[2] < Math.sin(-.833 / deg)) t += 30; return (t - new Date(y, m, d).getTime() / 1000) / 60; };
  near(clock(2026, 5, 21), 4 * 60 + 59, 3, 'sunrise in Lahore on 21 June');  // published almanac times
  near(clock(2026, 11, 21), 6 * 60 + 58, 3, 'and on 21 December');
  const east = A.sunAt(new Date(2026, 5, 21, 8).getTime() / 1000, LAT, LON), west = A.sunAt(new Date(2026, 5, 21, 17).getTime() / 1000, LAT, LON);
  check(east[0] > .7 && west[0] < -.7, 'in the east in the morning, in the west in the evening');
  const c = A.clearSky(Math.sin(60 / deg));
  check(c[0] > 850 && c[0] < 950 && c[1] > 800 && c[1] < 950 && c[2] > 60 && c[2] < 160, 'light of a clear sky ' + c.map(Math.round));
  check(['north', 'east', 'south', 'west', 'north-west', 'north'].every((w, i) => A.wayOf([0, 95, 170, 280, 320, 350][i]) === w), 'names of the directions');
});

// A pretend home. The truth has things the app knows nothing about: light that slides off at flat angles, brighter sky around the sun,
// haze, clouds that are not where the weather service has them.
function home(o) {
  const start = new Date(o.y || 2026, o.m == null ? 11 : o.m, o.d || 1).getTime() / 1000, hours = [], sky = {}, truth = {}, planes = o.planes, dust = {};
  let dirt = 1;
  for (let day = 0; day < o.days + (o.ahead || 0); day++) {
    const mood = rnd(), gloom = mood < .55 ? .06 : mood < .8 ? .45 : .8, haze = 1 - .12 * rnd(), rain = gloom > .7 && rnd() < .6 && !o.dry ? 6 : 0;
    dirt = rain ? Math.max(dirt, .97) : dirt * (1 - (o.dirt || 0));
    if (o.washed === day) dirt = 1;
    if (o.rainAt === day) dirt = 1;
    dust[day] = dirt;
    let cover = gloom;
    for (let h = 0; h < 24; h++) {
      const t = start + day * 86400 + h * 3600, s = [600, 1800, 3000].map(x => A.sunAt(t + x, LAT, LON)), up = Math.max(0, s[1][2]), clear = A.clearSky(up);
      cover = Math.max(0, Math.min(1, cover + (gloom - cover) * .4 + bell() * (.05 + .25 * gloom)));
      const light = c => { const b = clear[1] * Math.pow(1 - c, 1.6) * haze, d = Math.min(clear[2] * (1 + 2.2 * c) * (1 - .35 * c * c), clear[0] * .8); return [b * up + d, b, d]; };
      const real = light(cover), told = light(Math.max(0, Math.min(1, cover + bell() * (.04 + .22 * cover)))), warm = 12 + 12 * Math.max(0, Math.sin((h - 7) / 14 * Math.PI)) + (o.warm || 0);
      let w = 0;
      for (const [k, az, tilt] of planes) {
        const n = A.facing(az, tilt);
        let x = 0;
        for (const p of s) if (p[2] > 0) { const c = Math.max(0, p[0] * n[0] + p[1] * n[1] + p[2] * n[2]), slip = c > .05 ? Math.max(0, 1 - .07 * (1 / c - 1)) : 0, ring = .25 * (1 - cover) * c / Math.max(.17, p[2]); x += (real[1] * c * slip + real[2] * (ring + (1 - .25 * (1 - cover)) * (1 + n[2]) / 2) + real[0] * .1 * (1 - n[2])) / 3; }
        w += k * x * (1 - .0038 * (warm + .028 * x - 25));
      }
      if (o.shade && h >= o.shade[0] && h < o.shade[1]) w *= o.shade[2];
      w *= dirt;
      sky[t] = [told[0], told[1], told[2], warm, cover * 100, h === 3 ? rain : 0].map(Math.round);
      truth[t] = w;
      if (day >= o.days) continue;
      // the battery is full by noon on many days, then the panels are held back
      const free = h >= 12 && rnd() < (o.held == null ? .5 : o.held) ? Math.floor(rnd() * 14) : 60, made = free < 60 ? w * free / 60 + Math.min(w, 500) * (1 - free / 60) : w;
      hours.push([t, Math.round(made), Math.round(w * free / 60), free, 500, 0, 0, 0, 0, 60, 60]);
    }
  }
  return {hours, sky, truth, start, now: start + o.days * 86400, dust};
}
const O = {lat: LAT, lon: LON, kw: 4.6};

part('which way the panels face', () => {
  const off = [];
  for (const [az, tilt] of [[90, 20], [110, 25], [75, 30], [180, 30], [135, 15], [225, 20], [270, 25]]) for (const [m, days] of [[11, 14], [5, 14], [9, 40]]) {
    const h = home({m, days, planes: [[3.6, az, tilt]]}), p = A.learnSun(h.hours, h.sky, O, h.now);
    if (!check(p && p.learned, `${days} days are enough for ${az}/${tilt}`)) continue;
    const e = turn(p.az, az);
    off.push(e);
    // the lower the sun and the flatter the roof, the less sure: then it must say so
    check(e <= Math.max(16, p.sure) && e < 32, `faces ${az}° at ${tilt}°, found ${p.az}° ± ${p.sure}° at ${p.tilt}° in month ${m + 1}`);
    near(p.k, 3.6, .55, 'its size');
  }
  near(A && off.reduce((a, b) => a + b, 0) / off.length, 0, 11, 'off by, on average');
  const flat = home({days: 20, planes: [[3.6, 90, 2]]}), pf = A.learnSun(flat.hours, flat.sky, O, flat.now);
  check(pf.tilt <= 10, 'a flat roof is seen as flat: ' + pf.tilt);
  const few = home({days: 2, planes: [[3.6, 90, 20]]}), p2 = A.learnSun(few.hours, few.sky, O, few.now);
  check(p2 && !p2.learned, 'two days are not enough, the size on the label has to do');
  check(A.learnSun(few.hours, few.sky, {lat: LAT, lon: LON}, few.now) === null, 'and without that nothing is said');
});

part('tomorrow', () => {
  let e = 0, n = 0, zero = 0;
  for (const planes of [[[3.6, 95, 22]], [[1.9, 90, 20], [1.9, 270, 20]], [[3.6, 180, 28]]]) for (const m of [11, 3, 6]) {
    const h = home({m, days: 30, ahead: 4, planes, dirt: .003, warm: m === 6 ? 14 : 0}), p = A.learnSun(h.hours, h.sky, O, h.now);
    for (let d = 0; d < 4; d++) {
      let made = 0, said = 0;
      for (let k = 0; k < 24; k++) { const t = h.now + d * 86400 + k * 3600; made += h.truth[t]; said += A.powerIn(p, A.lightOf(t, h.sky[t], LAT, LON)); }
      e += Math.abs(said / made - 1); zero += said / made - 1; n++;
    }
  }
  near(e / n, 0, .13, `units of a day are wrong by, on average, with the weather known`);
  near(zero / n, 0, .06, 'and neither always too high nor too low');
});

part('shade', () => {
  const clean = home({m: 1, days: 40, planes: [[3.6, 100, 22]], held: .2}), p0 = A.learnSun(clean.hours, clean.sky, O, clean.now);
  check(A.shadeOf(p0, clean.hours, clean.sky, O).length === 0, 'none is found where there is none: ' + JSON.stringify(A.shadeOf(p0, clean.hours, clean.sky, O)) + p0.by.map(x => x.toFixed(1)));
  const h = home({m: 1, days: 40, planes: [[3.6, 180, 22]], shade: [15, 17, .35], held: .2}), p = A.learnSun(h.hours, h.sky, O, h.now), s = A.shadeOf(p, h.hours, h.sky, O);
  check(s.length === 1 && Math.abs(s[0][0] - 15) <= 1 && s[0][1] === 17 && s[0][2] > .3, 'from 3 to 5 pm: ' + JSON.stringify(s) + ` az ${p.az}`);
});

part('dirty panels', () => {
  const run = (o, told) => { const h = home(Object.assign({m: 2, days: 45, planes: [[3.6, 100, 22]], dry: true}, o)), p = A.learnSun(h.hours, h.sky, O, h.now); return A.dustOf(p, h.sky, told ? h.start + o.washed * 86400 : 0, h.now); };
  let d = run({});
  check(d && d.loss < .07, 'clean ones are not blamed: ' + (d && d.loss.toFixed(2)));
  d = run({dirt: .006});
  check(d && d.loss > .12 && d.loss < .3, 'six weeks of dust (24 %) are seen: ' + (d && d.loss.toFixed(2)));
  d = run({dirt: .006, washed: 34}, true);
  check(d && d.loss < .08 && d.gain > .08 && d.gain < .35, 'and are gone after washing, which brought: ' + (d && d.loss.toFixed(2) + ' ' + d.gain));
  check(!run({days: 6}), 'nothing is said after six days');
  check(!run({dirt: .006, washed: 44}, true), 'nor on the day after washing');
});

part('another direction', () => {
  // Units per month of 1 kW of panels to the south, as the Global Solar Atlas works them out for these towns with its own, much finer model
  const ATLAS = {Lahore: [27, 92.1, 111.3, 140.7, 146.3, 146.9, 130.8, 114.5, 120.7, 126.3, 128.7, 101.9, 99.2], Karachi: [27, 146.3, 146.7, 167.5, 161, 156.3, 132.4, 106.9, 105.9, 135.1, 156.2, 141.8, 141.9], Peshawar: [29, 99.9, 102.2, 128.4, 140, 148.7, 143.9, 135.1, 133.6, 136.9, 133.5, 104.9, 103.2],
    Quetta: [31, 146.8, 140.6, 166.7, 161.6, 168.4, 162.4, 154.7, 161.2, 175, 181.9, 160, 157.8], Multan: [28, 104.5, 121.1, 150.3, 151.3, 148.6, 135.1, 129.1, 137.2, 144.2, 145.5, 113.9, 110.1], Islamabad: [30, 103.8, 105.5, 135.6, 147.5, 158.1, 149, 134.4, 133.1, 142.4, 144.1, 112.3, 106.1]};
  const sum = y => y.reduce((a, m, i) => a + m[0] * new Date(2026, i + 1, 0).getDate(), 0);
  for (const [name, a] of Object.entries(ATLAS)) {
    const [, lat, lon] = A.CITIES.find(c => c[0] === name), y = A.yearOf(.9, [[1, 180, a[0]]], lat, lon, 2026), off = y.map((m, i) => m[0] * new Date(2026, i + 1, 0).getDate() / a[i + 1]);
    near(sum(y) / a.slice(1).reduce((x, m) => x + m, 0), 1, .06, name + ', a whole year');
    check(Math.max(...off) / Math.min(...off) < 1.16, name + ' month by month: ' + off.map(x => x.toFixed(2)));
  }
  const of = planes => A.yearOf(3.6, planes, LAT, LON, 2026), east = of([[1, 90, 22]]), south = of([[1, 180, 28]]), half = of([[.5, 90, 22], [.5, 270, 22]]), pm = y => y.reduce((s, m) => s + m[1], 0);
  check(sum(south) / sum(east) > 1.06 && sum(south) / sum(east) < 1.3, 'south is better over the year: ' + (sum(south) / sum(east)).toFixed(2));
  check(south[11][0] / east[11][0] > 1.25 && south[11][0] / east[11][0] < 1.8, 'and much better in December: ' + (south[11][0] / east[11][0]).toFixed(2));
  check(pm(south) > 1.3 * pm(east) && pm(half) > 1.25 * pm(east), `after 2 pm: ${[east, south, half].map(x => (pm(x) / 12).toFixed(1))}`);
  check(A.CITIES.length > 100 && A.CITIES.every(c => c[1] > 23.6 && c[1] < 37.1 && c[2] > 60.8 && c[2] < 77.1) && Object.keys(A.CLIMATE).every(n => A.CITIES.some(c => c[0] === n) && A.CLIMATE[n].length === 72), 'every town is in Pakistan, and every climate has its town');
});

// Batteries that follow four other laws than the book of the app (Shepherd's formula, with acid that needs time), so that nothing fits by itself.
// volt lost per share gone, bend at the end, resistance, the slow part of it, dearer strong currents, volt when full
const LAWS = {plain: [.135, .011, .15, 1.1, .18, 2.115], tubular: [.16, .016, .2, 1.3, .22, 2.12], soft: [.12, .03, .18, 1, .12, 2.1], worn: [.15, .02, .48, 1.2, .25, 2.09]};
function lead(law, size) {
  const [m, k, res, slow, pk, e] = LAWS[law], r = res / size;
  let gone = 0, wait = 0, most = size;
  const use = (a, sec) => {  // Ampere taken out; returns the voltage of a cell
    gone += a * Math.pow(Math.max(1, a) / (size / 20), pk) * sec / 3600;
    wait += (a * r * slow - wait) * Math.min(1, sec / 900);
    const x = Math.min(.99, gone / most);
    return e - m * x - k * x / (1 - x) - a * r * (1 + .8 * x) - wait;
  };
  const test = a => { gone = wait = 0; let n = 0; while (use(a, 60) > 1.75) n++; gone = wait = 0; return n * a / 60; };
  for (let i = 0; i < 30; i++) most *= Math.pow(size / test(size / 20), .9);
  return {use, test, full() { gone = wait = 0; }};
}
function evenings(b, n, o) {  // n uses as the box writes them down
  const list = [], now = new Date(2026, 11, 28).getTime() / 1000;
  for (let k = 0; k < n; k++) {
    b.full();
    const deep = o.deep ? o.deep[k % o.deep.length] : 60 + 70 * rnd(), from = now - (n - k) * 2 * 86400;
    let ah = 0, wh = 0, sec = 0, v = 0, first = null, a = 0, vs = 0, as = 0, low = 99, empty = '';
    while (ah < deep) {
      if (sec % 1200 === 0) a = (o.a || 11) * (.5 + rnd());
      v = 24 * b.use(a, 60);
      if (v < 44) { empty = ' low'; break; }
      ah += a / 60; wh += a * v / 60; sec += 60;
      vs = vs ? vs + (v - vs) / 3 : v; as = as ? as + (Math.round(a) - as) / 3 : a; low = Math.min(low, v);
      if (!first && ah >= 10) first = [ah, vs, as];
    }
    first = first || [0, 0, 0];
    const counted = 1 + .03 * bell(), known = !(o.blind && k % 2);
    list.push([k, from + sec, 'use', `${from} ${Math.round(sec / 60)} ${(ah * counted).toFixed(1)} ${wh.toFixed(0)} ${(vs + .03 * bell()).toFixed(2)} ${as.toFixed(1)} ${low.toFixed(2)} ${(first[0] * counted).toFixed(1)} ${first[1].toFixed(2)} ${first[2].toFixed(1)} 30 ${known ? (ah * counted).toFixed(1) : '-1.0'} 95 40${empty}`]);
  }
  return {list, now};
}

part('the size of the battery', () => {
  for (const [name, o, most] of [['now and then until it is empty', {deep: [300, 80, 60, 300]}, .13], ['evenings of any depth', {}, .15], ['half of them began at an unknown state', {blind: true}, .15]]) {
    let off = 0, n = 0, inside = 0, said = 0;
    for (const law in LAWS) for (const share of [1, .8, .6, .4]) {
      const b = lead(law, 200 * share), real = b.test(10), u = evenings(b, 10, o), s = A.sizeNow(A.findSize(A.usesOf(u.list), 24, u.now), 200);
      n++;
      if (!s) continue;
      said++;
      off += Math.abs(s[0] / real - 1);
      if (real >= s[1] && real <= s[2]) inside++;
      check(Math.abs(s[0] - real) < 45, `${law} with ${real.toFixed(0)} of 200 Ah, ${name}: says ${s.map(x => x.toFixed(0))}`);
    }
    near(off / said, 0, most, name + ': off by, on average');
    check(said === n && inside / n > .8, `${name}: says it ${said} of ${n} times, right within what it says ${inside} times`);
  }
  const b = lead('plain', 200), shallow = evenings(b, 5, {a: 6, deep: [14]}), z = A.findSize(A.usesOf(shallow.list), 24, shallow.now);
  check(A.sizeNow(z, 200) === null, 'shallow uses say nothing');
  check(A.findSize([], 24, 0) === null && A.sizeNow(null, 200) === null && A.usesOf([[1, 5, 'use', 'x'], [2, 5, 'use', '']]).length === 0, 'nor does rubbish');
  const twice = evenings(b, 4, {});
  check(A.usesOf(twice.list.concat(twice.list)).length === 4, 'the same use counts once');
  const u = evenings(b, 10, {}), free = A.sizeNow(A.findSize(A.usesOf(u.list), 24, u.now), 0);
  near(free[0], b.test(10), 40, 'without its label the size is told in Ah');
  near(A.labelAh({c: 191, e: 2.085, r: 1}, 200), 200, 6, "a battery as in the book, with 191 Ah in ten hours");
});

part('how long it lasts tonight', () => {
  let off = 0, n = 0;
  for (const law in LAWS) for (const share of [1, .6]) {
    const b = lead(law, 200 * share), u = evenings(b, 12, {deep: [300, 80, 60]}), z = A.findSize(A.usesOf(u.list), 24, u.now);
    b.full();
    let sec = 0, wh = 0, v = 50;
    while (v > 45 && sec < 90000) { v = 24 * b.use(560 / v, 60); wh += 560 / 60; sec += 60; }
    const r = A.runOn({missing: 0, z, cells: 24, watt: () => 560, limit: 45, from: 0, hours: 40});
    if (!check(r.t != null && Math.abs(r.t / sec - 1) < .3, `${law} ${share * 200} Ah: ${(sec / 3600).toFixed(1)} h until 45 V, says ${(r.t / 3600).toFixed(1)}`)) continue;
    off += Math.abs(r.t / sec - 1); n++;
  }
  near(off / n, 0, .15, 'off by, on average');
  const z = {c: 170, e: 2.1, r: 1}, half = A.missingBy(24 * A.cellV(.5, 10, z), 10, z, 24);
  near(half / A.roomAt(10, 170), .5, .02, 'the voltage under load tells how much is gone');
  const run = (missing, watt, hours) => A.runOn({missing, z, cells: 24, watt, limit: 46, from: 0, hours, most: 60});
  check(run(0, () => 0, 24).t === null, 'without a load it lasts');
  const filled = run(100, () => -1000, 24), last = filled.steps[filled.steps.length - 1];
  check(last[1] < 2 && filled.t === null && filled.full > 4 * 3600 && filled.full < 12 * 3600 && last[2] > 900, `spare sun fills it in ${(filled.full / 3600).toFixed(1)} h, then it is left over`);
  const night = run(0, t => t < 14 * 3600 ? 600 : -1200, 24);
  check(night.t > 5 * 3600 && night.t < 14 * 3600 && night.steps[143][1] < night.steps[84][1] - 40, 'empty in the night, and charged again in the morning');
});
console.log(`${good} of ${good + bad} checks passed`);
process.exit(bad ? 1 : 0);
