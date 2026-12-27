// The website on this computer, as it runs on Cloudflare Pages: files from site/ with their _headers, and
// site/_worker.js itself for /api. For tests and for looking at it:
//   node tool/ci/site_server.js 8080                       only the files (as if no server was set)
//   node tool/ci/site_server.js 8080 http://127.0.0.1:8787/exec
//   node tool/ci/site_server.js 8080 sample                with the sample fleet behind it
const http = require('http');
const fs = require('fs');
const path = require('path');
const { pathToFileURL } = require('url');

const SITE = path.join(__dirname, '../../site');
const TYPE = { html: 'text/html; charset=utf-8', css: 'text/css', js: 'text/javascript', json: 'application/json', svg: 'image/svg+xml', png: 'image/png', jpg: 'image/jpeg', webp: 'image/webp', woff2: 'font/woff2', txt: 'text/plain', xml: 'application/xml', webmanifest: 'application/manifest+json' };

function rules() {
  const list = []; let r = null;
  fs.readFileSync(path.join(SITE, '_headers'), 'utf8').split('\n').forEach(l => {
    if (/^\S/.test(l)) list.push(r = { re: new RegExp('^' + l.trim().replace(/[.+?^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '.*') + '$'), h: {} });
    else if (l.trim()) { const i = l.indexOf(':'); r.h[l.slice(0, i).trim().toLowerCase()] = l.slice(i + 1).trim(); }
  });
  return list;
}

/** Starts it. env: what the Cloudflare project's settings would hold. */
async function start(port, env) {
  const copy = path.join(require('os').tmpdir(), 'es_worker_' + process.pid + '_' + port + '.mjs');
  fs.copyFileSync(path.join(SITE, '_worker.js'), copy);
  const worker = (await import(pathToFileURL(copy).href)).default;
  const kept = new Map(), key = q => (typeof q === 'string' ? q : q.url);
  globalThis.caches = { default: { // like Cloudflare's cache: with an end, from cache-control
    match: async q => { const x = kept.get(key(q)); return x && x.until > Date.now() ? new Response(x.body, { headers: x.h }) : undefined; },
    put: async (q, r) => { const age = Number((/max-age=(\d+)/.exec(r.headers.get('cache-control') || '') || [])[1] || 0); kept.set(key(q), { body: await r.text(), h: Object.fromEntries(r.headers), until: Date.now() + age * 1000 }); } } };
  const head = rules();
  const server = http.createServer((req, res) => {
    const url = new URL(req.url, 'http://' + req.headers.host);
    if (url.pathname === '/api' || url.pathname === '/api/') {
      const parts = [];
      req.on('data', c => parts.push(c)).on('end', async () => {
        try {
          const h = new Headers(req.headers); h.set('cf-connecting-ip', req.headers['x-test-ip'] || req.socket.remoteAddress);
          const r = await worker.fetch(new Request(url, { method: req.method, headers: h, body: req.method === 'POST' ? Buffer.concat(parts) : undefined }), env, { waitUntil: p => p });
          res.writeHead(r.status, Object.fromEntries(r.headers)); res.end(Buffer.from(await r.arrayBuffer()));
        } catch (e) { console.error(e); res.writeHead(500); res.end(String(e)); }
      });
      return;
    }
    let f = path.join(SITE, decodeURIComponent(url.pathname)), code = 200;
    if (fs.existsSync(f) && fs.statSync(f).isDirectory()) {
      if (!url.pathname.endsWith('/')) { res.writeHead(308, { location: url.pathname + '/' + url.search }); res.end(); return; }
      f = path.join(f, 'index.html');
    }
    if (!f.startsWith(SITE) || !fs.existsSync(f)) { f = path.join(SITE, '404.html'); code = 404; }
    const h = { 'content-type': TYPE[f.split('.').pop()] || 'application/octet-stream' };
    head.forEach(r => { if (r.re.test(url.pathname)) Object.assign(h, r.h); });
    res.writeHead(code, h); res.end(fs.readFileSync(f));
  });
  await new Promise(ok => server.listen(port, ok));
  return server;
}
module.exports = { start };

if (require.main === module) (async () => {
  const port = Number(process.argv[2] || 8080), env = {};
  if (process.argv[3] === 'sample') {
    const fleet = require('./sample_fleet').build({ days: 14 });
    require('./gs_fake').serve(port + 1, fleet.srv); env.ECOSAFAR_SERVER = 'http://127.0.0.1:' + (port + 1) + '/exec';
    setInterval(() => fleet.cars.slice(0, 3).filter((c, i) => i !== 1).forEach(c => c.pos()), 8000);
    console.log('cars: ' + fleet.cars.map(c => c.vehicle + ' ' + c.key).join(', ') + ' · owner password ' + fleet.OW);
  } else if (process.argv[3]) env.ECOSAFAR_SERVER = process.argv[3];
  await start(port, env);
  console.log('http://127.0.0.1:' + port + '/');
})();
