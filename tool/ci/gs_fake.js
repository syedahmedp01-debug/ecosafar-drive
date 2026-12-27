// Runs cloud/EcoSafarFleet.gs in Node with small in-memory fakes of the Google services.
//   require('./gs_fake').load()      -> { doPost(body) -> object, state }
//   node tool/ci/gs_fake.js serve 8787 <upload-key>   -> HTTP server for emulator tests
//     (POST /exec like the real web app; GET /state shows what is stored;
//      GET /paste?key=... puts a newly pasted script with that key line over the same data;
//      GET /internet?allowed=0 takes Google's permission for the internet away, /allow stands for Google's page that gives it;
//      the AI gives the same answer to every question)
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const vm = require('vm');
const crypto = require('crypto');

function load(uploadKey = 'test-key-123', startProps = {}, frozen = 0) {
  const web = { calls: [], reply: () => ({ code: 500, body: '{}' }) }; // UrlFetchApp: tests set web.reply
  // Google's permission for the internet. internet: is it given; says: what Google's list says when that is not the same
  // (null: it can't be asked); me: the account the script is run by; page: Google's page that asks for the permission
  const auth = { internet: true, says: undefined, me: 'owner@example.com', page: 'https://script.google.com/allow-this',
    refusal: 'Exception: You do not have permission to call UrlFetchApp.fetch. Required permissions: https://www.googleapis.com/auth/script.external_request' };
  const logged = []; // console.log of the script
  const user = (mail) => ({ getEmail: () => mail });
  const files = {}; // "folder/name" -> text
  const sheets = {}; // tab -> rows (array of arrays), row 0 = header
  const cache = {};
  const lock = { held: false };
  const now = () => frozen || Date.now();
  const props = Object.assign({}, startProps); // Script Properties (startProps: kept from an earlier script)
  const use = { props: 0 }; // accesses to them: a free Google account may do 50,000 a day (see gs_web_test.js)

  const iter = (a) => { let i = 0; return { hasNext: () => i < a.length, next: () => a[i++] }; };
  const file = (k) => ({ getBlob: () => ({ getDataAsString: () => files[k] }), setContent: (t) => { files[k] = t; } });
  const folder = (p) => ({
    getFoldersByName: (n) => iter([folder(p + '/' + n)]),
    createFolder: (n) => folder(p + '/' + n),
    getFilesByName: (n) => iter(files[p + '/' + n] !== undefined ? [file(p + '/' + n)] : []),
    createFile: (n, text) => { files[p + '/' + n] = text; return file(p + '/' + n); },
    getUrl: () => 'https://drive/' + p,
    setTrashed: () => { Object.keys(files).filter(k => k.startsWith(p + '/')).forEach(k => { delete files[k]; }); },
    getName: () => p.split('/').pop(),
    getFiles: () => iter(Object.keys(files).filter((k) => k.slice(0, k.lastIndexOf('/')) === p)
      .map((k) => Object.assign(file(k), { getName: () => k.slice(k.lastIndexOf('/') + 1) }))),
  });
  const range = (tab, row, col, nr, nc) => ({
    setValues(v) {
      const rows = sheets[tab];
      for (let r = 0; r < v.length; r++) {
        rows[row - 1 + r] = rows[row - 1 + r] || [];
        for (let c = 0; c < v[r].length; c++) rows[row - 1 + r][col - 1 + c] = v[r][c];
      }
      return this;
    },
    getValues() {
      const out = [];
      for (let r = 0; r < nr; r++) {
        const src = sheets[tab][row - 1 + r] || [];
        const line = [];
        for (let c = 0; c < nc; c++) line.push(src[col - 1 + c] === undefined ? '' : src[col - 1 + c]);
        out.push(line);
      }
      return out;
    },
    setFontWeight() { return this; }, setBackground() { return this; }, setFontColor() { return this; },
    setNumberFormat() { return this; },
  });
  const sheet = (tab) => ({
    getLastRow: () => sheets[tab].length,
    getRange: (a, b, c, d) => (typeof a === 'string' ? range(tab, 1, 1, 0, 0) : range(tab, a, b, c || 1, d || 1)),
    appendRow: (r) => sheets[tab].push(r),
    getMaxRows: () => sheets[tab].length, insertRowsAfter() {},
    deleteRows: (from, n) => sheets[tab].splice(from - 1, n),
    setFrozenRows() {}, hideColumns() {},
    getConditionalFormatRules: () => [], setConditionalFormatRules() {},
  });
  const ss = {
    getSheetByName: (n) => (sheets[n] ? sheet(n) : null),
    insertSheet: (n) => { sheets[n] = []; return sheet(n); },
    getSheets: () => [{ name: 'Sheet1' }], deleteSheet() {},
    getId: () => 'SS1', getUrl: () => 'https://sheet/SS1',
  };
  const rule = () => {
    const b = { whenNumberLessThan: () => b, whenFormulaSatisfied: () => b, setBackground: () => b, setFontColor: () => b,
      setBold: () => b, setRanges: () => b, build: () => ({}) };
    return b;
  };
  const p2 = (x) => String(x).padStart(2, '0');
  // the fake runs in UTC; the real script uses the project's time zone
  const ctx = {
    console: Object.assign({}, console, { log: (...a) => logged.push(a.join(' ')), error: (...a) => logged.push('ERROR ' + a.join(' ')) }),
    ScriptApp: {
      AuthMode: { FULL: 'FULL' }, AuthorizationStatus: { REQUIRED: 'REQUIRED', NOT_REQUIRED: 'NOT_REQUIRED' },
      getScriptId: () => 'SCRIPT-1',
      getAuthorizationInfo: () => {
        const ok = auth.says === undefined ? auth.internet : auth.says;
        if (ok === null) throw new Error('Service unavailable');
        return { getAuthorizationStatus: () => (ok ? 'NOT_REQUIRED' : 'REQUIRED'), getAuthorizationUrl: () => (ok ? null : auth.page) };
      },
      // in the editor Google shows its box here and ends the run
      requireScopes: () => { if (!auth.internet) throw new Error('Authorization is required to perform that action.'); },
    },
    Utilities: {
      base64Decode: (s) => Buffer.from(s, 'base64'),
      newBlob: (bytes) => ({ bytes }),
      ungzip: (blob) => ({ getDataAsString: () => zlib.gunzipSync(blob.bytes).toString('utf8') }),
      formatDate: (d, tz, f) => {
        const s = `${d.getUTCFullYear()}-${p2(d.getUTCMonth() + 1)}-${p2(d.getUTCDate())}`;
        return f === 'yyyy-MM-dd' ? s : `${s} ${p2(d.getUTCHours())}:${p2(d.getUTCMinutes())}:${p2(d.getUTCSeconds())}`;
      },
      parseDate: (s) => new Date(String(s).replace(' ', 'T') + 'Z'),
      getUuid: () => crypto.randomUUID(),
      computeDigest: (alg, s) => [...crypto.createHash('sha256').update(s, 'utf8').digest()].map(b => (b > 127 ? b - 256 : b)),
      DigestAlgorithm: { SHA_256: 'sha256' },
      Charset: { UTF_8: 'utf8' },
    },
    // held by one request at a time; asking again for a lock this request already holds fails, so a nested
    // lock (Google does not say what happens then) shows up in the tests
    LockService: { getScriptLock: () => {
      let mine = false;
      return { tryLock: () => { if (lock.held) return false; lock.held = mine = true; return true; },
        releaseLock() { if (mine) lock.held = mine = false; } };
    } },
    DriveApp: { getRootFolder: () => Object.assign(folder('root'), { getOwner: () => user(auth.me) }),
      getFileById: () => ({ moveTo() {}, getOwner: () => user('owner@example.com') }) },
    SpreadsheetApp: { create: () => ss, openById: () => ss, newConditionalFormatRule: rule },
    PropertiesService: { getScriptProperties: () => ({ getProperty: (k) => { use.props++; return props[k] ?? null; }, setProperty: (k, v) => { use.props++; props[k] = String(v); },
      deleteProperty: (k) => { use.props++; delete props[k]; }, getProperties: () => { use.props++; return Object.assign({}, props); } }) },
    UrlFetchApp: { fetch: (url, o) => {
      if (!auth.internet) throw new Error(auth.refusal);
      if (url.endsWith('/generate_204')) return { getResponseCode: () => 204, getContentText: () => '' };
      web.calls.push({ url, ...o });
      const r = web.reply(url, o);
      return { getResponseCode: () => r.code, getContentText: () => r.body };
    } },
    // CacheService: values expire after the given seconds (like Apps Script's script cache)
    CacheService: {
      getScriptCache: () => ({
        get: (k) => (cache[k] && cache[k].until > now() ? cache[k].v : null),
        put: (k, v, s) => { cache[k] = { v: String(v), until: now() + 1000 * (s || 600) }; },
        getAll: (ks) => { const o = {}; ks.forEach(k => { if (cache[k] && cache[k].until > now()) o[k] = cache[k].v; }); return o; },
        remove: (k) => { delete cache[k]; },
      }),
    },
    Session: { getScriptTimeZone: () => 'UTC' },
    MimeType: { CSV: 'text/csv' },
    HtmlService: {
      createHtmlOutput: (h) => ({ html: h, setTitle() { return this; }, addMetaTag() { return this; } }),
    },
    ContentService: { createTextOutput: (t) => ({ text: t, setMimeType() { return this; } }), MimeType: { JSON: 'json' } },
  };
  vm.createContext(ctx);
  if (frozen) { // the script sees this moment as "now"
    ctx.__now = frozen;
    vm.runInContext('{ const D = Date; Date = class extends D { constructor(...a) { if (a.length) super(...a); else super(__now); } static now() { return __now; } }; }', ctx);
  }
  let src = fs.readFileSync(path.join(__dirname, '../../cloud/EcoSafarFleet.gs'), 'utf8');
  src = src.replace(/const UPLOAD_KEY = '[^']*';/, `const UPLOAD_KEY = ${JSON.stringify(uploadKey)};`);
  vm.runInContext(src + '\nthis.__doPost = doPost; this.__doGet = doGet; this.__dash = dashboardCall;', ctx);
  return {
    doPost: (body) => JSON.parse(ctx.__doPost({ postData: { contents: typeof body === 'string' ? body : JSON.stringify(body) } }).text),
    doGet: () => JSON.parse(ctx.__doGet({ parameter: { json: '1' } }).text),
    page: () => ctx.__doGet({ parameter: {} }).html,
    dashboardCall: (body) => JSON.parse(JSON.stringify(ctx.__dash(body))),
    run: (name) => vm.runInContext(`${name}()`, ctx), // a function run by hand in the script editor
    state: { files, sheets, props, web, cache, lock, use, auth, logged },
  };
}

function serve(port, srv) {
  const http = require('http');
  const ai = (url, o) => ({ code: 200, body: JSON.stringify({ modelVersion: 'test', candidates: [{ finishReason: 'STOP', content: { parts: [{
    text: o.payload.includes('responseJsonSchema') ? JSON.stringify({ summary: 'The battery is healthy.', findings: [
      { title: 'Cells are even', detail: 'They differ by 4 mV at rest.', action: '', level: 'good' }] }) : 'Car A is healthy.' }] } }] }) });
  srv.state.web.reply = ai;
  let posts = 0;
  return http.createServer((req, res) => {
    let data = '';
    req.on('data', (c) => { data += c; });
    req.on('end', () => {
      let out;
      try {
        if (req.method === 'GET' && req.url.startsWith('/state')) {
          const s = srv.state;
          out = { posts, files: Object.keys(s.files), rows: Object.fromEntries(Object.entries(s.sheets).map(([k, v]) => [k, v.length - 1])),
            vehicles: (s.sheets.Vehicles || []).slice(1).map(r => r[0]),
            customers: (s.sheets.Customers || []).slice(1).map(r => r[0]),
            phones: (s.sheets.Phones || []).slice(1).map(r => [r[1], r[4]]),
            links: Object.keys(s.props).filter(k => k.startsWith('SH:')).map(k => k.slice(3)) }; // live trips, for ui.py
        } else if (req.method === 'GET' && req.url.startsWith('/paste')) {
          const q = new URL(req.url, 'http://x').searchParams;
          const was = srv.state;
          srv = load(q.get('key'), was.props);
          if (q.get('forget')) delete srv.state.props.UPLOAD_KEY; // the script before did not remember its key
          Object.assign(srv.state.sheets, was.sheets);
          Object.assign(srv.state.files, was.files);
          srv.state.web.reply = ai;
          out = srv.doGet();
        } else if (req.method === 'GET' && req.url.startsWith('/internet')) {
          const a = srv.state.auth;
          a.internet = !req.url.includes('allowed=0');
          a.page = `http://${req.headers.host}/allow`;
          out = { internet: a.internet };
        } else if (req.method === 'GET' && req.url.startsWith('/allow')) {
          srv.state.auth.internet = true;
          res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
          res.end('<title>Google (test)</title><p>Allowed. Go back to the app.</p>');
          return;
        } else if (req.method === 'GET' && !req.url.includes('json')) {
          // the owner's web dashboard; the page talks to this server with POST /exec
          const html = srv.page().replace('<script>\n(function () {', '<script>window.ECOSAFAR_API = "/exec";\n(function () {');
          res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
          res.end(html);
          return;
        } else if (req.method === 'GET') {
          out = srv.doGet();
        } else {
          posts++;
          out = srv.doPost(data);
          const b = JSON.parse(data);
          console.log(new Date().toISOString(), b.action ? `admin ${b.action}` : (b.reg ? `phone ${b.reg}` : (b.ping ? 'ping' : 'upload')), JSON.stringify(out).slice(0, 160));
        }
      } catch (e) {
        out = { ok: false, error: String(e) };
        console.log('error', e);
      }
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify(out));
    });
  }).listen(port, '0.0.0.0', () => console.log('fake EcoSafar Fleet server on port', port));
}

module.exports = { load, serve };

if (require.main === module && process.argv[2] === 'serve') serve(Number(process.argv[3] || 8787), load(process.argv[4] || 'test-key-123'));
