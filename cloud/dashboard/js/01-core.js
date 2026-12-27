// ------------------------------------------------------------------ basics: icons, text, storage, dialogs
if (!window.ResizeObserver) window.ResizeObserver = class { constructor(f) { this.f = f; } observe() { addEventListener('resize', this.f); } disconnect() { removeEventListener('resize', this.f); } }; // before iOS 13.4
const LOGO = '%%LOGO%%';
const JK = %%JKDEFS%%;
const ICON = {
  home: '<path d="M3 11l9-8 9 8"/><path d="M5 10v10h14V10"/>',
  map: '<path d="M9 4L3 6v14l6-2 6 2 6-2V4l-6 2-6-2z"/><path d="M9 4v14M15 6v14"/>',
  car: '<path d="M5 16V11l2-5h10l2 5v5"/><path d="M3 16h18v3H3z"/><circle cx="7.5" cy="13" r="1"/><circle cx="16.5" cy="13" r="1"/>',
  people: '<circle cx="9" cy="8" r="3.2"/><path d="M3 20c0-3.3 2.7-6 6-6s6 2.7 6 6"/><circle cx="17" cy="9" r="2.5"/><path d="M15.5 14.2c3 .2 5.5 2.6 5.5 5.8"/>',
  bell: '<path d="M6 16V11a6 6 0 0112 0v5l2 2H4z"/><path d="M10 21h4"/>',
  gear: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 00.3 1.8l.1.1a2 2 0 11-2.8 2.8l-.1-.1a1.7 1.7 0 00-1.8-.3 1.7 1.7 0 00-1 1.5V21a2 2 0 11-4 0v-.1a1.7 1.7 0 00-1.1-1.5 1.7 1.7 0 00-1.8.3l-.1.1a2 2 0 11-2.8-2.8l.1-.1a1.7 1.7 0 00.3-1.8 1.7 1.7 0 00-1.5-1H3a2 2 0 110-4h.1a1.7 1.7 0 001.5-1.1 1.7 1.7 0 00-.3-1.8l-.1-.1a2 2 0 112.8-2.8l.1.1a1.7 1.7 0 001.8.3H9a1.7 1.7 0 001-1.5V3a2 2 0 114 0v.1a1.7 1.7 0 001 1.5 1.7 1.7 0 001.8-.3l.1-.1a2 2 0 112.8 2.8l-.1.1a1.7 1.7 0 00-.3 1.8V9a1.7 1.7 0 001.5 1H21a2 2 0 110 4h-.1a1.7 1.7 0 00-1.5 1z"/>',
  refresh: '<path d="M20 11a8 8 0 10-2.3 5.7"/><path d="M20 4v7h-7"/>',
  bolt: '<path d="M13 2L4 14h7l-1 8 9-12h-7z"/>',
  warn: '<path d="M12 3l10 18H2z"/><path d="M12 10v5M12 18v.5"/>',
  play: '<path d="M7 4l13 8-13 8z"/>',
  stop: '<rect x="6" y="6" width="12" height="12" rx="2"/>',
  key: '<circle cx="8" cy="15" r="4"/><path d="M11 12l9-9M17 6l3 3M15 8l2 2"/>',
  phone: '<rect x="7" y="2" width="10" height="20" rx="2"/><path d="M11 18h2"/>',
  copy: '<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V5a2 2 0 012-2h8"/>',
  send: '<path d="M22 2L11 13"/><path d="M22 2l-7 20-4-9-9-4z"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  out: '<path d="M15 4h4v16h-4"/><path d="M10 17l5-5-5-5M15 12H3"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8v.5"/>',
  route: '<circle cx="6" cy="19" r="2"/><circle cx="18" cy="5" r="2"/><path d="M8 19h7a3 3 0 000-6H9a3 3 0 010-6h7"/>',
  sheet: '<rect x="4" y="3" width="16" height="18" rx="2"/><path d="M4 9h16M4 15h16M10 3v18"/>',
  folder: '<path d="M3 6h6l2 2h10v11H3z"/>',
  back: '<path d="M15 18l-6-6 6-6"/>',
  leaf: '<path d="M5 19c0-9 5-14 15-15 0 10-5 15-13 15-1.5 0-2-.5-2-1"/><path d="M5 21c1-5 4-8 9-11"/>',
  search: '<circle cx="11" cy="11" r="7"/><path d="M16.5 16.5L21 21"/>',
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M5 19l2-2M17 7l2-2"/>',
  sliders: '<path d="M4 7h10M18 7h2M4 17h2M10 17h10"/><circle cx="16" cy="7" r="2"/><circle cx="8" cy="17" r="2"/>',
  down: '<path d="M6 9l6 6 6-6"/>',
  chart: '<path d="M4 4v16h16"/><path d="M8 15l3-4 3 2 5-7"/>',
  trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/>',
  spark: '<path d="M12 3l2 7 7 2-7 2-2 7-2-7-7-2 7-2z"/>',
  chat: '<path d="M4 5h16v11H9l-5 4z"/><path d="M8 9h8M8 12.5h5"/>',
  globe: '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18"/>',
  dl: '<path d="M12 4v11M7 11l5 5 5-5M5 20h14"/>',
  pause: '<path d="M8 5v14M16 5v14"/>',
  chip: '<rect x="6" y="6" width="12" height="12" rx="2"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/>'
};
const ic = (n, s) => '<svg class="i" aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="' + (s || 1.8) + '" stroke-linecap="round" stroke-linejoin="round">' + ICON[n] + '</svg>';
const esc = v => String(v == null ? '' : v).replace(/[&<>"']/g, c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'}[c]));
const n = v => { const x = typeof v === 'number' ? v : parseFloat(v); return isFinite(x) ? x : null; };
const f = (v, d, unit) => { const x = n(v); if (x == null) return '—'; return x.toLocaleString('en-PK', {maximumFractionDigits: d || 0, minimumFractionDigits: d || 0}) + (unit ? '<small>' + unit + '</small>' : ''); };
const $ = (s, el) => (el || document).querySelector(s);
const $$ = (s, el) => Array.from((el || document).querySelectorAll(s));
const pad = x => (x < 10 ? '0' : '') + x;
const sum = (a, g) => a.reduce((t, x) => t + (n(g ? g(x) : x) || 0), 0);
const clamp = (x, a, b) => Math.max(a, Math.min(b, x));
const median = a => { const b = a.slice().sort((x, y) => x - y); return b.length ? (b[(b.length - 1) >> 1] + b[b.length >> 1]) / 2 : null; };
const many = (k, one, more) => k + ' ' + (k === 1 ? one : (more || one + 's'));
const day = ms => new Date(ms).toLocaleDateString('en-GB', {day: 'numeric', month: 'short'});
const hm = ms => { const d = new Date(ms); return pad(d.getHours()) + ':' + pad(d.getMinutes()); };
const dt = ms => (ms ? day(ms) + ' ' + hm(ms) : '—');
const ymd = d => d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate());
const agoText = ms => {
  if (!ms) return 'never';
  const s = (Date.now() - ms) / 1000;
  if (s < 60) return 'just now';
  if (s < 3600) return Math.floor(s / 60) + ' min ago';
  if (s < 86400) return Math.floor(s / 3600) + ' h ago';
  return Math.floor(s / 86400) + ' d ago';
};
// kept fresh by a timer, so a page does not have to be drawn again only because a minute has passed
const ago = ms => (ms ? '<time data-ago="' + Number(ms) + '">' + agoText(ms) + '</time>' : 'never');
const dur = ms => { const m = Math.max(0, Math.round(ms / 60000)); return m < 60 ? m + ' min' : Math.floor(m / 60) + ' h ' + pad(m % 60) + ' min'; };
const store = (k, v) => { if (window.ES_DEMO) return; try { if (v == null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch (e) { return; } };
const load = k => { try { return window.ES_DEMO ? null : localStorage.getItem(k); } catch (e) { return null; } };
const waNum = p => { let d = String(p || '').replace(/[^0-9]/g, ''); if (d.charAt(0) === '0') d = '92' + d.slice(1); return d; };
const norm = s => String(s || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
const mapUrl = (la, lo) => 'https://maps.google.com/?q=' + Number(la) + ',' + Number(lo);
const out = (href, text) => '<a target="_blank" rel="noopener" href="' + esc(href) + '">' + text + '</a>';
const kv = (k, v) => '<div class="kv"><span>' + k + '</span><b>' + v + '</b></div>';
const stat = (l, v, u, col) => '<div class="stat"><div class="l">' + l + '</div><div class="v"' + (col ? ' style="color:' + col + '"' : '') + '>' + v + (u ? '<small>' + u + '</small>' : '') + '</div></div>';
const emptyBox = (icon, text) => '<div class="empty">' + ic(icon) + esc(text) + '</div>';
const loading = () => '<div class="loading"><span class="spin"></span></div>';
const btn = (act, label, cls, attrs) => '<button type="button" class="btn ' + (cls || '') + '" data-do="' + act + '" ' + (attrs || '') + '>' + label + '</button>';
const arg = v => 'data-arg="' + esc(v) + '"';

const DRIVE_APK = 'https://github.com/syedahmedp01-debug/ecosafar-drive/releases/download/latest/EcoSafar-Drive.apk';
const S = {
  pw: window.ES_DEMO ? 'demo' : load('es_pw') || '', remember: !!load('es_pw'), ver: 0,
  view: 'overview', car: null, tab: 'now', cars: [], alerts: [], customers: [], phones: [], settings: {esp: 'off'},
  updated: 0, sheet: '', folder: '', hist: {}, histAt: {}, live: {}, trail: {}, maps: {}, busy: false, failing: '',
  liveAsked: 0, sort: ['seen', -1], filter: '', carMode: 'all', custOpen: null, custQuery: '', alertType: 'all', timers: []
};
const UI = Object.assign({hidden: {}, shut: {}, theme: 'dark', cards: 0}, (() => { try { return JSON.parse(load('es_ui')) || {}; } catch (e) { return {}; } })());
const saveUI = () => store('es_ui', JSON.stringify(UI));
const applyTheme = () => { document.documentElement.setAttribute('data-theme', UI.theme === 'light' ? 'light' : 'dark'); };
applyTheme();

function api(action, args) {
  // trust: this browser's own secret from the server, so wrong passwords typed by strangers can't lock it out
  const trust = load('es_trust'), body = Object.assign({action: action, password: S.pw}, trust ? {trust: trust} : {}, args || {});
  if (window.EcoApi) return EcoApi.call(body); // on the EcoSafar website: through its own door to the server
  return new Promise((resolve, reject) => {
    const done = r => { if (r && r.ok) { resolve(r); return; } const e = new Error((r && r.error) || 'No reply from the server'); e.needKey = !!(r && r.needKey); e.net = r && r.needAllow ? r : null; reject(e); };
    if (window.google && google.script && google.script.run) {
      google.script.run.withSuccessHandler(done).withFailureHandler(e => reject(new Error(e && e.message ? e.message : String(e)))).dashboardCall(body);
    } else {
      fetch(window.ECOSAFAR_API || 'exec', {method: 'POST', headers: {'Content-Type': 'text/plain'}, body: JSON.stringify(body)})
        .then(r => r.json()).then(done, reject);
    }
  });
}

function toast(msg) {
  $$('.toast').forEach(t => t.remove());
  const t = document.createElement('div');
  t.className = 'toast'; t.setAttribute('role', 'status'); t.textContent = msg; document.body.appendChild(t);
  setTimeout(() => t.remove(), 3200);
}
const oops = e => toast(e.message);
function copy(text, what) {
  const ok = () => toast((what || 'Text') + ' copied');
  const fallback = () => { const a = document.createElement('textarea'); a.value = text; document.body.appendChild(a); a.select(); try { document.execCommand('copy'); ok(); } catch (e) { toast('Copy: ' + text); } a.remove(); };
  if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(text).then(ok, fallback); else fallback();
}
function saveCsv(name, head, rows) {
  // a cell that starts like a formula is quoted as text, so a spreadsheet does not run it
  const cell = v => { let s = String(v == null ? '' : v); if (/^[=+@\t\r]/.test(s) || (s[0] === '-' && !/^-\d*\.?\d+$/.test(s))) s = "'" + s; return /[",\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([[head].concat(rows).map(r => r.map(cell).join(',')).join('\n')], {type: 'text/csv'}));
  a.download = name + '.csv'; document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 5000);
}

function modal(html, onReady, cls) {
  const back = document.activeElement, d = document.createElement('div');
  d.className = 'modal'; d.innerHTML = '<div class="box ' + (cls || '') + '" role="dialog" aria-modal="true">' + html + '</div>';
  document.body.appendChild(d);
  const close = () => { if (!d.isConnected) return; d.remove(); document.removeEventListener('keydown', key); if (d.onclosed) d.onclosed(); if (back && back.isConnected) back.focus(); };
  const key = e => {
    if (e.key === 'Escape') { close(); return; }
    if (e.key !== 'Tab') return;
    const all = $$('button,input,select,textarea,a[href]', d).filter(x => !x.disabled), a = all[0], z = all[all.length - 1];
    if (!a) return;
    if (e.shiftKey && document.activeElement === a) { e.preventDefault(); z.focus(); } else if (!e.shiftKey && document.activeElement === z) { e.preventDefault(); a.focus(); }
  };
  document.addEventListener('keydown', key);
  d.addEventListener('mousedown', e => { if (e.target === d) close(); });
  $$('[data-close]', d).forEach(b => b.addEventListener('click', close));
  if (onReady) onReady(d, close);
  const first = $('input,select,textarea,button', d); if (first) first.focus();
  return d;
}
function ask(text, yes, danger) {
  const parts = text.split('\n\n');
  return new Promise(resolve => {
    let answer = false;
    const d = modal('<h2>' + esc(parts[0]) + '</h2>' + (parts[1] ? '<p class="muted">' + esc(parts.slice(1).join(' ')) + '</p>' : '') +
      '<div class="acts"><button class="btn" data-close>Cancel</button><button class="btn ' + (danger ? 'danger' : 'primary') + '" id="ay">' + esc(yes || 'Yes') + '</button></div>',
    (m, close) => $('#ay', m).addEventListener('click', () => { answer = true; close(); }));
    d.onclosed = () => resolve(answer);
  });
}

// ------------------------------------------------------------------ one click handler for the whole page
// Buttons carry data-do="name" data-arg="value"; ACT[name](arg, element) runs. Nothing has to be
// bound again after a part of the page is redrawn.
const ACT = {};
document.addEventListener('click', e => {
  const b = e.target.closest('[data-do]');
  if (!b || b.disabled) return;
  if (e.target.closest('a[href]') && !e.target.closest('a[data-do]')) return;
  if (b.tagName === 'A') e.preventDefault();
  const fn = ACT[b.getAttribute('data-do')];
  if (fn) fn(b.getAttribute('data-arg'), b);
});
document.addEventListener('keydown', e => {
  if ((e.key === 'Enter' || e.key === ' ') && e.target.matches && e.target.matches('tr[data-do],th[data-do]')) { e.preventDefault(); e.target.click(); }
});

// ------------------------------------------------------------------ boards: sections that can be folded and hidden
// def: {id, title, icon, w (columns of 12), html(), after(body), update(body), flush, meta, right}
// A section with update() keeps its content (maps, charts) and is told when new data came in.
function sectionHtml(view, d) {
  const shut = !!UI.shut[view + '.' + d.id];
  return '<section class="card sec w' + (d.w || 12) + (d.flush ? ' flush' : '') + (d.tall ? ' tall' : '') + (shut ? ' shut' : '') + '" data-sec="' + d.id + '"><header>' +
    '<button type="button" class="fold" data-do="fold" ' + arg(d.id) + ' aria-expanded="' + !shut + '" aria-label="Show or hide ' + esc(d.title) + '">' + ic('down', 2.2) + '</button>' +
    '<h2>' + esc(d.title) + '</h2><span class="meta"></span><span class="grow"></span>' + (d.right || '') + '</header><div class="bd"></div></section>';
}
let BOARD = {view: '', defs: []};
function fillSection(d, soft) {
  const el = $('#board [data-sec="' + d.id + '"]');
  if (!el) return;
  const m = $('.meta', el), meta = d.meta ? d.meta() : '';
  if (m._h !== meta) { m.innerHTML = meta; m._h = meta; }
  if (el.classList.contains('shut')) return; // drawn when it is opened
  const bd = $('.bd', el);
  if (soft && bd._h !== undefined && d.update) { d.update(bd); return; }
  const h = d.html();
  if (bd._h === h) return;
  // somebody is typing here: leave it alone until the next round
  if (soft && (bd.contains(document.activeElement) && /INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName) || $$('textarea', bd).some(t => t.value))) return;
  const sc = $('.tw,.scroll', bd), top = sc ? sc.scrollTop : 0;
  bd.innerHTML = h; bd._h = h;
  const s2 = $('.tw,.scroll', bd); if (s2 && top) s2.scrollTop = top;
  if (d.after) d.after(bd);
}
function drawBoard(view, defs, soft) {
  const el = $('#board');
  const shown = defs.filter(d => !(UI.hidden[view] || {})[d.id]);
  const key = view + '|' + shown.map(d => d.id).join();
  if (!soft || el._key !== key) {
    killMaps();
    el._key = key; soft = false;
    el.innerHTML = shown.map(d => sectionHtml(view, d)).join('') || '<div class="card w12">' + emptyBox('sliders', 'Every section of this page is hidden. Use "Sections" at the top to bring them back.') + '</div>';
  }
  BOARD = {view: view, defs: defs};
  shown.forEach(d => fillSection(d, soft));
}
ACT.fold = (id, b) => {
  const el = b.closest('[data-sec]'), k = BOARD.view + '.' + id, shut = !el.classList.contains('shut');
  el.classList.toggle('shut', shut); b.setAttribute('aria-expanded', String(!shut));
  if (shut) UI.shut[k] = 1; else delete UI.shut[k];
  saveUI();
  const d = BOARD.defs.find(x => x.id === id);
  if (!shut && d) fillSection(d, true);
  window.dispatchEvent(new Event('resize'));
};
ACT.sections = () => {
  const v = BOARD.view, hid = UI.hidden[v] = UI.hidden[v] || {};
  modal('<h2>Sections on this page</h2><p class="muted" style="margin-bottom:12px">Untick what you don\'t need. This computer remembers it.</p>' +
    BOARD.defs.map(d => '<label class="ctl" style="cursor:pointer"><input type="checkbox" data-s="' + d.id + '"' + (hid[d.id] ? '' : ' checked') + '><span class="h">' + esc(d.title) + '</span></label>').join('') +
    '<div class="acts"><button class="btn" id="sall">Show all</button><button class="btn primary" data-close>Done</button></div>',
  d => {
    const set = c => { if (c.checked) delete hid[c.dataset.s]; else hid[c.dataset.s] = 1; };
    d.addEventListener('change', e => { set(e.target); saveUI(); render(); });
    $('#sall', d).addEventListener('click', () => { $$('[data-s]', d).forEach(c => { c.checked = true; set(c); }); saveUI(); render(); });
  });
};
setInterval(() => { if (!document.hidden) $$('[data-ago]').forEach(t => { const x = agoText(+t.dataset.ago); if (t.textContent !== x) t.textContent = x; }); }, 20000);
