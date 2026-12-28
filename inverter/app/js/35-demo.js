// ---------------------------------------------------------------- made-up numbers, to try the app without an inverter
class Demo {
  constructor() {
    this.far = false; this.kind = 'demo'; this.every = 2500;
    this.rev = 1;
    const h = new Date().getHours();
    this.v = {output: h >= 17 && h < 23 ? 2 : 1, charger: 1, maxCharge: 80, inputRange: 0, battType: 2, restartLoad: 1, restartHot: 1, outHz: 50, outV: 230, maxGridCharge: 30, toGridV: 49, toBattV: 54, buzzer: 1, screenHome: 1, backlight: 1, sourceBeep: 1, bypass: 0, faultLog: 1,
      bulkV: 56.4, floatV: 54, cutoffV: 46, equalize: 0, equalizeV: 58.4, equalizeMin: 60, equalizeMax: 120, equalizeDays: 30, equalizeNow: 0, bulkMin: 0, maxDischarge: 0, solarBalance: 1, led: 1, ledBright: 1, ledSpeed: 1, ledEffect: 3, ledShows: 4, second: 1, secondV: 48, secondMin: 999, secondFrom: 0, secondTo: 23};
    this.timerText = '1 127 1020 output 2;1 127 1380 output 1';
    this.copied = Object.assign({}, this.v, {output: 0, charger: 2, maxCharge: 60});
    this.copyAt = Math.floor(Date.now() / 1000) - 86400 * 9;
    this.list = [];
  }
  // believable days: sun and clouds, cooking, evening, and load shedding at fixed hours
  sample(t) {
    const d = new Date(t * 1000), h = d.getHours() + d.getMinutes() / 60, day = Math.floor((t + 18000) / 86400), luck = k => { const x = Math.sin(day * 12.9898 + k) * 43758.5453; return x - Math.floor(x); };
    const wob = (k, s) => Math.sin(t / k + day * s) * .5 + Math.sin(t / (k * .37) + s) * .5;
    const sky = .5 + .5 * Math.sqrt(luck(1)), cloud = Math.max(.35, 1 - Math.max(0, wob(2100, 2.1)) * .8 * (1.1 - sky));
    const solar = h > 6.6 && h < 17.6 ? 5400 * Math.pow(Math.sin((h - 6.6) / 11 * Math.PI), 1.25) * sky * cloud : 0;
    const bump = (c, w, p) => p * Math.exp(-Math.pow((h - c) / w, 2));
    const load = (300 + bump(8, 1.1, 800) + bump(13.5, 2.2, 1300) + bump(20, 2.2, 1150) + Math.max(0, wob(900, 1.3)) * 380) * (.8 + .45 * luck(2));
    const out = [[9, 10.5], [15, 16.5], [21, 22]].some(r => h >= r[0] && h < r[1]);
    return {solar, load, grid: !out, h};
  }
  walk(from, to) {  // follows the battery from one day into the next
    const log = [];
    let e = this.left || 6200;  // Wh in a battery of 9600
    for (let t = from; t < to; t += 300) {
      const s = this.sample(t);
      let batt = Math.min(3800, s.solar - s.load), grid = 0;
      if (batt > 0 && e > 9300) batt *= Math.max(0, (9600 - e) / 300);
      if (batt < 0 && e < 3300 && s.grid) { grid = -batt; batt = 0; }
      const solar = Math.max(0, s.load + batt - grid);
      e += batt / 12;
      const soc = Math.max(5, Math.min(100, e / 96));
      log.push([t, Math.round(solar), Math.round(s.load), Math.round(batt), Math.round(grid), Math.round(soc), s.grid ? 5 : 0, +(49 + soc * .062 + batt / 2600).toFixed(1)]);
    }
    this.left = e;
    return log;
  }
  dayRow(key, log) {
    const sum = f => Math.round(log.reduce((a, s) => a + f(s), 0) / 12), top = i => Math.max(0, ...log.map(s => s[i])), socs = log.map(s => s[5]);
    return [key, sum(s => s[1]), sum(s => s[2]), sum(s => Math.max(0, s[3])), sum(s => Math.max(0, -s[3])), sum(s => s[4]), 0, log.reduce((a, s) => a + s[6], 0), log.length * 5, top(1), top(2), Math.min(...socs), Math.max(...socs)];
  }
  async history() {
    if (this.kept && Date.now() - this.keptAt < 200000) return this.kept;
    const start = d => Math.floor(addDays(today(), d).getTime() / 1000), end = Math.floor(Date.now() / 300000) * 300, days = [];
    let log = [];
    this.left = 0;
    for (let d = -45; d <= 0; d++) {
      const l = this.walk(start(d), d ? start(d + 1) : end);
      if (l.length) days.push(this.dayRow(dayKey(addDays(today(), d)), l));
      if (d >= -6) log = log.concat(l);
    }
    this.keptAt = Date.now();
    return this.kept = {days, log};
  }
  async state() {
    const h = await this.history(), l = h.log[h.log.length - 1], j = n => n && Math.round(n * (1 + Math.sin(Date.now() / 5000 + n) * .02));
    const solar = j(l[1]), load = j(l[2]), batt = l[3] ? solar - load + l[4] : 0;
    return {id: 'DEMO01', name: 'My inverter', fw: '2.0', now: Date.now() / 1000, up: 777600, ip: '192.168.1.50', rssi: -52, wifi: 'Home', low: 20, clock: true, setup: true, online: true, net: {on: true, state: 'ok', ago: 21},
      linked: true, ever: true, talks: 'PI30', wires: {a: 'l', b: 'l', direct: true, swapped: false, heard: true}, age: 1, mode: l[6] && l[4] > 20 ? 'L' : 'B', fault: 0, warn: [],
      live: {gridV: l[6] ? 224 + Math.round(Math.sin(Date.now() / 8000) * 3) : 0, gridHz: l[6] ? 50 : 0, gridW: l[4], gridSure: false, outV: 230.1, outHz: 50, loadW: load, loadVA: Math.round(load * 1.08), loadPct: Math.round(load / 65), battV: l[7],
        battA: +(batt / l[7]).toFixed(1), battW: batt, soc: l[5], temp: 41, solarW: solar, pv: solar ? [[342.5, Math.round(solar * .56)], [318.2, Math.round(solar * .44)]] : [[0, 0], [0, 0]], second: this.v.second, secondA: 1.8},
      inverter: {model: 'MAX2-6500', serial: '92932105105335', firmware: '00123.01', ratedW: 6500, battNominal: 48, solarTotal: 5230, loadTotal: 4110}, today: h.days[h.days.length - 1], rev: this.rev, events: 1 + this.list.length};
  }
  async settings() {
    const v = this.v, c = (id, p, o) => ({id, p, k: 'c', v: v[id], o}), b = (id, p) => ({id, p, k: 'b', v: v[id]}), n = (id, p, lo, hi, st, off) => Object.assign({id, p, k: 'n', v: v[id], r: [lo, hi, st]}, off == null ? {} : {off});
    const tens = (a, z) => Array.from({length: (z - a) / 10 + 1}, (_, i) => a + i * 10), ones = (a, z) => Array.from({length: z - a + 1}, (_, i) => a + i);
    return {rev: this.rev, copyAt: this.copyAt, copy: this.copied, timers: this.timerText, list: [c('output', 1, [0, 1, 2]), c('maxCharge', 2, tens(10, 160)), c('inputRange', 3, [0, 1]), c('battType', 5, [0, 1, 2, 3, 5, 6, 8, 9]), b('restartLoad', 6), b('restartHot', 7),
      c('outHz', 9, [50, 60]), c('outV', 10, [220, 230, 240]), c('maxGridCharge', 11, [2].concat(tens(10, 100))), c('toGridV', 12, ones(44, 56)), c('toBattV', 13, [0].concat(ones(48, 62))), c('charger', 16, [1, 2, 3]), b('buzzer', 18), b('screenHome', 19), b('backlight', 20),
      b('sourceBeep', 22), b('bypass', 23), b('faultLog', 25), n('bulkV', 26, 48, 62, .1), n('floatV', 27, 48, 62, .1), n('cutoffV', 29, 40, 52, .1), b('equalize', 30), n('equalizeV', 31, 48, 62, .1), n('bulkMin', 32, 5, 900, 5, 0), n('equalizeMin', 33, 5, 900, 5), n('equalizeMax', 34, 5, 900, 5),
      n('equalizeDays', 35, 0, 90, 1), b('equalizeNow', 36), {id: 'clearEnergy', p: 37, k: 'a'}, c('maxDischarge', 41, [0].concat(tens(30, 150))), b('led', 51), c('ledBright', 52, [0, 1, 2]), c('ledSpeed', 53, [0, 1, 2]), c('ledEffect', 54, [0, 1, 2, 3]), c('ledShows', 55, [0, 1, 2, 3, 4]), b('second', 0),
      n('secondV', 60, 42, 60, .1), n('secondMin', 61, 0, 990, 5, 999), n('secondFrom', 62, 0, 23, 1), n('secondTo', 62, 0, 23, 1), {id: 'secondAuto', p: 0, k: 'a'}, b('solarBalance', 0), {id: 'clearLog', p: 93, k: 'a'}, {id: 'logMin', p: 94, k: 'c', v: null, o: [3, 5, 10, 20, 30, 60]}, {id: 'factory', p: 0, k: 'a'}]};
  }
  async events() {
    const h = (await this.history()).log, out = [];
    let was = null, n = 0;
    for (const s of h) {
      const g = s[6] > 0, d = new Date(s[0] * 1000), m = d.getHours() * 60 + d.getMinutes();
      if (was != null && g !== was) out.push([++n, s[0], g ? 'gridOn' : 'gridOff', '']);
      if (m === 1020 || m === 1380) out.push([++n, s[0], 'set', m === 1020 ? 'timer output 1 2' : 'timer output 2 1']);  // the two timers above
      was = g;
    }
    out.push([++n, h[h.length - 1][0] - 30000, 'set', 'app maxCharge 60 80']);
    return out.sort((a, b) => a[1] - b[1]).map((e, i) => [i + 1, e[1], e[2], e[3]]).slice(-40).concat(this.list);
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
  async config() { await wait(300); return S.pin === '1234' ? {ok: true, code: 'done'} : {ok: false, code: 'pin'}; }
  async scan() { await wait(700); return {busy: false, list: [['Home', -48, true], ['PTCL-BB', -66, true], ['Neighbour', -80, true]]}; }
  async setup() { return {ok: true, code: 'done'}; }
  async report() { return {demo: true}; }
  async update() { return {ok: false, code: 'badfile'}; }
}
