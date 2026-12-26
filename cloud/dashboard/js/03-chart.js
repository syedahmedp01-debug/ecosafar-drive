// ------------------------------------------------------------------ charts (plain SVG, no library)
// panels: [{cap, unit, dec, series: [{name, col, pts: [[x, y]]}], bars, min, max}] stacked on one time axis
// opt: {time, labels, gaps: [{from, to, why}], h, hover(x), table}
function niceTicks(a, b, k) {
  const span = b - a || 1, raw = span / k, p = Math.pow(10, Math.floor(Math.log10(raw))), m = raw / p;
  const step = (m < 1.5 ? 1 : m < 3 ? 2 : m < 7 ? 5 : 10) * p, res = [];
  for (let t = Math.ceil(a / step - 1e-9) * step; t <= b + step * 1e-6; t += step) res.push(Math.abs(t) < step * 1e-9 ? 0 : t);
  return res;
}
function chart(el, panels, opt) {
  opt = opt || {};
  el.classList.add('chart');
  const draw = () => {
    const W = el.clientWidth;
    if (!W || el._w === W) return;
    el._w = W;
    const L = 46, R = 14, H = opt.h || 170, GAP = 34, TOP = 22, PH = H - TOP, total = panels.length * H + (panels.length - 1) * (GAP - TOP) + 24;
    const xs = [].concat.apply([], panels.map(p => [].concat.apply([], p.series.map(s => s.pts.map(q => q[0])))));
    const cat = !!opt.labels, x0 = cat ? -0.5 : Math.min.apply(null, xs), x1 = cat ? opt.labels.length - 0.5 : Math.max(Math.max.apply(null, xs), x0 + 1);
    const X = v => L + (v - x0) / (x1 - x0) * (W - L - R);
    let g = '';
    panels.forEach((p, i) => {
      const y0 = i * (H + GAP - TOP) + TOP, ys = [].concat.apply([], p.series.map(s => s.pts.map(q => q[1]).filter(v => v != null)));
      let lo = p.min != null ? p.min : Math.min.apply(null, ys), hi = p.max != null ? p.max : Math.max.apply(null, ys);
      if (!isFinite(lo) || !isFinite(hi)) { lo = 0; hi = 1; }
      if (hi - lo < 1e-9) hi = lo + 1;
      const tk = niceTicks(lo, hi, 3);
      if (p.max == null && tk.length > 1) { const s = tk[1] - tk[0]; if (hi > tk[tk.length - 1] + s * 0.05) { tk.push(tk[tk.length - 1] + s); } hi = Math.max(hi, tk[tk.length - 1]); }
      const Y = v => y0 + PH - (v - lo) / (hi - lo) * PH;
      p._Y = Y;
      if (p.cap) g += '<text class="cap" x="0" y="' + (y0 - 9) + '">' + esc(p.cap) + '</text>';
      tk.forEach(t => { g += '<line x1="' + L + '" x2="' + (W - R) + '" y1="' + Y(t) + '" y2="' + Y(t) + '" stroke="var(--line)"/><text x="' + (L - 8) + '" y="' + (Y(t) + 4) + '" text-anchor="end">' + f(t, tk[1] - tk[0] < 0.1 ? 2 : tk[1] - tk[0] < 1 ? 1 : 0) + '</text>'; });
      (opt.gaps || []).forEach(q => { const a = X(clamp(q.from, x0, x1)), b = X(clamp(q.to, x0, x1)); g += '<rect x="' + a + '" y="' + y0 + '" width="' + Math.max(2, b - a) + '" height="' + PH + '" fill="var(--muted)" opacity=".14"/>'; });
      const inGap = (a, b) => (opt.gaps || []).some(q => q.from < b && q.to > a);
      p.series.forEach((s, si) => {
        if (p.bars) {
          const slot = (W - L - R) / opt.labels.length, bw = clamp(slot / p.series.length - 3, 2, 22), base = Y(Math.max(0, lo));
          s.pts.forEach(q => {
            if (!q[1]) return;
            const cx = X(q[0]) + (si - (p.series.length - 1) / 2) * (bw + 2), t = Y(q[1]), r = Math.min(4, bw / 2, base - t);
            g += '<path d="M' + (cx - bw / 2) + ' ' + base + 'V' + (t + r) + 'q0 ' + -r + ' ' + r + ' ' + -r + 'h' + (bw - 2 * r) + 'q' + r + ' 0 ' + r + ' ' + r + 'V' + base + 'z" fill="' + s.col + '"/>';
          });
          return;
        }
        let d = '', pen = false, prev = null;
        s.pts.forEach(q => {
          if (q[1] == null) { pen = false; return; }
          if (prev != null && inGap(prev, q[0])) pen = false;
          d += (pen ? 'L' : 'M') + X(q[0]).toFixed(1) + ' ' + Y(q[1]).toFixed(1); pen = true; prev = q[0];
        });
        g += '<path d="' + d + '" fill="none" stroke="' + s.col + '" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>';
        if (s.pts.length < 40 && cat) s.pts.forEach(q => { if (q[1] != null) g += '<circle cx="' + X(q[0]) + '" cy="' + Y(q[1]) + '" r="3.5" fill="' + s.col + '" stroke="var(--card)" stroke-width="2"/>'; });
      });
      (p.marks || []).forEach(m => { if (m.y > hi || m.y < lo) return; g += '<line x1="' + L + '" x2="' + (W - R) + '" y1="' + Y(m.y) + '" y2="' + Y(m.y) + '" stroke="var(--muted)" stroke-dasharray="4 4"/><text x="' + (W - R) + '" y="' + (Y(m.y) - 5) + '" text-anchor="end">' + esc(m.t) + '</text>'; });
    });
    const by = total - 6;
    if (cat) { const every = Math.ceil(opt.labels.length / Math.max(2, Math.floor((W - L) / 58))); opt.labels.forEach((t, i) => { if ((opt.labels.length - 1 - i) % every === 0) g += '<text x="' + X(i) + '" y="' + by + '" text-anchor="middle">' + esc(t) + '</text>'; }); }
    else {
      const k = Math.max(2, Math.floor((W - L) / 90)), mins = [1, 2, 5, 10, 15, 30, 60, 120, 180, 360, 720, 1440].find(m => (x1 - x0) / 60000 / m <= k) || 1440, step = mins * 60000, off = new Date(x0).getTimezoneOffset() * 60000;
      for (let t = Math.ceil((x0 - off) / step) * step + off; t <= x1; t += step) if (X(t) > L + 12 && X(t) < W - R - 12) g += '<text x="' + X(t) + '" y="' + by + '" text-anchor="middle">' + hm(t) + '</text>';
    }
    el.innerHTML = '<svg viewBox="0 0 ' + W + ' ' + total + '" height="' + total + '" role="img" aria-label="' + esc(opt.label || panels.map(p => p.cap).join(', ')) + '">' + g + '<g class="cur"></g></svg><div class="tip hidden"></div>';
    const svg = $('svg', el), cur = $('.cur', el), tip = $('.tip', el);
    const at = v => {
      let xv = v;
      if (cat) xv = clamp(Math.round(v), 0, opt.labels.length - 1);
      let c = '<line x1="' + X(xv) + '" x2="' + X(xv) + '" y1="' + TOP + '" y2="' + (total - 24) + '" stroke="var(--muted)"/>', t = '<b>' + (cat ? esc(opt.labels[xv]) : hm(xv)) + '</b>';
      const gap = (opt.gaps || []).find(q => xv > q.from && xv < q.to);
      if (gap) t += '<br>No data: ' + esc(gap.why || 'connection lost');
      else panels.forEach(p => p.series.forEach(s => {
        const q = nearest(s.pts, xv, cat);
        if (!q || q[1] == null) return;
        if (!p.bars) c += '<circle cx="' + X(q[0]) + '" cy="' + p._Y(q[1]) + '" r="4.5" fill="' + s.col + '" stroke="var(--card)" stroke-width="2"/>';
        t += '<br><i style="background:' + s.col + '"></i>' + esc(s.name) + ' <b>' + f(q[1], p.dec || 0) + '</b> ' + esc(p.unit || '');
      }));
      cur.innerHTML = c; tip.innerHTML = t; tip.classList.remove('hidden');
      tip.style.left = clamp(X(xv) + 12, 0, Math.max(0, W - tip.offsetWidth)) + 'px';
      if (X(xv) + 12 + tip.offsetWidth > W) tip.style.left = Math.max(0, X(xv) - tip.offsetWidth - 12) + 'px';
      tip.style.top = TOP + 'px';
    };
    const off = () => { cur.innerHTML = ''; tip.classList.add('hidden'); };
    svg.addEventListener('pointermove', e => { const b = svg.getBoundingClientRect(), v = clamp(x0 + (e.clientX - b.left - L) / (W - L - R) * (x1 - x0), x0, x1); at(v); if (opt.hover) opt.hover(v); });
    svg.addEventListener('pointerleave', () => { off(); if (opt.hover) opt.hover(null); });
    el.setCursor = v => (v == null ? off() : at(v));
  };
  el._w = 0; draw();
  if (el._ro) el._ro.disconnect();
  el._ro = new ResizeObserver(() => requestAnimationFrame(draw)); el._ro.observe(el);
}
function nearest(pts, x, exact) {
  if (!pts.length) return null;
  let a = 0, b = pts.length - 1;
  while (b - a > 1) { const m = (a + b) >> 1; if (pts[m][0] < x) a = m; else b = m; }
  const q = Math.abs(pts[a][0] - x) <= Math.abs(pts[b][0] - x) ? pts[a] : pts[b];
  return exact && q[0] !== x ? null : q;
}
const legend = list => '<div class="legend">' + list.map(x => '<span><i style="background:' + x[1] + '"></i>' + esc(x[0]) + '</span>').join('') + '</div>';
const dayLabel = d => { const p = String(d).split('-'); return +p[2] + ' ' + ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][+p[1] - 1]; };
// the last k calendar days, with zeros for days the car stood still
function lastDays(rows, k) {
  const by = {}; rows.forEach(r => { by[r.day] = r; });
  const res = [];
  for (let i = k - 1; i >= 0; i--) { const d = new Date(); d.setHours(12); d.setDate(d.getDate() - i); const key = ymd(d); res.push(by[key] || {day: key, km: 0, kwh_out: 0, kwh_in: 0, kwh_regen: 0}); }
  while (res.length > 7 && !res[0].km && !res[0].kwh_in) res.shift();
  return res;
}
