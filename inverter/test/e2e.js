// The real app in a browser, the real firmware (live.cpp) and the real server script (google.js) together.
//   node inverter/test/e2e.js <the program made from live.cpp> [folder for screenshots]
const {chromium} = require('playwright'), {spawn} = require('child_process'), fs = require('fs'), http = require('http'), os = require('os'), path = require('path'), {load} = require('./google');
const [, , program, shots] = process.argv, BOX = 8200 + process.pid % 300 * 2, SRV = BOX + 1, URL_ = 'https://script.google.com/macros/s/TEST/exec';
let good = 0, bad = 0;
const check = (ok, what) => { ok ? good++ : bad++; if (!ok) console.log('  FAIL  ' + what); return ok; };
const wait = ms => new Promise(r => setTimeout(r, ms));
const until = async (f, ms = 15000) => { for (const end = Date.now() + ms; Date.now() < end; await wait(150)) { const v = await f().catch(() => null); if (v) return v; } return null; };
const fetchIt = (port, method, url, body) => new Promise((y, n) => { const q = http.request({port, method, path: url, headers: body ? {'Content-Length': Buffer.byteLength(body)} : {}}, r => { let d = ''; r.on('data', c => { d += c; }); r.on('end', () => y({status: r.statusCode, location: r.headers.location, text: d})); }); q.on('error', n); q.end(body); });
const google = async (method, url, body) => { let r = await fetchIt(SRV, method, url.replace(/^https:\/\/[^/]+/, ''), body); if (r.status === 302) r = await fetchIt(SRV, 'GET', r.location.replace(/^https:\/\/[^/]+/, '')); return r; };

(async () => {
  const server = spawn('node', [path.join(__dirname, 'google.js'), String(SRV)], {stdio: 'inherit'});
  const box = spawn(program, ['twin', '48'], {env: Object.assign({}, process.env, {SIM_PORT: String(BOX), SIM_SERVER: String(SRV)}), stdio: ['pipe', 'pipe', 'ignore']});
  let said = '';
  box.stdout.on('data', d => { said += d; });
  const tell = async line => { const n = said.length; box.stdin.write(line + '\n'); await until(async () => said.slice(n).includes('ok ' + line)); return said.slice(n).split('\n')[0]; };
  const browser = await chromium.launch();
  const errors = [];
  const person = async (options = {}) => {
    const c = await browser.newContext(Object.assign({viewport: {width: 390, height: 844}, deviceScaleFactor: 1.5, timezoneId: 'Asia/Karachi', acceptDownloads: false}, options)), p = await c.newPage();
    p.setDefaultTimeout(12000);
    pages.push(p);
    p.on('pageerror', e => errors.push(e.message));
    await p.route('https://script.google.com/**', async r => { const a = await google(r.request().method(), r.request().url(), r.request().postData()); await r.fulfill({status: a.status, body: a.text, headers: {'Access-Control-Allow-Origin': '*', 'Content-Type': 'text/plain'}}); });
    return p;
  };
  const shot = (p, name) => shots && p.screenshot({path: path.join(shots, name + '.png')});
  const text = (p, sel) => p.textContent(sel).then(t => t.replace(/\s+/g, ' ').trim());
  const tab = (p, t) => p.click(`#nav [data-do="tab:${t}"]`);
  const pin = async (p, n) => { await p.waitForSelector('#pinbox[open]'); await p.fill('#pin', n); await p.click('#pinform .main'); };
  let pages = [];
  const part = async (name, f) => { const b = bad, g = good, t = Date.now(); for (const q of pages) await q.evaluate(() => document.querySelectorAll('dialog[open]').forEach(d => d.close())); try { await f(); } catch (e) { check(false, name + ': ' + e.message.split('\n').slice(0, 3).join(' ')); } console.log(`${name.padEnd(34)} ${good - g} checks${bad > b ? '  FAILED' : ''}  ${((Date.now() - t) / 1000).toFixed(0)} s`); };

  try {
    check(await until(async () => said.includes('ready'), 30000), 'the firmware starts');
    const p = await person();

    await part('first start', async () => {
      await p.goto('http://127.0.0.1:' + BOX);
      await p.waitForSelector('text=Put the box into your Wi-Fi');
      await p.waitForSelector('[data-do="net:1"]');
      check((await text(p, '.choices')).includes('PTCL-BB') && (await text(p, '.choices')).includes('Neighbour'), 'networks found by the box are listed');
      await shot(p, '01-setup');
      await p.click('[data-do=setupsave]');
      check(await until(async () => (await text(p, '#page')).includes('Choose your home Wi-Fi.')), 'asks for the network');
      await p.click('[data-do="net:0"]');
      await p.fill('#s-pass', 'secret12');
      await p.fill('#s-pin', '12');
      await p.click('[data-do=setupsave]');
      check(await until(async () => (await text(p, '#page')).includes('A PIN has 4 to 12 digits')), 'a short PIN is refused');
      check(await p.inputValue('#s-pass') === 'secret12', 'what was typed stays');
      await p.fill('#s-pin', '2468');
      await p.click('[data-do=setupsave]');
      await p.waitForSelector('text=The box is in your Wi-Fi');
      check((await text(p, '#page')).includes('http://127.0.0.1'), 'shows the address');
      await shot(p, '02-setup-done');
      await p.click('[data-do=setupdone]');
      await p.waitForSelector('#hero');
    });

    if (bad) throw new Error('the start failed');
    await part('live view', async () => {
      await tell('grid on');
      check(await until(async () => (await text(p, '#pill')) === 'Live'), 'says Live');
      const s = JSON.parse((await fetchIt(BOX, 'GET', '/api/state')).text);
      const shown = await text(p, '#hero');
      check(s.live.loadW > 100 && shown.includes(s.live.soc + ' %'), 'battery level as in the inverter');
      check(/kWh/.test(await text(p, '#todaybox')) && /Rs/.test(await text(p, '#todaybox')), 'energy of today and savings');
      check(await until(async () => (await text(p, '#quick')).includes('SBU') && (await text(p, '#quick')).includes('CSO')), 'the two main settings');
      check((await text(p, '#readings')).includes('342 V') || s.live.solarW === 0, 'both solar inputs');
      await shot(p, '03-now');
    });

    await part('changing settings', async () => {
      await p.reload();  // opened again later: the PIN is asked now
      await p.waitForSelector('#quick [data-do="open:output"]');
      await p.click('#quick [data-do="open:output"]');
      await p.click('[data-do="choose:1"]');
      await p.click('[data-do=save]');
      await pin(p, '1111');
      check(await until(async () => (await text(p, '#sheet')).includes('Wrong PIN')), 'a wrong PIN changes nothing');
      check(!(await tell('orders')).includes('POP'), 'and nothing was sent');
      await p.click('[data-do=save]');
      await pin(p, '2468');
      check(await until(async () => (await text(p, '#sheet')).includes('The inverter confirms it')), 'confirmed by the inverter');
      await shot(p, '04-changed');
      check((await tell('orders')).includes('POP01'), 'POP01 went to the inverter');
      check(await until(async () => (await text(p, '#quick')).includes('SUB')), 'the page shows the new value');
      await tab(p, 'set');
      await p.fill('#query', '26');
      await p.click('#groups .row');
      check((await text(p, '#sheet')).includes('Program 26'), 'found by its number');
      for (let i = 0; i < 30; i++) await p.click('[data-do="nudge:-1"]');
      await p.click('[data-do=save]');
      check((await text(p, '[data-do=save]')) === 'Yes, change it', 'asks once more for battery values');
      await p.click('[data-do=save]');
      check(await until(async () => (await text(p, '#sheet')).includes('must be higher than "Float voltage", which is 54 V')), 'explains what stands in the way');
      await shot(p, '05-conflict');
      await p.click('[data-do=close]');
      await p.fill('#query', 'oso');
      check((await text(p, '#groups')).includes('What charges the battery'), 'found by the code on the screen');
      await p.fill('#query', '');
      await p.click('[data-do="flip:buzzer"]');
      check(await until(async () => (await p.getAttribute('[data-do="flip:buzzer"]', 'aria-checked')) === 'false'), 'a switch');
      check((await tell('orders')).includes('PDa'), 'PDa went to the inverter');
      check(await until(async () => (await text(p, '#toast')).includes('Beeper: off')), 'and it is said');
      await shot(p, '06-settings');
    });

    await part('timers and saved copy', async () => {
      await p.click('[data-do=peak]');
      await p.fill('#p-from', '18:30');
      await p.fill('#p-to', '22:30');
      await p.click('[data-do=peaksave]');
      check(await until(async () => (await text(p, '#groups')).includes('6:30 pm') && (await text(p, '#groups')).includes('10:30 pm')), 'peak hours make two timers');
      await p.click('[data-do="timer:0"]');
      await p.click('[data-do="tday:5"]');
      await p.click('[data-do="tday:6"]');
      await p.selectOption('#t-id', 'charger');
      await p.selectOption('#t-v', '3');
      await p.click('[data-do=tsave]');
      check(await until(async () => (await text(p, '#groups')).includes('Battery charges from OSO, Monday to Friday')), 'a timer is edited');
      check(JSON.parse((await fetchIt(BOX, 'GET', '/api/settings')).text).timers === '1 31 1110 charger 3;1 127 1350 output 1', 'and is in the box');
      const copy = await text(p, '#groups section:last-child');
      check(/2 are different now/.test(copy) && copy.includes('SUB → SBU'), 'the copy knows what was changed: ' + copy.slice(0, 160));
      await p.click('[data-do=restore]');
      await p.click('#form .main');
      check(await until(async () => (await text(p, '#groups section:last-child')).includes('Nothing has changed'), 40000), 'everything is put back');
      check((await tell('orders')).includes('POP02') && (await tell('orders')).includes('PEa'), 'by two orders');
    });

    await part('load shedding, faults, silence', async () => {
      await tell('grid off');
      await tab(p, 'now');
      check(await until(async () => /Off/.test(await text(p, '.fig.grid')) && (await text(p, '#story')).includes('The grid is off'), 20000), 'the grid goes off');
      check(await until(async () => /since \d/.test(await text(p, '#u-grid'))), 'since when');
      await shot(p, '07-gridoff');
      await tell('grid on');
      await tell('soc 14');
      await tab(p, 'bell');
      check(await until(async () => /The battery is down to 14 %/.test(await text(p, '#alerts')) && /No grid for/.test(await text(p, '#alerts')), 25000), 'both are written down');
      check(/times without grid/.test(await text(p, '#alerts')), 'the day is summed up');
      await shot(p, '08-alerts');
      await tell('fault 7');
      await tab(p, 'now');
      check(await until(async () => (await text(p, '#warns')).includes('Fault 07: Overload for too long'), 25000), 'a fault in words');
      await shot(p, '09-fault');
      await tell('fault 0');
      await tell('soc 70');
      await tell('off');
      check(await until(async () => (await text(p, '#pill')) === 'Inverter silent', 30000), 'a silent inverter is noticed');
      await tab(p, 'set');
      check((await text(p, '#groups')).includes('not connected'), 'and can not be changed');
      await tell('on');
      check(await until(async () => (await text(p, '#groups')).includes('Which source runs the home'), 40000), 'it comes back by itself');
    });

    await part('energy', async () => {
      await tab(p, 'energy');
      check(await until(async () => (await p.locator('#p1 path').count()) > 5), 'the curve of today');
      check(await p.locator('#p1 .off').count() > 0 || new Date().getHours() < 5, 'hours without grid are shaded');
      await p.click('[data-do="step:-1"]');
      check(await until(async () => (await text(p, '#sums')).includes('Solar made')), 'yesterday');
      const b = await p.locator('#p1').boundingBox();
      await p.mouse.move(b.x + b.width * 0.55, b.y + 60);
      check(await until(async () => /\d+:\d\d (am|pm).*Solar.*W.*Home.*W/.test(await text(p, '#keys'))), 'a moment can be read');
      await shot(p, '10-energy');
      await p.click('[data-do="span:month"]');
      check(await until(async () => (await p.locator('#p1 .day').count()) >= 1), 'the month');
      await p.click('[data-do=table]');
      check(await p.locator('#table tbody tr').count() >= 1, 'as a table');
    });

    await part('joining the server', async () => {
      await tab(p, 'more');
      await p.click('[data-do=server]');
      await shot(p, '10b-server');
      await p.waitForFunction('script !== null');
      await p.click('[data-do=script]');
      check((await text(p, '#toast')).includes('Copied'), 'the server script is copied');
      await p.context().grantPermissions(['clipboard-read']);
      const pasted = path.join(os.tmpdir(), `pasted-${process.pid}.gs`), html = (await (await fetch('http://127.0.0.1:' + BOX + '/')).text());
      fs.writeFileSync(pasted, await p.evaluate(() => navigator.clipboard.readText()));
      const mine = load({file: pasted, quiet: true});
      check(mine.alive().ok && mine.page() === html, 'and works when it is pasted, with the whole app in it');
      fs.unlinkSync(pasted);
      await fetchIt(SRV, 'GET', '/lose=2');  // a bad line: the first two answers of the server get lost
      await p.fill('#f-url', 'http://wrong');
      await p.fill('#f-pw', 'Solar-2026');
      await p.click('#form .main');
      check(await until(async () => (await text(p, '#f-note')).includes('Paste the whole link')), 'a wrong link is explained');
      await p.fill('#f-url', URL_);
      await p.click('#form .main');
      check(await until(async () => (await text(p, '#more')).includes('Connected'), 60000), 'the box is on the server, although two answers got lost');
      await shot(p, '11-more');
    });

    const far = await person({colorScheme: 'dark'});
    await part('from far away', async () => {
      await far.goto(`http://127.0.0.1:${SRV}/macros/s/TEST/exec`);
      await far.fill('#l-pw', 'wrong-one');
      await far.click('#login .main');
      check(await until(async () => (await text(far, '#login')).includes('Wrong password')), 'a wrong password is refused');
      await far.fill('#l-pw', 'Solar-2026');
      await far.click('#login .main');
      await far.waitForSelector('#hero');
      const s = JSON.parse((await fetchIt(BOX, 'GET', '/api/state')).text);
      check(await until(async () => Math.abs(parseInt(await text(far, '#v-batt')) - s.live.soc) <= 2), 'shows the same battery');
      check(await until(async () => ['Internet', '1 min ago', '2 min ago'].includes(await text(far, '#pill'))), 'and that it is far away');
      await shot(far, '12-far');
      check(await until(async () => !!(await far.$('#quick [data-do="open:charger"]'))), 'with all settings');
      await far.click('#quick [data-do="open:charger"]');
      await far.click('[data-do="choose:3"]');
      await far.click('[data-do=save]');
      check((await text(far, '#sheet')).includes('On its way to the inverter'), 'says that it takes a moment');
      check(await until(async () => (await text(far, '#sheet')).includes('The inverter confirms it'), 90000), 'a change from far away is confirmed');
      check((await tell('orders')).includes('PCP03'), 'PCP03 went to the inverter');
      check(await until(async () => (await text(far, '#quick')).includes('OSO')), 'and is shown');
      await tab(p, 'bell');
      check(await until(async () => (await text(p, '#alerts')).includes('Through the internet')), 'at home one sees where it came from');
      await tab(far, 'energy');
      check(await until(async () => (await far.locator('#p1 path').count()) > 5, 60000), 'the curve from the sheet');
      await shot(far, '13-far-energy');
      await tab(far, 'bell');
      check(/No grid for/.test(await text(far, '#alerts')), 'the events');
      await tab(far, 'more');
      await far.click('[data-do=mail]');
      await far.click('[data-do="mailon:grid"]');
      await wait(800);
      await far.click('[data-do=close]');
      await tell('grid off');
      check(await until(async () => JSON.parse((await fetchIt(SRV, 'GET', '/state')).text).mails.some(m => m.subject.includes('the grid went off')), 90000), 'an e-mail when the grid goes');
      const sheets = JSON.parse((await fetchIt(SRV, 'GET', '/state')).text).sheets;
      check(sheets.Days.length >= 4 && Object.keys(sheets).some(k => k.startsWith('Readings') && sheets[k].length > 100) && sheets.Events.length > 5, 'everything is in the Google Sheet');
      await tell('grid auto');
      await far.click('[data-do=signout]');
      check(await until(async () => (await text(far, '#page')).includes('Sign in')), 'signing out');
      await far.reload();
      check(await until(async () => (await text(far, '#page')).includes('Sign in')), 'stays signed out');
    });

    await part('the rest', async () => {
      await tab(p, 'more');
      await p.click('[data-do=report]');
      await p.waitForSelector('#reporttext');
      const r = await p.inputValue('#reporttext');
      check(r.includes('"QPIGS"') && r.includes('"QPIRI"') && !r.includes('2468') && !r.includes('secret12') && !r.includes('Solar-2026'), 'the report holds the replies and no secret');
      await p.click('[data-do=close]');
      await p.click('[data-do=update]');
      await p.setInputFiles('#f-file', {name: 'x.bin', mimeType: 'application/octet-stream', buffer: Buffer.from('not a program')});
      await p.click('#form .main');
      check(await until(async () => (await text(p, '#f-note')).includes('not an update')), 'a wrong update file is refused');
      await p.click('[data-do=close]');
      await p.click('[data-do=newpin]');
      await p.fill('#f-a', '9753');
      await p.fill('#f-b', '9753');
      await p.click('#form .main');
      check(await until(async () => (await text(p, '#toast')).includes('PIN is changed')), 'a new PIN');
      await tab(p, 'set');
      await p.click('[data-do="flip:backlight"]');
      check(await until(async () => (await p.getAttribute('[data-do="flip:backlight"]', 'aria-checked')) === 'false'), 'which is used at once');
      box.kill();
      await tab(p, 'now');
      check(await until(async () => (await text(p, '#pill')) === 'No answer', 60000), 'a box without power is noticed');
      check((await text(p, '#story')).includes('ago'), 'and the last reading is marked as old');
      await shot(p, '14-noanswer');
    });
    check(errors.length === 0, 'no script errors: ' + errors.join(' | '));
  } catch (e) {
    check(false, e.message);
  } finally {
    await browser.close();
    box.kill();
    server.kill();
  }
  console.log(`${good} of ${good + bad} checks passed`);
  process.exit(bad ? 1 : 0);
})();
