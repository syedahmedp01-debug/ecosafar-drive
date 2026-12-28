// ---------------------------------------------------------------- page: alerts
const ALERTS = () => `<header class="title"><h1>Alerts</h1></header><div class="chips" id="chips"></div><section class="panel" id="dark" hidden><h2>Load shedding</h2><p id="darksay"></p><div class="keys" id="darkkeys"></div><div class="plot" id="darkplot"></div></section><div id="alerts"></div>`;
const KINDS = {all: 'All', grid: 'Grid', batt: 'Battery', warn: 'Warnings', set: 'Changes'};
const kindOf = c => c === 'gridOn' || c === 'gridOff' ? 'grid' : c === 'use' || c === 'full' || c === 'low' ? 'batt' : c === 'set' || c === 'timer' ? 'set' : c === 'start' || c === 'found' || c === 'nonet' ? 'other' : 'warn';
const fromTo = (a, b) => dayKey(new Date(a * 1000)) === dayKey(new Date(b * 1000)) ? `${clock(a)} to ${clock(b)}` : `${small(new Date(a * 1000))} ${clock(a)} to ${small(new Date(b * 1000))} ${clock(b)}`;

const offBefore = (e, all) => { const i = all.indexOf(e), off = all.slice(0, i).reverse().find(x => x[2] === 'gridOff' || x[2] === 'gridOn' || x[2] === 'start'); return off && off[2] === 'gridOff' && off[1] && e[1] ? off : null; };
function eventText(e, all) {  // [icon, colour, what happened, more]
  const [, t, code, text] = e, f = String(text).split(' ');
  if (code === 'gridOff') return ['plugoff', 'warn', 'The grid is off', t ? 'since ' + clock(t) : ''];
  if (code === 'gridOn') {
    const off = offBefore(e, all);
    return off ? ['plugoff', 'warn', 'No grid for ' + span((t - off[1]) / 60), clock(off[1]) + ' to ' + clock(t)] : ['grid', 'good', 'The grid came back', ''];
  }
  if (code === 'low') return ['batt', 'bad', `The battery is down to ${text} %`, ''];
  if (code === 'warn') return ['warn', 'warn', WARN[text] || named(text), ''];
  if (code === 'fault') return ['warn', 'bad', `Fault ${pad(text % 100)}: ${FAULT[text] || 'see the manual'}`, ''];
  if (code === 'lost') return ['warn', 'bad', 'The inverter stopped answering', 'Is it switched off, or is the cable loose?'];
  if (code === 'found') return ['check', 'good', 'The inverter answers again', ''];
  if (code === 'start') return ['chip', text === 'crash' || text === 'weak' ? 'warn' : '', text === 'update' ? 'The box started again with new settings or a new version' : text === 'crash' ? 'The box got stuck and started again by itself' : text === 'weak' ? 'The box started again: its supply is too weak' : 'The box was switched on', text === 'weak' ? 'Try another charger or cable.' : ''];
  if (code === 'off') return ['plugoff', f[2] === 'power' ? 'warn' : 'bad', f[2] === 'battery' ? `The battery was empty: everything off for ${span((f[1] - f[0]) / 60)}` : f[2] === 'grid' ? `No light: the box was off for ${span((f[1] - f[0]) / 60)}` : `The box had no power for ${span((f[1] - f[0]) / 60)}`, fromTo(+f[0], +f[1]) + (f[2] === 'power' ? '. Somebody pulled its plug, or the inverter was off.' : '')];
  if (code === 'nonet') return ['wifi', '', f[2] === 'grid' ? `No internet for ${span((f[1] - f[0]) / 60)}, because the router had no light` : f[2] === 'wifi' ? `The home Wi-Fi was gone for ${span((f[1] - f[0]) / 60)}` : `No internet for ${span((f[1] - f[0]) / 60)}`, fromTo(+f[0], +f[1]) + '. The readings of this time were sent afterwards.'];
  if (code === 'use') { const u = readUse(e); return u ? ['batt', u.empty ? 'bad' : '', `The battery gave ${units(u.wh)} units`, `${fromTo(u.from, u.from + u.min * 60)}, down to ${u.lowV.toFixed(1)} V${u.empty ? ', until it was empty' : ''}`] : ['batt', '', 'The battery was used', '']; }
  if (code === 'full') return ['batt', 'good', 'The battery is full', ''];
  if (code === 'units') return ['bell', +f[0] >= +f[1] ? 'bad' : 'warn', +f[0] >= +f[1] ? `Over your limit: ${f[0]} units from the grid` : `${f[0]} units from the grid, your limit is ${f[1]}`, 'Since the last reading of the meter.'];
  if (code === 'timer') return ['clock', 'bad', `A timer could not change "${nameOf(f[0])}"`, answer({code: f[2], id: f[0]})];
  if (code === 'set') {
    const who = {app: 'With the app', net: 'Through the internet', timer: 'By a timer', screen: 'On the inverter itself', copy: 'From the saved copy'}[f[0]] || '', x = SET[f[1]] || {};
    return [f[0] === 'timer' ? 'clock' : 'set', '', nameOf(f[1]), (x.act ? '' : `${short(f[1], parseFloat(f[2]))} → ${short(f[1], parseFloat(f[3]))}. `) + who];
  }
  return ['bell', '', named(code + ' ' + text), ''];
}
function drawDark(kind) {
  const k = (kind === 'all' || kind === 'grid') && think(), d = k && k.dark, on = !!d && d.days > 3;
  $('#dark').hidden = !on;
  if (!on) return;
  const next = nextDark(k), long = d.usual.map(u => span(Math.round(u[1] / 10) * 10)), same = long.every(x => x === long[0]), often = d.usual.map((u, i) => hhmm(Math.round(u[0] / 5) * 5) + (same ? '' : ` (${long[i]})`));
  paint($('#darksay'), d.day < 3 ? 'The grid was there all the time in the last two weeks.' : `${span(Math.round(d.day / 5) * 5)} a day on average.${often.length ? ` It usually goes at <b>${often.length > 1 ? often.slice(0, -1).join(', ') + ' and ' + often[often.length - 1] : often[0]}</b>${same ? `, ${often.length > 1 ? 'each time ' : ''}for about <b>${long[0]}</b>` : ''}.` : ' It has no fixed times.'}${next ? ` The next time probably ${dated(next[0]).toLowerCase() === 'today' ? 'today' : 'tomorrow'} at ${clock(Math.round(next[0] / 300) * 300)}.` : ''}`);
  darkPlot($('#darkplot'), {rows: darkDays(PAST.hours, PAST.diary, 14), label: 'When the grid was off in the last two weeks'});
  const say = r => paint($('#darkkeys'), r ? `<span class="at">${small(r[0])}, ${hourText(r[1])}</span><span><b>${r[2] == null ? 'not seen' : r[2] < .02 ? 'grid there' : span(r[2] * 60) + ' off'}</b></span>` : '<span class="at">Last two weeks</span><span><i class="darker"></i>Grid off, darker: longer</span>');
  touchPlots([$('#darkplot')], r => { S.pickedK = r; say(r); });
  const still = S.pickedK || null;
  $('#darkplot')._show(still);
  say(still);
}
function drawAlerts() {
  if (!$('#alerts')) return;
  const all = S.events || [], k = S.kind || 'all', joined = new Set(all.filter(e => e[2] === 'gridOn').map(e => offBefore(e, all)));  // shown as one line with its return
  const list = all.filter((e, i) => (k === 'all' || kindOf(e[2]) === k) && !joined.has(e) && !(e[2] === 'start' && !e[3] && all.slice(i - 3 < 0 ? 0 : i - 3, i + 4).some(x => x[2] === 'off'))).slice().reverse();  // "switched on" says nothing beside "was off"
  drawDark(k);
  paint($('#chips'), Object.keys(KINDS).map(x => `<button data-do="kind:${x}" aria-pressed="${x === k}">${KINDS[x]}</button>`).join(''));
  if (!list.length) return paint($('#alerts'), `<div class="panel empty">${S.events ? 'Nothing here yet. Load shedding, warnings and changes of settings are written down as they happen.' : 'Loading'}</div>`);
  let day = '', html = '';
  for (const e of list) {
    const d = e[1] ? new Date(e[1] * 1000) : null, name = d ? dayName(new Date(d.getFullYear(), d.getMonth(), d.getDate())) : 'Before the clock was set';
    if (name !== day) {
      const same = d ? list.filter(x => x[2] === 'gridOn' && x[1] && dayKey(new Date(x[1] * 1000)) === dayKey(d) && offBefore(x, all)) : [], min = same.reduce((a, x) => a + (x[1] - offBefore(x, all)[1]) / 60, 0);
      html += (day ? '</section>' : '') + `<section class="panel list"><div class="grouphead"><h2>${name}</h2>${same.length > 1 ? `<p>${same.length} times without grid, ${span(min)} together</p>` : ''}</div>`;
      day = name;
    }
    const [icon, cls, what, more] = eventText(e, all);
    html += `<div class="row ev"><span class="badge ${cls}">${ic(icon)}</span><span class="grow"><b>${esc(what)}</b>${more ? `<small>${esc(more)}</small>` : ''}</span><time>${d ? clock(e[1]) : ''}</time></div>`;
  }
  paint($('#alerts'), html + '</section>');
}
