// ---------------------------------------------------------------- what the app remembers of this home: hours, uses of the battery, weather. And what follows from it
const PAST = {id: '', hours: [], diary: [], at: 0, busy: false, old: false};
const SKYLOG = {key: '', rows: {}, at: 0, tried: 0, busy: false, by: ''};
const nowS = () => Date.now() / 1000, atHour = t => Math.floor(t / HOUR) * HOUR;

// The hours and the diary come from the box or the server, only what is new. The rest stays in this browser.
async function loadPast() {
  const l = S.link, s = S.state;
  if (!l || !s || !s.id || PAST.busy) return;
  if (PAST.id !== s.id) {
    const k = l.kind === 'demo' ? {} : store.get('past:' + s.id, {});
    Object.assign(PAST, {id: s.id, hours: k.hours || [], diary: k.diary || [], at: 0, old: false});
  }
  PAST.old = !s.memory || PAST.old === 'server' ? PAST.old || 'box' : false;
  if (!s.memory || Date.now() - PAST.at < (l.far ? 1800e3 : 600e3)) return;
  PAST.busy = true;
  const now = Math.floor(nowS()), last = a => a.length ? a[a.length - 1] : null, h0 = last(PAST.hours), d0 = last(PAST.diary);
  try {
    const hours = await l.hours(h0 ? h0[0] - 7200 : now - 100 * 86400), diary = await l.diary(d0 ? d0[1] - 7200 : now - 200 * 86400);
    if (S.link !== l) return;
    const by = {}, seen = {};
    PAST.hours.concat(hours).forEach(h => { if (h[0] > now - 100 * 86400) by[h[0]] = h; });
    PAST.hours = Object.keys(by).map(Number).sort((a, b) => a - b).map(t => by[t]);
    PAST.diary = PAST.diary.concat(diary).filter(e => ['use', 'full', 'gridOn', 'gridOff', 'off', 'nonet'].includes(e[2]) && e[1] > now - (e[2] === 'use' || e[2] === 'full' ? 200 : 40) * 86400 && !seen[e.slice(1)] && (seen[e.slice(1)] = 1)).sort((a, b) => a[1] - b[1]);
    PAST.at = Date.now();
    PAST.old = false;
    if (l.kind !== 'demo') store.set('past:' + s.id, {hours: PAST.hours, diary: PAST.diary});
  } catch (e) {
    if (e.message === 'badrequest') PAST.old = 'server';  // a server script from before version 2
    PAST.at = Date.now() - (e.message === 'badrequest' ? 0 : l.far ? 1740e3 : 540e3);
  } finally { PAST.busy = false; draw(); }
}

// ---------- the weather ----------
// Hours: {t: [light on level ground, straight from the sun, from the rest of the sky (W per m²), °C, clouds %, rain mm]}, t: when the hour begins.
// Only the coordinates of the town leave this phone.

const readMeteo = j => j.hourly.time.map((t, i) => { const h = j.hourly; return [t - HOUR, h.shortwave_radiation[i], h.direct_normal_irradiance[i], h.diffuse_radiation[i], h.temperature_2m[i], h.cloud_cover[i], h.precipitation[i]]; }).filter(r => r.every(ok));  // its light at 11:00 is the average since 10:00
function readNorway(j, lat, lon) {  // knows clouds, not light
  const a = j.properties.timeseries, out = [];
  a.forEach((x, i) => {
    const t = Date.parse(x.time) / 1000, end = a[i + 1] ? Date.parse(a[i + 1].time) / 1000 : t + HOUR, d = x.data, now = d.instant.details, rain = d.next_1_hours || d.next_6_hours, c = now.cloud_area_fraction / 100;
    for (let k = t; k < Math.min(end, t + 6 * HOUR); k += HOUR) {
      const up = Math.max(0, sunAt(k + 1800, lat, lon)[2]), s = clearSky(up), all = s[0] * .92 * (1 - .75 * Math.pow(c, 3.4)), beam = s[1] * .8 * Math.pow(1 - c, 1.2);
      out.push([k, all, beam, Math.max(0, all - beam * up), now.air_temperature, c * 100, rain ? rain.details.precipitation_amount / (d.next_1_hours ? 1 : 6) : 0]);
    }
  });
  return out.filter(r => r.every(ok));
}
async function loadSky() {
  const lat = home('lat'), lon = home('lon'), key = lat + ',' + lon;
  if (lat == null || lon == null || SKYLOG.busy) return;
  if (S.link.kind === 'demo') { if (SKYLOG.key !== 'demo') { Object.assign(SKYLOG, {key: 'demo', rows: await S.link.sky(), at: Date.now(), by: 'demo'}); draw(); } return; }
  if (SKYLOG.key !== key) {
    const k = store.get('sky', {}), rows = {};
    if (k.key === key) k.rows.forEach(r => { rows[r[0]] = r.slice(1); });
    Object.assign(SKYLOG, {key, rows, at: k.key === key ? k.at : 0, tried: 0, by: k.key === key ? k.by : ''});
  }
  if (Date.now() - SKYLOG.at < 3 * 3600e3 || Date.now() - SKYLOG.tried < 180e3) return;
  SKYLOG.busy = true;
  SKYLOG.tried = Date.now();
  try {
    const back = SKYLOG.at ? Math.min(90, Math.ceil((Date.now() - SKYLOG.at) / 864e5) + 2) : 75, get = async (url, read) => { const r = await http('GET', url, null, null, 25000), j = r.status === 200 && parse(r.text); try { return j ? read(j) : null; } catch (e) { return null; } };
    let by = 'meteo', rows = await get(`https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}&hourly=shortwave_radiation,direct_normal_irradiance,diffuse_radiation,temperature_2m,cloud_cover,precipitation&timeformat=unixtime&past_days=${back}&forecast_days=4`, readMeteo);
    if (!rows) { by = 'norway'; rows = await get(`https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=${lat}&lon=${lon}`, j => readNorway(j, lat, lon)); }
    if (!rows || !rows.length || SKYLOG.key !== key) return;
    rows.forEach(r => { SKYLOG.rows[r[0]] = r.slice(1, 5).map(Math.round).concat(Math.round(r[5]), Math.round(r[6] * 10) / 10); });
    for (const t in SKYLOG.rows) if (t < nowS() - 100 * 86400) delete SKYLOG.rows[t];
    if (by === 'meteo') SKYLOG.at = Date.now();  // the other one is only a help for these days: ask the first one again soon
    SKYLOG.by = by;
    store.set('sky', {key, by, at: SKYLOG.at, rows: Object.keys(SKYLOG.rows).map(t => [+t].concat(SKYLOG.rows[t]))});
  } finally { SKYLOG.busy = false; draw(); }
}

// ---------- what follows from it ----------

let KNOW = null, thinking = false;
const knowStamp = () => [PAST.id, PAST.hours.length, PAST.diary.length, SKYLOG.key, SKYLOG.at, SKYLOG.by, JSON.stringify(homeValues()), nominal()].join();
async function bitByBit(g) { for (let t = performance.now(); ;) { const r = g.next(); if (r.done) return r.value; if (performance.now() - t > 14) { await wait(0); t = performance.now(); } } }
// What is known, at once, also from the last time. When something new has come, everything is worked out again meanwhile.
function think() {
  if (!S.state || !PAST.id) return null;
  if (KNOW && KNOW.id !== PAST.id) KNOW = null;
  if (!KNOW) KNOW = store.get('know:' + PAST.id, null);
  const stamp = knowStamp();
  if (!thinking && (!KNOW || KNOW.stamp !== stamp)) {
    thinking = true;
    workOut(stamp, PAST.id).then(k => { KNOW = k; noteTold(k); if (k.id !== 'DEMO01') store.set('know:' + k.id, k); }, e => { KNOW = Object.assign({}, KNOW, {stamp, id: PAST.id, failed: 1}); setTimeout(() => { throw e; }); }).then(() => { thinking = false; draw(); });
  }
  return KNOW;
}
async function workOut(stamp, id) {
  const now = nowS(), k = {stamp, id, lat: home('lat'), lon: home('lon'), sun: null, uses: usesOf(PAST.diary), cells: nominal() / 2};
  if (k.lat != null) {
    const o = {lat: k.lat, lon: k.lon, kw: home('kw'), az: home('az')};
    k.sun = await bitByBit(learnSun(PAST.hours, SKYLOG.rows, o, now));
    if (k.sun) { k.shade = shadeOf(k.sun, PAST.hours, SKYLOG.rows, o); k.dust = dustOf(k.sun, SKYLOG.rows, home('washed') || 0, now); }
  }
  // what the home usually takes at every hour of the day, from the last two weeks
  const by = Array.from({length: 24}, () => []), live0 = (live() || {}).loadW || 300;
  PAST.hours.forEach(h => { if (h[0] > now - 15 * 86400 && h[10] >= 40) by[hourOf(h[0])].push([h[4] / h[10] * 60, 1]); });
  const all = by.reduce((a, x) => a.concat(x), []), usual = all.length ? middle(all) : live0;
  k.usual = by.map(x => x.length > 1 ? middle(x) : usual);
  k.known = all.length > 40;
  // the battery
  k.size = await bitByBit(findSize(k.uses, k.cells, now));
  k.health = sizeNow(k.size, home('ah'));
  const guess = home('ah') ? {c: .96 * home('ah'), e: 2.1, r: 1} : null;
  k.z = k.health ? k.size : guess;  // the battery as far as it is known; without anything better, as on its label
  k.guess = !k.health;
  k.months = [];  // how it was at the end of the last months
  for (let m = 5; m >= 1; m--) {
    const d = new Date(), end = new Date(d.getFullYear(), d.getMonth() - m + 1, 1).getTime() / 1000, uses = k.uses.filter(u => u.from < end && u.from > end - 75 * 86400), h = uses.length > 2 && uses[uses.length - 1].from > end - 31 * 86400 && sizeNow(await bitByBit(findSize(uses, k.cells, end)), home('ah'));
    if (h) k.months.push([end - 86400, h[0]]);
  }
  k.dark = darkOf(PAST.hours, PAST.diary, now);
  return k;
}

// ---------- without grid ----------

// The last days, for every hour the share of it without grid (null: the box did not see it): [[day, [24 shares]], ...], today last
function darkDays(hours, diary, days) {
  const by = {}, gone = diary.filter(e => e[2] === 'off' && /(battery|grid)$/.test(e[3])).map(e => e[3].split(' ').map(Number));  // the box itself was without power, and so was the home
  hours.forEach(h => { if (h[10] >= 5) by[h[0]] = Math.max(0, Math.min(1, 1 - h[9] / h[10])); });
  return Array.from({length: days}, (_, i) => { const d = addDays(today(), i + 1 - days), a = d.getTime() / 1000; return [d, Array.from({length: 24}, (_, h) => { const t = a + h * HOUR; return gone.some(g => g[0] < t + 1800 && g[1] > t + 1800) ? 1 : by[t] == null ? null : by[t]; })]; });
}
const outages = (diary, from) => { const out = []; let off = 0; for (const e of diary) if (e[2] === 'gridOff') off = off || e[1]; else if (e[2] === 'gridOn') { if (off && e[1] > off + 60 && off >= from) out.push([off, e[1]]); off = 0; } return out; };
// When it usually goes: {usual: [[minute of the day, minutes long, on how many of ten days], ...], day: minutes a day on average, days}
function darkOf(hours, diary, now) {
  const days = darkDays(hours, diary, 15).slice(0, 14).filter(d => d[1].filter(v => v != null).length > 18), n = days.length, r = {usual: [], day: 0, days: n};
  if (n < 4) return r;
  r.day = days.reduce((a, d) => a + d[1].reduce((x, v) => x + (v || 0) * 60, 0), 0) / n;
  const often = Array.from({length: 24}, (_, h) => days.filter(d => d[1][h] >= .2).length / n), list = outages(diary, now - 15 * 86400).map(([a, b]) => { const d = new Date(a * 1000); return [d.getHours() * 60 + d.getMinutes(), (b - a) / 60]; });
  for (let h = 0; h < 24; h++) {
    if (often[h] < .55 || (h && often[h - 1] >= .55)) continue;
    let end = h;
    while (end < 23 && often[end + 1] >= .55) end++;
    const near = list.filter(x => x[0] > h * 60 - 50 && x[0] < end * 60 + 60 && x[1] > 10), mid = i => near.map(x => x[i]).sort((a, b) => a - b)[near.length >> 1];
    r.usual.push(near.length > 2 ? [mid(0), mid(1), Math.max(...often.slice(h, end + 1))] : [h * 60, (end + 1 - h) * 60, Math.max(...often.slice(h, end + 1))]);
  }
  return r;
}
// The next time the grid will probably go: [time, minutes long] or null
function nextDark(k) {
  const now = nowS(), list = ((k && k.dark && k.dark.usual) || []).reduce((a, u) => a.concat([0, 1].map(d => [addDays(today(), d).getTime() / 1000 + u[0] * 60, u[1]])), []).filter(x => x[0] > now).sort((a, b) => a[0] - b[0]);
  return list[0] || null;
}

// ---------- the bill ----------

// What was bought since the last reading of the meter: {from, to, wh, seen: since when the box counts, likely: Wh until the next reading}
function billOf() {
  const day = Math.min(28, Math.max(1, home('bill') || 1)), t = today(), a = new Date(t.getFullYear(), t.getMonth() - (t.getDate() >= day ? 0 : 1), day), b = new Date(a.getFullYear(), a.getMonth() + 1, day), from = a.getTime() / 1000, to = b.getTime() / 1000, now = nowS();
  const mine = PAST.hours.filter(h => h[0] >= from), wh = mine.reduce((s, h) => s + h[7], 0), last = PAST.hours.filter(h => h[0] >= now - 14 * 86400);
  if (!last.length) return null;
  const rate = last.reduce((s, h) => s + h[7], 0) / Math.max(1, (now - last[0][0]) / 86400);
  return {from, to, wh, seen: PAST.hours[0][0] > from + 86400 ? PAST.hours[0][0] : 0, likely: wh + rate * (to - now) / 86400};
}
const lightAt = (k, t) => { const w = SKYLOG.rows[atHour(t)]; return w ? lightOf(atHour(t), w, k.lat, k.lon) : null; };
const sunWatt = (k, t) => { const l = k.sun && lightAt(k, t); return l ? powerIn(k.sun, l) : 0; };

// One day of sun. rows: [t, watt the panels can give, watt they gave (null: still to come), what the home usually takes]. Null without a forecast.
function sunDay(k, d) {
  if (!k || !k.sun) return null;
  const a = d.getTime() / 1000, now = nowS(), rows = [], by = {};
  PAST.hours.forEach(h => { if (h[0] >= a && h[0] < a + 86400) by[h[0]] = h; });
  let sum = 0, left = 0, clouds = 0, weight = 0, rain = 0;
  for (let t = a; t < a + 86400; t += HOUR) {
    const w = SKYLOG.rows[t], h = by[t], past = t + HOUR <= now;
    if (!w && !past) return null;
    const can = past && h && h[3] >= 15 ? h[2] / h[3] * 60 : w ? powerIn(k.sun, lightOf(t, w, k.lat, k.lon)) : 0;
    rows.push([t, Math.round(can), h && (past || h[10] > 10) ? Math.round(h[1] / h[10] * 60) : null, Math.round(k.usual[hourOf(t)])]);
    sum += can;
    left += can * Math.max(0, Math.min(1, (t + HOUR - now) / HOUR));
    const c = w ? clearSky(sunAt(t + 1800, k.lat, k.lon)[2])[0] : 0;
    if (c > 0) { clouds += c * w[4]; weight += c; rain += w[5]; }
  }
  clouds = weight ? clouds / weight : 0;
  const off = Math.max(0, Math.round((a - today().getTime() / 1000) / 86400)), miss = .07 + .0022 * clouds + .02 * off + (k.sun.learned ? 0 : .12), sure = 1 - (sum - left) / Math.max(1, sum);
  return {rows, sum, left, clouds, rain, low: sum * (1 - miss * sure), high: sum * (1 + miss * sure)};
}
const units = (a, b) => { const f = x => (x / 1000).toFixed(b == null ? (x < 99500 ? 1 : 0) : b < 5000 ? 1 : 0); return b == null || f(a) === f(b) ? f(a) : f(a) + ' to ' + f(b); };
// What was expected for a day is noted the day before, so the owner can see how right it was: {20261228: [low, high]}
function noteTold(k) {
  const d = addDays(today(), 1), s = sunDay(k, d), key = 'told:' + PAST.id, told = store.get(key, {});
  if (!s || S.link.kind === 'demo') return;
  told[dayKey(d)] = [Math.round(s.low), Math.round(s.high)];
  for (const x in told) if (x < dayKey(addDays(today(), -9))) delete told[x];
  store.set(key, told);
}
function toldFor(k, d) {  // {low, high, came: what the panels could give then, made}
  const s = sunDay(k, d), t = s && (S.link.kind === 'demo' ? [s.sum * .93, s.sum * 1.12] : store.get('told:' + PAST.id, {})[dayKey(d)]), made = s ? s.rows.reduce((a, r) => a + (r[2] || 0), 0) : 0;
  return t && s.rows.filter(r => r[2] != null).length > 21 ? {low: t[0], high: t[1], came: s.sum, made} : null;
}

// The voltage at which the battery stops helping: where the home moves back to the grid, or where the inverter switches off
const lastVolt = () => { const c = (setting('cutoffV') || {}).v, n = nominal(); return Math.max(ok(c) ? c : 0, n * 11 / 12); };
// Ah missing in the battery now: counted by the box since it was full, or judged from its voltage under load
function missingNow(k) {
  const l = live(), b = S.state && S.state.battery;
  if (!l || !k || !k.z) return null;
  if (b && ok(b.missing)) return b.missing;
  return l.battW < -20 ? missingBy(l.battV, -l.battA, k.z, k.cells) : null;
}
// Goes on from now with the usual use and the expected sun. night: as if there were no grid.
function runAhead(k, missing, watt, from, hours, limit) {
  const most = (setting('maxCharge') || {}).v;
  return runOn({missing, z: k.z, cells: k.cells, watt, limit: limit || lastVolt(), from, hours, most: ok(most) ? most : 60});
}
// The best stretch of a day for heavy loads: when the most sun is left over. Returns {from, to, watt} or null.
function bestHours(k, d) {
  const s = sunDay(k, d);
  if (!s) return null;
  const now = nowS(), start = s.rows[0][0], spare = s.rows.map(r => r[0] + HOUR > now ? Math.max(0, r[1] - r[3]) : 0);
  if (k.z) {  // the battery comes first: what is left over after that counts double
    const at = missingNow(k), begin = Math.max(now, start), r = runAhead(k, at == null || begin > now ? .35 * k.z.c : at, t => k.usual[hourOf(t)] - sunWatt(k, t), begin > now ? start + 6 * HOUR : begin, 16);
    r.steps.forEach(x => { const i = Math.floor((x[0] - start) / HOUR); if (i >= 0 && i < 24) spare[i] += x[2] / 6; });
  }
  const top = Math.max(...spare);
  if (top < 350) return null;
  let best = null, run = null;
  spare.concat([0]).forEach((w, i) => {
    if (w >= .55 * top) { run = run || {i, sum: 0}; run.sum += w; return; }
    if (run && (!best || run.sum > best.sum)) best = Object.assign(run, {end: i});
    run = null;
  });
  const real = s.rows.slice(best.i, best.end).map(r => Math.max(0, r[1] - r[3])), from = Math.max(start + best.i * HOUR, Math.ceil(now / 900) * 900);
  return {from, to: start + best.end * HOUR, watt: real.reduce((a, b) => a + b, 0) / real.length};
}
// What the panels could give at this moment, against what they give. Null in the dark or without a fresh reading.
function skyNow(k) {
  const l = live(), t = nowS(), w = SKYLOG.rows[atHour(t)];
  if (!k || !k.sun || !l || isOld()) return null;
  const clear = clearPower(k.sun, t, w ? w[3] : NaN, k.lat, k.lon);
  if (clear < 100 * k.sun.k) return null;
  const could = l.held ? Math.max(l.solarW, Math.min(clear, sunWatt(k, t))) : l.solarW, share = Math.min(1, l.solarW / clear);
  // clouds that are still on their way
  const thin = x => { const s = SKYLOG.rows[x], c = clearSky(sunAt(x + 1800, k.lat, k.lon)[2])[0]; return s && c > 150 ? s[0] / c : null; };
  let next = null;
  for (let h = 1; h < 6 && next == null; h++) { const x = thin(atHour(t) + h * HOUR); if (x == null) break; if (x < .5 && share > .65) next = atHour(t) + h * HOUR; }
  return {clear, could, share, held: !!l.held, told: w ? w[4] : null, next};
}
