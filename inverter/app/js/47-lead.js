// ---------------------------------------------------------------- the lead-acid battery: its size today, and how long it lasts
// After Copetti, Lorenzo and Chenlo, "A general battery model for PV system simulation" (1993), with the inner resistance learned as well.
// Only arithmetic, tested in test/learn_test.js. A battery here is z = {c: Ah it gives in 10 hours, e: volt of a full cell at rest, r: its resistance against an ordinary one}
const roomAt = (a, c) => 1.67 * c / (1 + .67 * Math.pow(Math.max(.5, a) / (c / 10), .9));  // Ah it gives at that current until it is empty
const sagOf = (s, a, c) => a / c * (4 / (1 + Math.pow(Math.max(0, a), 1.3)) + .27 / Math.pow(Math.max(.03, s), 1.5) + .02);
const cellV = (s, a, z) => z.e - .12 * (1 - s) - z.r * sagOf(s, a, z.c);  // the voltage of one cell with the share s left in it, while a Ampere flow out
const seek = (low, high, more, n) => { for (let k = 0; k < (n || 16); k++) { const m = (low + high) / 2; if (more(m)) low = m; else high = m; } return low; };

// A line of the diary: how much one use took out of the battery, and how the voltage fell. See battery.h
function readUse(e) {
  const f = String(e[3]).split(' ').map(Number);
  return f.length < 14 || !(f[2] > 0) ? null : {from: f[0], min: f[1], ah: f[2], wh: f[3], endV: f[4], endA: f[5], lowV: f[6], firstAh: f[7], firstV: f[8], firstA: f[9], mohm: f[10], missing: f[11], socFrom: f[12], socTo: f[13], empty: / low$/.test(e[3])};
}
function usesOf(events) {  // the same use can come twice after a restart
  const by = {};
  for (const e of events) if (e[2] === 'use') { const u = readUse(e); if (u) by[u.from] = u; }
  return Object.values(by).sort((a, b) => a.from - b.from);
}

// Which battery explains the voltages of all uses best? cells: 24 for 48 V. Returns the battery with .near, all sizes that explain them nearly as well, or null.
function* findSize(uses, cells, now) {
  const points = uses.filter(u => u.ah >= 8 && u.endV > 0 && u.from > now - 200 * 86400 && u.from < now).slice(-40).map(u => ({
    a: u.ah / Math.max(.2, u.min / 60), known: u.missing > 0, start: Math.max(0, u.missing - u.ah), took: u.ah, first: u.firstAh, fv: u.firstV / cells, fa: u.firstA, v: u.endV / cells, i: u.endA,
    w: Math.pow(.5, (now - u.from) / (45 * 86400))}));  // the battery of today, not of last year
  if (!points.length) return null;
  // the law of the battery is never quite that of the book: more than five evenings do not make it surer
  const all = points.reduce((s, p) => s + p.w, 0), trust = Math.min(5, all) / all / .015 / .015, line = [];
  for (let c = 10; c < 1300; c *= 1.03) {
    let best = null;
    for (const r of [.35, .45, .6, .8, 1, 1.25, 1.6, 2, 2.6, 3.3]) {
      let e = 2.1, off = 0;
      for (let turn = 0; turn < 3; turn++) {  // the e that fits best, then again without the evenings that fit badly
        const need = [];
        for (const p of points) {
          const room = roomAt(p.a, c), rest = (out, v, i) => v + .12 * out / room + r * sagOf(1 - out / room, i, c);
          let start = p.start;
          if (!p.known) {  // nobody knows how full it was: the voltage at the beginning tells it
            if (!(p.fv > 1)) continue;
            start = seek(0, room, m => rest(m + p.first, p.fv, p.fa) < e, 9);
          } else if (p.fv > 1) need.push([rest(start + p.first, p.fv, p.fa), .5 * p.w * trust]);
          need.push([rest(start + p.took, p.v, p.i), p.w * trust]);
        }
        let sw = 2500, sx = 2.1 * 2500;  // 2.10 V, give or take 0.02
        for (const [y, w] of need) { const d = (y - e) / .015, q = turn ? w / (1 + d * d / 9) : w; sw += q; sx += q * y; }
        e = sx / sw;
        off = Math.pow(Math.log(r) / .35, 2) + Math.pow((e - 2.1) / .02, 2);
        for (const [y, w] of need) off += w * .002025 * Math.log(1 + Math.pow((y - e) / .015, 2) / 9);
      }
      if (!best || off < best.off) best = {off, e, r, c};
    }
    line.push(best);
    yield;
  }
  const top = line.reduce((a, b) => b.off < a.off ? b : a);
  return Object.assign({near: line.filter(x => x.off < top.off + 2.7), n: points.length}, top);
}
// What the test on its label would give today: a twentieth of the label as current, until 1.75 V a cell
function labelAh(z, label) {
  const a = label / 20, room = roomAt(a, z.c);
  return room * seek(0, 1, m => cellV(1 - m, a, z) > 1.75);
}
// The same without a label: the size that it would carry on its label today
const sizeOf = z => { let ah = z.c; for (let k = 0; k < 6; k++) ah = labelAh(z, ah); return ah; };
// [now, at least, at most] in Ah, or null while the uses were too shallow to say it. The three sixths more or less are for the book's law.
function sizeNow(z, label) {
  if (!z) return null;
  const of = x => label ? labelAh(x, label) : sizeOf(x), r = [of(z), of(z.near[0]) * .87, of(z.near[z.near.length - 1]) * 1.15];
  return r[2] / r[1] < 2.6 ? r : null;
}

// Ah that are missing now when nobody has counted: from the voltage under the present load
const missingBy = (v, a, z, cells) => { const room = roomAt(a, z.c); return room * seek(0, 1, m => cellV(1 - m, Math.max(0, a), z) > v / cells); };
// Lets the hours pass, in steps of ten minutes. o: {missing: Ah now, z, cells, watt(t): what the home needs from the battery (below 0: the sun has that much left),
// limit: volt at which the battery stops, from, hours, most: A of charging}
// Returns {t: when it is empty (null: not within the time), wh: what it gives until then, full: when it is full, steps: [[t, Ah missing, watt that nothing could take]]}
function runOn(o) {
  const {z, cells} = o, r = {t: null, wh: 0, full: null, steps: []};
  let out = o.missing, slow = 0, v = z.e * cells;
  for (let t = o.from; t < o.from + o.hours * HOUR; t += 600) {
    const w = o.watt(t);
    let spare = 0;
    if (w <= 0) {  // the fuller it is, the less it takes
      const a = Math.min(-w / (cells * 2.28), o.most || 999, out / 1.5 + .5);
      out = Math.max(0, out - a / 6 * .88);
      spare = Math.max(0, -w - a * cells * 2.28);
      if (r.full == null && out < .04 * z.c) r.full = t;
      if (out < .5 * z.c) slow = 0;
    } else if (r.t == null) {
      let a = w / v;
      slow = slow ? slow + (a - slow) / 6 : a;
      const s = 1 - out / roomAt(slow, z.c);
      v = Math.max(cells * 1.5, cellV(s, a, z) * cells);
      if (v <= o.limit || s <= .02) r.t = t;
      else { a = w / v; out += a / 6; r.wh += w / 6; }
    }
    r.steps.push([t, out, spare]);
  }
  return r;
}
