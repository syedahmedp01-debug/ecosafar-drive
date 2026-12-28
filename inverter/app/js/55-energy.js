// ---------------------------------------------------------------- page: energy
const ENERGY = () => `<header class="title"><h1>Energy</h1><div class="seg" role="group" aria-label="Time span"><button data-do="span:day">Day</button><button data-do="span:month">Month</button></div></header>
<div class="stepper"><button class="round" data-do="step:-1" aria-label="Earlier">${ic('back')}</button><b id="when"></b><button class="round" data-do="step:1" aria-label="Later">${ic('next')}</button></div>
<div class="cols"><section class="panel" id="plots"><div class="keys" id="keys"></div><div class="plot" id="p1"></div><div id="socbox"><div class="keys" id="keys2"></div><div class="plot" id="p2"></div></div><p class="dim" id="empty"></p><button class="link" data-do="table" id="tablebtn"></button><div id="table"></div></section><section id="sums"></section></div>`;

const DAYCOLS = [[1, 'Solar', 'solar'], [2, 'Home', 'home'], [4, 'Grid', 'grid']];
const spansOff = rows => {  // when there was no grid
  const out = [];
  for (const r of rows) {
    if (r[6] >= 5) continue;
    const from = r[6] ? r[0] + 60 * r[6] : r[0], last = out[out.length - 1];
    if (last && r[0] - last[1] < 60) last[1] = r[0] + 300; else out.push([from, r[0] + 300]);
  }
  return out;
};
const rowsOf = d => { const a = d.getTime() / 1000; return S.log.filter(r => r[0] >= a && r[0] < a + 86400); };
const totalOf = d => S.days.find(x => x[0] === dayKey(d)) || (S.state && S.state.today && S.state.today[0] === dayKey(d) ? S.state.today : null);

function drawKeys(r) {
  const grid = r ? (r[6] === 0 ? 'Grid off' : watt(r[4])) : '';
  paint($('#keys'), `<span class="at">${r ? clock(r[0]) : 'Power'}</span>` + DAYCOLS.map(([i, n, c]) => `<span><i style="background:var(--${c})"></i>${n}${r ? ` <b>${i === 4 ? grid : watt(r[i])}</b>` : ''}</span>`).join(''));
  paint($('#keys2'), `<span class="at">${r ? clock(r[0]) : 'Battery'}</span><span><i style="background:var(--batt)"></i>${r ? `<b>${r[5]} %</b> ${r[7]} V, ${r[3] > 25 ? 'charging ' + watt(r[3]) : r[3] < -25 ? 'giving ' + watt(-r[3]) : 'resting'}` : 'Level'}</span>`);
}

function drawEnergy() {
  if (!$('#plots')) return;
  document.querySelectorAll('.seg button').forEach(b => b.setAttribute('aria-pressed', b.dataset.do === 'span:' + S.span));
  const month = S.span === 'month', d = month ? S.month : S.day, later = month ? new Date(d.getFullYear(), d.getMonth() + 1, 1) : addDays(d, 1);
  paint($('#when'), esc(month ? d.toLocaleDateString('en-GB', {month: 'long', year: 'numeric'}) : dayName(d)));
  $('[data-do="step:1"]').disabled = later > new Date();
  let sum, note = '';
  if (!month) {
    const rows = rowsOf(d), from = d.getTime() / 1000;
    sum = totalOf(d);
    $('#p1').hidden = $('#keys').hidden = $('#socbox').hidden = !rows.length;
    if (rows.length) {
      const low = S.state && S.state.low;
      dayPlot($('#p1'), {rows, from, height: 210, left: 34, bands: spansOff(rows), lines: DAYCOLS.map(([at, name, c]) => ({at, name, color: `var(--${c})`, fill: at === 1})), tick: v => trim(v / 1000, 2), label: 'Solar, home and grid power over the day in kilowatt'});
      dayPlot($('#p2'), {rows, from, height: 130, left: 34, top: 100, steps: [0, 50, 100], bands: spansOff(rows), lines: [{at: 5, name: 'Battery', color: 'var(--batt)', fill: true}], mark: low ? [low, 'Alert below ' + low + ' %', Math.abs(rows[0][5] - low) > Math.abs(rows[rows.length - 1][5] - low) && rows[rows.length - 1][0] - from > 60000] : null, tick: v => v, label: 'Battery level over the day in percent'});
      touchPlots([$('#p1'), $('#p2')], r => { S.picked = r; drawKeys(r); });
      const still = S.picked && rows.find(r => r[0] === S.picked[0]) || null;  // the finger may still be on the chart
      [$('#p1'), $('#p2')].forEach(b => b._show(still));
      drawKeys(still);
      note = spansOff(rows).length ? 'Shaded: no grid. ' : '';
    }
    note = rows.length ? note + 'Power in kW. Touch the chart to read a moment.' : S.loading ? 'Loading' : sum ? 'The curve of this day is not kept here, only its totals.' : 'Nothing was recorded on this day.';
    paint($('#table'), S.table && rows.length ? `<div class="wide"><table><thead><tr><th>Time</th><th>Solar</th><th>Home</th><th>Grid</th><th>Battery</th></tr></thead><tbody>${rows.filter((r, i) => i % 6 === 0).map(r => `<tr><td>${clock(r[0])}</td><td>${watt(r[1])}</td><td>${watt(r[2])}</td><td>${r[6] ? watt(r[4]) : 'off'}</td><td>${r[5]} %</td></tr>`).join('')}</tbody></table></div>` : '');
  } else {
    const key = d.getFullYear() * 100 + d.getMonth() + 1, days = S.days.filter(x => Math.floor(x[0] / 100) === key), n = new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate();
    const t = S.state && S.state.today;
    if (t && Math.floor(t[0] / 100) === key && !days.some(x => x[0] === t[0])) days.push(t);
    $('#socbox').hidden = true;
    $('#p1').hidden = $('#keys').hidden = !days.length;
    if (days.length) {
      monthPlot($('#p1'), days, n);
      $('#p1')._pick = null;
      paint($('#keys'), `<span class="at">kWh a day</span><span><i style="background:var(--solar)"></i>Solar</span><span><i style="background:var(--home)"></i>Home</span>`);
      sum = days.reduce((a, x) => a.map((v, i) => i === 0 ? 0 : i === 9 || i === 10 || i === 12 ? Math.max(v, x[i]) : i === 11 ? Math.min(v, x[i]) : v + x[i]), days[0].map((v, i) => i === 11 ? 100 : 0));
    }
    note = days.length ? 'Tap a day to open it.' : S.loading ? 'Loading' : 'Nothing was recorded in this month.';
    paint($('#table'), S.table && days.length ? `<div class="wide"><table><thead><tr><th>Day</th><th>Solar</th><th>Home</th><th>Grid</th><th>Grid off</th></tr></thead><tbody>${days.slice().sort((a, b) => a[0] - b[0]).map(x => `<tr><td>${dayOf(x[0]).toLocaleDateString('en-GB', {day: 'numeric', month: 'short'})}</td><td>${kwh(x[1])}</td><td>${kwh(x[2])}</td><td>${kwh(x[5])}</td><td>${span(Math.max(0, x[8] - x[7]))}</td></tr>`).join('')}</tbody></table></div>` : '');
  }
  paint($('#empty'), esc(note));
  $('#tablebtn').hidden = $('#p1').hidden;
  paint($('#tablebtn'), S.table ? 'Hide the table' : 'Show as a table');
  paint($('#sums'), sum ? sumsPanel(sum, month) : '');
}

function sumsPanel(t, month) {
  const solarUsed = Math.max(0, t[1] - t[6]), row = (n, v, c, sub) => `<div class="sum"><i${c ? ` style="background:var(--${c})"` : ''}></i><span>${n}${sub ? `<small>${sub}</small>` : ''}</span><b>${v}</b></div>`;
  return `<div class="panel"><h2>${month ? 'The month' : 'The day'}</h2>${row('Solar made', kwh(t[1]), 'solar', t[9] ? 'highest ' + watt(t[9]) : '')}${row('Home used', kwh(t[2]), 'home', t[10] ? 'highest ' + watt(t[10]) : '')}${row('From the grid', kwh(t[5]), 'grid', 'worked out from the other powers')}${t[6] > 50 ? row('To the grid', kwh(t[6]), 'grid') : ''}${row('Into the battery', kwh(t[3]), 'batt')}${row('Out of the battery', kwh(t[4]), 'batt', !month && t[12] ? `between ${t[11]} and ${t[12]} %` : '')}${row('Without grid', span(Math.max(0, t[8] - t[7])), '', t[8] < (month ? 600 : 1380) ? 'watched for ' + span(t[8]) : '')}
<p class="dim">Solar saved about <b>${rupees(solarUsed / 1000 * P.price)}</b> at Rs ${esc(P.price)} a unit.</p><button class="link" data-do="prefs">Change the price</button></div>`;
}

async function loadHistory(force) {
  const need = S.span === 'month' ? S.month : S.day, l = S.link, stamp = need.getTime();
  const fresh = S.span === 'day' && +S.day === +today() && !rowsOf(S.day).length ? 15000 : 240000;  // the first readings may still be on their way
  if (S.loading || (!force && S.historyFor === stamp + S.span && Date.now() - S.historyAt < fresh)) return;
  S.loading = true;
  drawEnergy();
  try {
    const end = S.span === 'month' ? new Date(need.getFullYear(), need.getMonth() + 1, 1) : addDays(need, 1);
    const h = await l.history(stamp / 1000, end.getTime() / 1000, S.span);
    if (S.link !== l) return;
    S.days = l.far ? S.days.filter(x => !h.days.some(y => y[0] === x[0])).concat(h.days) : h.days;
    if (S.span === 'day' || !l.far) S.log = h.log;
    S.historyFor = stamp + S.span;
    S.historyAt = Date.now();
  } catch (e) { S.historyFor = ''; } finally { S.loading = false; drawEnergy(); }
}
