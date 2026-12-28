// ---------------------------------------------------------------- charts
const niceTop = v => { const p = Math.pow(10, Math.floor(Math.log10(Math.max(v, 1)))); return [1, 1.5, 2, 3, 4, 5, 6, 8, 10].map(k => k * p).find(x => x >= v) || v; };
const hourText = h => (h % 24 === 0 ? '12 am' : h === 12 ? 'noon' : h < 12 ? h + ' am' : h - 12 + ' pm');

// Lines over one day. rows: samples; lines: [{at, name, color, fill}]; bands: spans without grid.
function dayPlot(box, o) {
  const W = box.clientWidth || 328, H = o.height, L = o.left, R = 6, T = 10, B = 22, from = o.from, x = t => L + (t - from) / 86400 * (W - L - R);
  const top = o.top || niceTop(Math.max(1, ...o.rows.map(r => Math.max(...o.lines.map(l => r[l.at]))))), y = v => T + (1 - Math.max(0, v) / top) * (H - T - B);
  const path = (at, area) => {
    let d = '', last = 0;
    for (const r of o.rows) {
      const gap = !d || r[0] - last > 1200, p = x(r[0] + 150).toFixed(1) + ' ' + y(r[at]).toFixed(1);
      if (gap && area && d) d += `V${y(0)}Z`;
      d += gap ? (area ? `M${x(r[0] + 150).toFixed(1)} ${y(0)}L${p}` : 'M' + p) : 'L' + p;
      last = r[0];
    }
    return area && d ? d + `V${y(0)}Z` : d;
  };
  const steps = o.steps || [0, top / 2, top];
  let s = `<svg width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(o.label)}">`;
  for (const [a, b] of o.bands || []) s += `<rect class="off" x="${x(a).toFixed(1)}" y="${T}" width="${Math.max(1.5, x(b) - x(a)).toFixed(1)}" height="${H - T - B}"/>`;
  s += steps.map(v => `<path class="rule" d="M${L} ${y(v)}H${W - R}"/><text class="tick" x="${L - 6}" y="${y(v) + 4}" text-anchor="end">${o.tick(v)}</text>`).join('');
  s += [0, 6, 12, 18, 24].map(h => `<text class="tick" x="${x(from + h * 3600)}" y="${H - 5}" text-anchor="${h === 0 ? 'start' : h === 24 ? 'end' : 'middle'}">${hourText(h)}</text>`).join('');
  s += o.lines.filter(l => l.fill).map(l => `<path d="${path(l.at, true)}" fill="${l.color}" opacity=".14"/>`).join('');
  if (o.mark) s += `<path class="mark" d="M${L} ${y(o.mark[0])}H${W - R}"/><text class="marktext" x="${o.mark[2] ? L + 4 : W - R}" y="${y(o.mark[0]) - 5}" text-anchor="${o.mark[2] ? 'start' : 'end'}">${esc(o.mark[1])}</text>`;
  s += o.lines.map(l => `<path d="${path(l.at)}" fill="none" stroke="${l.color}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>`).join('');
  paint(box, s + '<g class="cur"></g></svg>');
  const cur = $('.cur', box);
  const show = r => {
    if (cur) cur.innerHTML = r ? `<path class="hair" d="M${x(r[0] + 150)} ${T}V${H - B}"/>` + o.lines.map(l => `<circle cx="${x(r[0] + 150)}" cy="${y(r[l.at])}" r="4.500" fill="${l.color}"/>`).join('') : '';
  };
  box._pick = px => {  // the sample nearest to the finger
    const t = from + (px - L) / (W - L - R) * 86400 - 150;
    let best = null;
    for (const r of o.rows) if (!best || Math.abs(r[0] - t) < Math.abs(best[0] - t)) best = r;
    return best;
  };
  box._show = show;
}

// The charts of one page share the finger: they all mark the same moment.
function touchPlots(boxes, onPick) {
  for (const b of boxes) {
    const move = e => { const r = b._pick && b._pick(e.clientX - b.getBoundingClientRect().left); if (!r) return; boxes.forEach(k => k._show && k._show(r)); onPick(r); };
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
      const r = b._pick && b._pick(at);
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
