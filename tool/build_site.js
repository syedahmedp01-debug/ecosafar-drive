#!/usr/bin/env node
// Makes the website in site/ from web/ (never edit site/ by hand). Needs only Node:
//   node tool/build_site.js            site/ is then ready to be put on any free host as it is
//   node tool/build_site.js --check    fails when site/ is older than its sources (used by the tests)
// Pages in two languages come from one template (web/pages) and one list of texts (web/text.js).
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const ROOT = path.join(__dirname, '..'), WEB = path.join(ROOT, 'web'), OUT = path.join(ROOT, 'site');
const read = p => fs.readFileSync(path.join(WEB, p), 'utf8');
const out = {}; // path in site/ -> Buffer
const put = (p, data) => { out[p] = Buffer.isBuffer(data) ? data : Buffer.from(data); };
const files = dir => fs.readdirSync(path.join(WEB, dir), { withFileTypes: true }).flatMap(e => (e.isDirectory() ? files(dir + '/' + e.name) : [dir + '/' + e.name]));

const site = JSON.parse(read('site.json')), text = require(path.join(WEB, 'text.js')), EcoQr = require(path.join(WEB, 'assets/qr.js'));
const mark = fs.readFileSync(path.join(ROOT, 'admin/brand/logo.svg'), 'utf8').trim().replace(/ width="512" height="512"/, ' aria-hidden="true"').replace(/\n/g, '');

// comments and indentation are for people: the page is sent without them (strings are left alone)
const slimCss = s => older(s.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\n\s*/g, ''));

/** The same in words that the browser of an old phone (iOS 12 to 15) understands too. */
function older(css) {
  // splits at [sep] outside of brackets
  const cut = (v, sep) => { let deep = 0, x = ''; const all = []; for (const c of v.trim()) { deep += (c === '(') - (c === ')'); if (!deep && c === sep) { if (x) all.push(x); x = ''; } else x += c; } return all.concat(x || []); };
  for (let i; (i = css.indexOf('clamp(')) >= 0;) { // clamp(a,b,c) is max(a,min(b,c))
    let e = i + 5, deep = 0;
    do { deep += (css[e] === '(') - (css[e] === ')'); e++; } while (deep);
    const [a, b, c] = cut(css.slice(i + 6, e - 1), ',');
    css = `${css.slice(0, i)}max(${a},min(${b},${c}))${css.slice(e)}`;
  }
  return css.replace(/([;{])(inset|padding-block|padding-inline|margin-block|margin-inline):([^;{}]+)/g, (m, a, k, v) => {
    const [x, y = x, z = x, w = y] = cut(v, ' ');
    if (k === 'inset') return `${a}top:${x};right:${y};bottom:${z};left:${w}`;
    const box = k.split('-')[0], [p, q] = k.endsWith('block') ? ['top', 'bottom'] : ['inline-start', 'inline-end'];
    return `${a}${box}-${p}:${x};${box}-${q}:${y}`;
  }).replace(/([;{])([a-z-]+):([^;{}]*\d)dvh([^;{}]*)/g, '$1$2:$3vh$4;$2:$3dvh$4'); // the later one counts where it is known
}
const slimJs = s => s.replace(/^\s*\/\/.*\n/gm, '').replace(/^\s+/gm, '');

// every file under assets/ gets a stamp of its content, so browsers may keep it for good
const stamp = {};
files('assets').forEach(p => {
  const raw = fs.readFileSync(path.join(WEB, p)), t = p.endsWith('.css') ? slimCss(raw.toString()) : p.endsWith('.js') && !p.includes('/leaflet') ? slimJs(raw.toString()) : raw;
  put(p, t); stamp[p] = crypto.createHash('sha256').update(t).digest('hex').slice(0, 8);
});
const asset = (up, p) => up + 'assets/' + p + '?v=' + stamp['assets/' + p];

function page(o) { // { lang, up, title, description, body, scripts, css, cls, head }
  const ur = o.lang === 'ur';
  return `<!DOCTYPE html>
<html lang="${o.lang}" dir="${ur ? 'rtl' : 'ltr'}"${o.cls ? ` class="${o.cls}"` : ''}>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>${o.title}</title>
<meta name="description" content="${o.description || ''}">
<meta name="theme-color" content="${o.colour || '#0b1f30'}">
<link rel="icon" href="${o.up}img/icon.svg" type="image/svg+xml"><link rel="apple-touch-icon" href="${o.up}img/icon-180.png">
<link rel="preload" href="${o.up}assets/fonts/barlow-700.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="${asset(o.up, 'fonts.css')}">${(o.css || []).map(c => `<link rel="stylesheet" href="${asset(o.up, c)}">`).join('')}
${o.head || ''}</head>
<body>
${o.body}
${(o.scripts || []).map(s => (s[0] === '<' ? s : `<script src="${asset(o.up, s)}" defer></script>`)).join('')}
</body>
</html>
`;
}
const T = lang => { const i = lang === 'ur' ? 1 : 0; return (k, v) => { let s = text[k]; if (!s) throw new Error('no text for ' + k); s = s[i]; Object.keys(v || {}).forEach(x => { s = s.split('{' + x + '}').join(v[x]); }); return s; }; };
const JS_TEXT = ['paid_back', 'not_back', 'months', 'years', 'there_back', 'odo', 'wa_text', 'f_wa', 'f_bad_name', 'f_bad_phone', 'f_ok', 'f_fail', 'f_send', 'f_sending'];

['en', 'ur'].forEach(lang => {
  const t = T(lang), ur = lang === 'ur', dir = ur ? 'ur/' : '', up = ur ? '../' : '';
  const x = Object.assign({}, site, { lang, mark, qr: EcoQr.svg(site.url + '/passport/?demo') });
  const alt = p => { p = p.replace('.html', ''); return `<link rel="canonical" href="${site.url}/${dir}${p}"><link rel="alternate" hreflang="en" href="${site.url}/${p}"><link rel="alternate" hreflang="ur" href="${site.url}/ur/${p}">\n`; }; // Cloudflare serves privacy.html as /privacy
  const card = `<meta property="og:type" content="website"><meta property="og:site_name" content="EcoSafar"><meta property="og:title" content="${t('h1')}"><meta property="og:description" content="${t('lead')}"><meta property="og:url" content="${site.url}/${dir}"><meta property="og:image" content="${site.url}/img/share-${lang}.jpg"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta property="og:locale" content="${ur ? 'ur_PK' : 'en_PK'}"><meta name="twitter:card" content="summary_large_image">\n`;
  const facts = { '@context': 'https://schema.org', '@type': 'AutoRepair', name: 'EcoSafar', url: site.url + '/', telephone: site.phone, image: site.url + '/img/share-en.jpg', description: t('description'), address: { '@type': 'PostalAddress', addressLocality: 'Islamabad', addressCountry: 'PK' }, areaServed: 'PK' };
  const data = { lang, petrol: site.petrol, unit: site.unit, roads: site.roads, live: true, text: Object.fromEntries(JS_TEXT.map(k => [k, t(k)])) };
  put(`assets/site-${lang}.js`, 'window.ES_SITE=' + JSON.stringify(data) + ';');
  stamp[`assets/site-${lang}.js`] = crypto.createHash('sha256').update(out[`assets/site-${lang}.js`]).digest('hex').slice(0, 8);
  put(dir + 'index.html', page({ lang, up, title: t('title'), description: t('description'), css: ['site.css'], head: alt('') + card + `<script type="application/ld+json">${JSON.stringify(facts)}</script>\n`,
    body: require(path.join(WEB, 'pages/home.js'))(t, x), scripts: [`site-${lang}.js`, 'api.js', 'scene.js', 'site.js'] }));
  put(dir + 'privacy.html', page({ lang, up, title: t('p_title'), description: t('p_title'), css: ['site.css'], head: alt('privacy.html'), body: require(path.join(WEB, 'pages/privacy.js'))(t, x) }));
});
{ const t = T('en'), u = T('ur');
  put('404.html', page({ lang: 'en', up: '/', title: t('lost_h'), css: ['site.css'], body: `<main class="text"><h1>${t('lost_h')}</h1><p>${t('lost_p')}</p><p lang="ur" dir="rtl">${u('lost_p')}</p><p><a href="/">EcoSafar</a></p></main>` })); }
put('robots.txt', `User-agent: *\nDisallow: /fleet/\nDisallow: /live/\nDisallow: /my/\nSitemap: ${site.url}/sitemap.xml\n`);
put('sitemap.xml', `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${['', 'ur/', 'privacy', 'ur/privacy'].map(p => `<url><loc>${site.url}/${p}</loc></url>`).join('')}</urlset>\n`);
files('img').forEach(p => put(p, fs.readFileSync(path.join(WEB, p))));
if (fs.existsSync(path.join(WEB, 'host'))) files('host').forEach(p => put(p.slice(5), fs.readFileSync(path.join(WEB, p))));
if (fs.existsSync(path.join(WEB, 'apps.js'))) require(path.join(WEB, 'apps.js'))({ out, put, page, asset, site, mark, read, files, stamp, ROOT, WEB, slimJs, slimCss, crypto });

// A phone that can't read a script shows an empty page. The iPhones 6 and 7 stay on iOS 12 and 15 for good: nothing newer in our scripts.
const NEWER = /\?\.(?=[a-z_$([])|\?\?|\(\?<[=!]|\|\|=|&&=|\.(?:at|replaceAll|matchAll|replaceChildren|findLast|findLastIndex|toSorted|toReversed|groupBy|allSettled|any|withResolvers)\(|structuredClone|randomUUID|\bstatic\b|\bthis\.#/i;
Object.keys(out).filter(p => p.endsWith('.js') && !/leaflet|_worker/.test(p)).forEach(p => {
  const t = out[p].toString(), m = NEWER.exec(t);
  if (m) throw new Error(`${p}: "${m[0]}" is unknown to older iPhones: ${t.slice(Math.max(0, m.index - 40), m.index + 40).replace(/\n/g, ' ')}`);
});
const all = dir => (fs.existsSync(dir) ? fs.readdirSync(dir, { withFileTypes: true }).flatMap(e => (e.isDirectory() ? all(path.join(dir, e.name)) : [path.join(dir, e.name)])) : []);
const old = all(OUT).map(p => path.relative(OUT, p).split(path.sep).join('/'));
if (process.argv.includes('--check')) {
  const bad = Object.keys(out).filter(p => !fs.existsSync(path.join(OUT, p)) || !fs.readFileSync(path.join(OUT, p)).equals(out[p])).concat(old.filter(p => !out[p]));
  if (bad.length) { console.error('site/ is not up to date, run: node tool/build_site.js\n  ' + bad.join('\n  ')); process.exit(1); }
  console.log('site/ is up to date (' + Object.keys(out).length + ' files)');
} else {
  old.filter(p => !out[p]).forEach(p => fs.unlinkSync(path.join(OUT, p)));
  Object.keys(out).forEach(p => { const f = path.join(OUT, p); fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, out[p]); });
  console.log('site/: ' + Object.keys(out).length + ' files, ' + Math.round(Object.values(out).reduce((a, b) => a + b.length, 0) / 1024) + ' KB');
}
