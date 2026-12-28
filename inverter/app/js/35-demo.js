// ---------------------------------------------------------------- made-up numbers, to try the app without an inverter
class Demo {
  constructor() {
    this.far = false; this.kind = 'demo'; this.every = 2500;
    this.rev = 1;
    const h = new Date().getHours();
    this.v = {output: h >= 17 && h < 23 ? 2 : 1, charger: 1, maxCharge: 80, inputRange: 0, battType: 2, restartLoad: 1, restartHot: 1, outHz: 50, outV: 230, maxGridCharge: 30, toGridV: 46, toBattV: 54, buzzer: 1, screenHome: 1, backlight: 1, sourceBeep: 1, bypass: 0, faultLog: 1,
      bulkV: 56.4, floatV: 54, cutoffV: 44, equalize: 0, equalizeV: 58.4, equalizeMin: 60, equalizeMax: 120, equalizeDays: 30, equalizeNow: 0, bulkMin: 0, maxDischarge: 0, solarBalance: 1, led: 1, ledBright: 1, ledSpeed: 1, ledEffect: 3, ledShows: 4, second: 1, secondV: 48, secondMin: 999, secondFrom: 0, secondTo: 23};
    this.timerText = '1 127 1020 output 2;1 127 1380 output 1';
    this.copied = Object.assign({}, this.v, {output: 0, charger: 2, maxCharge: 60});
    this.copyAt = Math.floor(Date.now() / 1000) - 86400 * 9;
    this.list = [];
    this.home = `price=60;ah=220;kw=4.6;place=Lahore;lat=31.56;lon=74.35;limit=200;bill=5;water=${Math.floor(Date.now() / 1000) - 71 * 86400}`;
  }
  // believable days in Lahore: panels that face east, clouds, cooking, evening, load shedding at fixed hours, and a battery that is no longer new
  luck(t, k) { const x = Math.sin(Math.floor((t + 18000) / 86400) * 12.9898 + k) * 43758.5453; return x - Math.floor(x); }
  light(t) {
    const mood = this.luck(t, 1), gloom = mood < .58 ? .04 : mood < .84 ? .42 : .82, up = Math.max(0, sunAt(t, 31.56, 74.35)[2]), c = clearSky(up);
    const cover = Math.max(0, Math.min(1, gloom + (.05 + .35 * gloom) * (Math.sin(t / 2900 + mood * 40) * .6 + Math.sin(t / 971 + mood * 90) * .4))), beam = c[1] * Math.pow(1 - cover, 1.6) * .93, sky = Math.min(c[2] * (1 + 2.2 * cover) * (1 - .35 * cover * cover), c[0] * .8);
    return {all: beam * up + sky, beam, sky, cover, warm: 13 + 11 * Math.max(0, Math.sin((hourOf(t) - 7) / 14 * Math.PI)) + 12 * Math.sin((new Date(t * 1000).getMonth() - 3.5) / 6 * Math.PI)};
  }
  async sky() {
    const rows = {}, now = atHour(nowS());
    for (let t = now - 75 * 86400; t < now + 96 * HOUR; t += HOUR) {
      const l = [600, 1800, 3000].map(x => this.light(t + x)), of = k => l.reduce((a, x) => a + x[k], 0) / 3;
      rows[t] = [of('all'), of('beam'), of('sky'), of('warm'), of('cover') * 100, this.luck(t, 1) > .9 && hourOf(t) === 4 ? 3 : 0].map(Math.round);
    }
    return rows;
  }
  sample(t) {
    const h = new Date(t * 1000).getHours() + new Date(t * 1000).getMinutes() / 60, l = this.light(t), day = this.luck(t, 7) * 9;
    const dust = 1 - .0032 * Math.min(45, Math.max(0, 47 - (nowS() - t) / 86400));  // for six weeks it has not rained
    const solar = l.all > 5 ? 3700 * onPlane(Object.assign({s: [sunAt(t, 31.56, 74.35)]}, l), facing(97, 18)) * dust : 0;
    const bump = (c, w, p) => p * Math.exp(-Math.pow((h - c) / w, 2)), wob = Math.max(0, Math.sin(t / 900 + day) * .5 + Math.sin(t / 333 + day) * .5);
    const load = (150 + bump(8, 1.1, 560) + bump(13.5, 1.8, 420) + bump(20, 2.4, 640) + wob * 260) * (.8 + .4 * this.luck(t, 2)), off = [[9, 10.5], [15, 16.5], [20.5, 22]].some((r, i) => { const late = .4 * this.luck(t, 3 + i) - .1; return h >= r[0] + late && h < r[1] + late; });
    return {solar, load, grid: !off, h};
  }
  // Follows the home from one moment to another. m carries the battery from one stretch into the next: Ah missing, the use that is going on, when it was full.
  walk(from, to, m, events) {
    const log = [], z = {c: 172, e: 2.1, r: 1.1}, note = (t, code, text) => events.push([0, t, code, text]);
    for (let t = from; t < to; t += 300) {
      const s = this.sample(t), sbu = s.h >= 17 && s.h < 23;
      let need = s.load - s.solar, batt = 0, grid = 0, solar = s.solar, v, free = 100;
      if (m.gone && t >= m.gone && t < m.gone + 11700) { m.off = 1; continue; }  // one night the battery got empty, and the box went off with the inverter
      if (m.off) { note(t, 'off', `${m.gone} ${t} battery`); note(t, 'start', ''); m.off = m.gone = 0; }
      if (need > 0) {
        const a = need / 49, volt = 24 * cellV(1 - m.out / roomAt(a, z.c), a, z);
        if (s.grid && (!sbu || m.spent)) grid = need; else if (volt < 46 && s.grid) { grid = need; m.spent = 1; } else batt = -need;
      } else {
        const a = Math.min(-need / 55, 80, m.out / 1.5 + .5);
        batt = a * 55;
        if (batt < -need - 60) free = 0;
        solar = s.load + batt;
      }
      if (!sbu) m.spent = 0;
      m.a = batt / (batt < 0 ? 49 : 55);
      m.out = Math.max(0, m.out - m.a / 12 * (m.a > 0 ? .88 : 1));
      v = m.a < -.3 ? Math.max(44.4, 24 * cellV(Math.max(.03, 1 - m.out / roomAt(-m.a, z.c)), -m.a, z)) : m.out < 4 ? 54 : Math.min(56.4, 24 * (2.13 + .1 * (1 - m.out / z.c) + .5 * Math.max(0, m.a) / z.c));
      const aim = Math.max(5, Math.min(100, m.a < -.3 ? (v - 45.2) * 14 : 100 - m.out * .5));
      m.soc = m.soc == null ? aim : m.soc + Math.max(-2, Math.min(2, aim - m.soc));
      const soc = Math.round(m.soc);
      if (m.was != null && s.grid !== m.was) note(t, s.grid ? 'gridOn' : 'gridOff', '');
      m.was = s.grid;
      // the use of the battery, as the box writes it down
      const u = m.use;
      if (m.a < -.3) {
        const n = m.use = u || {from: t, ah: 0, wh: 0, low: 99, soc};
        n.ah -= m.a / 12; n.wh -= batt / 12; n.low = Math.min(n.low, v); n.end = [v, -m.a, m.out, soc, t + 300];
        if (!n.first && n.ah > 11) n.first = [n.ah, v, -m.a];
      } else if (u && (m.back = (m.back || 0) + Math.max(0, m.a) / 12) + (t - u.end[4]) / 3600 > 2) {
        const f = u.first || [0, 0, 0];
        if (u.ah > 7) note(u.end[4], 'use', [u.from, Math.round((u.end[4] - u.from) / 60), u.ah.toFixed(1), Math.round(u.wh), u.end[0].toFixed(2), u.end[1].toFixed(1), u.low.toFixed(2), f[0].toFixed(1), f[1].toFixed(2), f[2].toFixed(1), 15, u.end[2].toFixed(1), u.soc, u.end[3]].join(' '));
        m.use = null; m.back = 0;
      }
      if (m.out < 5) { if (!m.full || t - m.full > 72000) note(t, 'full', ''); m.full = t; }
      log.push([t, Math.round(solar), Math.round(s.load), Math.round(batt), Math.round(grid), soc, s.grid ? 5 : 0, +v.toFixed(1), free]);
    }
    return log;
  }
  dayRow(key, log) {
    const sum = f => Math.round(log.reduce((a, s) => a + f(s), 0) / 12), top = i => Math.max(0, ...log.map(s => s[i])), socs = log.map(s => s[5]);
    return [key, sum(s => s[1]), sum(s => s[2]), sum(s => Math.max(0, s[3])), sum(s => Math.max(0, -s[3])), sum(s => s[4]), 0, log.reduce((a, s) => a + s[6], 0), log.length * 5, top(1), top(2), Math.min(...socs), Math.max(...socs)];
  }
  // Two months until this midnight once, then only the day of today again and again
  past() {
    const start = d => Math.floor(addDays(today(), d).getTime() / 1000), end = Math.floor(Date.now() / 300000) * 300 + 300;
    if (this.first !== start(0)) {
      this.first = start(0);
      const m = {out: 40, gone: start(-5) + 10200}, events = [], logs = {};
      for (let d = -62; d < 0; d++) logs[dayKey(addDays(today(), d))] = this.walk(start(d), start(d + 1), m, events);
      const t = start(-2) + 40000;
      events.push([0, t + 5400, 'nonet', `${t} ${t + 5400} net`]);
      Object.assign(this, {m, old: events, logs});
    }
    if (this.end !== end) {
      const m = Object.assign({}, this.m), events = [];
      if (m.use) m.use = Object.assign({}, m.use);
      this.logs[dayKey(today())] = this.walk(this.first, end, m, events);
      Object.assign(this, {end, now: m, fresh: events});
    }
    return this.logs;
  }
  async history(from, to) {
    const l = this.past(), log = [], days = [];
    for (const k in l) if (l[k].length) { days.push(this.dayRow(+k, l[k])); if (l[k][0][0] < to && l[k][0][0] >= from) log.push(...l[k]); }
    return {days, log};
  }
  async hours(from) {
    const l = this.past(), by = {};
    for (const k in l) for (const s of l[k]) if (s[0] >= from) {
      const t = atHour(s[0]), h = by[t] = by[t] || [t, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], f = s[8] / 100;
      [s[1] / 12, s[1] * f / 12, 5 * f, s[2] / 12, Math.max(0, s[3]) / 12, Math.max(0, -s[3]) / 12, s[4] / 12, 0, s[6], 5].forEach((v, i) => { h[i + 1] += v; });
    }
    return Object.keys(by).map(t => by[t].map(Math.round));
  }
  async diary(from) { this.past(); return this.old.concat(this.fresh, this.timed(), this.list).filter(e => e[1] >= from).sort((a, b) => a[1] - b[1]).map((e, i) => [i + 1, e[1], e[2], e[3]]); }
  timed() { return [-3, -2, -1, 0].reduce((a, d) => { const t = addDays(today(), d).getTime() / 1000; return a.concat([[0, t + 61200, 'set', 'timer output 1 2'], [0, t + 82800, 'set', 'timer output 2 1']]); }, [[0, Math.floor(nowS()) - 30000, 'set', 'app maxCharge 60 80']]).filter(e => e[1] < nowS()); }
  async events() { return (await this.diary(nowS() - 6 * 86400)).slice(-60); }
  keepHome(home) { return this.config({home}); }
  async state() {
    const logs = this.past(), l = logs[dayKey(today())], s = l[l.length - 1], now = this.now, j = n => n && Math.round(n * (1 + Math.sin(Date.now() / 5000 + n) * .02));
    const solar = j(s[1]), load = j(s[2]), batt = s[3] ? solar - load + s[4] : 0, u = now.use;
    return {id: 'DEMO01', name: 'My inverter', fw: '3.0', now: Date.now() / 1000, up: 777600, ip: '192.168.1.50', rssi: -52, wifi: 'Home', low: 20, clock: true, setup: true, online: true, net: {on: true, state: 'ok', ago: 21},
      linked: true, ever: true, talks: 'PI30', wires: {a: 'l', b: 'l', direct: true, swapped: false, heard: true}, age: 1, mode: s[6] && s[4] > 20 ? 'L' : 'B', fault: 0, warn: [],
      live: {gridV: s[6] ? 224 + Math.round(Math.sin(Date.now() / 8000) * 3) : 0, gridHz: s[6] ? 50 : 0, gridW: s[4], gridSure: false, outV: 230.1, outHz: 50, loadW: load, loadVA: Math.round(load * 1.08), loadPct: Math.round(load / 65), battV: s[7],
        battA: +(batt / s[7]).toFixed(1), battW: batt, soc: s[5], temp: 41, solarW: solar, pv: solar ? [[342.5, Math.round(solar * .56)], [318.2, Math.round(solar * .44)]] : [[0, 0], [0, 0]], second: this.v.second, secondA: 1.8, held: !s[8]},
      inverter: {model: 'MAX2-6500', serial: '92932105105335', firmware: '00123.01', ratedW: 6500, battNominal: 48, solarTotal: 5230, loadTotal: 4110}, today: this.dayRow(dayKey(today()), l),
      battery: {missing: +now.out.toFixed(1), full: now.full, mohm: 15, gain: .88, use: u ? [u.from, +u.ah.toFixed(1), Math.round(u.wh)] : undefined}, memory: {days: 270, every: 60, since: this.first - 62 * 86400}, rev: this.rev, events: this.old.length + this.fresh.length + this.list.length};
  }
  async settings() {
    const v = this.v, c = (id, p, o) => ({id, p, k: 'c', v: v[id], o}), b = (id, p) => ({id, p, k: 'b', v: v[id]}), n = (id, p, lo, hi, st, off) => Object.assign({id, p, k: 'n', v: v[id], r: [lo, hi, st]}, off == null ? {} : {off});
    const tens = (a, z) => Array.from({length: (z - a) / 10 + 1}, (_, i) => a + i * 10), ones = (a, z) => Array.from({length: z - a + 1}, (_, i) => a + i);
    return {rev: this.rev, home: this.home, copyAt: this.copyAt, copy: this.copied, timers: this.timerText, list: [c('output', 1, [0, 1, 2]), c('maxCharge', 2, tens(10, 160)), c('inputRange', 3, [0, 1]), c('battType', 5, [0, 1, 2, 3, 5, 6, 8, 9]), b('restartLoad', 6), b('restartHot', 7),
      c('outHz', 9, [50, 60]), c('outV', 10, [220, 230, 240]), c('maxGridCharge', 11, [2].concat(tens(10, 100))), c('toGridV', 12, ones(44, 56)), c('toBattV', 13, [0].concat(ones(48, 62))), c('charger', 16, [1, 2, 3]), b('buzzer', 18), b('screenHome', 19), b('backlight', 20),
      b('sourceBeep', 22), b('bypass', 23), b('faultLog', 25), n('bulkV', 26, 48, 62, .1), n('floatV', 27, 48, 62, .1), n('cutoffV', 29, 40, 52, .1), b('equalize', 30), n('equalizeV', 31, 48, 62, .1), n('bulkMin', 32, 5, 900, 5, 0), n('equalizeMin', 33, 5, 900, 5), n('equalizeMax', 34, 5, 900, 5),
      n('equalizeDays', 35, 0, 90, 1), b('equalizeNow', 36), {id: 'clearEnergy', p: 37, k: 'a'}, c('maxDischarge', 41, [0].concat(tens(30, 150))), b('led', 51), c('ledBright', 52, [0, 1, 2]), c('ledSpeed', 53, [0, 1, 2]), c('ledEffect', 54, [0, 1, 2, 3]), c('ledShows', 55, [0, 1, 2, 3, 4]), b('second', 0),
      n('secondV', 60, 42, 60, .1), n('secondMin', 61, 0, 990, 5, 999), n('secondFrom', 62, 0, 23, 1), n('secondTo', 62, 0, 23, 1), {id: 'secondAuto', p: 0, k: 'a'}, b('solarBalance', 0), {id: 'clearLog', p: 93, k: 'a'}, {id: 'logMin', p: 94, k: 'c', v: null, o: [3, 5, 10, 20, 30, 60]}, {id: 'factory', p: 0, k: 'a'}]};
  }
  async set(id, value) {
    await wait(900);
    if (S.pin !== '1234') return {ok: false, code: 'pin'};
    if (id === 'bulkV' && value < this.v.floatV) return {ok: false, code: 'under', ref: 'floatV'};
    if (id === 'floatV' && value > this.v.bulkV) return {ok: false, code: 'over', ref: 'bulkV'};
    const s = (await this.settings()).list.find(x => x.id === id);
    if (s.k === 'a' || id === 'logMin') return {ok: true, code: 'sent'};
    if (this.v[id] === value) return {ok: true, code: 'same'};
    this.list.push([900 + this.list.length, Math.floor(Date.now() / 1000), 'set', `app ${id} ${this.v[id]} ${value}`]);
    this.v[id] = value;
    this.rev++;
    return {ok: true, code: 'done'};
  }
  async timers(t) { await wait(400); if (S.pin !== '1234') return {ok: false, code: 'pin'}; this.timerText = t; this.rev++; return {ok: true, code: 'done'}; }
  async copy(what) { await wait(600); if (S.pin !== '1234') return {ok: false, code: 'pin'}; if (what === 'restore') this.v = Object.assign({}, this.copied); else { this.copied = Object.assign({}, this.v); this.copyAt = Date.now() / 1000; } this.rev++; return {ok: true, code: 'done'}; }
  async config(o) { await wait(300); if (S.pin !== '1234') return {ok: false, code: 'pin'}; if (o.home != null) { this.home = o.home; this.rev++; } return {ok: true, code: 'done'}; }
  async scan() { await wait(700); return {busy: false, list: [['Home', -48, true], ['PTCL-BB', -66, true], ['Neighbour', -80, true]]}; }
  async setup() { return {ok: true, code: 'done'}; }
  async report() { return {demo: true}; }
  async update() { return {ok: false, code: 'badfile'}; }
}
