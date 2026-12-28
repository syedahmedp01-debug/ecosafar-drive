// Runs cloud/EcoInverter.gs in Node with stand-ins for the Google services, as strict about limits as the real ones.
//   require('./google').load()            -> {post(body), box(message), run(body), page(), state}
//   node google.js <port>                 -> a server that behaves like script.google.com, with its redirect
const crypto = require('crypto'), fs = require('fs'), path = require('path'), vm = require('vm'), zlib = require('zlib');

function load(options = {}) {
  const props = options.props || {}, cache = {}, sheets = options.sheets || {}, mails = [], triggers = [], tz = 'Asia/Karachi';
  const clock = {shift: 0}, now = () => Date.now() + clock.shift, use = {day: 0, props: 0, most: 0, busy: false, held: false};
  const count = () => { const d = Math.floor(now() / 864e5); if (d !== use.day) { use.day = d; use.props = 0; } use.most = Math.max(use.most, ++use.props); if (use.props > 50000) fail('Service invoked too many times for one day: properties'); };
  const fail = m => { throw new Error(m); };
  const parts = d => Object.fromEntries(new Intl.DateTimeFormat('en-GB', {timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23'}).formatToParts(d).map(p => [p.type, p.value]));
  const like = v => (typeof v === 'string' && /^[-+]?(\d+\.?\d*|\.\d+)(e[-+]?\d+)?$/i.test(v.trim()) ? Number(v) : v);  // Sheets makes numbers of such texts
  const sheet = name => {
    const s = sheets[name];
    const range = (row, col, nr = 1, nc = 1) => {
      if (typeof row === 'string') {
        const m = /^([A-Z]):([A-Z])$/.exec(row) || fail('range ' + row);
        return {setNumberFormat(f) { for (let c = m[1].charCodeAt(0) - 64; c <= m[2].charCodeAt(0) - 64; c++) s.text[c] = f === '@'; return this; }};
      }
      if (!(row >= 1 && col >= 1 && nr >= 1 && nc >= 1) || row + nr - 1 > s.max || col + nc - 1 > s.columns) fail(`range ${name} ${row},${col},${nr},${nc} of ${s.max}`);
      return {
        setValues(v) {
          if (v.length !== nr || v.some(r => r.length !== nc)) fail(`values ${v.length}x${v[0] && v[0].length} into ${nr}x${nc}`);
          v.forEach((r, i) => { s.rows[row - 1 + i] = s.rows[row - 1 + i] || []; r.forEach((x, k) => { if (typeof x === 'number' && !isFinite(x)) fail('not a number'); s.rows[row - 1 + i][col - 1 + k] = s.text[col + k] ? String(x) : like(x); }); });
          return this;
        },
        getValues: () => Array.from({length: nr}, (_, i) => Array.from({length: nc}, (_, k) => { const x = (s.rows[row - 1 + i] || [])[col - 1 + k]; return x === undefined ? '' : x; })),
        setFontWeight() { return this; }, setBackground() { return this; }, setFontColor() { return this; }, setNumberFormat() { return this; }
      };
    };
    return {getLastRow: () => s.rows.length, getMaxRows: () => s.max, insertRowsAfter: (a, n) => { s.max += n; }, getRange: range, setFrozenRows() {}, hideColumns: c => (c >= 1 && c <= s.columns ? 0 : fail('column')),
      insertColumnsAfter: (at, n) => { if (at !== s.columns || !(n >= 1)) fail('columns'); s.columns += n; }, getMaxColumns: () => s.columns, deleteColumns: (at, n) => { if (!(n >= 1) || at + n - 1 > s.columns) fail('columns'); s.columns -= n; }, getName: () => name};
  };
  const book = {getId: () => 'BOOK', getSheetByName: n => (sheets[n] ? sheet(n) : null), insertSheet: n => (sheets[n] ? fail('there is one already') : (sheets[n] = {rows: [], max: 1000, columns: 26, text: {}}, sheet(n))), getSheets: () => [{}], deleteSheet() {}};
  class FakeDate extends Date { constructor(...a) { a.length ? super(...a) : super(now()); } static now() { return now(); } }
  const context = {
    console: {log: (...a) => options.quiet || console.log(...a)}, Date: FakeDate,
    Utilities: {
      base64Decode: s => Buffer.from(s, 'base64'), newBlob: b => ({b}), ungzip: x => ({getDataAsString: () => zlib.gunzipSync(x.b).toString()}), getUuid: () => crypto.randomUUID(),
      computeDigest: (a, s) => [...crypto.createHash('sha256').update(s).digest()].map(b => (b > 127 ? b - 256 : b)), DigestAlgorithm: {SHA_256: 1}, Charset: {UTF_8: 1},
      formatDate: (d, z, f) => { const p = parts(d); if (isNaN(d)) fail('date'); return f.replace(/yyyy|MMM|MM|dd|HH|mm|ss|\b[dha]\b/g, k => ({yyyy: p.year, MMM: 'Dec', MM: p.month, dd: p.day, d: String(+p.day), HH: p.hour, h: String(p.hour % 12 || 12), a: p.hour < 12 ? 'AM' : 'PM', mm: p.minute, ss: p.second})[k]); }
    },
    PropertiesService: {getScriptProperties: () => ({
      getProperty: k => { count(); return k in props ? props[k] : null; }, deleteProperty: k => { count(); delete props[k]; },
      setProperty: (k, v) => { count(); if (typeof v !== 'string') fail('property ' + k + ' is no text'); if (Buffer.byteLength(v) > 9216) fail('property ' + k + ' too long'); props[k] = v; if (Object.values(props).join('').length > 500000) fail('properties full'); }
    })},
    CacheService: {getScriptCache: () => ({
      get: k => (cache[k] && cache[k].until > now() ? cache[k].v : null), remove: k => { delete cache[k]; },
      put: (k, v, s = 600) => { if (k.length > 250 || Buffer.byteLength(String(v)) > 102400 || s > 21600) fail('cache ' + k); cache[k] = {v: String(v), until: now() + s * 1000}; }
    })},
    LockService: {getScriptLock: () => ({tryLock: () => { if (use.held) fail('a lock inside a lock'); return use.busy ? false : (use.held = true); }, releaseLock() { use.held = false; }})},
    SpreadsheetApp: {create: () => book, openById: id => (id === 'BOOK' && !options.gone ? book : fail('no such sheet'))},
    Session: {getEffectiveUser: () => ({getEmail: () => 'owner@example.com'})},
    MailApp: {sendEmail: (to, subject, text) => mails.push({to, subject, text})},
    ScriptApp: {getProjectTriggers: () => triggers, deleteTrigger: t => triggers.splice(triggers.indexOf(t), 1), getService: () => ({getUrl: () => 'https://script.google.com/macros/s/TEST/exec'}),
      newTrigger: f => ({timeBased: () => ({everyMinutes: n => ({create: () => ([1, 5, 10, 15, 30].includes(n) ? triggers.push({getHandlerFunction: () => f}) : fail('minutes'))})})})},
    ContentService: {createTextOutput: t => ({t, setMimeType() { return this; }}), MimeType: {JSON: 1, TEXT: 2}},
    HtmlService: {createHtmlOutput: h => ({h, setTitle() { return this; }, addMetaTag() { return this; }})}
  };
  vm.createContext(context);
  const names = ['doGet', 'doPost', 'appCall', 'lookForSilence'];
  vm.runInContext(fs.readFileSync(options.file || path.join(__dirname, '../cloud/EcoInverter.gs'), 'utf8') + '\n;this.api={' + names.join() + '}', context);
  const raw = body => context.api.doPost({postData: {contents: typeof body === 'string' ? body : JSON.stringify(body)}}).t;
  return {
    raw, post: b => JSON.parse(raw(b)), box: b => raw(b), run: b => JSON.parse(JSON.stringify(context.api.appCall(b))), page: () => context.api.doGet({parameter: {}}).h,
    alive: () => JSON.parse(context.api.doGet({parameter: {json: '1'}}).t), silence: () => context.api.lookForSilence(), clock, use, state: {props, cache, sheets, mails, triggers}
  };
}
module.exports = {load};

if (require.main === module) {
  const http = require('http'), port = +process.argv[2], server = load({quiet: true}), waiting = {};
  let n = 0, lose = 0;  // /lose=2: the next two replies get lost on the way, after the script has run
  http.createServer((req, res) => {
    let data = '';
    req.on('data', c => { data += c; });
    req.on('end', () => {
      const send = (code, type, body, more) => { res.writeHead(code, Object.assign({'Content-Type': type, 'Content-Length': Buffer.byteLength(body), 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*'}, more)); res.end(body); };
      try {
        if (req.url.startsWith('/state')) return send(200, 'application/json', JSON.stringify({mails: server.state.mails, sheets: Object.fromEntries(Object.entries(server.state.sheets).map(([k, v]) => [k, v.rows])), props: Object.keys(server.state.props)}));
        if (req.url.startsWith('/shift=')) { server.clock.shift += +req.url.slice(7) * 1000; return send(200, 'text/plain', 'ok'); }
        if (req.url.startsWith('/lose=')) { lose = +req.url.slice(6); return send(200, 'text/plain', 'ok'); }
        if (req.url.startsWith('/macros/echo')) {
          const k = req.url.split('=')[1], out = waiting[k];
          if (lose > 0 && out && !out.startsWith('{')) { lose--; delete waiting[k]; return req.socket.destroy(); }
          delete waiting[k]; return out == null ? send(404, 'text/html', 'gone') : send(200, 'text/plain', out); }
        if (req.url === '/run') return send(200, 'application/json', JSON.stringify(server.run(JSON.parse(data))));
        if (req.method === 'POST') { waiting[++n] = server.raw(data); return send(302, 'text/html', '', {Location: (req.url === '/plain/exec' ? '' : 'https://script.googleusercontent.com') + '/macros/echo?key=' + n}); }
        const shim = `<script>window.google={script:{run:new Proxy({},{get(_,k){let y,z;const o={withSuccessHandler(f){y=f;return o},withFailureHandler(f){z=f;return o},appCall(b){fetch('/run',{method:'POST',body:JSON.stringify(b)}).then(r=>r.json()).then(y,z)}};return o[k]}})}}</script>`;
        return send(200, 'text/html; charset=utf-8', server.page().replace('<head>', '<head>' + shim));
      } catch (e) { console.error(e); send(500, 'text/html', String(e)); }
    });
  }).listen(port, '127.0.0.1', () => console.log('server on ' + port));
}
