// What the browser tests share: the real firmware as a program (live.cpp), the real server script (google.js), a browser, small helpers.
const {chromium} = require('playwright'), {spawn} = require('child_process'), http = require('http'), path = require('path'), sky = require('./weather');
const URL_ = 'https://script.google.com/macros/s/TEST/exec';
const wait = ms => new Promise(r => setTimeout(r, ms));
const until = async (f, ms = 15000) => { for (const end = Date.now() + ms; Date.now() < end; await wait(150)) { const v = await f().catch(() => null); if (v) return v; } return null; };
const fetchIt = (port, method, url, body, headers) => new Promise((y, n) => {
  const q = http.request({port, method, path: url, headers: Object.assign({}, headers, body ? {'Content-Length': Buffer.byteLength(body)} : {})}, r => { let d = ''; r.on('data', c => { d += c; }); r.on('end', () => y({status: r.statusCode, location: r.headers.location, text: d})); });
  q.on('error', n);
  q.end(body);
});

// play gets everything below; hours: how long the inverter has already lived
module.exports = async (hours, play) => {
  const [, , program, shots] = process.argv, BOX = 8200 + process.pid % 300 * 2, SRV = BOX + 1;
  let good = 0, bad = 0, said = '', pages = [];
  const errors = [];
  const check = (ok, what) => { ok ? good++ : bad++; if (!ok) console.log('  FAIL  ' + what); return ok; };
  const server = spawn('node', [path.join(__dirname, 'google.js'), String(SRV)], {stdio: ['ignore', 'ignore', 'inherit']});
  const box = spawn(program, ['twin', String(hours)], {env: Object.assign({}, process.env, {SIM_PORT: String(BOX), SIM_SERVER: String(SRV)}), stdio: ['pipe', 'pipe', 'ignore']});
  box.stdout.on('data', d => { said += d; });
  const browser = await chromium.launch();
  const stage = {
    BOX, SRV, URL_, check, wait, until, fetchIt, box, server, browser, errors, sky,
    // one line for the pretend inverter, see live.cpp
    tell: async line => { const n = said.length; box.stdin.write(line + '\n'); await until(async () => said.slice(n).includes('ok ' + line)); return said.slice(n).split('\n')[0]; },
    google: async (method, url, body) => { let r = await fetchIt(SRV, method, url.replace(/^https:\/\/[^/]+/, ''), body); if (r.status === 302) r = await fetchIt(SRV, 'GET', r.location.replace(/^https:\/\/[^/]+/, '')); return r; },
    page: async options => {
      const c = await browser.newContext(Object.assign({viewport: {width: 390, height: 844}, deviceScaleFactor: 1.5, timezoneId: 'Asia/Karachi', acceptDownloads: false}, options)), p = await c.newPage();
      p.setDefaultTimeout(12000);
      await p.route(sky.hosts, r => { const a = sky.answer(r.request().url()); return r.fulfill({status: a.status, body: a.text, headers: {'Access-Control-Allow-Origin': '*', 'Content-Type': 'application/json'}}); });
      p.on('pageerror', e => errors.push(e.message));
      pages.push(p);
      return p;
    },
    shot: (p, name) => shots && p.screenshot({path: path.join(shots, name + '.png')}),
    text: (p, sel) => p.textContent(sel).then(t => t.replace(/\s+/g, ' ').trim()),
    tab: (p, t) => p.click(`#nav [data-do="tab:${t}"]`),
    pin: async (p, n) => { await p.waitForSelector('#pinbox[open]'); await p.fill('#pin', n); await p.click('#pinform .main'); },
    part: async (name, f) => {
      const b = bad, g = good, t = Date.now();
      for (const q of pages) await q.evaluate(() => document.querySelectorAll('dialog[open]').forEach(d => d.close()));
      try { await f(); } catch (e) { check(false, name + ': ' + e.message.split('\n').slice(0, 3).join(' ')); }
      console.log(`${name.padEnd(34)} ${good - g} checks${bad > b ? '  FAILED' : ''}  ${((Date.now() - t) / 1000).toFixed(0)} s`);
      return bad === b;
    }
  };
  try {
    if (check(await until(async () => said.includes('ready'), 30000), 'the firmware starts')) await play(stage);
    check(errors.length === 0, 'no script errors: ' + errors.join(' | '));
  } catch (e) {
    check(false, e.stack);
  } finally {
    await browser.close();
    box.kill();
    server.kill();
  }
  console.log(`${good} of ${good + bad} checks passed`);
  process.exit(bad ? 1 : 0);
};
