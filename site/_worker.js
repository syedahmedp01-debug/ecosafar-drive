// Runs on Cloudflare (free plan) for /api only; every other address is a plain file.
// It passes the website's requests on to the EcoSafar server (the Google Apps Script), whose link is kept
// in the project's settings as ECOSAFAR_SERVER and never appears in a page. It also slows down guessing:
// wrong passwords and keys are counted per visitor, so one stranger can't lock anybody else out.
const MAX_BODY = 20000, WINDOW = 900, WRONG = 6, CALLS = 240; // seconds; wrong tries and requests per visitor in that time
const KEEP = { hello: 1800, pass: 600 }; // the same answer for everybody: kept for so many seconds

const reply = (o, status) => new Response(JSON.stringify(o), { status: status || 200, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff' } });

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (url.pathname !== '/api' && url.pathname !== '/api/') return env.ASSETS.fetch(request);
    const server = String(env.ECOSAFAR_SERVER || '').trim();
    if (request.method === 'GET') return reply({ ok: true, service: 'EcoSafar website', server: server ? 'set' : 'MISSING' });
    if (request.method !== 'POST') return reply({ ok: false, error: 'not allowed' }, 405);
    // only pages of this website may ask
    const from = request.headers.get('origin');
    if (from && from !== url.origin) return reply({ ok: false, error: 'not allowed' }, 403);
    if (!server) return reply({ ok: false, setup: true, error: 'The website is not connected to the EcoSafar server yet' });
    const text = await request.text();
    if (text.length > MAX_BODY) return reply({ ok: false, error: 'too much' }, 413);
    let body = null;
    try { body = JSON.parse(text); } catch (e) { return reply({ ok: false, error: 'bad request' }, 400); }
    // the owner's dashboard ("action") and the website ("web"), nothing else: phones talk to the server directly
    const web = body && typeof body.web === 'string' ? body.web : '', action = body && typeof body.action === 'string' ? body.action : '';
    if (!web === !action) return reply({ ok: false, error: 'bad request' }, 400);

    const who = request.headers.get('cf-connecting-ip') || 'unknown', store = caches.default;
    const slot = n => new Request(url.origin + '/_count/' + n + '/' + encodeURIComponent(who) + '/' + Math.floor(Date.now() / 1000 / WINDOW));
    const count = async n => { const r = await store.match(slot(n)); return r ? Number(await r.text()) || 0 : 0; };
    const add = (n, k) => store.put(slot(n), new Response(String(k), { headers: { 'cache-control': 'max-age=' + WINDOW } }));
    const guess = web === 'login' || (action && action !== 'live');
    if (guess && await count('wrong') >= WRONG) return reply({ ok: false, error: 'Too many wrong tries from here. Try again in 15 minutes.' }, 429);
    if (web === 'lead' || web === 'login' || web === 'view' || web === 'pass') {
      const n = await count('calls') + 1;
      if (n > CALLS) return reply({ ok: false, error: 'Too many requests. Try again in a few minutes.' }, 429);
      ctx.waitUntil(add('calls', n));
    }

    const kept = KEEP[web] ? new Request(url.origin + '/_kept/' + web + '/' + encodeURIComponent(String(body.id || ''))) : null;
    if (kept) { const hit = await store.match(kept); if (hit) return new Response(hit.body, { headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } }); }

    let r;
    try {
      // Google answers with a redirect to the result; fetch follows it
      r = await fetch(server, { method: 'POST', headers: { 'content-type': 'text/plain;charset=utf-8' }, body: text, redirect: 'follow' });
    } catch (e) { return reply({ ok: false, error: 'The EcoSafar server does not answer. Try again in a minute.' }, 502); }
    if (!/json/.test(r.headers.get('content-type') || '')) return reply({ ok: false, error: 'The EcoSafar server gave no usable answer. Check its link in the website settings.' }, 502);
    if (guess || kept) {
      const answer = await r.text();
      if (guess && answer.length < 400 && /wrong password|key is wrong|Too many wrong/.test(answer)) ctx.waitUntil(add('wrong', await count('wrong') + 1));
      if (kept && /^\{"ok":true/.test(answer)) ctx.waitUntil(store.put(kept, new Response(answer, { headers: { 'cache-control': 'max-age=' + KEEP[web] } })));
      return new Response(answer, { headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
    }
    return new Response(r.body, { headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
  }
};
