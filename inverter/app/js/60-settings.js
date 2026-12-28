// ---------------------------------------------------------------- page: settings
const SETTINGS = () => `<header class="title"><h1>Settings</h1></header>
<label class="find">${ic('search')}<input id="query" type="search" placeholder="Number or name: 16, SBU, float" autocomplete="off" aria-label="Find a setting"></label><div id="groups" class="cols"></div>`;

const settingRow = x => {
  const m = SET[x.id] || {n: named(x.id)}, w = said(x.id, x.v), num = `<span class="prog">${x.p ? pad(x.p) : ''}</span>`;
  if (x.k === 'b' && !m.care) return `<div class="row">${num}<span class="grow"><b>${esc(m.n)}</b></span><button class="switch" role="switch" aria-checked="${x.v === 1}" aria-label="${esc(m.n)}" data-do="flip:${x.id}"${S.busy ? ' disabled' : ''}><i></i></button></div>`;
  return `<button class="row" data-do="open:${x.id}">${num}<span class="grow"><b>${esc(m.n)}</b>${x.k === 'a' ? '' : `<small>${esc(w[1])}</small>`}</span>${w[0] && x.k !== 'a' ? `<code>${esc(w[0])}</code>` : ''}${ic('next')}</button>`;
};

function found(x, q) {
  const m = SET[x.id] || {n: x.id}, all = [m.n, m.h || '', (GROUPS.find(g => g[0] === m.g) || ['', ''])[1]].concat(...Object.values(m.o || {})), text = all.concat(urdu ? all.map(words) : []).join(' ').toLowerCase();
  return /^\d+$/.test(q) ? x.p === +q : q.split(/\s+/).every(w => text.includes(w));
}

function drawSettings() {
  const box = $('#groups'), all = S.settings && S.settings.list;
  if (!box) return;
  if (!all || !all.length) return paint(box, `<div class="panel empty">${S.state && !S.state.linked ? 'The inverter is not connected. Its settings appear here as soon as it answers.' : 'Reading the settings from the inverter'}</div>`);
  const q = S.query.trim().toLowerCase();
  if (q) {
    const hits = all.filter(x => found(x, q));
    return paint(box, hits.length ? `<div class="panel list">${hits.map(settingRow).join('')}</div>` : `<div class="panel empty">Nothing found. Your inverter may not have this setting.</div>`);
  }
  const known = new Set(GROUPS.map(g => g[0])), rank = Object.keys(SET);
  const group = ([g, name, sub]) => {
    const rows = all.filter(x => (SET[x.id] && known.has(SET[x.id].g) ? SET[x.id].g : 'records') === g).sort((a, b) => rank.indexOf(a.id) - rank.indexOf(b.id));
    return rows.length ? `<section class="panel list"><div class="grouphead"><h2>${name}</h2>${sub ? `<p>${sub}</p>` : ''}</div>${rows.map(settingRow).join('')}</section>` : '';
  };
  paint(box, group(GROUPS[0]) + timersPanel() + GROUPS.slice(1).map(group).join('') + copyPanel());
}

// ---------- the editor of one setting ----------

let edit = null;  // {id, v, sure, result}
function openSetting(id) {
  const x = setting(id);
  if (!x) return;
  edit = {id, v: x.k === 'a' ? 1 : ok(x.v) ? x.v : x.k === 'c' ? x.o[0] : x.r ? x.r[0] : 0, sure: false};
  drawEditor();
  openSheet();
}

function drawEditor() {
  const x = setting(edit.id), m = SET[edit.id] || {n: named(edit.id)}, dirty = x.k === 'a' || !ok(x.v) || Math.abs(edit.v - x.v) > .001;
  let field = '';
  if (x.k === 'b' || (x.k === 'c' && m.o)) {
    const o = x.k === 'b' ? [1, 0] : x.o;
    field = `<div class="choices" role="radiogroup">${o.map(v => { const w = said(x.id, v); return `<button role="radio" aria-checked="${edit.v === v}" data-do="choose:${v}"><span class="grow"><b>${esc(w[1])}</b>${w[2] ? `<small>${esc(w[2])}</small>` : ''}</span>${w[0] ? `<code>${esc(w[0])}</code>` : ''}</button>`; }).join('')}</div>`;
  } else if (x.k === 't') {
    field = `<input class="big" type="time" id="time" value="${pad(Math.floor(edit.v / 60))}:${pad(edit.v % 60)}" aria-label="${esc(m.n)}">`;
  } else if (x.k !== 'a') {
    const list = numbersOf(x), at = nearest(list, edit.v);
    field = `<div class="dial"><button class="round" data-do="nudge:-1" aria-label="Less"${at <= 0 ? ' disabled' : ''}>−</button><output>${big(said(x.id, edit.v)[1])}</output><button class="round" data-do="nudge:1" aria-label="More"${at >= list.length - 1 ? ' disabled' : ''}>+</button></div>
<input type="range" id="slide" min="0" max="${list.length - 1}" value="${at}" style="--f:${(at / Math.max(1, list.length - 1) * 100).toFixed(1)}%" aria-label="${esc(m.n)}" aria-valuetext="${esc(said(x.id, edit.v)[1])}"><div class="ends"><span>${esc(said(x.id, list[0])[1])}</span><span>${esc(said(x.id, list[list.length - 1])[1])}</span></div>`;
  }
  const r = edit.result, now = x.k === 'a' || !ok(x.v) ? '' : `<p class="dim">Now: ${esc(inWords(x.id, x.v))}</p>`;
  paint($('#sheet'), `<div class="sheethead"><span class="grow">${x.p ? `<small>Program ${pad(x.p)}</small>` : ''}<h2>${esc(m.n)}</h2></span><button class="round" data-do="close" aria-label="Close">${ic('close')}</button></div>
${m.h ? `<p>${esc(m.h)}</p>` : ''}${now}<div id="field">${field}</div>
${r ? `<div class="note ${r.busy ? '' : r.ok ? 'good' : 'bad'}">${r.busy ? '<span class="spin"></span>' : ic(r.ok ? 'check' : 'warn')}<div>${esc(r.text)}</div></div>` : ''}
<button class="btn main${edit.sure ? ' sure' : ''}" data-do="save"${!dirty || S.busy ? ' disabled' : ''}>${esc(edit.sure ? 'Yes, change it' : m.act || (dirty ? 'Save' : 'No change'))}</button>`);
}
// the value on the dial: its number large
const big = text => { const t = words(text).replace(/[\u2066-\u2069]/g, ''), w = /[\d.:]+/.exec(t); return w ? named(esc(t).replace(w[0], '<b>$&</b>')) : `<b class="word">${esc(text)}</b>`; };
const numbersOf = x => {
  if (x.k === 'c') return x.o.slice().sort((a, b) => a - b);
  const [a, b, st] = x.r, n = Math.round((b - a) / st), l = Array.from({length: n + 1}, (_, i) => +(a + i * st).toFixed(2));
  if (ok(x.off)) x.off > b ? l.push(x.off) : l.unshift(x.off);
  return l;
};
const nearest = (l, v) => l.reduce((best, x, i) => Math.abs(x - v) < Math.abs(l[best] - v) ? i : best, 0);

function editTo(v) { edit.v = v; edit.sure = false; edit.result = null; drawEditor(); }

async function saveSetting() {
  const m = SET[edit.id] || {};
  if (m.care && !edit.sure) { edit.sure = true; return drawEditor(); }
  const mine = edit;
  mine.sure = false;
  mine.result = {busy: true, text: S.link.far ? 'On its way to the inverter. This can take a minute.' : 'Sending to the inverter'};
  const r = await change(mine.id, mine.v, () => edit === mine && drawEditor());
  mine.result = r && {ok: r.ok, text: answer(r)};
  if (edit !== mine) return r && toast(nameOf(mine.id) + ': ' + answer(r), r.ok);
  drawEditor();
  if (r && r.ok) { await wait(1400); if (edit === mine) closeSheet(); }
}

// Asks for the PIN when needed, sends, and reads the settings again.
async function change(id, v, started) {
  if (!(await havePin())) { S.busy = false; return null; }
  S.busy = true;
  if (started) started();
  draw();
  let r = await S.link.set(id, v);
  if (r.code === 'pin') { forgetPin(); }
  await freshSettings();
  S.busy = false;
  draw();
  return Object.assign({id}, r);
}
async function flip(id) {
  const x = setting(id), v = x.v ? 0 : 1, r = await change(id, v);
  if (r) toast(`${nameOf(id)}: ${r.ok ? (v ? 'on' : 'off') : answer(r)}`, r.ok);
}

// ---------- timers ----------

const readTimers = () => (S.settings && S.settings.timers ? S.settings.timers.split(';') : []).map(t => t.split(' ')).map(f => ({on: f[0] === '1', days: +f[1], minute: +f[2], id: f[3], v: +f[4]}));
const writeTimers = l => l.map(t => [t.on ? 1 : 0, t.days, t.minute, t.id, trim(t.v, 1)].join(' ')).join(';');
const WEEK = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const daysText = d => d === 127 ? 'every day' : d === 31 ? 'Monday to Friday' : d === 96 ? 'Saturday and Sunday' : d === 0 ? 'never' : WEEK.filter((_, i) => d >> i & 1).join(', ');
function timersPanel() {
  const l = readTimers();
  return `<section class="panel list"><div class="grouphead"><h2>Timers</h2><p>${l.length ? 'The box changes these by itself, also without internet' : 'Let the box change a setting at a time of day. For example battery in the expensive peak hours.'}</p></div>
${l.map((t, i) => `<div class="row"><button class="plain grow" data-do="timer:${i}"><b>${hhmm(t.minute)}</b><small>${esc((SET[t.id] || {}).t || nameOf(t.id))} ${esc(short(t.id, t.v))}, ${daysText(t.days)}</small></button><button class="switch" role="switch" aria-checked="${t.on}" aria-label="Timer ${hhmm(t.minute)}" data-do="timeron:${i}"><i></i></button></div>`).join('')}
<div class="pad two"><button class="btn" data-do="timer:new">${ic('plus')}New timer</button><button class="btn" data-do="peak">${ic('clock')}Peak hours</button></div></section>`;
}
let tedit = null;
function openTimer(i) {
  const l = readTimers();
  tedit = i === 'new' ? {at: -1, on: true, days: 127, minute: 1020, id: 'output', v: (setting('output') || {}).v || 0} : Object.assign({at: +i}, l[+i]);
  edit = null;
  drawTimer();
  openSheet();
}
function drawTimer() {
  const t = tedit, have = TIMED.filter(id => setting(id)), x = setting(t.id), opts = x ? (x.k === 'b' ? [1, 0] : x.o) : [];
  paint($('#sheet'), `<div class="sheethead"><h2 class="grow">${t.at < 0 ? 'New timer' : 'Timer'}</h2><button class="round" data-do="close" aria-label="Close">${ic('close')}</button></div>
<label class="field"><span>Time</span><input type="time" id="t-time" value="${pad(Math.floor(t.minute / 60))}:${pad(t.minute % 60)}"></label>
<label class="field"><span>Change</span><select id="t-id">${have.map(id => `<option value="${id}"${id === t.id ? ' selected' : ''}>${esc(nameOf(id))}</option>`).join('')}</select></label>
<label class="field"><span>To</span><select id="t-v">${opts.map(v => `<option value="${v}"${v === t.v ? ' selected' : ''}>${esc(inWords(t.id, v))}</option>`).join('')}</select></label>
<div class="field"><span>On these days</span><div class="days">${WEEK.map((d, i) => `<button data-do="tday:${i}" aria-pressed="${!!(t.days >> i & 1)}">${d}</button>`).join('')}</div></div>
${t.text ? `<div class="note bad">${ic('warn')}<div>${esc(t.text)}</div></div>` : ''}
<button class="btn main" data-do="tsave"${S.busy || !t.days ? ' disabled' : ''}>Save timer</button>${t.at >= 0 ? `<button class="btn quiet" data-do="tdrop">Delete timer</button>` : ''}`);
}
function drawPeak() {
  paint($('#sheet'), `<div class="sheethead"><h2 class="grow">Peak hours</h2><button class="round" data-do="close" aria-label="Close">${ic('close')}</button></div>
<p>In these hours the home runs on solar and battery (SBU), so you buy no expensive units. Afterwards it goes back to solar and grid (SUB), and the battery is kept for load shedding.</p>
<div class="two"><label class="field"><span>From</span><input type="time" id="p-from" value="17:00"></label><label class="field"><span>Until</span><input type="time" id="p-to" value="23:00"></label></div>
${tedit && tedit.text ? `<div class="note bad">${ic('warn')}<div>${esc(tedit.text)}</div></div>` : ''}<button class="btn main" data-do="peaksave"${S.busy ? ' disabled' : ''}>Add both timers</button>`);
}
const minutesOf = id => { const f = ($(id).value || '0:0').split(':'); return +f[0] * 60 + +f[1]; };
async function sendTimers(list, fail) {
  if (list.length > 10) return fail('There is room for 10 timers. Delete one first.');
  if (!(await havePin())) return;
  S.busy = true;
  draw();
  const r = await S.link.timers(writeTimers(list));
  if (r.code === 'pin') forgetPin();
  await freshSettings();
  S.busy = false;
  draw();
  if (!r.ok) return fail(answer(r));
  toast('Timers saved', true);
  closeSheet();
}

// ---------- the saved copy ----------

function copyPanel() {
  const s = S.settings, n = Object.keys(s.copy || {}).length;
  if (!n) return '';
  const moved = Object.keys(s.copy).filter(id => { const x = setting(id); return x && ok(x.v) && Math.abs(x.v - s.copy[id]) > .001; });
  return `<section class="panel"><h2>Saved copy</h2><p class="dim">${n} settings${s.copyAt ? ' as they were on ' + new Date(s.copyAt * 1000).toLocaleDateString('en-GB', {day: 'numeric', month: 'long', year: 'numeric'}) : ''}. ${moved.length ? moved.length + (moved.length > 1 ? ' are' : ' is') + ' different now.' : 'Nothing has changed since then.'}</p>
${moved.length ? `<ul class="moved">${moved.slice(0, 12).map(id => `<li><span>${esc(nameOf(id))}</span><b>${esc(short(id, setting(id).v))} → ${esc(short(id, s.copy[id]))}</b></li>`).join('')}${moved.length > 12 ? `<li><span>and ${moved.length - 12} more</span></li>` : ''}</ul>` : ''}
<div class="two"><button class="btn" data-do="restore"${moved.length ? '' : ' disabled'}>Put them back</button><button class="btn" data-do="keep">Save a new copy</button></div></section>`;
}
const short = (id, v) => { const w = said(id, v); return w[0] || w[1]; };
