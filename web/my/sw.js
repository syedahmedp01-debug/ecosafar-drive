// Keeps the app's own files on the phone: it opens at once, also without internet. Never the car's data:
// that stays where the customer can delete it (sign out).
const NAME = 'my-%%STAMP%%', FILES = "%%FILES%%";
self.addEventListener('install', e => { e.waitUntil(caches.open(NAME).then(c => c.addAll(FILES)).then(() => self.skipWaiting())); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(k => Promise.all(k.filter(x => x.startsWith('my-') && x !== NAME).map(x => caches.delete(x)))).then(() => self.clients.claim())); });
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin || u.pathname.endsWith('/api')) return;
  if (e.request.mode === 'navigate') { // the newest page when there is internet, else the kept one
    e.respondWith(fetch(e.request).then(r => { if (r.ok && !u.search) { const c = r.clone(); caches.open(NAME).then(k => k.put('./', c)); } return r; }).catch(() => caches.match('./')));
    return;
  }
  e.respondWith(caches.match(e.request).then(hit => hit || fetch(e.request).then(r => { if (r.ok && (u.search.startsWith('?v=') || /\.(woff2|svg|png)$/.test(u.pathname))) { const c = r.clone(); caches.open(NAME).then(k => k.put(e.request, c)); } return r; })));
});
