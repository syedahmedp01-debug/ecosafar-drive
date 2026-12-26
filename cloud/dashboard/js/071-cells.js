// ------------------------------------------------------------------ every cell at every battery level, daily use, expected health
// action socMap -> rows: [{soc, n, t, cells: [V] or null, ir: [mΩ] or null, v_lo, v_hi}], one row per whole percent seen.
// Older logs kept only the lowest and highest cell: those are drawn as two lines until full rows arrive.
const CM = {data: {}, mode: 'v'};
const socMapToggle = () => '<div class="seg" style="margin-right:8px">' + [['v', 'Voltage'], ['ir', 'Resistance']].map(x => '<button type="button" data-do="cellMode" class="' + (CM.mode === x[0] ? 'on' : '') + '" ' + arg(x[0]) + '>' + x[1] + '</button>').join('') + '</div>';
ACT.cellMode = m => { CM.mode = m; $$('[data-do=cellMode]').forEach(b => b.classList.toggle('on', b.dataset.arg === m)); socMapDraw(carBy(S.car)); };
function socMapHtml(c) {
  const v = c.vehicle, a = CM.data[v];
  if (!a || (a.rows && Date.now() - a.at > HIST_AGE)) {
    CM.data[v] = Object.assign({}, a, {at: Date.now(), busy: true});
    api('socMap', {vehicle: v}).then(r => { CM.data[v] = {rows: (r.rows || []).sort((x, y) => x.soc - y.soc), note: r.note || '', at: Date.now()}; if (S.car === v) render(true); }, e => { CM.data[v] = {err: needsUpdate(e), at: Date.now()}; if (S.car === v) render(true); });
  }
  const d = CM.data[v];
  if (d.err) return emptyBox('info', d.err);
  if (!d.rows) return loading();
  if (!d.rows.length) return emptyBox('info', 'Nothing stored yet. The table fills up by itself as the car drives and charges through each percent.');
  return '<div id="cmx" data-n="' + d.rows.length + '|' + d.rows[d.rows.length - 1].t + '"></div><div id="cml" style="margin-top:12px"></div><h3 class="h3">Voltage curve of this battery</h3><div id="cvb"></div>';
}
// lowest and highest cell at each percent, also from the older recordings that did not keep every cell
function curveByLevel(all) {
  const el = $('#cvb'), lim = r => (n(r.v_lo) != null && n(r.v_hi) != null ? [r.v_lo, r.v_hi] : r.cells && r.cells.length ? [Math.min.apply(null, r.cells), Math.max.apply(null, r.cells)] : null);
  if (!el) return;
  const b = all.map(r => [Math.round(r.soc), lim(r)]).filter(x => x[1]);
  if (b.length < 2) { el.innerHTML = '<p class="muted">Needs readings at more than one battery level.</p>'; return; }
  el.innerHTML = legend([['Lowest cell', 'var(--c1)'], ['Highest cell', 'var(--c2)']]) + '<div style="margin-top:8px"></div>';
  chart(el.lastChild, [{cap: 'Cell voltage, V', unit: 'V', dec: 3, series: [{name: 'Lowest cell', col: 'var(--c1)', pts: b.map((x, i) => [i, x[1][0]])}, {name: 'Highest cell', col: 'var(--c2)', pts: b.map((x, i) => [i, x[1][1]])}]}], {labels: b.map(x => x[0] + '%'), h: 200, label: 'Cell voltage at each battery percentage'});
}
function socMapDraw(c) {
  const el = $('#cmx'), D = CM.data[c.vehicle]; if (!el || !D || !D.rows || !D.rows.length) return;
  curveByLevel(D.rows);
  const d = {rows: D.rows.filter(r => r.cells && r.cells.length)}, note = D.note ? ' <span class="faint">' + esc(D.note) + '</span>' : '';
  el._w = 0; if (el._ro) { el._ro.disconnect(); el._ro = null; }
  if (!d.rows.length) {
    el.innerHTML = emptyBox('info', 'Not stored cell by cell yet. The table fills up as the car sends its cells. The lowest and highest cell are below.'); $('#cml').innerHTML = '';
    return;
  }
  const N = Math.max.apply(null, d.rows.map(r => r.cells.length)), ir = CM.mode === 'ir', by = {};
  d.rows.forEach(r => { by[Math.round(r.soc)] = r; });
  const val = (r, i) => n(ir ? (r.ir || [])[i] : r.cells[i]), avg = r => { const l = (ir ? r.ir || [] : r.cells).map(n).filter(x => x != null); return l.length ? median(l) : null; };
  // colour: how far the cell is from the middle cell at that percent (one high cell must not make all others look low)
  const diff = []; d.rows.forEach(r => { const m = avg(r); for (let i = 0; i < N; i++) { const x = val(r, i); if (x != null && m) diff.push(Math.abs(ir ? (x - m) / m * 100 : (x - m) * 1000)); } });
  if (!diff.length) { el.innerHTML = emptyBox('info', ir ? 'No cell resistance stored yet. It is measured while the current changes quickly, so it needs some driving.' : 'No cell voltages stored yet.'); $('#cml').innerHTML = ''; return; }
  diff.sort((a, b) => a - b);
  const top = Math.max(ir ? 10 : 5, diff[Math.floor(diff.length * 0.98)]);
  el.classList.add('chart');
  const W = Math.max(560, el.clientWidth), L = 46, cw = (W - L - 8) / 101, ch = 15, H = N * ch + 26;
  let g = '';
  for (let i = 0; i < N; i++) if (i % 4 === 0 || i === N - 1) g += '<text x="' + (L - 8) + '" y="' + (i * ch + 12) + '" text-anchor="end">' + (i + 1) + '</text>';
  for (let p = 0; p <= 100; p += 10) g += '<text x="' + (L + (p + 0.5) * cw) + '" y="' + (H - 6) + '" text-anchor="middle">' + p + '%</text>';
  for (let p = 0; p <= 100; p++) {
    const r = by[p], m = r && avg(r);
    for (let i = 0; i < N; i++) {
      const x = r ? val(r, i) : null, k = x == null || !m ? null : clamp((ir ? (x - m) / m * 100 : (x - m) * 1000) / top, -1, 1);
      g += '<rect x="' + (L + p * cw + 0.4).toFixed(1) + '" y="' + (i * ch + 0.5) + '" width="' + (cw - 0.8).toFixed(1) + '" height="' + (ch - 1) + '" fill="' + (k == null ? 'var(--bg2)' : 'color-mix(in srgb,' + (k > 0 ? 'var(--c2)' : 'var(--c1)') + ' ' + Math.round(Math.abs(k) * 100) + '%,var(--card2))') + '"/>';
    }
  }
  el.style.overflowX = 'auto';
  el.innerHTML = '<svg style="width:' + W + 'px" viewBox="0 0 ' + W + ' ' + H + '" height="' + H + '" role="img" aria-label="' + (ir ? 'Resistance' : 'Voltage') + ' of each cell at each battery percentage">' + g + '</svg><div class="tip hidden"></div>';
  $('#cml').innerHTML = '<div class="toolbar" style="margin:0"><span class="muted sm-t">Rows are cells 1 to ' + N + ', columns are battery levels.</span><span class="grow"></span>' + legend([[(ir ? Math.round(top) + '%' : Math.round(top) + ' mV') + ' below the others', 'var(--c1)'], ['same as the others', 'var(--card2)'], [(ir ? Math.round(top) + '%' : Math.round(top) + ' mV') + ' above', 'var(--c2)']]) + '</div><p class="note">' + socMapWords(d.rows, val, avg, N, ir) + note + '</p>';
  const svg = $('svg', el), tip = $('.tip', el);
  svg.addEventListener('pointermove', e => {
    const b = svg.getBoundingClientRect(), p = Math.floor((e.clientX - b.left - L) / cw), i = Math.floor((e.clientY - b.top) / ch), r = by[p];
    if (!r || i < 0 || i >= N) { tip.classList.add('hidden'); return; }
    const m = avg(r), x = val(r, i);
    tip.innerHTML = '<b>Cell ' + (i + 1) + ' at ' + p + '%</b><br>' + f(r.cells[i], 3) + ' V' + (n((r.ir || [])[i]) != null ? ', ' + f(r.ir[i], 2) + ' mΩ' : '') + (x != null && m ? '<br>' + (ir ? f((x - m) / m * 100) + '% from the middle cell' : f((x - m) * 1000) + ' mV from the middle cell') : '') + (r.t ? '<br><span class="faint">' + dt(r.t) + '</span>' : '');
    tip.classList.remove('hidden');
    tip.style.left = clamp(e.clientX - b.left + 14, 0, W - tip.offsetWidth - 4) + 'px'; tip.style.top = clamp(e.clientY - b.top + 14, 0, H - tip.offsetHeight) + 'px';
  });
  svg.addEventListener('pointerleave', () => tip.classList.add('hidden'));
}
// the cell that is most often the odd one out
function socMapWords(rows, val, avg, N, ir) {
  const off = []; for (let i = 0; i < N; i++) { const l = rows.map(r => { const x = val(r, i), m = avg(r); return x == null || !m ? null : ir ? (x - m) / m * 100 : (x - m) * 1000; }).filter(x => x != null); off.push(l.length ? sum(l) / l.length : 0); }
  const lo = off.indexOf(Math.min.apply(null, off)), hi = off.indexOf(Math.max.apply(null, off)), u = ir ? '%' : ' mV', k = many(rows.length, 'level') + ' of 101 stored so far. ';
  if (ir) return k + 'Highest resistance: cell <b>' + (hi + 1) + '</b>, ' + f(off[hi]) + u + ' above the middle cell. A cell that keeps climbing here is ageing faster than the rest.';
  return k + 'Lowest most of the time: cell <b>' + (lo + 1) + '</b> (' + f(off[lo], 1) + u + '). Highest: cell <b>' + (hi + 1) + '</b> (+' + f(off[hi], 1) + u + '). The lowest cell ends the drive, the highest one ends the charge.';
}

const useRows = r => { const u = r.analysis && r.analysis.soc_daily; return u && u.length ? u.slice().sort((a, b) => (a.day < b.day ? -1 : 1)).slice(-30) : null; };
function useHtml(r) {
  const u = useRows(r);
  if (!u) return emptyBox('chart', 'Daily percentages appear once your server script is updated and the car has driven.');
  const d = u.filter(x => n(x.used) > 0), full = d.length ? sum(d, x => x.used) / d.length : 0;
  return legend([['Used', 'var(--c1)'], ['Charged', 'var(--c2)']]) + '<div id="cus" data-n="' + sum(u, x => (n(x.used) || 0) + (n(x.charged) || 0)).toFixed(1) + '"></div><p class="note">About <b>' + f(full) + '%</b> on a day with driving' + (full ? ', so a full battery lasts around ' + f(100 / full, 1) + ' such days' : '') + '.</p>';
}
function useDraw(r) { const u = useRows(r); if (u) dayChart('cus', [['Used', 'used', 'var(--c1)'], ['Charged', 'charged', 'var(--c2)']], '%', 0, u); }
