// Talks to the EcoSafar server. On the website this goes through /api (see _worker.js), which knows the
// server's address. Without it (another host, a copy on a disk) a server link kept in this browser is used.
(function (root) {
  'use strict';
  const base = new URL('..', document.currentScript.src).href, KEY = 'es_server';
  let door = null; // true: /api answers, false: it does not
  const keep = v => { try { if (v) localStorage.setItem(KEY, v); return localStorage.getItem(KEY) || ''; } catch (e) { return ''; } };
  const fail = (msg, more) => Object.assign(new Error(msg), more);
  async function post(url, body, kind) {
    let r;
    try { r = await fetch(url, { method: 'POST', headers: { 'Content-Type': kind }, body: JSON.stringify(body) }); } catch (e) { throw fail('No internet, or the server does not answer', { offline: true }); }
    const text = await r.text();
    try { return JSON.parse(text); } catch (e) { return null; }
  }
  async function call(body) {
    if (door !== false) {
      const r = await post(base + 'api', body, 'application/json');
      if (r && !r.setup) { door = true; return check(r); }
      door = false; // this host has no /api, or nobody told it where the server is
    }
    const s = keep();
    if (!s) throw fail('This website is not connected to the EcoSafar server yet', { setup: true });
    const r = await post(s, body, 'text/plain;charset=utf-8');
    if (!r) throw fail('The server link does not answer. Check the link.', { setup: true });
    return check(r);
  }
  function check(r) { if (r.ok) return r; throw fail(r.error || 'No reply from the server', r); }
  const link = s => { s = String(s || '').trim(); const m = /AKfyc[\w-]{40,}/.exec(s); return m ? 'https://script.google.com/macros/s/' + m[0] + '/exec' : /^https?:\/\/(localhost|127\.0\.0\.1)[:/]/.test(s) ? s : ''; };
  root.EcoApi = { base, call, link, server: s => { const l = link(s); if (l) { keep(l); door = null; } return l || (s ? '' : keep()); } };
})(window);
