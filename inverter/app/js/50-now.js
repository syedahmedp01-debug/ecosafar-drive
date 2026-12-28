// ---------------------------------------------------------------- page: now
const fig = (id, name) => `<div class="fig ${id}"${id === 'solar' ? ' data-do="tab:sun"' : id === 'batt' ? ' data-do="tab:batt"' : ''}><span>${name}</span><b id="v-${id}">–</b><small id="u-${id}"></small></div>`;
const NOW = () => `<div class="hero" id="hero">${SCENE}
<header class="top"><button class="who" data-do="boxes"><span id="name"></span></button><span class="pill" id="pill"></span></header>
${fig('solar', 'Solar')}${fig('grid', 'Grid')}${fig('batt', 'Battery')}${fig('home', 'Home')}</div>
<div class="body"><div id="ask"></div><p class="story" id="story"></p><div id="warns"></div><div class="cols"><section id="quick"></section><section id="todaybox"></section><section id="sunbox"></section><section id="battbox"></section><section id="readings"></section></div></div>`;

function pillOf() {
  const s = S.state, l = S.link;
  if (l.kind === 'demo') return ['demo', 'Demo'];
  if (!s && !S.bad) return ['', 'Connecting'];
  if (S.bad > 2 || !s) return ['bad', l.far ? 'No internet' : 'No answer'];
  if (!s.linked) return ['bad', s.ever ? 'Inverter silent' : 'Searching'];
  const a = readingAge();
  if (isOld()) return ['warn', ago(a) + ' old'];
  return l.far ? ['good', a > 90 ? ago(a) + ' ago' : 'Internet'] : ['good', 'Live'];
}

function story() {
  const s = S.state, l = live();
  if (!l) return '';
  if (isOld()) return `This was ${ago(readingAge())} ago. ${S.bad > 2 ? 'Waiting for ' + (S.link.far ? 'the internet.' : 'the box.') : s.linked ? '' : 'The inverter does not answer the box.'}`;
  if (s.mode === 'F') return 'The inverter has stopped.';
  const load = l.loadW || 0, solar = l.solarW || 0, batt = l.battW || 0, grid = l.gridW || 0, gridOn = l.gridV > 90;
  const by = [];
  if (solar > 40) by.push('Solar');
  if (batt < -40) by.push(by.length ? 'the battery' : 'The battery');
  if (grid > 40) by.push(by.length ? 'the grid' : 'The grid');
  const and = a => a.length < 3 ? a.join(' and ') : a.slice(0, -1).join(', ') + ' and ' + a[a.length - 1];
  let t = by.length ? and(by) + (by.length > 1 ? ' run' : ' runs') + ' the home' : gridOn && s.mode !== 'B' ? 'The grid line runs the home' : 'The home uses almost nothing';
  if (batt > 40) t += by.length > 1 ? ' and charge the battery' : ' and charges the battery';
  t += '.';
  if (grid < -40) t += ` ${watt(-grid)} goes to the grid.`;
  if (!gridOn) t += ' The grid is off.';
  const k = think(), n = batt < -40 && k && k.z && tonight(k);
  if (n) {
    const x = n.grid && n.grid.t ? n.grid : n.out;
    if (x.t && x.t < nowS() + 43200) t += x === n.grid ? ` At about ${around(x.t)} the grid takes over.` : x.t < nowS() + 900 ? ' The battery is almost empty.' : ` The battery lasts until about ${around(x.t)}.`;
  }
  return t;
}

// the two cards that open pages of their own
const cells = list => `<div class="four">${list.map(([n, v, c]) => `<div><span>${c ? `<i style="background:var(--${c})"></i>` : ''}${n}</span><b>${v}</b></div>`).join('')}</div>`;
function sunCard(k) {
  const head = `<button class="head" data-do="tab:sun"><h2>Sunshine</h2>${ic('next')}</button>`;
  if (PAST.old === 'box' && home('lat') == null) return '';
  if (home('lat') == null) return `<div class="panel">${head}<p>How much sun comes tomorrow? Choose your town, then the app tells it, and the best hours for heavy loads.</p><button class="btn" data-do="prefs">Choose the town</button></div>`;
  const a = k && sunDay(k, today()), b = k && sunDay(k, addDays(today(), 1));
  if (!a || !b) return '';
  const over = a.left < 100, d = over ? addDays(today(), 1) : today(), best = bestHours(k, d) || (!over && bestHours(k, addDays(today(), 1))), sky = skyText(k), u = k.dust, name = best && dated(best.from) === 'Today' ? 'today' : 'tomorrow';
  const say = sky && sky.cls !== 'good' ? `<b>${esc(sky.what)}.</b> ${esc(sky.more)}` : u && u.loss >= .12 ? `<b>The panels are probably dirty:</b> ${Math.round(100 * u.loss)} % less than at their best.` : '';
  return `<div class="panel">${head}${cells([[over ? 'Today' : 'Still to come today', over ? kwh((S.state.today || [])[1]) : units(a.left * .85, a.left * 1.15) + ' units', 'solar'], ['Tomorrow', units(b.low, b.high) + ' units', 'solar']])}
<p class="under">${best ? `Best time for heavy loads: <b>${name === 'today' ? '' : 'tomorrow '}${stretch(best)}</b>.` : `Tomorrow: ${skyWords(b).toLowerCase()}.`}${say ? ' ' + say : ''}</p></div>`;
}
function battCard(k) {
  const l = live(), t = S.state.today, need = PAST.old, n = k && k.z && tonight(k), h = k && k.health, ah = home('ah'), b = S.state.battery || {}, head = `<button class="head" data-do="tab:batt"><h2>Battery</h2>${ic('next')}</button>`;
  if (need || !k || !l) return '';
  const days = b.full ? (nowS() - b.full) / 86400 : null, dark = nextDark(k);
  return `<div class="panel">${head}${cells([['If the grid goes now', !n ? 'not known yet' : n.out.t == null ? 'over a day' : 'until ' + around(n.out.t), 'batt'], ['Health', h ? (ah ? Math.min(100, Math.round(100 * h[0] / ah)) + ' %' : Math.round(h[0]) + ' Ah') : 'not known yet', '']].concat(t && t[8] > 0 ? [['Given today', kwh(t[4])], ['Taken in today', kwh(t[3])]] : []))}
<p class="under">${days > 7 ? `<b>Not full for ${Math.round(days)} days.</b> That makes a lead-acid battery weak.` : dark && l.gridV > 90 ? `The grid usually goes at about ${clock(dark[0])}, for ${span(Math.round(dark[1] / 10) * 10)}.` : ''}</p></div>`;
}

function drawNow() {
  const s = S.state, l = live(), hero = $('#hero');
  if (!hero) return;
  dressScene(hero, s, window.sceneTime);
  paint($('#ask'), !urdu && store.get('lang') == null ? `<div class="panel"><p lang="ur" dir="rtl">یہ ایپ اب اردو میں بھی ہے۔</p><div class="two"><button class="btn" data-do="lang:ur">اردو</button><button class="btn" data-do="lang:en">English</button></div></div>` : '');
  if (s) paint($('#name'), esc(boxName(s.name)) + (S.boxes && S.boxes.length > 1 ? ic('next') : ''));
  const p = pillOf();
  paint($('#pill'), `<i></i>${esc(p[1])}`);
  $('#pill').className = 'pill ' + p[0];
  if (!s) return paint($('#story'), S.bad ? esc(S.link.far ? ANSWER.noserver : ANSWER.nobox) : '');
  if (l) {
    const g = l.gridV > 90, off = (S.events || []).slice().reverse().find(e => e[2] === 'gridOff' || e[2] === 'gridOn');
    paint($('#v-solar'), watt(l.solarW));
    paint($('#u-solar'), l.solarW > 0 ? (l.pv || []).filter(x => x[0] > 20).map(x => Math.round(x[0]) + ' V').join(' and ') : 'no sun');
    paint($('#v-grid'), !g ? 'Off' : Math.abs(l.gridW) > 25 ? (l.gridSure ? '' : '≈ ') + watt(Math.abs(l.gridW)) : 'On');
    paint($('#u-grid'), !g ? (off && off[2] === 'gridOff' && off[1] ? 'since ' + clock(off[1]) : 'no supply') : (l.gridW > 25 ? 'buying, ' : l.gridW < -25 ? 'selling, ' : 'not used, ') + Math.round(l.gridV) + ' V');
    paint($('#v-batt'), ok(l.soc) ? Math.round(l.soc) + ' %' : ok(l.battV) ? l.battV.toFixed(1) + ' V' : '–');
    paint($('#u-batt'), l.battW > 25 ? 'charging ' + watt(l.battW) : l.battW < -25 ? 'giving ' + watt(-l.battW) : 'resting');
    paint($('#v-home'), watt(l.loadW));
    paint($('#u-home'), ok(l.loadPct) ? Math.round(l.loadPct) + ' % load' : '');
  }
  hero.classList.toggle('old', isOld());
  paint($('#story'), esc(story()));
  const w = [];
  if (s.linked && s.fault) w.push(`Fault ${pad(s.fault % 100)}: ${FAULT[s.fault] || 'see the manual'}`);
  if (s.linked) for (const c of s.warn || []) if (!(s.fault && c === 'inverterFault')) w.push(WARN[c] || named(c));
  paint($('#warns'), w.length ? `<div class="note bad">${ic('warn')}<div>${w.map(esc).join('<br>')}</div></div>` : '');

  const pick = id => { const x = setting(id); return x ? `<button class="row" data-do="open:${id}"><span class="grow"><small>${id === 'output' ? 'The home runs on' : 'The battery charges from'}</small><b>${esc(said(id, x.v)[1])}</b></span><code>${esc(said(id, x.v)[0])}</code>${ic('next')}</button>` : ''; };
  const sec = setting('second');
  paint($('#quick'), S.settings && S.settings.list.length ? `<div class="panel list">${l ? `<button class="row" data-do="run"><span class="badge good">${ic('play')}</span><span class="grow"><b>Can I run it now?</b><small>Iron, pump, AC: on the sun, or better later</small></span>${ic('next')}</button>` : ''}${pick('output')}${pick('charger')}${sec ? toggleRow(sec, 'Second output', ok(l && l.secondA) && sec.v ? l.secondA.toFixed(1) + ' A' : 'L2, for heavy loads') : ''}</div>` : '');

  const t = s.today;
  if (t && t[8] > 0) {
    const saved = Math.max(0, t[1] - t[6]) / 1000 * (home('price') || 0), sum = t[1] + t[5];
    paint($('#todaybox'), `<div class="panel"><button class="head" data-do="tab:energy"><h2>Today</h2>${ic('next')}</button>
${cells([['Solar made', kwh(t[1]), 'solar'], ['Home used', kwh(t[2]), 'home'], ['From the grid', (l && !l.gridSure && t[5] > 0 ? '≈ ' : '') + kwh(t[5]), 'grid'], ['Grid was off', span(Math.max(0, t[8] - t[7])), '']])}
${sum > 100 ? `<div class="share" role="img" aria-label="Solar ${Math.round(t[1] / sum * 100)} percent, grid ${Math.round(t[5] / sum * 100)} percent">${t[1] > 0 ? `<i style="flex:${t[1]};background:var(--solar)"></i>` : ''}${t[5] > 0 ? `<i style="flex:${t[5]};background:var(--grid)"></i>` : ''}</div>` : ''}
<p class="dim">${sum > 100 ? Math.round(t[1] / sum * 100) + ' % of today\'s energy came from the sun. ' : ''}${saved >= 1 ? 'Saved about ' + rupees(saved) + '.' : ''}</p></div>`);
  } else paint($('#todaybox'), '');

  const k = S.state.ever ? think() : null;
  paint($('#sunbox'), k ? sunCard(k) : '');
  paint($('#battbox'), k ? battCard(k) : '');

  if (l) {
    const r = [['Grid', `${l.gridV.toFixed(0)} V, ${l.gridHz.toFixed(1)} Hz`], ['Output', `${l.outV.toFixed(0)} V, ${l.outHz.toFixed(1)} Hz`], ['Load', `${Math.round(l.loadVA)} VA`], ['Battery', `${l.battV.toFixed(1)} V, ${l.battA > 0 ? '+' : ''}${trim(l.battA, 1)} A`]];
    (l.pv || []).forEach((x, i) => r.push([l.pv.length > 1 ? 'Solar ' + (i + 1) : 'Solar', `${x[0].toFixed(0)} V, ${watt(x[1])}`]));
    r.push(['Inverter', Math.round(l.temp) + ' °C, ' + (MODE[s.mode] || '')]);
    paint($('#readings'), `<div class="panel"><h2>Readings</h2><dl>${r.map(([k, v]) => `<div><dt>${k}</dt><dd>${esc(v)}</dd></div>`).join('')}</dl></div>`);
  }
}

// a switch in a list
const toggleRow = (x, name, sub) => {
  const care = SET[x.id] && SET[x.id].care;
  return `<div class="row"><span class="grow"><b>${esc(name)}</b>${sub ? `<small>${esc(sub)}</small>` : ''}</span><button class="switch" role="switch" aria-checked="${x.v === 1}" aria-label="${esc(name)}" data-do="${care ? 'open:' + x.id : 'flip:' + x.id}"${S.busy ? ' disabled' : ''}><i></i></button></div>`;
};
