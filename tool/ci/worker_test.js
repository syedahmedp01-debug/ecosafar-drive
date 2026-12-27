// The website's part on Cloudflare (web/host/_worker.js): run here with a stand-in for its cache and for the
// EcoSafar server. What must hold: nothing is passed on that is not ours, a guesser is slowed down without
// locking anybody else out, answers for everybody are asked for once, and the server's link never leaks.
//   node tool/ci/worker_test.js
const assert = require('assert'), fs = require('fs'), path = require('path');
const LINK = 'https://script.google.example/macros/s/secret-link/exec', SITE = 'https://site.example';

(async () => {
  const src = fs.readFileSync(path.join(__dirname, '../../web/host/_worker.js'), 'utf8');
  const worker = (await import('data:text/javascript;base64,' + Buffer.from(src).toString('base64'))).default;
  const box = new Map();
  global.caches = { default: { async match(r) { const x = box.get(r.url); return x ? new Response(x) : undefined; }, async put(r, res) { box.set(r.url, await res.text()); } } };
  let calls = [], answer = b => (b.password && b.password !== 'right' ? { ok: false, error: 'wrong password' } : { ok: true, echo: b.web || b.action }), type = 'application/json';
  global.fetch = async (url, o) => { calls.push([url, o.body]); if (type === 'down') throw new Error('no route'); const a = answer(JSON.parse(o.body)); return new Response(typeof a === 'string' ? a : JSON.stringify(a), { headers: { 'content-type': type } }); };
  const ask = async (body, o = {}) => {
    const waits = [], req = new Request(SITE + (o.path || '/api'), { method: o.method || 'POST', headers: Object.assign({ 'cf-connecting-ip': o.ip || '1.1.1.1' }, o.origin === null ? {} : { origin: o.origin || SITE }), body: o.method === 'GET' ? undefined : typeof body === 'string' ? body : JSON.stringify(body) });
    const r = await worker.fetch(req, Object.assign({ ECOSAFAR_SERVER: LINK, ASSETS: { fetch: async () => new Response('a file') } }, o.env || {}), { waitUntil: p => waits.push(p) });
    const text = await r.text(); await Promise.all(waits);
    assert(!text.includes('secret-link'), 'the link of the server is never told');
    let j = null; try { j = JSON.parse(text); } catch (e) { /* a file */ }
    return { status: r.status, text, j };
  };

  assert.strictEqual((await ask('', { path: '/index.html', method: 'GET' })).text, 'a file', 'every other address is a plain file');
  assert.strictEqual((await ask('', { method: 'GET' })).j.server, 'set');
  assert.strictEqual((await ask('', { method: 'GET', env: { ECOSAFAR_SERVER: '' } })).j.server, 'MISSING');
  assert.strictEqual((await ask({ web: 'hello' }, { env: { ECOSAFAR_SERVER: '' } })).j.setup, true, 'not connected yet: the page asks for the link');

  // only this website, only its two kinds of requests, nothing huge
  assert.strictEqual((await ask({ web: 'hello' }, { origin: 'https://other.example' })).status, 403);
  assert.strictEqual((await ask({ key: 'x', reg: 'register' })).status, 400, 'phones talk to the server directly');
  assert.strictEqual((await ask({ web: 'hello', action: 'fleet' })).status, 400);
  assert.strictEqual((await ask('{nonsense')).status, 400);
  assert.strictEqual((await ask({ web: 'lead', text: 'x'.repeat(21000) })).status, 413);
  assert.strictEqual((await ask({ web: 'hello' }, { method: 'PUT' })).status, 405);
  assert.strictEqual(calls.length, 0, 'none of these reached the server');

  // the same for everybody: asked once
  for (let i = 0; i < 5; i++) assert.strictEqual((await ask({ web: 'hello' }, { ip: '9.9.9.' + i })).j.ok, true);
  assert.strictEqual(calls.length, 1);
  for (const id of ['a', 'b', 'a']) assert.strictEqual((await ask({ web: 'pass', id })).j.ok, true);
  assert.strictEqual(calls.length, 3, 'one per battery passport');
  answer = () => ({ ok: false, ended: true });
  await ask({ web: 'pass', id: 'c' }); await ask({ web: 'pass', id: 'c' });
  assert.strictEqual(calls.length, 5, 'an error is not kept');
  answer = b => (b.password && b.password !== 'right' ? { ok: false, error: 'wrong password' } : { ok: true, echo: b.web || b.action });

  // guessing the owner's password: slowed down at this address, but the owner's own browser (it brings a
  // secret from the server) and the customers on the same mobile network go on
  const NET = '6.6.6.6';
  for (let i = 0; i < 6; i++) assert.strictEqual((await ask({ action: 'login', password: 'guess' + i }, { ip: NET })).j.error, 'wrong password');
  calls = [];
  assert.strictEqual((await ask({ action: 'login', password: 'guess7' }, { ip: NET })).status, 429);
  assert.strictEqual(calls.length, 0, 'the server is not even asked');
  assert.strictEqual((await ask({ action: 'fleet', password: 'right', trust: 'secret' }, { ip: NET })).j.ok, true);
  assert.strictEqual((await ask({ web: 'login', vehicle: 'ES-01', code: 'x' }, { ip: NET })).j.ok, true);
  assert.strictEqual((await ask({ action: 'login', password: 'right' }, { ip: '7.7.7.7' })).j.ok, true, 'the owner somewhere else');

  // guessing a customer's key: this car is closed for the address, the next car is not, until it gets too much
  answer = b => (b.web === 'login' && b.code !== 'RIGHT' ? { ok: false, error: 'The car number or the key is wrong' } : { ok: true, echo: b.web });
  for (let i = 0; i < 6; i++) await ask({ web: 'login', vehicle: ' es 02', code: 'k' + i }, { ip: NET });
  assert.strictEqual((await ask({ web: 'login', vehicle: 'ES-02', code: 'RIGHT' }, { ip: NET })).status, 429, 'however the number is written');
  assert.strictEqual((await ask({ web: 'login', vehicle: 'ES-03', code: 'RIGHT' }, { ip: NET })).j.ok, true);
  let through = 0;
  for (let i = 0; i < 80; i++) if ((await ask({ web: 'login', vehicle: 'ES-' + (100 + i), code: 'k' }, { ip: '6.6.6.7' })).status === 200) through++;
  assert.strictEqual(through, 40, 'a new car number for every try does not help');

  // a live link on many phones in one house: every one gets its answer, the server is asked once in 5 s
  answer = b => ({ ok: true, echo: b.web || b.action });
  calls = [];
  for (let i = 0; i < 400; i++) assert.strictEqual((await ask({ web: 'view', id: 'trip' }, { ip: '5.5.5.5' })).status, 200);
  assert.strictEqual(calls.length, 1);
  let stopped = 0;
  for (let i = 0; i < 50; i++) if ((await ask({ web: 'lead', name: 'x' }, { ip: '5.5.5.5' })).status === 429) stopped++;
  assert.strictEqual(stopped, 10, 'a flood of enquiries');
  assert.strictEqual((await ask({ web: 'lead', name: 'x' }, { ip: '5.5.5.6' })).j.ok, true);

  // Google down, or a wrong link (Google's sign-in page)
  type = 'down'; assert.strictEqual((await ask({ action: 'fleet', password: 'right' })).status, 502);
  type = 'text/html'; answer = () => '<html>Error</html>';
  let r = await ask({ action: 'fleet', password: 'right' }); assert.strictEqual(r.status, 502); assert(/is busy/.test(r.j.error), 'a passing trouble at Google is no reason to doubt the link');
  const plain = global.fetch;
  global.fetch = async (...a) => Object.defineProperty(await plain(...a), 'url', { value: 'https://accounts.google.com/ServiceLogin' });
  r = await ask({ action: 'fleet', password: 'right' }); assert(r.status === 502 && /link .* is wrong/.test(r.j.error), 'only for people who sign in to Google');
  global.fetch = async (...a) => new Response('<html>Page not found</html>', { status: 404, headers: { 'content-type': 'text/html' } });
  r = await ask({ action: 'fleet', password: 'right' }); assert(r.status === 502 && /link .* is wrong/.test(r.j.error), 'no such script');

  // Google's permission for the internet is missing: the pages behind the website's door (Fleet Control) still learn how to give it
  {
    const read = f => require('fs').readFileSync(require('path').join(__dirname, '../..', f), 'utf8');
    const no = { ok: false, needAllow: true, error: 'Google has not allowed it', allowUrl: 'https://script.google.com/allow-this', account: 'owner@example.com' };
    const page = { document: { currentScript: { src: 'https://x.pages.dev/assets/api.js' } }, URL, localStorage: { getItem: () => null, setItem() {} }, needsUpdate: e => e.message,
      fetch: async () => ({ text: async () => JSON.stringify(no) }) };
    page.window = page;
    require('vm').runInNewContext(read('web/assets/api.js') + '\n' + /^const aiErr = .*$/m.exec(read('cloud/dashboard/js/07-car.js'))[0] + '\nwindow.aiErr = aiErr;', page);
    const e = page.aiErr(await page.EcoApi.call({ action: 'insights' }).then(() => assert.fail('refused'), x => x));
    assert.deepStrictEqual([e.err, e.net.allowUrl, e.net.account], [no.error, no.allowUrl, no.account]);
  }

  console.log('Website worker test: PASS (only our own requests, guessing per address and car, floods, shared answers asked once, server link never told, errors in words)');
})().catch(e => { console.error('Website worker test: FAILED\n', e); process.exit(1); });
