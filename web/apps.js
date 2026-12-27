// Adds the app-like pages to the website: My EcoSafar, the live trip, the battery passport, Fleet Control,
// and the made-up car for the demo, which runs through the real server script.
const path = require('path');

/** The demo's answers: what the server would send for a car that does not exist. */
function demo(ROOT) {
  const { build } = require(path.join(ROOT, 'tool/ci/sample_fleet.js'));
  const now = Date.UTC(2026, 11, 26, 15, 40);
  const f = build({ days: 16, now, frozen: true, cars: ['ES-01'], tour: ['i9-lakeview', 'lakeview-saidpur', 'saidpur-centaurus', 'centaurus-i9'] });
  const c = f.cars[0], web = (what, a) => { const r = f.post(Object.assign({ web: what }, a)); if (!r.ok) throw new Error(what + ': ' + r.error); return r; };
  f.owner('settings', { settings: { petrol: 305, kwh: 60, support: '', site: '' } });
  f.owner('message', { vehicle: 'ES-01', text: 'Your battery passport is ready. Switch it on under Battery to get the link and the code.', level: 'info' });
  const me = { id: 'web-demo-demo-demo-demo', model: 'Demo' }, s = web('login', { dev: me, vehicle: 'ES-01', code: c.key }), as = { dev: me.id, tok: s.token };
  const car = web('car', Object.assign({ more: true }, as));
  // names and numbers of the made-up car
  Object.assign(car, { vehicle: 'DEMO', name: '', shares: [], passport: '' });
  car.messages.forEach((m, i) => { m.id = 'm' + i; });
  const id = web('passport', Object.assign({ on: true }, as)).passport, pass = web('pass', { id });
  const slim = (rows, d) => rows.map(r => r.map((v, i) => (typeof v === 'number' && i ? Math.round(v * d) / d : v)));
  car.analysis.sessions = car.analysis.sessions.slice(0, 20);
  car.trips = car.trips.slice(0, 40).map(t => { const x = Object.assign({}, t); delete x.score; return x; }); car.charges = car.charges.slice(0, 16);
  const tracks = {}, curves = {};
  car.trips.slice(0, 8).forEach(t => { const r = web('track', Object.assign({ start: t.start, end: t.end }, as)), k = Math.max(1, Math.ceil(r.points.length / 420)); tracks[t.start] = { ok: true, points: slim(r.points.filter((p, i) => i % k === 0 || i === r.points.length - 1), 1e5), breaks: [] }; });
  car.analysis.sessions.slice(0, 6).forEach(q => { const r = web('curve', Object.assign({ start: q.start, end: q.end }, as)), k = Math.max(1, Math.ceil(r.points.length / 160)); curves[q.start] = { ok: true, points: slim(r.points.filter((p, i) => i % k === 0 || i === r.points.length - 1 || r.gaps.some(g => g.from === p[0] || g.to === p[0])), 1000), gaps: r.gaps }; });
  const tour = c.life.tour.map(p => [Math.round(p[0] * 1e5), Math.round(p[1] * 1e5), Math.round(p[2]), Math.round(p[3] * 10) / 10]);
  return { made: now, car, tracks, curves, tour, pass };
}

// for a browser that runs no scripts
const NOSCRIPT = '<noscript><p style="position:fixed;top:62%;left:0;right:0;margin:0;padding:0 24px;text-align:center;color:#eaf4f8">This page needs JavaScript.<br><span lang="ur" dir="rtl">اس صفحے کے لیے جاوا اسکرپٹ آن کریں۔</span></p></noscript>';

module.exports = x => {
  const { put, page, asset, site, mark, read, stamp, slimJs, slimCss, crypto } = x;
  const own = (dir, name) => { // files that belong to one page, stamped like the assets
    const raw = read(dir + '/' + name), t = name.endsWith('.css') ? slimCss(raw) : name.endsWith('.js') ? slimJs(raw) : raw;
    put(dir + '/' + name, t); return './' + name + '?v=' + crypto.createHash('sha256').update(t).digest('hex').slice(0, 8);
  };
  const d = JSON.stringify(demo(x.ROOT)), stampOf = crypto.createHash('sha256').update(d).digest('hex').slice(0, 8);
  put('my/demo.json', d);
  const shell = (dir, o) => {
    const css = own(dir, dir + '.css'), js = own(dir, dir + '.js');
    put(dir + '/index.html', page(Object.assign({}, o, { lang: 'en', up: '../', css: ['app.css'].concat(o.map ? ['leaflet/leaflet.css'] : []), scripts: (o.map ? ['leaflet/leaflet.js'] : []).concat(['api.js', 'words.js', 'app.js'], o.scripts || [], [`<script src="${js}" defer></script>`]),
      head: `<link rel="stylesheet" href="${css}">\n${o.head || ''}`, body: `<div id="app" data-demo="${stampOf}" data-phone="${site.phone}" data-show="${site.phone_show}" data-site="${site.url}">${o.body || ''}</div>${NOSCRIPT}` })));
  };
  const wait = `<div class="boot">${mark}</div>`;
  shell('my', { title: 'My EcoSafar', description: 'Your EcoSafar car in the browser: battery, range, trips, charging.', map: true, scripts: ['scene.js', 'qr.js'], body: wait,
    head: '<link rel="manifest" href="./app.webmanifest"><meta name="apple-mobile-web-app-capable" content="yes"><meta name="mobile-web-app-capable" content="yes"><meta name="apple-mobile-web-app-title" content="EcoSafar"><meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">\n' });
  shell('live', { title: 'EcoSafar live trip', description: 'Where the car is right now.', map: true, body: wait, head: '<meta name="robots" content="noindex">\n' });
  shell('passport', { title: 'EcoSafar battery passport', description: 'The measured facts of an electric car’s battery.', scripts: ['qr.js'], body: wait });
  const icons = [192, 512].map(n => ({ src: '../img/icon-' + n + '.png', sizes: n + 'x' + n, type: 'image/png', purpose: 'any maskable' }));
  put('my/app.webmanifest', JSON.stringify({ name: 'My EcoSafar', short_name: 'EcoSafar', start_url: './', scope: './', display: 'standalone', background_color: '#0b1f30', theme_color: '#0b1f30', icons }));
  // the app opens at once and also without internet: every script and style of its page is kept on the phone.
  // The list is read from the finished page, so it is never short of one.
  const keep = ['./', ...[...x.out['my/index.html'].toString().matchAll(/(?:src|href)="([^"]+\.(?:js|css)\?v=[0-9a-f]+)"/g)].map(m => m[1])];
  fleet(x);
  put('my/sw.js', slimJs(read('my/sw.js')).replace('%%STAMP%%', crypto.createHash('sha256').update(keep.join()).digest('hex').slice(0, 12)).replace('"%%FILES%%"', JSON.stringify(keep)));
};
module.exports.demo = demo;

/** Fleet Control: the same dashboard as in the server script (tool/build_dashboard.py), with its parts as files. */
function fleet(x) {
  const { put, page, asset, mark, read, slimJs, slimCss, crypto, ROOT } = x, { load } = require(path.join(ROOT, 'tool/ci/gs_fake.js'));
  const html = load().page(), css = /<style>([\s\S]*?)<\/style>/.exec(html)[1], js = /<script>\n(\(function \(\) \{[\s\S]*?)<\/script>/.exec(html)[1];
  const add = (name, t) => { put('fleet/' + name, t); return './' + name + '?v=' + crypto.createHash('sha256').update(t).digest('hex').slice(0, 8); };
  const c = add('fleet.css', '@font-face{font-family:"DM Serif Display";src:url(../assets/fonts/eco.woff2) format("woff2")}' + slimCss(css)), j = add('fleet.js', slimJs(js)), data = add('demo.json', JSON.stringify(fleetDemo(ROOT))), d = add('demo.js', slimJs(read('fleet/demo.js')).replace('%%DATA%%', data));
  put('fleet/index.html', page({ lang: 'en', up: '../', colour: '#0b161d', title: 'EcoSafar Fleet Control', description: 'For EcoSafar staff.', css: ['leaflet/leaflet.css'], head: `<link rel="stylesheet" href="${c}"><meta name="robots" content="noindex"><link rel="manifest" href="./app.webmanifest"><meta name="mobile-web-app-capable" content="yes">\n`,
    body: '<div id="root"><div class="loading"><span class="spin"></span></div></div>' + NOSCRIPT, scripts: ['leaflet/leaflet.js', 'api.js', `<script src="${d}" defer></script><script src="${j}" defer></script>`] }));
  put('fleet/app.webmanifest', JSON.stringify({ name: 'EcoSafar Fleet Control', short_name: 'Fleet', start_url: './', scope: './', display: 'standalone', background_color: '#0b161d', theme_color: '#0b161d', icons: [192, 512].map(n => ({ src: '../img/icon-' + n + '.png', sizes: n + 'x' + n, type: 'image/png', purpose: 'any maskable' })) }));
}

/** Four made-up cars for /fleet/?demo: the answers of the real server script at one moment. */
function fleetDemo(ROOT) {
  const { build } = require(path.join(ROOT, 'tool/ci/sample_fleet.js')), now = Date.UTC(2026, 11, 26, 15, 40), f = build({ days: 14, now, frozen: true }), own = (a, b) => { const r = f.owner(a, b); if (!r.ok) throw new Error(a + ': ' + r.error); return r; };
  own('settings', { settings: { petrol: 305, kwh: 60, support: '0300 0000000', site: 'https://ecosafar.pages.dev' } });
  [['Kamran S.', '0300 0000011', 'Lahore', 'Mehran 2015', 2400, 'I drive for a ride app. How long does the conversion take?', 'en'], ['نادیہ', '0300 0000012', 'راولپنڈی', 'مہران 2013', 900, 'کیا میرے سولر سے چارج ہو جائے گی؟', 'ur'], ['Farhan M.', '0300 0000013', 'Islamabad', 'Mehran 2018', 1500, '', 'en']]
    .forEach(l => f.post({ web: 'lead', name: l[0], phone: l[1], city: l[2], car: l[3], km: l[4], text: l[5], lang: l[6] }));
  const thin = (p, k) => { const s = Math.max(1, Math.ceil(p.length / k)); return p.filter((r, i) => i % s === 0 || i === p.length - 1).map(r => r.map((v, i) => (i && typeof v === 'number' ? Math.round(v * 1e5) / 1e5 : v))); };
  const out = { made: now, fleet: own('fleet'), customers: own('customers'), leads: own('leads'), live: own('live', {}), vehicle: {}, track: {}, curve: {}, map: {} };
  // ids made at random would change the demo with every build
  const ids = {}, plain = o => JSON.parse(JSON.stringify(o).replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/g, u => ids[u] || (ids[u] = 'demo-' + (Object.keys(ids).length + 1))).replace(/"key":"[A-Z0-9]{4}-[A-Z0-9]{4}"/g, '"key":"DEMO-KEYS"').replace(/"code":"\d{4}"/g, '"code":"0000"'));
  f.cars.forEach((c, i) => {
    const v = c.vehicle, r = own('vehicle', { vehicle: v }); r.trips = r.trips.slice(0, 30); r.events = r.events.slice(0, 40); out.vehicle[v] = r;
    [0, 1].forEach(b => { const day = new Date(now - b * 864e5).toISOString().slice(0, 10), t = own('track', { vehicle: v, day }), p = thin(t.points, 500); out.track[v + '|' + b] = { ok: true, points: p, breaks: [], dropped: t.dropped }; });
    r.analysis.sessions.slice(0, 2).forEach(q => { const t = own('chargeCurve', { vehicle: v, start: q.start, end: q.end }); out.curve[v + '|' + q.start] = { ok: true, points: thin(t.points, 140), gaps: t.gaps }; });
    if (i === 0 || i === 2) { const t = own('socMap', { vehicle: v }); out.map[v] = t; }
  });
  return plain(out);
}
module.exports.fleet = fleet;
