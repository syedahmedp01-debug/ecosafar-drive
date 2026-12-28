// ---------------------------------------------------------------- page: battery
const backHead = name => `<header class="title"><button class="round" data-do="tab:now" aria-label="Back">${ic('back')}</button><h1 class="grow">${name}</h1></header>`;
const BATT = () => `${backHead('Battery')}<div id="b-need"></div><div class="cols"><section class="panel" id="b-size"></section>
<section class="panel" id="b-night"><div id="b-until"></div><div class="keys" id="b-keys"></div><div class="plot" id="b-plot"></div></section>
<section class="panel" id="b-days"><h2>Units a day</h2><p id="b-mean"></p><div class="keys" id="b-dkeys"></div><div class="plot" id="b-dplot"></div></section>
<section class="panel list" id="b-care"></section><section class="panel" id="b-more"></section></div>`;

const around = t => clock(Math.round(t / 600) * 600);
const dated = t => dayName(new Date(new Date(t * 1000).setHours(0, 0, 0, 0)));
const small = d => d.toLocaleDateString('en-GB', {day: 'numeric', month: 'short'});
const tip = (cls, text, act) => `<div class="note ${cls}">${ic(cls === 'good' ? 'check' : cls ? 'warn' : 'bell')}<div>${text}${act || ''}</div></div>`;
// What stands in the way of the two pages, or ''
function needs() {
  if (PAST.old === 'box' && S.state && S.state.id) return tip('warn', `The box has version ${esc(named(S.state.fw || '?'))}. It remembers the days and counts the battery from version 3.0 on.${S.link.far ? ' Update it at home, under More.' : ''}`, S.link.far ? '' : '<button class="link" data-do="update">Update the box</button>');
  if (PAST.old === 'server') return tip('warn', 'Your Google server has the script from before. The new one is in this app: at home, More, Connect to the server, "Copy the server\'s script". Paste it over the old one at script.google.com, then Deploy, Manage deployments, pencil, New version.');
  return '';
}

// The battery from this moment on, as if the grid went now. grid: the same while the grid may take over, at the voltage of program 12
function tonight(k, more) {
  const l = live(), missing = missingNow(k);
  if (missing == null || !l) return null;
  const now = nowS(), watt = t => { const x = Math.min(1, (t - now) / 5400); return l.loadW * (1 - x) + k.usual[hourOf(t)] * x + (more ? more(t - now) : 0) - (t - now < 900 ? l.solarW : sunWatt(k, t)); };
  const out = runAhead(k, missing, watt, now, 24), g = (setting('toGridV') || {}).v, sbu = (setting('output') || {}).v === 2;
  return {missing, out, grid: sbu && ok(g) && l.gridV > 90 && g > lastVolt() ? runAhead(k, missing, watt, now, 24, g) : null};
}
const leftOf = (k, missing) => Math.max(0, Math.min(100, 100 * (1 - missing / k.z.c)));
// Units in and out for every day, from the hours: [[day, in, out], ...]
function battDays(n) {
  const by = {}, from = addDays(today(), 1 - n).getTime() / 1000;
  PAST.hours.forEach(h => { if (h[0] >= from) { const d = dayKey(new Date(h[0] * 1000)), a = by[d] = by[d] || [d, 0, 0]; a[1] += h[5]; a[2] += h[6]; } });
  return Object.keys(by).sort().map(d => by[d]);
}
// What the battery needs from its owner: [kind, icon, what, why, button]
function careOf(k) {
  const b = S.state.battery || {}, out = [], now = nowS(), days = b.full ? (now - b.full) / 86400 : null, wet = home('water') != null || (setting('battType') || {}).v === 1, ah = home('ah'), last = k.uses[k.uses.length - 1], sbu = (setting('output') || {}).v === 2;
  if (days == null) out.push(['', 'batt', 'Not full yet since the box counts', 'A lead-acid battery wants to be really full at least once a week.']);
  else if (days > 7) out.push(['bad', 'batt', `Not full for ${Math.round(days)} days`, 'Lead-acid batteries lose size for good when they stay half empty. Let it get full: less load on a sunny day, or "Solar and grid together" for one night.', 'open:charger']);
  else out.push(['good', 'batt', days < .1 ? 'It is full' : 'Full the last time ' + (days < 1 && dated(b.full) === 'Today' ? 'at ' + clock(b.full) : dated(b.full).replace(/^(Today|Yesterday)$/, x => x.toLowerCase())), 'Once a week is what a lead-acid battery needs.']);
  if (last && k.z && last.missing > 0) {
    const deep = Math.round(100 * Math.min(1, last.missing / k.z.c));
    if (deep >= 5) out.push([deep > 80 ? 'bad' : deep > 55 ? 'warn' : 'good', 'down', `The last use emptied it to ${100 - deep} %`, deep <= 55 ? 'Not more than half every night, so it lives long.' : sbu ? 'The deeper every night, the shorter its life. Half is a good limit: raise "Back to the grid at" (program 12) a little.' : 'The deeper every time, the shorter its life. Half is a good limit: no heavy loads while the grid is off.', deep > 55 && sbu && setting('toGridV') ? 'open:toGridV' : '']);
  }
  const w = home('water'), since = w ? Math.round((now - w) / 86400) : null;
  out.push([since == null ? '' : since > 60 ? 'warn' : 'good', 'drop', since == null ? 'Water: not noted yet' : `Water checked ${since < 1 ? 'today' : since === 1 ? 'yesterday' : since + ' days ago'}`, 'Tubular batteries need distilled water every month or two, up to the mark, after charging.', 'water']);
  const eq = setting('equalize'), type = setting('battType');
  if (wet && eq && !eq.v) out.push(['', 'set', 'Equalizing is off', 'A battery with water needs this strong charge about once a month. It evens out the cells. Fill up the water first.', 'open:equalize']);
  if (wet && type && type.v === 0) out.push(['warn', 'set', 'The inverter charges as for a sealed battery', 'Program 05 says AGM. For a battery with water it is FLD, which charges it higher.', 'open:battType']);
  const most = (setting('maxCharge') || {}).v;
  if (ah && ok(most) && most > .25 * ah) out.push(['', 'set', `Charging with up to ${most} A`, `Much for ${ah} Ah. Usual are 10 to 20 % of its size, ${Math.round(ah / 10)} to ${Math.round(ah / 5)} A. Look at its label.`, 'open:maxCharge']);
  return out;
}

function drawBatt() {
  if (!$('#b-size')) return;
  const k = think(), l = live(), s = S.state, need = needs(), b = (s && s.battery) || {}, ah = home('ah');
  paint($('#b-need'), need || (!k ? '<div class="panel empty"><span class="spin"></span> Working it out</div>' : ''));
  for (const id of ['size', 'night', 'days', 'care', 'more']) $('#b-' + id).hidden = !k || !!need;
  if (!k || need || !s) return;

  // its size
  const h = k.health, share = h && ah ? h.map(x => Math.round(100 * x / ah)) : null, deepest = Math.max(0, ...k.uses.map(u => u.missing > 0 ? u.missing : u.ah));
  const word = share && (share[0] >= 78 ? ['good', 'Good'] : share[0] >= 58 ? ['warn', 'Used'] : ['bad', 'Weak']);
  paint($('#b-size'), `<h2>Health</h2>` + (share ? `<div class="figure"><b>${Math.min(100, share[0])} %</b><span class="tagged ${word[0]}">${word[1]}</span></div>
<div class="meter" role="img" aria-label="${share[0]} percent of a new battery, somewhere between ${share[1]} and ${share[2]}"><i class="band" style="left:${Math.min(100, share[1])}%;right:${Math.max(0, 100 - share[2])}%"></i><i class="fill" style="width:${Math.min(100, share[0])}%"></i></div>
<p>Of the ${ah} Ah on its label it still gives about <b>${Math.round(h[0])} Ah</b>. Somewhere between ${share[1]} and ${Math.min(100, share[2])} % is right.</p>`
      : h ? `<div class="figure"><b>${Math.round(h[0])} Ah</b></div><p>This much it still gives. Enter the size printed on its label, then you see how much of it is left.</p><button class="link" data-do="prefs">Enter the size</button>`
      : `<p>Not known yet. The battery must once give more than half of its charge, for example on an evening without grid. ${deepest ? `The deepest so far: ${Math.round(deepest)} Ah.` : ''}</p>${ah ? '' : '<button class="link" data-do="prefs">Enter the size on its label</button>'}`)
    + (k.months && k.months.length > 1 ? `<dl>${k.months.slice(-4).map(([t, x]) => `<div><dt>End of ${new Date(t * 1000).toLocaleDateString('en-GB', {month: 'long'})}</dt><dd>${ah ? Math.min(100, Math.round(100 * x / ah)) + ' %' : Math.round(x) + ' Ah'}</dd></div>`).join('')}</dl>` : '')
    + `<p class="dim">${h ? `From ${k.size.n} ${k.size.n > 1 ? 'uses' : 'use'}: how far its voltage falls under which load. A deep use makes it surer, a cold night makes it look weaker.` : 'The percent on the inverter is only the voltage in other words. The box counts instead what goes in and out.'}</p>`);

  // the next hours
  const n = k.z && tonight(k), plan = n && (n.grid || n.out);
  $('#b-plot').hidden = $('#b-keys').hidden = !n;
  if (!n) paint($('#b-until'), `<h2>If the grid goes now</h2><p>${k.z ? 'Not known yet: the box has to see the battery full once, then it counts.' : 'Enter the size on the battery\'s label, or wait until the app has seen some deep uses.'}</p>${k.z ? '' : '<button class="link" data-do="prefs">Enter the size</button>'}`);
  else {
    const o = n.out, g = n.grid, day = !k.sun && hourOf(nowS()) > 6 && hourOf(nowS()) < 17, deep = o.steps.reduce((a, x) => x[1] > a[1] ? x : a), low = Math.round(leftOf(k, deep[1]));
    paint($('#b-until'), `<h2>If the grid goes now</h2><div class="figure"><b>${o.t == null ? 'More than a day' : o.t < nowS() + 900 ? 'A few minutes' : 'until ' + around(o.t)}</b></div>
<p>${o.t == null ? `The sun of the day and the battery carry the home.${low < 90 && deep[0] > nowS() + 1800 ? ` The lowest will be ${low} % at about ${around(deep[0])}.` : ''}` : `It then gives about <b>${units(o.wh)} units</b>, down to ${trim(lastVolt(), 1)} V, with the use that is usual at these hours${day ? ' and without any sun' : ''}.`}${g && g.t ? ` With the grid the home goes over to it at about ${around(g.t)}, at ${trim(setting('toGridV').v, 1)} V.` : ''}${k.guess ? ' This takes the battery for a new one. When its health is known, it becomes exact.' : ''}</p>`);
    const rows = plan.steps.map(x => [x[0], leftOf(k, x[1])]);
    dayPlot($('#b-plot'), {rows, from: rows[0][0], half: 0, height: 140, left: 34, top: 100, steps: [0, 50, 100], lines: [{at: 1, name: 'Battery', color: 'var(--batt)', fill: true}], tick: v => v, label: 'How full the battery will be in the next 24 hours in percent'});
    const say = r => paint($('#b-keys'), `<span class="at">${r ? clock(r[0]) : 'Next 24 hours'}</span><span><i style="background:var(--batt)"></i>${r ? `<b>${Math.round(r[1])} %</b>` : 'Left in the battery'}</span>`);
    touchPlots([$('#b-plot')], r => { S.pickedB = r; say(r); });
    const still = S.pickedB && rows.find(r => Math.abs(r[0] - S.pickedB[0]) < 300) || null;
    $('#b-plot')._show(still);
    say(still);
  }

  // day by day
  const days = battDays(30), full = days.slice(0, -1).slice(-14), mean = full.length ? full.reduce((a, d) => a + d[2], 0) / full.length : null, t = days[days.length - 1];
  $('#b-dplot').hidden = $('#b-dkeys').hidden = days.length < 2;
  paint($('#b-mean'), mean == null ? 'The first whole day is not over yet.' : `It gives <b>${units(mean)} units</b> on an ordinary day. Today ${units(t ? t[2] : 0)} out, ${units(t ? t[1] : 0)} in.`);
  if (days.length > 1) {
    daysPlot($('#b-dplot'), {rows: days.map(d => [d[0], d[2]]), color: 'var(--batt)', label: 'Units out of the battery on each of the last days'});
    const say = r => paint($('#b-dkeys'), `<span class="at">${r ? small(dayOf(r[0])) : 'Units'}</span><span><i style="background:var(--batt)"></i>${r ? `<b>${units(r[1])} units</b>` : 'Out of the battery'}</span>`);
    touchPlots([$('#b-dplot')], r => { S.pickedD = r; say(r); });
    const still = S.pickedD && $('#b-dplot')._pick && days.map(d => [d[0], d[2]]).find(r => r[0] === S.pickedD[0]);
    if (!still) $('#b-dplot')._show(null);
    say(still || null);
  }

  paint($('#b-care'), `<div class="grouphead"><h2>Care</h2></div>${careOf(k).map(([cls, icon, what, why, act]) => `<div class="row ev"><span class="badge ${cls}">${ic(icon)}</span><span class="grow"><b>${esc(what)}</b><small>${esc(why)}</small>${act === 'water' ? '<button class="link" data-do="water">I checked the water today</button>' : act ? `<button class="link" data-do="${act}">Look at the setting</button>` : ''}</span></div>`).join('')}`);

  // the numbers behind it
  const inOut = full.reduce((a, d) => [a[0] + d[1], a[1] + d[2]], [0, 0]), u = b.use, rows = [];
  if (n) rows.push(['Left now, counted', Math.round(leftOf(k, n.missing)) + ' %']);
  if (l && ok(l.soc)) rows.push(['Left now, says the inverter', Math.round(l.soc) + ' %']);
  if (l) rows.push(['Voltage', l.battV.toFixed(1) + ' V']);
  if (u) rows.push([`Given since ${clock(u[0])}`, units(Math.abs(u[2])) + ' units']);
  if (inOut[0] > 3000) rows.push(['Of 10 units in come out', trim(Math.min(10, 10 * inOut[1] / inOut[0]), 1)]);
  if (b.mohm > 0) rows.push(['Resistance inside', Math.round(b.mohm) + ' mΩ']);
  paint($('#b-more'), `<h2>In numbers</h2><dl>${rows.map(([a, v]) => `<div><dt>${esc(a)}</dt><dd>${esc(v)}</dd></div>`).join('')}</dl>`);
}
