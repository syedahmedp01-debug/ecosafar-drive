// ---------------------------------------------------------------- small tools
const $ = (s, e) => (e || document).querySelector(s);
const esc = v => String(v == null ? '' : v).replace(/[&<>"']/g, c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'}[c]));
const ok = v => typeof v === 'number' && isFinite(v);
const wait = ms => new Promise(r => setTimeout(r, ms));
const pad = n => String(n).padStart(2, '0');
// writes only what changed, so a button under the finger or a running animation is not replaced
const paint = (el, html) => { if (el && el._html !== html) { el._html = html; el.innerHTML = dress(html); } };
const tidy = html => html.replace(/(\d) (?=(?:kW|W|VA|V|Ah|A|Hz|%|°C|mΩ|h|min|am|pm)(?!\w))/g, '$1\u00a0').replace(/Rs (?=\d)/g, 'Rs\u00a0');  // a number and its unit stay on one line
const store = {
  get(k, d) { try { const v = localStorage.getItem('eco_' + k); return v == null ? d : JSON.parse(v); } catch (e) { return d; } },
  set(k, v) { try { v == null ? localStorage.removeItem('eco_' + k) : localStorage.setItem('eco_' + k, JSON.stringify(v)); } catch (e) { return; } }
};

const trim = (v, d) => { const s = v.toFixed(d); return s.includes('.') ? s.replace(/\.?0+$/, '') : s; };
const watt = w => !ok(w) ? '–' : Math.abs(w) < 1000 ? Math.round(w) + ' W' : (w / 1000).toFixed(Math.abs(w) < 9995 ? 2 : 1) + ' kW';
const kwh = wh => !ok(wh) ? '–' : (wh / 1000).toFixed(wh < 99950 ? 1 : 0) + ' units';  // the word on every electricity bill in Pakistan
const rupees = r => 'Rs ' + Math.round(r).toLocaleString('en-PK');
const span = min => { min = Math.round(min); const h = Math.floor(min / 60), m = min % 60; return h ? h + ' h' + (m ? ' ' + m + ' min' : '') : m + ' min'; };
const clock = t => { const d = new Date(t * 1000), h = d.getHours(); return (h % 12 || 12) + ':' + pad(d.getMinutes()) + (h < 12 ? ' am' : ' pm'); };
const hhmm = min => { const h = Math.floor(min / 60); return (h % 12 || 12) + ':' + pad(min % 60) + (h < 12 ? ' am' : ' pm'); };
const dayKey = d => d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate();
const dayOf = key => new Date(Math.floor(key / 10000), Math.floor(key / 100) % 100 - 1, key % 100);
const today = () => { const d = new Date(); d.setHours(0, 0, 0, 0); return d; };
const addDays = (d, n) => new Date(d.getFullYear(), d.getMonth(), d.getDate() + n);
const dayName = d => { const n = Math.round((today() - d) / 864e5); return n === 0 ? 'Today' : n === 1 ? 'Yesterday' : d.toLocaleDateString('en-GB', {weekday: 'short', day: 'numeric', month: 'short'}); };
const ago = s => !ok(s) ? '' : s < 60 ? Math.round(s) + ' s' : s < 5400 ? Math.round(s / 60) + ' min' : s < 172800 ? Math.round(s / 3600) + ' h' : Math.round(s / 86400) + ' days';

const ICON = {
  now: '<path d="M3 11l9-8 9 8"/><path d="M5 9.5V21h14V9.5"/><path d="M12.5 11L10 15h4l-2.5 4"/>',
  energy: '<path d="M4 4v16h16"/><path d="M8 16v-4M12 16V8M16 16v-6M20 16V6"/>',
  set: '<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2.2"/><circle cx="9" cy="17" r="2.2"/>',
  bell: '<path d="M6 16V11a6 6 0 0112 0v5l2 2H4z"/><path d="M10 21h4"/>',
  more: '<circle cx="5" cy="12" r="1.4"/><circle cx="12" cy="12" r="1.4"/><circle cx="19" cy="12" r="1.4"/>',
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M5 19l2-2M17 7l2-2"/>',
  grid: '<path d="M8 21L12 3l4 18M6 8h12M7 13h10M9.5 17.5l6-6M14.5 17.5l-6-6"/>', plugoff: '<path d="M4 4l16 16"/><path d="M8 21l2.2-10M16 21L13 7.500 12 3l-.8 3.600M6 8h2M12 8h6M7 13h4"/>',
  batt: '<rect x="3" y="7" width="16" height="10" rx="2"/><path d="M22 11v2M6 10v4M10 10v4"/>', home: '<path d="M3 11l9-8 9 8"/><path d="M5 9.500V21h14V9.500M10 21v-6h4v6"/>',
  warn: '<path d="M12 3l10 18H2z"/><path d="M12 10v5M12 18v.500"/>', check: '<path d="M4 12.500l5 5L20 6.500"/>', next: '<path d="M9 5l7 7-7 7"/>', back: '<path d="M15 5l-7 7 7 7"/>', close: '<path d="M5 5l14 14M19 5L5 19"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3.500 2"/>', copy: '<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V5a2 2 0 012-2h8"/>', wifi: '<path d="M2 9a15 15 0 0120 0M5.500 12.500a10 10 0 0113 0M9 16a5 5 0 016 0"/><path d="M12 20v.100"/>',
  cloud: '<path d="M7 18a4.500 4.500 0 01-.500-9 6 6 0 0111.500 1.500A3.800 3.800 0 0117.500 18z"/>', chip: '<rect x="6" y="6" width="12" height="12" rx="2"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/>',
  search: '<circle cx="11" cy="11" r="7"/><path d="M16.500 16.500L21 21"/>', key: '<circle cx="8" cy="15" r="4"/><path d="M11 12l9-9M17 6l3 3M15 8l2 2"/>', mail: '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M4 7l8 6 8-6"/>', plus: '<path d="M12 5v14M5 12h14"/>',
  drop: '<path d="M12 3c4 5 6 8 6 11a6 6 0 01-12 0c0-3 2-6 6-11z"/>', play: '<circle cx="12" cy="12" r="9"/><path d="M10 8.500l5.500 3.500-5.500 3.500z"/>', share: '<path d="M12 15V4M8 8l4-4 4 4M5 13v6h14v-6"/>', talk: '<path d="M4 5h16v11H9l-5 4z"/><path d="M8 9h8M8 12h5"/>',
  trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/>', down: '<path d="M12 4v11M7 11l5 5 5-5M5 20h14"/>', tag: '<path d="M4 4h8l8 8-8 8-8-8z"/><path d="M8 8v.100"/>'
};
const ic = n => `<svg class="i${n === 'next' || n === 'back' ? ' turns' : ''}" viewBox="0 0 24 24" aria-hidden="true">${ICON[n]}</svg>`;

// ---------------------------------------------------------------- what the app knows
const S = {
  tab: 'now', link: null, state: null, settings: null, events: null, log: [], days: [], logDay: 0,
  at: 0, bad: 0, pin: '', day: today(), month: new Date(today().getFullYear(), today().getMonth(), 1), span: 'day', query: '', table: false, busy: false, boxes: null
};
// What the owner has told about the home: price (of a unit), ah (on the battery's label), kw (all panels), az (where they face), place, lat, lon, limit (units a month),
// bill (day of the meter reading), washed and water (when the panels were washed, when the battery got water).
// The box keeps it, so every phone knows it. A box from before version 3 can not, then this phone does.
const P = Object.assign({price: 60}, store.get('prefs', {}));
const homeValues = () => { const o = Object.assign({}, P); ((S.settings || {}).home || '').split(';').forEach(x => { const e = x.indexOf('='); if (e > 0) o[x.slice(0, e)] = x.slice(e + 1); }); return o; };
const home = k => { const v = homeValues()[k]; return v == null || v === '' ? null : isNaN(v) ? v : +v; };
async function saveHome(o) {  // returns an error text, true when the PIN was not given, or nothing when it worked
  const all = Object.assign(homeValues(), o);
  if (S.settings && S.settings.home != null) {
    const text = Object.keys(all).filter(k => all[k] != null && all[k] !== '' && all[k] !== 0).map(k => k + '=' + String(all[k]).replace(/[^\w .,-]/g, '')).join(';');
    if (!(await havePin())) return true;
    const r = await S.link.keepHome(text);
    if (r.code === 'pin') forgetPin();
    if (r.ok) S.settings.home = text; else if (r.code !== 'badrequest') return answer(r);  // a server from before version 2 does not know the order
  }
  Object.assign(P, all);
  store.set('prefs', P);
}

const setting = id => S.settings && S.settings.list.find(x => x.id === id);
const live = () => (S.state && S.state.live) || null;
const nominal = () => { const l = live(), i = S.state && S.state.inverter; return i && i.battNominal > 0 ? i.battNominal : l && l.battV > 36 ? 48 : l && l.battV > 18 ? 24 : 12; };
// seconds since the inverter's last reading, counted on while no answer comes
const readingAge = () => { const s = S.state; return !s || !ok(s.age) ? null : s.age + (Date.now() - S.at) / 1000; };
const isOld = () => { const s = S.state, a = readingAge(); return !s || !s.linked || a == null || a > (S.link.far ? 200 : 20) || S.bad > 2; };

// how a value is shown: [code on the screen, words]
function said(id, v) {
  const m = SET[id] || {}, s = setting(id);
  if (!ok(v)) return ['', 'not shown'];
  if (m.o && m.o[v]) return m.o[v];
  if (s && s.k === 't') return ['', hhmm(v)];
  if (m.off && v === (s && ok(s.off) ? s.off : 0)) return ['', m.off];
  if (m.u === 'h') return ['', hhmm(v * 60)];
  return ['', trim(v, 2) + (m.u ? ' ' + m.u : '')];
}
const nameOf = id => (SET[id] ? SET[id].n : named(id));
const inWords = (id, v) => { const w = said(id, v); return w[1] + (w[0] ? ' (' + w[0] + ')' : ''); };

function answer(r) {  // the inverter's or box's reply in words
  if (r.code === 'under' || r.code === 'over') return `This must be ${r.code === 'under' ? 'higher' : 'lower'} than "${nameOf(r.ref)}", which is ${said(r.ref, (setting(r.ref) || {}).v)[1]}. Change that one first.`;
  let t = ANSWER[r.code] || 'Something went wrong (' + named(r.code) + ').';
  const type = setting('battType');
  if (r.code === 'refused' && ['bulkV', 'floatV', 'cutoffV', 'equalize', 'equalizeV'].includes(r.id) && type && type.v !== 2) t += ' This value can be changed when the battery type (program 05) is "Own values".';
  if (r.code === 'refused' && r.id === 'outMode') t += ' It can be changed only in standby, with the inverter\'s power switch off.';
  return t;
}
