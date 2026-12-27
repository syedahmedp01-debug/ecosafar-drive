// ---------------------------------------------------------------- page: alerts
const ALERTS = () => `<header class="title"><h1>Alerts</h1></header><div class="chips" id="chips"></div><div id="alerts"></div>`;
const KINDS = {all: 'All', grid: 'Grid', warn: 'Warnings', set: 'Changes'};
const kindOf = c => c === 'gridOn' || c === 'gridOff' ? 'grid' : c === 'set' || c === 'timer' ? 'set' : c === 'start' || c === 'found' ? 'other' : 'warn';

const offBefore = (e, all) => { const i = all.indexOf(e), off = all.slice(0, i).reverse().find(x => x[2] === 'gridOff' || x[2] === 'gridOn' || x[2] === 'start'); return off && off[2] === 'gridOff' && off[1] && e[1] ? off : null; };
function eventText(e, all) {  // [icon, colour, what happened, more]
  const [, t, code, text] = e, f = String(text).split(' ');
  if (code === 'gridOff') return ['plugoff', 'warn', 'The grid is off', t ? 'since ' + clock(t) : ''];
  if (code === 'gridOn') {
    const off = offBefore(e, all);
    return off ? ['plugoff', 'warn', 'No grid for ' + span((t - off[1]) / 60), clock(off[1]) + ' to ' + clock(t)] : ['grid', 'good', 'The grid came back', ''];
  }
  if (code === 'low') return ['batt', 'bad', `The battery is down to ${text} %`, ''];
  if (code === 'warn') return ['warn', 'warn', WARN[text] || text, ''];
  if (code === 'fault') return ['warn', 'bad', `Fault ${pad(text % 100)}: ${FAULT[text] || 'see the manual'}`, ''];
  if (code === 'lost') return ['warn', 'bad', 'The inverter stopped answering', 'Is it switched off, or is the cable loose?'];
  if (code === 'found') return ['check', 'good', 'The inverter answers again', ''];
  if (code === 'start') return ['chip', '', 'The box was switched on', ''];
  if (code === 'timer') return ['clock', 'bad', `A timer could not change "${nameOf(f[0])}"`, answer({code: f[2], id: f[0]})];
  if (code === 'set') {
    const who = {app: 'With the app', net: 'Through the internet', timer: 'By a timer', screen: 'On the inverter itself', copy: 'From the saved copy'}[f[0]] || '', x = SET[f[1]] || {};
    return [f[0] === 'timer' ? 'clock' : 'set', '', nameOf(f[1]), (x.act ? '' : `${short(f[1], parseFloat(f[2]))} → ${short(f[1], parseFloat(f[3]))}. `) + who];
  }
  return ['bell', '', code + ' ' + text, ''];
}
function drawAlerts() {
  if (!$('#alerts')) return;
  const all = S.events || [], k = S.kind || 'all', joined = new Set(all.filter(e => e[2] === 'gridOn').map(e => offBefore(e, all)));  // shown as one line with its return
  const list = all.filter(e => (k === 'all' || kindOf(e[2]) === k) && !joined.has(e)).slice().reverse();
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
