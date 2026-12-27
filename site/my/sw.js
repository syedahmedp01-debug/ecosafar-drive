const NAME = 'my-4d0c6d320c5a', FILES = ["./","../assets/fonts.css?v=827107ba","../assets/app.css?v=08863010","../assets/leaflet/leaflet.css?v=1cd000d4","./my.css?v=3a75bee5","../assets/leaflet/leaflet.js?v=db49d009","../assets/api.js?v=31ad4ea0","../assets/words.js?v=78aafb7e","../assets/app.js?v=b6ba554c","../assets/scene.js?v=55536d25","../assets/qr.js?v=244b80c0","./my.js?v=7a0d4a67"];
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
