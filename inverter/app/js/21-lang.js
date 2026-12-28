// ---------------------------------------------------------------- the language
// The pages are written in English. With Urdu chosen, every text passes through here at the moment it is shown:
// numbers, times, dates and money by rule (amounts), everything else by the table in 22-urdu.js, whole or sentence by sentence.
// What comes from outside (the name of a box, a network, a town) is marked by named() and stays as it is.
let urdu = null;  // while Urdu is on: {whole, parts, seen, missing}

const chosenLang = () => store.get('lang', /^ur/i.test(navigator.language || '') ? 'ur' : 'en');
function speak(lang) {
  const root = document.documentElement;
  root.lang = lang;
  root.dir = lang === 'ur' ? 'rtl' : 'ltr';
  urdu = lang === 'ur' ? learnWords(URDU) : null;
}
function learnWords(table) {
  const whole = new Map(), parts = [], letters = t => t.replace(/<\/?b>|\{\}|[^A-Za-z]/g, '').length;
  for (const row of table.split('\n')) {
    const at = row.indexOf(' = ');
    if (at < 1 || row.startsWith('//')) continue;
    const en = row.slice(0, at), ur = row.slice(at + 3);
    if (!en.includes('{}')) { whole.set(en, apart(ur)); continue; }
    const bits = en.split('{}');
    parts.push({ur, first: bits[0], weight: letters(en), re: new RegExp('^' + bits.map(b => b.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('(.+?)') + '$')});
  }
  parts.sort((a, b) => b.weight - a.weight);  // the most exact first
  return {whole, parts, seen: new Map(), missing: new Set()};
}

// A number with its unit, a sign with its number and an address read from left to right, also inside a line that runs the other way.
const apart = t => t.replace(/\u2066[^\u2069]*\u2069|https?:[^\s،,]+|(^|[^\w.,+-])((?:≈ )?[+-]?\d[\d.,]*\s?(?:kWh?|W|VA|V|Ah|A|[GM]?Hz|%|°C|°|mΩ)(?![A-Za-z])|[+-]\d[\d.,]*)/g, (all, before, amount) => amount ? before + '\u2066' + amount + '\u2069' : all[0] === 'h' ? '\u2066' + all + '\u2069' : all);

const named = v => { v = String(v == null ? '' : v); return urdu && v ? '\u2068' + v.replace(/[\u2066-\u2069]/g, '') + '\u2069' : v; };
const boxName = n => !n || n === 'My inverter' || n === 'New box' ? n || 'My inverter' : named(n);

// A piece of page in the language of the owner. Texts end at every tag but <b>, which may stand inside a sentence.
function dress(html) {
  if (!urdu) return tidy(html);
  const names = [];
  let out = '', run = '', chart = false;  // chart: a text drawn in a chart, whose lines begin on the left
  const flush = () => { const u = run && textInUrdu(run); out += chart && /[\u0600-\u06ff]/.test(u) ? '\u2067' + u + '\u2069' : u; run = ''; };
  html = html.replace(/\u2068[^\u2069]*\u2069/g, m => String.fromCharCode(0xE000 + names.push(m) - 1));
  for (const bit of html.split(/(<[^>]*>)/)) {
    if (bit[0] !== '<' || bit === '<b>' || bit === '</b>') run += bit;
    else { flush(); chart = bit.startsWith('<text'); out += bit.replace(/ (aria-label|aria-valuetext|placeholder|title)="([^"]*)"/g, (_, k, v) => ` ${k}="${textInUrdu(v).replace(/"/g, '&quot;')}"`); }
  }
  flush();
  return tidy(out).replace(/[\uE000-\uF8FF]/g, c => names[c.charCodeAt(0) - 0xE000]);
}
const words = t => urdu ? dress(t) : t;  // a text that is not part of a page

function textInUrdu(run) {
  const t = run.trim();
  if (!/[A-Za-z]/.test(t)) return apart(run);
  const at = run.indexOf(t), key = t.replace(/&#39;/g, "'").replace(/&quot;/g, '"').replace(/\s+/g, ' ');
  let u = toUrdu(key);
  if (u == null) u = sentences(key).map(s => { const x = toUrdu(s); if (x == null) urdu.missing.add(s); return x == null ? '\u2066' + s + '\u2069' : x; }).join(' ');
  return run.slice(0, at) + u + run.slice(at + t.length);
}
function toUrdu(t) {  // null when it is not known
  const {whole, seen} = urdu;
  if (whole.has(t)) return whole.get(t);
  if (seen.has(t)) return seen.get(t);
  if (seen.size > 4000) seen.clear();
  seen.set(t, null);
  const u = findUrdu(t);
  seen.set(t, u);
  return u;
}
function findUrdu(t) {
  const {whole, parts} = urdu, other = t[0] === t[0].toLowerCase() ? t[0].toUpperCase() + t.slice(1) : t[0].toLowerCase() + t.slice(1);
  if (whole.has(other)) return whole.get(other);
  const n = t.includes(' → ') ? null : amounts(t);
  if (n != null) return n;
  for (const p of parts) {
    if (!t.startsWith(p.first)) continue;
    const m = p.re.exec(t);
    if (!m || m.slice(1).some(h => sentences(h).length > 1)) continue;  // what changes is never longer than a sentence
    const holes = m.slice(1).map(toUrdu);
    if (!holes.includes(null)) return apart(fill(p.ur, holes));
  }
  for (const re of [/^([^<]+)( <b>)(.+)(<\/b>)$/, /^(.+)( \()([^()]+)(\))$/]) {  // a label and its value, a name and its code
    const m = re.exec(t), x = m && toUrdu(m[1]), y = m && toUrdu(m[3]);
    if (x != null && y != null) return x + m[2] + y + m[4];
  }
  const b = /^((?:<\/?b>)*)(.*?)((?:<\/?b>)*)$/.exec(t);
  if (b[1] || b[3]) { const x = b[2] && toUrdu(b[2]); return x == null ? null : b[1] + x + b[3]; }
  const s = sentences(t);
  if (s.length > 1) { const x = s.map(toUrdu); return x.includes(null) ? null : x.join(' '); }
  if (/[^.]\.$/.test(t)) { const x = toUrdu(t.slice(0, -1)); if (x != null) return x + '۔'; } else if (whole.has(t + '.')) return whole.get(t + '.').replace(/۔$/, '');
  for (const [cut, with_] of [[' → ', ' سے '], [': ', ': '], [', ', '، '], [' and ', ' اور ']]) {  // put together from two texts
    const i = t.indexOf(cut);
    if (i < 1) continue;
    const x = toUrdu(t.slice(0, i)), y = toUrdu(t.slice(i + cut.length));
    if (x != null && y != null) return x + with_ + y;
  }
  return null;
}
function sentences(t) {
  const out = [], end = /[.?!](?:<\/b>)? (?=[A-Z0-9"<\uE000-\uF8FF])/g;
  let from = 0, m;
  while ((m = end.exec(t))) { out.push(t.slice(from, end.lastIndex - 1)); from = end.lastIndex; }
  return out.concat(t.slice(from));
}
const fill = (ur, holes) => { let n = 0; return ur.replace(/\{(\d?)\}/g, (_, k) => holes[k ? k - 1 : n++]).replace(/(گھنٹ|مہین)[ہے] (?=(?:کے|کی|کا|تک|سے|میں)(?:\s|$|۔))/g, '$1ے '); };

// Numbers with what they count. null when something else is in the text.
const UR_MONTHS = {Jan: 'جنوری', Feb: 'فروری', Mar: 'مارچ', Apr: 'اپریل', May: 'مئی', Jun: 'جون', Jul: 'جولائی', Aug: 'اگست', Sep: 'ستمبر', Oct: 'اکتوبر', Nov: 'نومبر', Dec: 'دسمبر'};
const UR_DAYS = {Mon: 'پیر', Tue: 'منگل', Wed: 'بدھ', Thu: 'جمعرات', Fri: 'جمعہ', Sat: 'ہفتہ', Sun: 'اتوار'};
const partOfDay = (at, half) => { const h = parseInt(at, 10) % 12 + (half === 'pm' ? 12 : 0); return h < 5 || h >= 20 ? 'رات' : h < 12 ? 'صبح' : h < 16 ? 'دوپہر' : 'شام'; };
function amounts(t) {
  const M = '(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*', H = '(\\d+(?::\\d\\d)?) (am|pm)', say = (at, half) => partOfDay(at, half) + '\u00a0' + at;
  t = t.replace(/\bnoon\b/g, '12 pm')
    .replace(/(\d+ [A-Z][a-z]+ \d+:\d\d [ap]m) to (\d+ [A-Z][a-z]+ \d+:\d\d [ap]m)/g, '$1 سے $2 تک')
    .replace(new RegExp(H + ' to ' + H, 'g'), (_, a, x, b, y) => `${say(a, x)} سے ${partOfDay(a, x) === partOfDay(b, y) ? b : say(b, y)} تک`)
    .replace(new RegExp(H, 'g'), (_, a, x) => say(a, x))
    .replace(/\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*,? (?=\d)/g, (_, d) => UR_DAYS[d] + ' ')
    .replace(new RegExp('(\\d) ' + M, 'g'), (_, d, m) => d + '\u00a0' + UR_MONTHS[m])
    .replace(new RegExp('\\b' + M + ' (?=\\d{4})', 'g'), (_, m) => UR_MONTHS[m] + ' ')
    .replace(/\bRs (\d[\d,.]*)/g, '$1\u00a0روپے').replace(/(\d) units?\b/g, '$1\u00a0یونٹ')
    .replace(/(\d+) h\b/g, (_, n) => n + '\u00a0' + (n === '1' ? 'گھنٹہ' : 'گھنٹے')).replace(/(\d) min\b/g, '$1\u00a0منٹ').replace(/(\d) s\b/g, '$1\u00a0سیکنڈ')
    .replace(/(\d) days?\b/g, '$1\u00a0دن').replace(/(\d+) months?\b/g, (_, n) => n + '\u00a0' + (n === '1' ? 'مہینہ' : 'مہینے'))
    .replace(/(\d) to (?=\d)/g, '$1 سے ');
  t = apart(t);
  if (/[A-Za-z]/.test(t.replace(/\u2066[^\u2069]*\u2069|<\/?b>|\b[A-Z0-9]{2,}b?\b/g, ''))) return null;
  return t.replace(/, (?=\S)/g, '، ').replace(/([\u0600-\u06ff\u2069])\.$/, '$1۔');
}
