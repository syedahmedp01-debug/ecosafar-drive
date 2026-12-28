// ---------------------------------------------------------------- "Can I run it now?"
const LOADS = [['Iron', 1000, 30], ['Water pump', 1000, 30], ['Washing machine', 500, 60], ['AC, 1 ton', 1100, 120], ['AC, 1.5 ton', 1600, 120], ['Microwave', 1300, 15], ['Electric kettle', 2000, 10], ['Electric heater', 2000, 60]];
// [kind, short answer, what it costs or changes]
function canRun(k, w, min) {
  const l = live(), rated = (S.state.inverter || {}).ratedW, total = l.loadW + w, price = home('price') || 0, now = nowS(), bill = wh => `${units(wh)} units from the grid${price ? ', ' + rupees(wh / 1000 * price) : ''}`;
  if (rated && total > rated * .93) return ['bad', 'No, too much at once', `with what is on now ${watt(total)}, the inverter carries ${watt(rated)}`];
  const sky = k && skyNow(k), could = Math.max(l.solarW, sky ? sky.could : 0), spare = Math.max(0, could - l.loadW), rest = Math.max(0, w - spare), grid = l.gridV > 90, first = (setting('output') || {}).v, wh = rest * min / 60;
  if (grid && first === 0) return ['warn', 'Yes, on the grid', bill(w * min / 60)];
  if (rest < .15 * w) return ['good', 'Yes, on the sun', ''];
  if (grid && first !== 2) return ['warn', spare > .3 * w ? 'Yes, partly on the grid' : 'Yes, on the grid', bill(wh)];
  const n = k && k.z && tonight(k);
  if (!n) return ['warn', 'Yes, on the battery', `it has to give ${units(wh)} units`];
  const m = tonight(k, x => x < min * 60 ? w : 0), a = n.grid || n.out, z = m.grid || m.out, same = z.t === a.t, than = !same && a.t && a.t - z.t > 900 ? ` instead of ${around(a.t)}` : '';
  if (!m.grid && z.t != null && z.t < now + min * 60) return ['bad', 'No, the battery would not hold', `it would be empty at about ${clock(z.t)}`];
  if (same) return ['warn', 'Yes, on the battery', `it has to give ${units(wh)} units`];
  return ['warn', 'Yes, on the battery', m.grid ? `the grid then takes over at about ${around(z.t)}${than}` : `it then lasts until about ${around(z.t)}${than}`];
}
let runs = null;
function openRun() {
  edit = tedit = formed = null;
  runs = store.get('own', {w: 1500, min: 30});
  const f = $('#sheet');
  f._html = '';
  paint(f, `<div class="sheethead"><h2 class="grow">Can I run it now?</h2><button class="round" data-do="close" aria-label="Close">${ic('close')}</button></div><p id="r-now"></p><div id="r-list" class="list verdicts"></div>
<div class="two"><label class="field"><span>Something else, watt</span><input id="r-w" type="number" inputmode="numeric" value="${runs.w}"></label><label class="field"><span>For minutes</span><input id="r-min" type="number" inputmode="numeric" value="${runs.min}"></label></div><div id="r-own"></div>`);
  drawRun();
  openSheet();
}
function drawRun() {
  if (!runs || !$('#r-list')) return;
  const l = live(), k = think(), all = [], row = (n, w, min) => { const [cls, word, why] = canRun(k, w, min); all.push(cls); return `<div class="row ev"><span class="badge ${cls}">${ic(cls === 'good' ? 'check' : cls === 'bad' ? 'close' : 'clock')}</span><span class="grow"><b>${esc(n)}: ${esc(word)}</b><small>${watt(w)} for ${span(min)}${why ? ': ' + esc(why) : ''}</small></span></div>`; };
  if (!l || isOld()) { paint($('#r-now'), 'There is no fresh reading from the inverter.'); paint($('#r-list'), ''); return paint($('#r-own'), ''); }
  const w = Math.max(0, Math.min(15000, runs.w || 0)), min = Math.max(1, Math.min(1440, runs.min || 1)), dark = k && nextDark(k), grid = l.gridV > 90;
  paint($('#r-list'), LOADS.map(x => row(...x)).join(''));
  paint($('#r-own'), w ? `<div class="list verdicts">${row('This', w, min)}</div>` : '');
  const b = k && k.sun && all.some(c => c !== 'good') && [0, 1].map(i => bestHours(k, addDays(today(), i))).find(x => x && x.to > nowS() + 1800);
  paint($('#r-now'), `The home uses ${watt(l.loadW)}, the sun gives ${watt(l.solarW)}, the grid is ${grid ? 'there' : 'off'}.${all.includes('good') && l.battW > 100 && !l.held ? ' What runs on the sun makes the battery charge slower.' : ''}${dark && dark[0] < nowS() + 3 * HOUR && grid ? ` The grid usually goes at about ${clock(dark[0])}.` : ''}${b ? ` <b>The most sun to spare: ${b.from < nowS() + 1800 ? 'now until ' + clock(b.to) : (dated(b.from) === 'Today' ? 'today ' : 'tomorrow ') + stretch(b)}.</b>` : ''}`);
}
