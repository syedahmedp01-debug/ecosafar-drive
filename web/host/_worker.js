// Runs on Cloudflare (free plan) for /api only; every other address is a plain file.
// It passes the website's requests on to the EcoSafar server (the Google Apps Script), whose link is kept
// in the project's settings as ECOSAFAR_SERVER and never appears in a page. It also slows down guessing.
// Whole mobile networks share one internet address, so wrong tries are counted per address AND per car:
// a stranger guessing at one car stops neither the other customers nor the owner on the same network.
const MAX_BODY = 20000, WINDOW = 900; // seconds
const WRONG = 6, WRONG_ALL = 40; // wrong tries in that time from one address: at one car or the owner's door, and at all cars
const CALLS = { lead: 40, login: 120, pass: 400, view: 1500 }; // requests that reach the server in that time from one address
const KEEP = { hello: 1800, pass: 600, view: 5 }; // the same answer for everybody: kept for so many seconds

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
    // the owner's own browser brings a secret from the server ("trust"): counted apart from everybody else's tries
    const door = web === 'login' ? 'car-' + String(body.vehicle || '').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 20) : body.trust ? 'owner-known' : 'owner';
    if (guess && (await count(door) >= WRONG || (web && await count('cars') >= WRONG_ALL))) return reply({ ok: false, error: 'Too many wrong tries from here. Try again in 15 minutes.' }, 429);

    const kept = KEEP[web] ? new Request(url.origin + '/_kept/' + web + '/' + encodeURIComponent(String(body.id || ''))) : null;
    if (kept) { const hit = await store.match(kept); if (hit) return new Response(hit.body, { headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } }); }

    if (CALLS[web]) {
      const n = await count('ask-' + web) + 1;
      if (n > CALLS[web]) return reply({ ok: false, error: 'Too many requests. Try again in a few minutes.' }, 429);
      ctx.waitUntil(add('ask-' + web, n));
    }

    let r;
    try {
      // Google answers with a redirect to the result; fetch follows it
      r = await fetch(server, { method: 'POST', headers: { 'content-type': 'text/plain;charset=utf-8' }, body: text, redirect: 'follow' });
    } catch (e) { return reply({ ok: false, error: 'The EcoSafar server does not answer. Try again in a minute.' }, 502); }
    if (!/json/.test(r.headers.get('content-type') || '')) {
      // Google knows no such script, or wants a sign-in: the link is wrong. Any other page of Google's is a passing trouble
      const wrong = r.status === 404 || /^https:\/\/accounts\.google\./.test(r.url || '');
      return reply({ ok: false, error: wrong ? 'The link to the EcoSafar server is wrong. Check it in the website settings.' : 'The EcoSafar server is busy. Try again in a minute.' }, 502);
    }
    if (guess || kept) {
      const answer = await r.text();
      if (guess && answer.length < 400 && /wrong password|key is wrong|Too many wrong/.test(answer)) {
        ctx.waitUntil(add(door, await count(door) + 1));
        if (web) ctx.waitUntil(add('cars', await count('cars') + 1));
      }
      if (kept && /^\{"ok":true/.test(answer)) ctx.waitUntil(store.put(kept, new Response(answer, { headers: { 'cache-control': 'max-age=' + KEEP[web] } })));
      return new Response(answer, { headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
    }
    return new Response(r.body, { headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
  }
};
