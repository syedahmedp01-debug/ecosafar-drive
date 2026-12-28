// ---------------------------------------------------------------- charts
const niceTop = v => { const p = Math.pow(10, Math.floor(Math.log10(Math.max(v, 1)))); return [1, 1.5, 2, 3, 4, 5, 6, 8, 10].map(k => k * p).find(x => x >= v) || v; };
const hourText = h => { h %= 24; return h === 0 ? '12 am' : h === 12 ? 'noon' : h < 12 ? h + ' am' : h - 12 + ' pm'; };

// Lines over one day. rows: samples; lines: [{at, name, color, fill}]; bands: spans without grid. half: seconds from the time of a row to its middle; dash: where the future begins
function dayPlot(box, o) {
  const W = box.clientWidth || 328, H = o.height, L = o.left, R = 6, T = 10, B = 22, from = o.from, half = o.half == null ? 150 : o.half, x = t => L + (t - from) / 86400 * (W - L - R);
  const top = o.top || niceTop(Math.max(1, ...o.rows.map(r => Math.max(...o.lines.map(l => r[l.at]))))), y = v => T + (1 - Math.max(0, v) / top) * (H - T - B);
  const path = (at, area) => {
    let d = '', last = 0;
    for (const r of o.rows) {
      const gap = !d || r[0] - last > 1200, p = x(r[0] + half).toFixed(1) + ' ' + y(r[at]).toFixed(1);
      if (gap && area && d) d += `V${y(0)}Z`;
      d += gap ? (area ? `M${x(r[0] + half).toFixed(1)} ${y(0)}L${p}` : 'M' + p) : 'L' + p;
      last = r[0];
    }
    return area && d ? d + `V${y(0)}Z` : d;
  };
  const steps = o.steps || [0, top / 2, top];
  let s = `<svg width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(o.label)}">`;
  for (const [a, b] of o.bands || []) s += `<rect class="off" x="${x(a).toFixed(1)}" y="${T}" width="${Math.max(1.5, x(b) - x(a)).toFixed(1)}" height="${H - T - B}"/>`;
  s += steps.map(v => `<path class="rule" d="M${L} ${y(v)}H${W - R}"/><text class="tick" x="${L - 6}" y="${y(v) + 4}" text-anchor="end">${o.tick(v)}</text>`).join('');
  s += hourTicks(from).map(([t, h]) => `<text class="tick" x="${x(t).toFixed(1)}" y="${H - 5}" text-anchor="${t < from + 2400 ? 'start' : t > from + 84000 ? 'end' : 'middle'}">${hourText(h)}</text>`).join('');
  s += o.lines.filter(l => l.fill).map(l => `<path d="${path(l.at, true)}" fill="${l.color}" opacity=".14"/>`).join('');
  if (o.mark) s += `<path class="mark" d="M${L} ${y(o.mark[0])}H${W - R}"/><text class="marktext" x="${o.mark[2] ? L + 4 : W - R}" y="${y(o.mark[0]) - 5}" text-anchor="${o.mark[2] ? 'start' : 'end'}">${esc(o.mark[1])}</text>`;
  s += o.lines.map(l => `<path d="${path(l.at)}" fill="none" stroke="${l.color}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>`).join('');
  paint(box, s + '<g class="cur"></g></svg>');
  const cur = $('.cur', box);
  const show = r => {
    if (cur) cur.innerHTML = r ? `<path class="hair" d="M${x(r[0] + half)} ${T}V${H - B}"/>` + o.lines.map(l => `<circle cx="${x(r[0] + half)}" cy="${y(r[l.at])}" r="4.500" fill="${l.color}"/>`).join('') : '';
  };
  box._pick = px => {  // the sample nearest to the finger
    const t = from + (px - L) / (W - L - R) * 86400 - half;
    let best = null;
    for (const r of o.rows) if (!best || Math.abs(r[0] - t) < Math.abs(best[0] - t)) best = r;
    return best;
  };
  box._show = show;
}

const hourTicks = from => { const d = new Date(from * 1000), h0 = d.getHours() + d.getMinutes() / 60, out = []; for (let h = Math.ceil(h0 / 6 - .01) * 6; h <= h0 + 24.05; h += 6) out.push([from + (h - h0) * 3600, h]); return out; };
const column = (x, w, a, b) => { const h = a - b, r = Math.min(4, h, w / 2); return h < .5 ? '' : `M${x.toFixed(1)} ${a.toFixed(1)}V${(b + r).toFixed(1)}q0-${r.toFixed(1)} ${r.toFixed(1)}-${r.toFixed(1)}h${(w - 2 * r).toFixed(1)}q${r.toFixed(1)} 0 ${r.toFixed(1)} ${r.toFixed(1)}V${a.toFixed(1)}z`; };

// One day of sun, a column for every hour. rows: [t, watt possible, watt made or null, watt the home usually takes]; best: {from, to}
function sunPlot(box, o) {
  const W = box.clientWidth || 328, H = 216, L = 34, R = 4, T = 24, B = 22, rows = o.rows.filter(r => hourOf(r[0]) > 4 && hourOf(r[0]) < 20), slot = (W - L - R) / rows.length, w = Math.min(26, slot - 2), start = rows[0][0];
  const top = niceTop(Math.max(800, ...rows.map(r => Math.max(r[1], r[2] || 0, r[3])))), y = v => T + (1 - v / top) * (H - T - B), at = t => L + (t - start) / HOUR * slot;
  let s = `<svg width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(o.label)}">`;
  if (o.best) { const a = at(o.best.from), b = at(o.best.to); s += `<rect class="best" x="${a.toFixed(1)}" y="${T - 4}" width="${(b - a).toFixed(1)}" height="${H - T - B + 4}" rx="4"/><text class="marktext" x="${Math.max(L + 26, Math.min(W - 26, (a + b) / 2)).toFixed(1)}" y="${T - 10}" text-anchor="middle">best time</text>`; }
  s += [0, top / 2, top].map(v => `<path class="rule" d="M${L} ${y(v)}H${W - R}"/><text class="tick" x="${L - 6}" y="${y(v) + 4}" text-anchor="end">${trim(v / 1000, 2)}</text>`).join('');
  s += [6, 9, 12, 15, 18].map(h => `<text class="tick" x="${at(start + (h - 5) * HOUR).toFixed(1)}" y="${H - 5}" text-anchor="middle">${hourText(h)}</text>`).join('');
  rows.forEach((r, i) => {
    const x = L + i * slot + (slot - w) / 2, made = r[2] || 0, more = r[1] - made > top * .02;
    if (more) s += `<path class="maybe" d="${column(x, w, y(made) - (made > 0 ? 2 : 0), y(r[1]))}"/>`;
    if (made > 0) s += `<path d="${more ? `M${x.toFixed(1)} ${y(0)}V${y(made).toFixed(1)}h${w.toFixed(1)}V${y(0)}z` : column(x, w, y(0), y(made))}" fill="var(--solar)"/>`;
  });
  s += `<path d="${rows.map((r, i) => (i ? 'V' : `M${L} `) + `${y(r[3]).toFixed(1)}H${(L + (i + 1) * slot).toFixed(1)}`).join('')}" fill="none" stroke="var(--home)" stroke-width="2" stroke-linejoin="round"/>`;
  paint(box, s + '<g class="cur"></g></svg>');
  const cur = $('.cur', box);
  box._pick = px => rows[Math.max(0, Math.min(rows.length - 1, Math.floor((px - L) / slot)))];
  box._show = r => { cur.innerHTML = r ? `<rect class="over" x="${at(r[0]).toFixed(1)}" y="${T}" width="${slot.toFixed(1)}" height="${H - T - B}"/>` : ''; };
}

// One column for every day. rows: [day as 20261228, value in Wh]
function daysPlot(box, o) {
  const W = box.clientWidth || 328, H = 150, L = 34, R = 4, T = 10, B = 22, slot = (W - L - R) / o.rows.length, w = Math.min(18, slot - 2), top = niceTop(Math.max(500, ...o.rows.map(r => r[1]))), y = v => T + (1 - v / top) * (H - T - B), n = o.rows.length;
  const every = Math.ceil(n / 5), day = k => dayOf(k).toLocaleDateString('en-GB', {day: 'numeric', month: 'short'});
  let s = `<svg width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(o.label)}">` + [0, top / 2, top].map(v => `<path class="rule" d="M${L} ${y(v)}H${W - R}"/><text class="tick" x="${L - 6}" y="${y(v) + 4}" text-anchor="end">${trim(v / 1000, 2)}</text>`).join('');
  s += o.rows.map((r, i) => `<path d="${column(L + i * slot + (slot - w) / 2, w, y(0), y(r[1]))}" fill="${o.color}"/>` + ((n - 1 - i) % every === 0 && (i > 1 || i === 0) ? `<text class="tick" x="${i === n - 1 ? W : (L + (i + .5) * slot).toFixed(1)}" y="${H - 5}" text-anchor="${i === n - 1 ? 'end' : 'middle'}">${day(r[0])}</text>` : '')).join('');
  paint(box, s + '<g class="cur"></g></svg>');
  const cur = $('.cur', box);
  box._pick = px => o.rows[Math.max(0, Math.min(n - 1, Math.floor((px - L) / slot)))];
  box._show = r => { cur.innerHTML = r ? `<rect class="over" x="${(L + o.rows.indexOf(r) * slot).toFixed(1)}" y="${T}" width="${slot.toFixed(1)}" height="${H - T - B}"/>` : ''; };
}

// Two weeks without grid: a line for every day, a cell for every hour, darker the longer it was off. rows: [day, [24 shares or null]]
function darkPlot(box, o) {
  const W = box.clientWidth || 328, L = 62, R = 2, T = 2, step = 17, B = 20, H = T + step * o.rows.length + B, slot = (W - L - R) / 24;
  let s = `<svg width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(o.label)}">`;
  o.rows.forEach(([d, list], i) => {
    s += `<text class="tick" x="${L - 8}" y="${T + i * step + 12.5}" text-anchor="end">${d.toLocaleDateString('en-GB', {weekday: 'short', day: 'numeric'})}</text>`;
    list.forEach((v, h) => { if (v != null) s += `<rect class="cell" x="${(L + h * slot + 1).toFixed(1)}" y="${T + i * step + 1}" width="${(slot - 2).toFixed(1)}" height="${step - 2}" rx="2" fill-opacity="${v < .02 ? .07 : (.2 + .75 * v).toFixed(2)}"/>`; });
  });
  s += [0, 6, 12, 18].map(h => `<text class="tick" x="${(L + h * slot).toFixed(1)}" y="${H - 4}" text-anchor="${h ? 'middle' : 'start'}">${hourText(h)}</text>`).join('') + `<text class="tick" x="${W - R}" y="${H - 4}" text-anchor="end">12 am</text>`;
  paint(box, s + '<g class="cur"></g></svg>');
  const cur = $('.cur', box);
  box._pick = (px, py) => { const i = Math.max(0, Math.min(o.rows.length - 1, Math.floor((py - T) / step))), h = Math.max(0, Math.min(23, Math.floor((px - L) / slot))); return [o.rows[i][0], h, o.rows[i][1][h], i]; };
  box._show = r => { cur.innerHTML = r ? `<rect class="ringed" x="${(L + r[1] * slot).toFixed(1)}" y="${T + r[3] * step}" width="${slot.toFixed(1)}" height="${step}" rx="3"/>` : ''; };
}

// The charts of one page share the finger: they all mark the same moment.
function touchPlots(boxes, onPick) {
  for (const b of boxes) {
    const move = e => { const at = b.getBoundingClientRect(), r = b._pick && b._pick(e.clientX - at.left, e.clientY - at.top); if (!r) return; boxes.forEach(k => k._show && k._show(r)); onPick(r); };
    const leave = () => { boxes.forEach(k => k._show && k._show(null)); onPick(null); };
    b.onpointerdown = move;
    b.onpointermove = e => { if (e.pointerType === 'mouse' || e.buttons || e.pressure) move(e); };
    b.onpointerleave = leave;
    b.onpointercancel = leave;
    b.tabIndex = 0;
    b.onblur = leave;
    let at = -1;
    b.onkeydown = e => {
      if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return;
      e.preventDefault();
      const w = b.clientWidth;
      at = at < 0 ? w / 2 : Math.max(0, Math.min(w, at + (e.key === 'ArrowRight' ? 8 : -8)));
      const r = b._pick && b._pick(at, 9);
      if (r) { boxes.forEach(k => k._show && k._show(r)); onPick(r); }
    };
  }
}

// Two thin columns for every day of a month.
function monthPlot(box, days, last, picked) {
  const W = box.clientWidth || 328, H = 200, L = 34, R = 2, T = 10, B = 22, n = last, slot = (W - L - R) / n, w = Math.min(9, (slot - 3) / 2);
  const top = niceTop(Math.max(1000, ...days.map(d => Math.max(d[1], d[2])))), y = v => T + (1 - v / top) * (H - T - B);
  const bar = (x, v, c) => { const h = H - B - y(v); return v > 0 ? `<path d="M${x.toFixed(1)} ${H - B}v${-Math.max(0, h - 2).toFixed(1)}q0-2 2-2h${(w - 4 > 0 ? w - 4 : 0).toFixed(1)}q2 0 2 2v${Math.max(0, h - 2).toFixed(1)}z" fill="${c}"/>` : ''; };
  let s = `<svg width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" role="group" aria-label="Solar and home use for each day of the month">`;
  s += [0, top / 2, top].map(v => `<path class="rule" d="M${L} ${y(v)}H${W - R}"/><text class="tick" x="${L - 6}" y="${y(v) + 4}" text-anchor="end">${trim(v / 1000, 1)}</text>`).join('');
  for (let d = 1; d <= n; d++) {
    const r = days.find(k => k[0] % 100 === d), x = L + (d - 1) * slot + (slot - 2 * w - 2) / 2;
    if (r) s += `<g class="day${picked === r[0] ? ' on' : ''}" data-do="pick:${r[0]}" tabindex="0" role="button" aria-label="${dayOf(r[0]).toLocaleDateString('en-GB', {day: 'numeric', month: 'long'})}: solar ${kwh(r[1])}, home ${kwh(r[2])}"><rect class="hit" x="${(L + (d - 1) * slot).toFixed(1)}" y="${T}" width="${slot.toFixed(1)}" height="${H - T}"/>${bar(x, r[1], 'var(--solar)')}${bar(x + w + 2, r[2], 'var(--home)')}</g>`;
    if (d === 1 || d % 5 === 0 && d < n - 1 || d === n) s += `<text class="tick" x="${(L + (d - .5) * slot).toFixed(1)}" y="${H - 5}" text-anchor="middle">${d}</text>`;
  }
  paint(box, s + '</svg>');
}
