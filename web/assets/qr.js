// A QR code as a grid of true/false: EcoQr('text') -> [[bool]]. Bytes, error correction M (15 %), up to
// version 10 (213 bytes), after ISO/IEC 18004. EcoQr.svg('text') draws it with its quiet zone.
(function (root) {
  'use strict';
  const ECC = [0, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26], BLOCKS = [0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5], TOTAL = [0, 26, 44, 70, 100, 134, 172, 196, 242, 292, 346];
  const ALIGN = [[], [], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34], [6, 22, 38], [6, 24, 42], [6, 26, 46], [6, 28, 50]];
  const EXP = new Uint8Array(512), LOG = new Uint8Array(256);
  for (let i = 0, x = 1; i < 255; i++) { EXP[i] = EXP[i + 255] = x; LOG[x] = i; x = x & 128 ? (x << 1) ^ 0x11d : x << 1; }
  const mul = (a, b) => (a && b ? EXP[LOG[a] + LOG[b]] : 0);
  function remainder(data, n) { // Reed-Solomon
    let g = [1];
    for (let i = 0; i < n; i++) { const q = new Array(g.length + 1).fill(0); g.forEach((c, j) => { q[j] ^= c; q[j + 1] ^= mul(c, EXP[i]); }); g = q; }
    const r = data.concat(new Array(n).fill(0));
    for (let i = 0; i < data.length; i++) { const f = r[i]; if (f) g.forEach((c, j) => { r[i + j] ^= mul(c, f); }); }
    return r.slice(data.length);
  }
  function EcoQr(text) {
    const bytes = Array.from(new TextEncoder().encode(text));
    let v = 1; while (v <= 10 && bytes.length + 2 + (v > 9 ? 1 : 0) > TOTAL[v] - ECC[v] * BLOCKS[v]) v++;
    if (v > 10) throw new Error('too long for this QR code');
    const room = TOTAL[v] - ECC[v] * BLOCKS[v], bits = [], put = (x, n) => { for (let i = n - 1; i >= 0; i--) bits.push((x >> i) & 1); };
    put(4, 4); put(bytes.length, v > 9 ? 16 : 8); bytes.forEach(b => put(b, 8)); put(0, Math.min(4, room * 8 - bits.length)); while (bits.length % 8) bits.push(0);
    const data = []; for (let i = 0; i < bits.length; i += 8) data.push(parseInt(bits.slice(i, i + 8).join(''), 2));
    for (let p = 0xec; data.length < room; p ^= 0xec ^ 0x11) data.push(p);
    const n = BLOCKS[v], short = Math.floor(room / n), long = room % n, parts = [];
    for (let i = 0, k = 0; i < n; i++) { const len = short + (i >= n - long ? 1 : 0), d = data.slice(k, k + len); k += len; parts.push([d, remainder(d, ECC[v])]); }
    const words = [];
    for (let i = 0; i <= short; i++) parts.forEach(p => { if (i < p[0].length) words.push(p[0][i]); });
    for (let i = 0; i < ECC[v]; i++) parts.forEach(p => words.push(p[1][i]));

    const s = v * 4 + 17, m = Array.from({ length: s }, () => new Array(s).fill(false)), fixed = m.map(r => r.slice());
    const set = (x, y, on) => { if (x >= 0 && y >= 0 && x < s && y < s) { m[y][x] = !!on; fixed[y][x] = true; } };
    for (let i = 0; i < s; i++) { set(6, i, i % 2 === 0); set(i, 6, i % 2 === 0); }
    [[3, 3], [s - 4, 3], [3, s - 4]].forEach(c => { for (let dy = -4; dy <= 4; dy++) for (let dx = -4; dx <= 4; dx++) { const d = Math.max(Math.abs(dx), Math.abs(dy)); set(c[0] + dx, c[1] + dy, d !== 2 && d !== 4); } });
    ALIGN[v].forEach((y, i, a) => a.forEach((x, j) => { if ((!i && !j) || (!i && j === a.length - 1) || (i === a.length - 1 && !j)) return; for (let dy = -2; dy <= 2; dy++) for (let dx = -2; dx <= 2; dx++) set(x + dx, y + dy, Math.max(Math.abs(dx), Math.abs(dy)) !== 1); }));
    const format = mask => { // level M is 00
      let r = mask; for (let i = 0; i < 10; i++) r = (r << 1) ^ ((r >> 9) * 0x537); const b = ((mask << 10) | r) ^ 0x5412, bit = i => (b >> i) & 1;
      for (let i = 0; i < 6; i++) set(8, i, bit(i)); set(8, 7, bit(6)); set(8, 8, bit(7)); set(7, 8, bit(8)); for (let i = 9; i < 15; i++) set(14 - i, 8, bit(i));
      for (let i = 0; i < 8; i++) set(s - 1 - i, 8, bit(i)); for (let i = 8; i < 15; i++) set(8, s - 15 + i, bit(i)); set(8, s - 8, true);
    };
    format(0);
    if (v >= 7) { let r = v; for (let i = 0; i < 12; i++) r = (r << 1) ^ ((r >> 11) * 0x1f25); const b = (v << 12) | r; for (let i = 0; i < 18; i++) { const on = (b >> i) & 1, a = s - 11 + i % 3, c = Math.floor(i / 3); set(a, c, on); set(c, a, on); } }
    let k = 0;
    for (let right = s - 1; right >= 1; right -= 2) { if (right === 6) right = 5; for (let q = 0; q < s; q++) for (let j = 0; j < 2; j++) { const x = right - j, y = ((right + 1) & 2) === 0 ? s - 1 - q : q; if (!fixed[y][x] && k < words.length * 8) { m[y][x] = !!((words[k >> 3] >> (7 - (k & 7))) & 1); k++; } } }
    const MASK = [(x, y) => (x + y) % 2, (x, y) => y % 2, x => x % 3, (x, y) => (x + y) % 3, (x, y) => (Math.floor(x / 3) + Math.floor(y / 2)) % 2, (x, y) => x * y % 2 + x * y % 3, (x, y) => (x * y % 2 + x * y % 3) % 2, (x, y) => ((x + y) % 2 + x * y % 3) % 2];
    const flip = i => { for (let y = 0; y < s; y++) for (let x = 0; x < s; x++) if (!fixed[y][x] && MASK[i](x, y) === 0) m[y][x] = !m[y][x]; };
    const cost = () => {
      let c = 0, dark = 0;
      const line = f => { let run = 1, h = ''; for (let i = 0; i < s; i++) { h += f(i) ? 1 : 0; if (i && f(i) === f(i - 1)) { run++; if (run === 5) c += 3; else if (run > 5) c++; } else run = 1; } for (let i = h.indexOf('1011101'); i >= 0; i = h.indexOf('1011101', i + 1)) if ('0000'.startsWith(h.slice(Math.max(0, i - 4), i)) || '0000'.startsWith(h.slice(i + 7, i + 11))) c += 40; };
      for (let y = 0; y < s; y++) { line(i => m[y][i]); line(i => m[i][y]); for (let x = 0; x < s; x++) { if (m[y][x]) dark++; if (x && y && m[y][x] === m[y][x - 1] && m[y][x] === m[y - 1][x] && m[y][x] === m[y - 1][x - 1]) c += 3; } }
      return c + 10 * Math.floor(Math.abs(dark * 20 - s * s * 10) / (s * s));
    };
    let best = 0, low = Infinity;
    for (let i = 0; i < 8; i++) { flip(i); format(i); const c = cost(); if (c < low) { low = c; best = i; } flip(i); }
    flip(best); format(best);
    return m;
  }
  EcoQr.svg = function (text, colour) {
    const m = EcoQr(text), s = m.length + 8;
    let d = '';
    m.forEach((r, y) => { for (let x = 0; x < r.length; x++) if (r[x]) { let w = 1; while (r[x + w]) w++; d += 'M' + (x + 4) + ' ' + (y + 4) + 'h' + w + 'v1h-' + w + 'z'; x += w; } });
    return '<svg viewBox="0 0 ' + s + ' ' + s + '" shape-rendering="crispEdges" role="img" aria-label="QR"><path fill="#fff" d="M0 0h' + s + 'v' + s + 'H0z"/><path fill="' + (colour || '#0a2a38') + '" d="' + d + '"/></svg>';
  };
  if (typeof module === 'object' && module.exports) module.exports = EcoQr; else root.EcoQr = EcoQr;
})(typeof window === 'object' ? window : this);
