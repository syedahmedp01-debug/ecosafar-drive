// ---------------------------------------------------------------- page: sun
const SUN = () => `${backHead('Sunshine')}<div id="s-need"></div><div class="cols"><section class="panel" id="s-day"><div class="seg wide-seg" id="s-days"></div><div id="s-say"></div><div class="keys" id="s-keys"></div><div class="plot" id="s-plot"></div><button class="link" data-do="suntable" id="s-tbtn"></button><div id="s-table"></div></section>
<section class="panel" id="s-now"></section><section class="panel" id="s-way"></section><section class="panel" id="s-clean"></section><section class="panel" id="s-lost"></section><p class="dim source" id="s-from"></p></div>`;

const skyWords = d => (d.clouds < 14 ? 'Clear sky' : d.clouds < 38 ? 'A few clouds' : d.clouds < 68 ? 'Cloudy at times' : 'Cloudy') + (d.rain >= 1 ? ', with rain' : '');
const dayWord = i => i === 0 ? 'Today' : i === 1 ? 'Tomorrow' : addDays(today(), i).toLocaleDateString('en-GB', {weekday: 'long'});
const stretch = b => `${clock(b.from)} to ${clock(b.to)}`;

// The sky over the panels at this moment, in words: {cls, what, now, more} or null. From what they give, and from the weather service.
function skyText(k) {
  const x = skyNow(k), l = live();
  if (!x) return null;
  const could = watt(Math.round(x.clear / 50) * 50), next = x.next ? `The weather service expects clouds from about ${clock(x.next)}.` : '';
  if (x.held) return {cls: 'good', what: 'The panels are held back', now: `They make ${watt(l.solarW)} and could give about ${watt(Math.round(x.could / 50) * 50)}: the battery is full and the home needs little.`, more: next};
  if (x.share > .78) return {cls: 'good', what: 'The sky is clear over your panels', now: `${watt(l.solarW)}, about as much as they can give at this hour.`, more: next};
  const told = x.told == null ? '' : x.told >= 45 ? `The weather service says so too: ${x.told} % clouds.` : x.told < 25 ? 'The weather service knows nothing of these clouds. If it stays like this on sunny days, look at the panels: shade, dirt or a loose cable.' : '';
  let clears = '';
  for (let h = 1; h < 8 && !clears; h++) { const t = atHour(nowS()) + h * HOUR, w = SKYLOG.rows[t], c = clearSky(sunAt(t + 1800, k.lat, k.lon)[2])[0]; if (!w || c < 150) break; if (w[0] / c > .7) clears = `It should clear up at about ${clock(t)}.`; }
  return {cls: x.share > .45 ? '' : 'warn', what: x.share > .45 ? 'Thin clouds or haze' : 'Clouds are over your panels', now: `${watt(l.solarW)} now, without them about ${could}.`, more: [told, clears || next].filter(Boolean).join(' ')};
}

// The same panels another way round: [[name, units a day, of it after 2 pm], ...] over an ordinary year, and what is worth doing
function waysOf(k) {
  const p = k.sun, y = planes => yearOf(p.k, planes, k.lat, k.lon, new Date().getFullYear()).reduce((a, m) => [a[0] + m[0] / .012, a[1] + m[1] / .012], [0, 0]), tilt = Math.max(10, Math.min(35, p.tilt)), back = (p.az + 180) % 360;
  const out = [['As they stand now', ...y([[1, p.az, p.tilt]])], ['All to the south', ...y([[1, 180, 27]])]];
  if (turned(p.az, 180) > 40) out.push([`Half ${wayOf(p.az)}, half ${wayOf(back)}`, ...y([[.5, p.az, p.tilt], [.5, back, tilt]])], [`Half ${wayOf(p.az)}, half south-west`, ...y([[.5, p.az, p.tilt], [.5, 225, 25]])]);
  return out;
}
const compass = p => { const [e, n] = facing(p.az, 90), x = 48 + 30 * e, y = 48 - 30 * n, a = p.az * RAD, w = Math.min(179, p.sure) * RAD, far = urdu ? 9 : 0; return `<svg class="compass" viewBox="${-2 * far} 0 ${96 + 4 * far} 96" role="img" aria-label="The panels face ${wayOf(p.az)}"><circle cx="48" cy="48" r="34"/>${[['N', 48, 11], ['E', 89 + far, 52.5], ['S', 48, 94], ['W', 7 - far, 52.5]].map(([t, i, j]) => `<text x="${i}" y="${j}" text-anchor="middle">${t}</text>`).join('')}<path class="cone" d="M48 48L${48 + 34 * Math.sin(a - w)} ${48 - 34 * Math.cos(a - w)}A34 34 0 ${w > Math.PI / 2 ? 1 : 0} 1 ${48 + 34 * Math.sin(a + w)} ${48 - 34 * Math.cos(a + w)}Z"/><path class="arrow" d="M${48 - 10 * e} ${48 + 10 * n}L${x} ${y}"/><circle class="tipp" cx="${x}" cy="${y}" r="4.500"/></svg>`; };

function drawSun() {
  if (!$('#s-day')) return;
  const k = think(), need = needs(), show = (id, on) => { $('#s-' + id).hidden = !on; }, off = S.sunDay || 0, d = k && k.sun ? sunDay(k, addDays(today(), off)) : null;
  let stop = '';
  if (k && k.lat == null) stop = `<div class="panel"><h2>Where is your home?</h2><p>For the sun of the next days the app needs the nearest town and the size of your panels. Only the place of that town goes to the weather service.</p><button class="btn main" data-do="prefs">Choose the town</button></div>`;
  else if (!k) stop = '<div class="panel empty"><span class="spin"></span> Working it out</div>';
  else if (!SKYLOG.at && !Object.keys(SKYLOG.rows).length) stop = SKYLOG.busy ? '<div class="panel empty"><span class="spin"></span> Asking for the weather</div>' : tip('warn', 'No weather yet. This phone needs internet for it, the app tries again by itself.');
  else if (!k.sun) stop = `<div class="panel"><h2>How many panels?</h2><p>With the size of your panels the forecast starts today. Without it the app needs about a week of sunny days first.</p><button class="btn main" data-do="prefs">Enter the size</button></div>`;
  else if (!d) stop = tip('warn', 'The weather of this day is not here yet. This phone needs internet for it.');
  paint($('#s-need'), need + stop);
  show('day', k && k.sun && d);
  const p = k && k.sun, sky = p && skyText(k);
  show('now', sky); show('way', p); show('clean', p); show('from', p);
  if (!p) return show('lost', false);
  const was = off === 0 && d && toldFor(k, addDays(today(), -1));

  // one day
  if (d) {
    paint($('#s-days'), [0, 1, 2, 3].map(i => `<button data-do="sunday:${i}" aria-pressed="${i === off}">${i < 2 ? dayWord(i) : addDays(today(), i).toLocaleDateString('en-GB', {weekday: 'short'})}</button>`).join(''));
    const best = bestHours(k, addDays(today(), off)), made = d.rows.reduce((a, r) => a + (r[2] || 0), 0), t = off === 0 && S.state && S.state.today, over = off === 0 && d.left < 60;
    paint($('#s-say'), `<div class="figure"><b>${over ? kwh(t ? t[1] : made) : units(d.low, d.high) + ' units'}</b><span class="tagged">${skyWords(d)}</span></div>
<p>${over ? 'The sun of today is over.' : off === 0 ? `Expected for the whole day. ${t ? `So far ${units(t[1])} were made, ` : ''}${units(d.left * .85, d.left * 1.15)} can still come.` : `Expected ${off === 1 ? 'tomorrow' : 'on ' + dayWord(off)}.`} ${best ? `<b>Best time for heavy loads: ${stretch(best)}.</b> About ${watt(Math.round(best.watt / 100) * 100)} more than usual can run on the sun then.` : over ? '' : 'There will not be much to spare for heavy loads.'}</p>${p.learned || off > 1 ? '' : `<p class="dim">For now this counts with the size you entered and an ordinary roof. After about a week of sunny days the app knows how your panels really work.</p>`}${was ? `<p class="dim">Yesterday ${units(was.low, was.high)} units were expected, ${units(was.came)} came${was.made < .93 * was.came ? `, and ${units(was.made)} of them were used` : ''}.</p>` : ''}`);
    sunPlot($('#s-plot'), {rows: d.rows, best, label: `Sun power of ${dayWord(off)} by the hour in kilowatt`});
    const say = r => paint($('#s-keys'), `<span class="at">${r ? hourText(hourOf(r[0])) : 'kW'}</span>${off === 0 ? `<span><i style="background:var(--solar)"></i>Made${r ? ` <b>${r[2] == null ? '–' : watt(r[2])}</b>` : ''}</span>` : ''}<span><i class="maybe"></i>${off === 0 ? 'Possible' : 'Expected'}${r ? ` <b>${watt(r[1])}</b>` : ''}</span><span><i class="lined" style="background:var(--home)"></i>Home usually${r ? ` <b>${watt(r[3])}</b>` : ''}</span>`);
    touchPlots([$('#s-plot')], r => { S.pickedS = r; say(r); });
    const still = S.pickedS && d.rows.find(r => r[0] === S.pickedS[0]) || null;
    $('#s-plot')._show(still);
    say(still);
    paint($('#s-tbtn'), S.sunTable ? 'Hide the table' : 'Show as a table');
    paint($('#s-table'), S.sunTable ? `<div class="wide"><table><thead><tr><th>Hour</th>${off === 0 ? '<th>Made</th>' : ''}<th>${off === 0 ? 'Possible' : 'Expected'}</th><th>Home usually</th></tr></thead><tbody>${d.rows.filter(r => r[1] > 0 || r[2]).map(r => `<tr><td>${hourText(hourOf(r[0]))}</td>${off === 0 ? `<td>${r[2] == null ? '–' : watt(r[2])}</td>` : ''}<td>${watt(r[1])}</td><td>${watt(r[3])}</td></tr>`).join('')}</tbody></table></div>` : '');
  }

  if (sky) paint($('#s-now'), `<h2>Right now</h2><div class="say"><span class="badge ${sky.cls}">${ic(sky.cls === 'good' ? 'sun' : 'cloud')}</span><p><b>${esc(sky.what)}</b><br>${esc(sky.now)} ${esc(sky.more)}</p></div><button class="btn" data-do="run">${ic('play')} What can I run now?</button>`);

  // how they stand
  const price = home('price') || 0;
  if (!p.learned) paint($('#s-way'), `<h2>Your panels</h2><p>Which way they face is not known yet. The app finds it out from about a week of sunny days, by itself.${p.hours ? ` So far it has ${p.hours} hours of sun.` : ''}</p>`);
  else {
    const w = waysOf(k), now = w[0], best = w.slice(1).reduce((a, b) => b[1] > a[1] ? b : a), late = w.slice(1).reduce((a, b) => b[2] > a[2] ? b : a), south = turned(p.az, 180) <= 40, flat = p.tilt < 6, vague = p.sure > 45;
    paint($('#s-way'), `<h2>Your panels</h2><div class="say">${flat ? '' : compass(p)}<p>${flat ? '<b>They lie almost flat.</b> The direction makes little difference then.' : `${vague ? `<b>They probably face ${wayOf(p.az)}</b>, but that is not sure yet. More sunny days make it clearer.` : `<b>They face ${wayOf(p.az)}</b>, tilted about ${Math.round(p.tilt / 5) * 5 || 5}°. Worked out from your own readings, give or take ${Math.round(p.sure)}°.`}`} In full sun they give about ${watt(Math.round(p.k * 10) * 100)}.</p></div>
${flat || vague ? '' : south ? '<p>That is a good direction for the whole day.</p>' : `<p>${now[2] / now[1] < .2 ? `That is why so little comes after 2 pm: only ${Math.round(100 * now[2] / now[1])} % of the day.` : `After 2 pm comes ${Math.round(100 * now[2] / now[1])} % of the day.`} The same panels another way, on average over the year:</p>
<table class="ways"><thead><tr><th></th><th>Units a day</th><th>After 2 pm</th></tr></thead><tbody>${w.map((x, i) => `<tr${i ? '' : ' class="own"'}><td>${x[0]}</td><td>${(x[1] / 1000).toFixed(1)}</td><td>${(x[2] / 1000).toFixed(1)}</td></tr>`).join('')}</tbody></table>
<p>${best[1] - now[1] > 500 ? `${best[0]}: ${units(best[1] - now[1])} units more a day${price ? `, about ${rupees((best[1] - now[1]) / 1000 * price * 30)} a month` : ''}.` : ''} ${late[2] - now[2] > 500 && late !== best ? `${late[0]}: ${units(late[2] - now[2])} units more after 2 pm.` : ''}</p>
<p class="dim">Ask your installer before anything is turned. All panels in one row of cables must face the same way, and the frame must hold in the wind.</p>`}`);
  }

  // clean, and without shade
  {
    const u = p.learned && k.dust, sunny = d ? d.sum : 0, lost = u ? u.loss : 0, brings = lost / (1 - lost) * sunny, washed = home('washed'), fresh = washed && nowS() - washed < 86400 * 14 && (!u || u.at > washed);
    const t = !u ? ['', 'Not known yet', fresh ? 'After a few sunny days you see what the washing has brought.' : 'After about ten sunny days the app sees whether they are getting dirty.'] : lost >= .12 ? ['bad', `Probably dirty: ${Math.round(100 * lost)} % less`, `Against their best days around ${small(new Date(u.at * 1000))}. Washing should bring about ${units(brings)} units a day${price ? ', ' + rupees(brings / 1000 * price) : ''}. Early in the morning, with plain water and a soft cloth.`] : lost >= .07 ? ['warn', `A little dust: ${Math.round(100 * lost)} % less`, `Against their best days around ${small(new Date(u.at * 1000))}. Washing is worth it soon${u.rain < nowS() - 20 * 86400 ? ', it has not rained for a while' : ''}.`] : ['good', 'Clean', 'On sunny days they give as much as at their best.'];
    paint($('#s-clean'), `<h2>Dirt and shade</h2><div class="say"><span class="badge ${t[0]}">${ic('drop')}</span><p><b>${esc(t[1])}</b><br>${esc(t[2])}${u && u.gain > .02 ? ` The last washing brought ${Math.round(100 * u.gain)} % more.` : ''}</p></div>
${(k.shade || []).map(x => `<div class="say"><span class="badge warn">${ic('cloud')}</span><p><b>Shade from ${hourText(x[0])} to ${hourText(x[1])}</b><br>On bright days about ${Math.round(100 * x[2])} % are missing there: a tree, a wall or a tank?</p></div>`).join('')}
<button class="btn" data-do="washed">${ic('drop')} I washed them today</button>${washed ? `<p class="dim">Washed the last time: ${small(new Date(washed * 1000))}</p>` : ''}`);
  }

  // what found no use
  let lost = 0, seen = 0;
  for (const h of PAST.hours) if (h[0] > nowS() - 7 * 86400 && h[10] >= 40 && SKYLOG.rows[h[0]]) { seen++; if (h[3] < 55) lost += Math.max(0, (h[3] >= 15 ? h[2] / h[3] * 60 : sunWatt(k, h[0])) - h[1]); }
  show('lost', seen > 60);
  if (seen > 60) paint($('#s-lost'), `<h2>Sun without use</h2><p>${lost > 2500 ? `In the last 7 days the panels could have given <b>${units(lost)} units more</b>${price ? `, worth ${rupees(lost / 1000 * price)}` : ''}. The battery was full and the home needed little. Run heavy loads in the best hours.` : 'In the last 7 days almost everything the panels could give was used.'}</p>`);
  paint($('#s-from'), `Weather: ${SKYLOG.by === 'norway' ? '<a href="https://api.met.no" target="_blank" rel="noopener">MET Norway</a>' : '<a href="https://open-meteo.com" target="_blank" rel="noopener">Open-Meteo</a>'} (CC BY 4.0) for ${home('place') ? esc(named(home('place'))) : 'your town'}. Ordinary years: Global Solar Atlas, Solargis for the World Bank. Towns: GeoNames.`);
}
