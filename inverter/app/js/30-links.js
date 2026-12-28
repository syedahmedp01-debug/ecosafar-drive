// ---------------------------------------------------------------- ways to the inverter: the box itself, the server, or made-up numbers
const Phone = window.Native || null;  // inside the Android app
// The page reaches under the phone's status bar and navigation bar. The app calls this again when they change.
window.setEdges = (top, bottom) => { const s = document.documentElement.style; s.setProperty('--st', top + 'px'); s.setProperty('--sb', bottom + 'px'); };
if (Phone) setEdges(...Phone.edges().split(' '));
const waiting = {};
let calls = 0;
// Called by the Android app when a request, a search or an update has finished.
window.nativeDone = (id, status, text) => { const f = waiting[id]; delete waiting[id]; if (f) f({status, text}); };
const native = (name, ...args) => new Promise(r => { const id = ++calls; waiting[id] = r; Phone[name](id, ...args); });

async function http(method, url, headers, body, ms) {
  if (Phone) return native('request', method, url, JSON.stringify(headers || {}), body || '', ms || 9000);
  const stop = new AbortController(), t = setTimeout(() => stop.abort(), ms || 9000);
  try {
    const r = await fetch(url, {method, headers: headers || {}, body: method === 'POST' ? body : undefined, signal: stop.signal, cache: 'no-store'});
    return {status: r.status, text: await r.text()};
  } catch (e) {
    return {status: 0, text: ''};
  } finally {
    clearTimeout(t);
  }
}
const form = o => Object.keys(o).map(k => encodeURIComponent(k) + '=' + encodeURIComponent(o[k])).join('&');
const parse = t => { try { return JSON.parse(t); } catch (e) { return null; } };

// The box answers in the home Wi-Fi, without internet.
class Box {
  constructor(base) { this.base = base || ''; this.far = false; this.kind = 'box'; this.every = 2500; }
  async get(path, ms) { const r = await http('GET', this.base + path, null, null, ms); const j = r.status === 200 && parse(r.text); if (!j) throw new Error('nobox'); return j; }
  async post(path, data, pin, ms) {
    const r = await http('POST', this.base + path, {'Content-Type': 'application/x-www-form-urlencoded', 'X-Pin': pin == null ? S.pin : pin}, form(data), ms || 25000);
    return parse(r.text) || {ok: false, code: 'nobox'};
  }
  state() { return this.get('/api/state?now=' + Math.floor(Date.now() / 1000)); }
  settings() { return this.get('/api/settings'); }
  events() { return this.get('/api/events'); }
  async history(from, to, span) {
    if (!(S.state || {}).memory) return this.get('/api/history', 20000);  // before version 3 it knew only the last two days
    return span === 'month' ? {days: await this.get(`/api/days?from=${from}&to=${to}`, 40000), log: []} : this.get(`/api/history?after=${from - 1}&until=${to}`, 30000);
  }
  hours(from) { return this.get('/api/hours?from=' + from, 60000); }
  diary(from) { return this.get('/api/events?from=' + from, 40000); }
  keepHome(home) { return this.post('/api/config', {home}); }
  set(id, value) { return this.post('/api/set', {id, value}); }
  timers(timers) { return this.post('/api/timers', {timers}); }
  copy(what) { return this.post('/api/copy', {do: what}); }
  config(o) { return this.post('/api/config', o); }
  setup(o, pin) { return this.post('/api/setup', o, pin); }
  scan() { return this.get('/api/scan'); }
  report() { return this.get('/api/report', 20000); }
  async update(file) {
    const d = new FormData();
    d.append('firmware', file);
    try { const r = await fetch('/api/update', {method: 'POST', headers: {'X-Pin': S.pin}, body: d}); return await r.json(); } catch (e) { return {ok: false, code: 'nobox'}; }
  }
}

// The owner's Google server, from anywhere. Needs the password once per device.
class Server {
  constructor(url, token, box) { this.url = url; this.token = token; this.box = box; this.far = true; this.kind = 'server'; this.every = 6000; }
  async ask(o, ms) {
    const body = Object.assign({token: this.token, box: this.box}, o);
    let r;
    if (this.url) r = parse((await http('POST', this.url, {'Content-Type': 'text/plain'}, JSON.stringify(body), ms || 40000)).text);
    else r = await new Promise(y => google.script.run.withSuccessHandler(y).withFailureHandler(() => y(null)).appCall(body));
    r = r || {ok: false, code: 'noserver'};
    if (r.code === 'login' && this.token) { this.token = ''; signOut(this); }
    return r;
  }
  async must(o) { const r = await this.ask(o); if (!r.ok) throw new Error(r.code); return r; }
  async state() {
    const r = await this.must({action: 'state', rev: S.settings ? S.settings.rev : -1, events: S.events ? S.events.length && S.events[S.events.length - 1][0] : -1});
    if (r.settings) this.newSettings = r.settings;
    if (r.events) this.newEvents = r.events;
    if (!r.state) throw new Error('empty');
    r.state.age = (r.state.age || 0) + r.seen;  // what the server has is as old as the box's last message
    r.state.seen = r.seen;
    return r.state;
  }
  async settings() { const n = this.newSettings; this.newSettings = null; return n || S.settings; }
  async events() { const n = this.newEvents; this.newEvents = null; return n || S.events; }
  history(from, to) { return this.must({action: 'history', from, to}); }
  async hours(from) { return (await this.must({action: 'hours', from})).hours; }
  async diary(from) { return (await this.must({action: 'diary', from})).events; }
  keepHome(home) { return this.order({do: 'home', value: home}); }
  async order(o) {
    const r = await this.ask(Object.assign({action: 'order'}, o));
    if (!r.ok) return r;
    for (const end = Date.now() + 150000; Date.now() < end;) {
      await wait(2500);
      const a = await this.ask({action: 'result', order: r.order});
      if (a.ok && a.done) return {ok: ['done', 'same', 'sent'].includes(a.code), code: a.code, ref: a.ref};
    }
    return {ok: false, code: 'late'};
  }
  set(id, value) { return this.order({do: 'set', id, value}); }
  timers(timers) { return this.order({do: 'timers', value: timers}); }
  copy(what) { return this.order({do: what === 'restore' ? 'restore' : 'copy'}); }
}
