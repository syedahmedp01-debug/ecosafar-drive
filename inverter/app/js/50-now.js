// ---------------------------------------------------------------- page: now
const fig = (id, name) => `<div class="fig ${id}"><span>${name}</span><b id="v-${id}">–</b><small id="u-${id}"></small></div>`;
const NOW = () => `<div class="hero" id="hero">${SCENE}
<header class="top"><button class="who" data-do="boxes"><span id="name"></span></button><span class="pill" id="pill"></span></header>
${fig('solar', 'Solar')}${fig('grid', 'Grid')}${fig('batt', 'Battery')}${fig('home', 'Home')}</div>
<div class="body"><p class="story" id="story"></p><div id="warns"></div><div class="cols"><section id="quick"></section><section id="todaybox"></section><section id="readings"></section></div></div>`;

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
  const full = P.ah * nominal() * (nominal() === 48 ? 1.066 : 1);
  if (full && ok(l.soc)) {
    if (batt < -40) { const min = full * Math.max(0, l.soc - 10) / 100 / -batt * 60; if (min < 2880) t += ` The battery lasts about ${span(min > 90 ? Math.round(min / 10) * 10 : min)} at this use.`; }
    if (batt > 40 && l.soc < 98) { const min = full * (100 - l.soc) / 100 / batt * 63; if (min < 1440) t += ` Full in about ${span(min > 90 ? Math.round(min / 10) * 10 : min)}.`; }
  }
  return t;
}

function drawNow() {
  const s = S.state, l = live(), hero = $('#hero');
  if (!hero) return;
  dressScene(hero, s, window.sceneTime);
  if (s) paint($('#name'), esc(s.name || 'My inverter') + (S.boxes && S.boxes.length > 1 ? ic('next') : ''));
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
  if (s.linked) for (const c of s.warn || []) if (!(s.fault && c === 'inverterFault')) w.push(WARN[c] || c);
  paint($('#warns'), w.length ? `<div class="note bad">${ic('warn')}<div>${w.map(esc).join('<br>')}</div></div>` : '');

  const pick = id => { const x = setting(id); return x ? `<button class="row" data-do="open:${id}"><span class="grow"><small>${id === 'output' ? 'The home runs on' : 'The battery charges from'}</small><b>${esc(said(id, x.v)[1])}</b></span><code>${esc(said(id, x.v)[0])}</code>${ic('next')}</button>` : ''; };
  const sec = setting('second');
  paint($('#quick'), S.settings && S.settings.list.length ? `<div class="panel list">${pick('output')}${pick('charger')}${sec ? toggleRow(sec, 'Second output', ok(l && l.secondA) && sec.v ? l.secondA.toFixed(1) + ' A' : 'L2, for heavy loads') : ''}</div>` : '');

  const t = s.today;
  if (t && t[8] > 0) {
    const saved = Math.max(0, t[1] - t[6]) / 1000 * P.price, sum = t[1] + t[5], cell = (n, v, c) => `<div><span>${c ? `<i style="background:var(--${c})"></i>` : ''}${n}</span><b>${v}</b></div>`;
    paint($('#todaybox'), `<div class="panel"><button class="head" data-do="tab:energy"><h2>Today</h2>${ic('next')}</button>
<div class="four">${cell('Solar made', kwh(t[1]), 'solar')}${cell('Home used', kwh(t[2]), 'home')}${cell('From the grid', (l && !l.gridSure && t[5] > 0 ? '≈ ' : '') + kwh(t[5]), 'grid')}${cell('Grid was off', span(Math.max(0, t[8] - t[7])), '')}</div>
${sum > 100 ? `<div class="share" role="img" aria-label="Solar ${Math.round(t[1] / sum * 100)} percent, grid ${Math.round(t[5] / sum * 100)} percent">${t[1] > 0 ? `<i style="flex:${t[1]};background:var(--solar)"></i>` : ''}${t[5] > 0 ? `<i style="flex:${t[5]};background:var(--grid)"></i>` : ''}</div>` : ''}
<p class="dim">${sum > 100 ? Math.round(t[1] / sum * 100) + ' % of today\'s energy came from the sun. ' : ''}${saved >= 1 ? 'Saved about ' + rupees(saved) + '.' : ''}</p></div>`);
  } else paint($('#todaybox'), '');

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
