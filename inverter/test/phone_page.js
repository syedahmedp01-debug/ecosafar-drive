// The page inside the phone app: at home, away, home again. The Android side is played here; its own code is tested by phone.sh.
//   node inverter/test/phone_page.js <the program made from live.cpp> [folder for screenshots]
const fs = require('fs'), path = require('path');
const HOME = 'https://appassets.androidplatform.net/index.html', PAGE = path.join(__dirname, '../android/app/src/main/assets/index.html');

require('./stage')(3, async ({BOX, SRV, URL_, check, wait, until, fetchIt, tell, google, page, shot, text, tab, pin, part, sky}) => {
  // where the phone is, and what it was asked to do
  const world = {home: true, internet: true, joined: false, deaf: false, ip: '', remembered: {}, saw: 0, asked: 0, light: null, sent: null, left: 0, copied: '', late: 0, live: [], pinned: 0};
  const real = t => t.replace(/"ip":"127\.0\.0\.1"/, `"ip":"${world.ip}"`);
  const native = {
    async request(method, url, headers, body) {
      const u = new URL(url);
      if (u.protocol === 'https:') {
        if (!world.internet) return [0, ''];
        if (sky.hosts.test(url)) { const a = sky.answer(url); return [a.status, a.text]; }
        const late = body.includes('"action":"state"') ? world.late : 0;
        if (late) world.late = 0;  // only the next one
        const r = await google(method, url, body);
        await wait(late);
        return [r.status, real(r.text)];
      }
      if (!(world.joined && u.hostname === '192.168.4.1') && !(world.home && !world.joined && u.hostname === world.ip)) { await wait(400); return [0, '']; }
      const r = await fetchIt(BOX, method, u.pathname + u.search, body, JSON.parse(headers));
      if (u.pathname === '/api/setup' && r.status === 200) world.ip = '192.168.1.50';
      return [r.status, real(r.text)];
    },
    async find(ms) { await wait(Math.min(ms, 700)); return [200, JSON.stringify(world.home && !world.joined && !world.deaf && world.ip ? [{id: 'A1B2C3', name: 'My inverter', ip: world.ip}] : [])]; },
    async joinBox() { await wait(500); world.joined = !world.ip; return world.joined ? [200, 'true'] : [0, '']; },
    async program() { const s = (...a) => world.page.evaluate(([x, y]) => cableSays(x, y), a); await s('look', 0); await wait(300); if (world.cable === 'none') return [0, 'none']; await s('boot', 0); await wait(900); await s('write', 42); await wait(900); return [200, 'esp32s3']; },
    async sendFirmware(base, code, chip) { world.sent = [base, code, chip]; return [200, '{"ok":true,"code":"done"}']; },
    leaveBox() { world.joined = false; world.left++; }, remember(json) { world.remembered = JSON.parse(json); }, saw(t) { world.saw = t; }, askNotify() { world.asked++; }, live(json) { world.live.push(JSON.parse(json)); }, pinWidget() { world.pinned++; },
    bars(light) { world.light = light; }, share(t) { world.shared = t; }, copy(t) { world.copied = t; }, wifiSettings() {}
  };
  const open = async options => {
    const p = await page(Object.assign({isMobile: true, hasTouch: true}, options));
    await p.route('**/*', r => (r.request().url().split('#')[0] === HOME ? r.fulfill({body: fs.readFileSync(PAGE), contentType: 'text/html; charset=utf-8'}) : (check(false, 'the page went out by itself: ' + r.request().url()), r.abort())));
    await p.exposeFunction('played', async (name, args) => native[name](...args));
    await p.addInitScript(names => {
      const answers = ['request', 'find', 'joinBox', 'sendFirmware', 'program'], n = {firmware: () => sessionStorage.fw || '2.1', canJoin: () => true, hasUsb: () => true, canPin: () => true, edges: () => '30 16'};
      names.forEach(k => { n[k] = answers.includes(k) ? (id, ...a) => { played(k, a).then(([s, t]) => nativeDone(id, s, t)); } : (...a) => { played(k, a); }; });
      window.Native = n;
    }, Object.keys(native));
    return p;
  };
  const pill = async (p, ...words) => { let t = ''; const r = await until(async () => { t = await text(p, '#pill'); return words.some(w => t.includes(w)); }, 30000); if (!r) console.log(`  the page says "${t}"`); return r; };
  const away = async (p, yes) => { world.home = !yes; await p.evaluate(() => { Object.defineProperty(document, 'hidden', {value: true, configurable: true}); document.dispatchEvent(new Event('visibilitychange')); }); await wait(300); await p.evaluate(() => { delete document.hidden; document.dispatchEvent(new Event('visibilitychange')); }); };
  const p = world.page = await open();

  await part('a new ESP32 on the cable', async () => {
    await p.goto(HOME);
    await p.waitForSelector('[data-do=cable]');
    await p.click('[data-do=cable]');
    await shot(p, 'c1-cable');
    world.cable = 'none';
    await p.click('[data-do=program]');
    check(await until(async () => (await text(p, '#page')).includes('This phone sees no ESP32')), 'says when there is no board');
    world.cable = '';
    await p.click('[data-do=program]');
    check(await until(async () => (await text(p, '#page')).includes('Hold the BOOT button')), 'says which button to press');
    check(await until(async () => (await text(p, '#page')).includes('42 %')), 'shows how far it is');
    check(await p.evaluate(() => goBack() && S.screen === 'cable'), 'and does not leave while it writes');
    await shot(p, 'c2-write');
    check(await until(async () => (await text(p, '#page')).includes('GPIO 1 and 3')), 'and names the pins of this board');
    await shot(p, 'c3-ready');
  });

  if (!await part('a new box', async () => {
    await p.goto(HOME);
    check(await until(async () => (await text(p, '#page')).includes('No box in this Wi-Fi')), 'nothing found yet');
    check(world.light === true, 'dark signs in the status bar of a light page');
    await shot(p, 'a1-find');
    await p.click('[data-do=newbox]');
    await p.waitForSelector('[data-do="net:0"]');
    await p.click('[data-do="net:0"]');
    await p.fill('#s-pass', 'secret12');
    await p.fill('#s-pin', '2468');
    await shot(p, 'a2-setup');
    await p.click('[data-do=setupsave]');
    check(await pill(p, 'Live'), 'after setup the phone finds the box at home by itself');
    check(world.left > 0 && !world.joined, 'and has left the Wi-Fi of the box');
    const r = world.remembered;
    check(r.ip === '192.168.1.50' && r.id === 'A1B2C3' && r.alerts.gridOff === 1 && r.words.fault[7] === 'Overload for too long' && r.words.warn.overload && r.words.say.low === 'The battery was down to {n} % at {at}' && !r.words.hours, 'the alerts know the box and the words');
    check(!JSON.stringify(r).includes('2468') && !JSON.stringify(r).includes('secret12'), 'but no PIN and no Wi-Fi password');
    check(await until(async () => world.asked === 1, 12000), 'the phone asks once whether it may notify');
    check(await until(async () => world.saw > 1.7e9), 'what was seen in the app is not notified');
    world.saw = 0;
    check(await until(async () => world.saw > 1.7e9, 9000), 'the page says so at every look, for the app does not listen while it is not on the screen');
    await shot(p, 'a3-now');
    const s = JSON.parse((await fetchIt(BOX, 'GET', '/api/state')).text), n = world.live.length, last = world.live[n - 1] || {live: {}};
    check(n === 1 && last.name === 'My inverter' && Math.abs(last.live.soc - s.live.soc) <= 2 && last.today.length === s.today.length && last.age < 30, 'the widget on the home screen gets the numbers, not more than once a minute: ' + n);
    await p.evaluate(() => { Object.defineProperty(document, 'hidden', {value: true, configurable: true}); document.dispatchEvent(new Event('visibilitychange')); delete document.hidden; });
    check(await until(async () => world.live.length === n + 1), 'and the newest ones when the app is left');
  })) return;

  await part('opened before the phone is in its Wi-Fi', async () => {
    world.home = false;
    await p.goto(HOME);
    check(await until(async () => (await text(p, '#page')).includes('No box in this Wi-Fi yet'), 20000), 'nothing is found at first');
    await p.focus('#srv');
    world.home = true;
    check(await until(() => p.$('[data-do="found:0"]'), 20000) && await p.evaluate(() => document.activeElement.id === 'srv'), 'the box shows up by itself, and whoever is typing can go on');
    world.home = false;
    await p.goto(HOME);
    check(await until(async () => (await text(p, '#page')).includes('No box in this Wi-Fi yet'), 20000), 'once more');
    world.home = true;
    check(await pill(p, 'Live'), 'the box this phone knows is opened by itself');
  });

  await part('back button and alerts', async () => {
    await tab(p, 'set');
    await p.click('[data-do="open:output"]');
    check(await p.evaluate(() => goBack()) && !(await p.$('#sheet[open]')), 'closes the sheet first');
    check(await p.evaluate(() => goBack()) && await p.$('#hero'), 'then goes to the first page');
    check(await p.evaluate(() => goBack()) === false, 'then leaves the app');
    check(await p.evaluate(() => { openSetting('output'); closeSheet(); return goBack(); }), 'but not when it comes just as a sheet has closed by itself');
    await wait(1000);
    check(await p.evaluate(() => goBack()) === false, 'a moment later it does');
    await tab(p, 'more');
    await p.click('[data-do="notify:low"]');
    check(world.remembered.alerts.low === 0 && world.remembered.alerts.fault === 1, 'an alert is switched off');
    await p.click('[data-do="notify:low"]');
    check(world.remembered.alerts.units === 1 && await p.$('[data-do="notify:units"][aria-checked=true]'), 'the alert for the units is on, also for somebody who has switched another one before it existed');
    await p.click('[data-do=widget]');
    check(await until(async () => world.pinned === 1), 'the phone is asked to put the widget on its home screen');
    await shot(p, 'a4-more');
    await p.click('[data-do=lang]');
    check(await until(async () => world.remembered.words.say.gridOff === '{at} پر لائٹ گئی') && world.remembered.words.hours[19] === 'شام' && world.remembered.words.tile.solar === 'سولر' && world.remembered.words.fault[7] === 'بہت دیر تک اوور لوڈ', 'in Urdu the notifications and the widget speak Urdu too');
    await p.click('[data-do=lang]');
    check(await until(async () => world.remembered.words.tile.solar === 'Solar' && !world.remembered.words.hours), 'and English again');
    await p.goto('about:blank');
    await p.goto(HOME + '#bell');
    check(await until(async () => (await text(p, '#page')).includes('Alerts') && !p.url().includes('#')), 'a notification opens the alerts');
  });

  await part('the clock of the phone and the page', async () => {
    const at = y => p.evaluate(v => { scrollTo(0, v); const r = s => { const q = document.querySelector(s); return q && q.getBoundingClientRect(); }; return {strip: document.elementFromPoint(120, 12) === document.body, hero: r('#hero'), grid: r('.fig.grid'), pole: r('#hero svg > g:last-of-type rect'), first: r('#nav button'), last: r('#nav button:last-child'), home: r('.fig.home'), day: !!document.querySelector('#hero.day')}; }, y);
    await tab(p, 'more');
    check((await at(400)).strip && world.light === true, 'what is scrolled goes under a strip, not behind the clock');
    await tab(p, 'now');
    let r = await at(0);
    await wait(100);
    check(!r.strip && r.hero.top === 0 && world.light === r.day && r.grid.bottom <= r.pole.top, 'the sky reaches under the clock, no figure lies on the pole');
    r = await at(700);
    await wait(100);
    check(r.strip && world.light === true, 'below the house the strip is there again');
    await at(0);
    await p.setViewportSize({width: 866, height: 400});
    await wait(300);
    r = await at(0);
    check(r.first.top >= 30 && r.last.bottom <= 400 && r.hero.top >= 30 && r.hero.bottom <= 400 && r.grid.bottom <= r.pole.top + 1 && r.home.bottom <= r.hero.bottom, 'sideways the whole house and the whole menu fit, below the clock');
    await shot(p, 'a4-sideways');
    await p.setViewportSize({width: 390, height: 844});
    await p.evaluate(() => setEdges(44, 20));
    check((await at(0)).hero.height > 844 * .5 && await p.evaluate(() => getComputedStyle(document.querySelector('.top')).paddingTop) === '56px', 'and it follows when the phone changes them');
  });

  await part('server from the phone', async () => {
    await tab(p, 'more');
    await p.click('[data-do=server]');
    await p.waitForFunction('script !== null');
    await p.click('[data-do=script]');
    check(await until(async () => world.copied.includes('function doPost') && world.copied.length > 90000), 'the script can be copied');
    await p.fill('#f-url', URL_);
    await p.fill('#f-pw', 'Solar-2026');
    await p.click('#form .main');
    await pin(p, '2468');
    check(await until(async () => (await text(p, '#more')).includes('Connected'), 60000), 'connected');
    check(world.remembered.server === URL_ && world.remembered.token && world.remembered.box === 'A1B2C3', 'the alerts can ask the server');
  });

  await part('the weather', async () => {
    sky.down = true;
    await tab(p, 'now');
    await p.click('#sunbox .btn');
    await p.selectOption('#f-place', 'Multan');
    await p.fill('#f-kw', '4600');
    await p.click('#form .main');
    check(await until(async () => (await text(p, '#sunbox')).includes('Tomorrow'), 20000), 'comes from the second service when the first is too busy');
    check(sky.asked.length === 2 && sky.asked[1].startsWith('https://api.met.no/'), 'asked once each: ' + sky.asked);
    await p.click('.fig.solar');
    check(await until(async () => (await text(p, '#s-from')).includes('MET Norway')), 'and is named');
    sky.down = false;
    await wait(1000);
    check(await p.evaluate(() => { SKYLOG.tried = 0; return goBack() && S.tab === 'now'; }), 'the back button leads to the first page');
    check(await until(async () => (await p.evaluate(() => SKYLOG.by)) === 'meteo', 12000), 'later the first one answers again');
  });

  await part('leaving home', async () => {
    await tab(p, 'now');
    const t = Date.now();
    await away(p, true);
    check(await pill(p, 'Internet', 'min ago') && Date.now() - t < 15000, `the app goes over to the server in ${Math.round((Date.now() - t) / 1000)} s`);
    await p.waitForSelector('#quick [data-do="open:output"]');
    await p.click('#quick [data-do="open:output"]');
    await p.click('[data-do="choose:1"]');
    await p.click('[data-do=save]');
    check(await until(async () => (await text(p, '#sheet')).includes('The inverter confirms it'), 90000), 'changes a setting from there, without the PIN');
    check((await tell('orders')).includes('POP01'), 'it arrived');
    await p.click('[data-do=close]');
    await shot(p, 'a5-away');
  });

  await part('two boxes on the server', async () => {
    const ask = async o => JSON.parse((await google('POST', URL_, JSON.stringify(Object.assign({token: world.remembered.token}, o)))).text);
    const {join} = await ask({action: 'add'}), {state, settings} = await ask({action: 'state', box: 'A1B2C3', rev: -1}), mine = settings.list.find(x => x.id === 'output').v;
    // the other box has the same number of settings changes behind it, so the app could not tell the two by that
    const shop = {esp: 'B0B0B0', join, state: Object.assign({}, state, {id: 'B0B0B0', name: 'Shop'}), settings: {list: settings.list.map(x => (x.id === 'output' ? Object.assign({}, x, {v: mine ? 0 : 1}) : x))}};
    for (let i = 0; i < state.rev; i++) await google('POST', URL_, JSON.stringify(shop));
    const shown = () => p.evaluate(() => S.state && S.settings && [S.state.name, S.state.rev, S.settings.list.find(x => x.id === 'output').v].join());
    world.late = 6000;
    await p.goto(HOME);
    await until(async () => !world.late, 12000);
    await tab(p, 'more');
    await p.click('[data-do="usebox:B0B0B0"]');  // while the first one's answer is on its way
    await wait(9000);
    check(await until(async () => (await shown()) === ['Shop', state.rev, mine ? 0 : 1].join(), 9000), 'a late answer of the one is not shown for the other: ' + await shown());
    await tab(p, 'more');
    await p.click('[data-do="usebox:A1B2C3"]');
    check(await until(async () => (await shown() || '').startsWith('My inverter,') && (await shown()).endsWith(',' + mine)), 'and back');
    check((await ask({action: 'remove', box: 'B0B0B0'})).ok && world.remembered.box === 'A1B2C3', 'the other one is taken off the server again');
    await tab(p, 'now');
  });

  await part('coming home', async () => {
    world.ip = '192.168.1.77';  // the router has given out a new address
    await tab(p, 'set');
    check(await until(async () => JSON.parse((await google('POST', URL_, JSON.stringify({action: 'state', token: world.remembered.token, box: 'A1B2C3', rev: -1}))).text).seen < 5, 70000), 'the box reports to the server');
    await wait(7000);
    const t = Date.now();
    await away(p, false);
    check(await until(async () => p.evaluate(() => S.link.kind === 'box' && !!S.settings && S.tab === 'set')) && Date.now() - t < 12000, `and back to the box in ${Math.round((Date.now() - t) / 1000)} s, on the same page of the app`);
    await tab(p, 'now');
    check(await pill(p, 'Live'), 'live again');
    check(world.remembered.ip === '192.168.1.77', 'at its new address');
  });

  await part('a new version', async () => {
    await p.evaluate(() => { sessionStorage.fw = '9.0'; });
    await p.goto(HOME);
    await pill(p, 'Live');
    await tab(p, 'more');
    check((await text(p, '#more')).includes('Version 9.0 is ready'), 'is offered');
    await p.click('[data-do=update]');
    await shot(p, 'a6-update');
    await p.click('#form .main');  // the PIN is remembered on this phone
    check(await until(async () => world.sent && world.sent[0] === 'http://192.168.1.77' && world.sent[1] === '2468' && world.sent[2] === 'esp32'), 'and sent with the PIN');
    await until(() => p.evaluate(() => store.get('tried')));
    await p.goto(HOME);
    await pill(p, 'Live');
    await tab(p, 'more');
    check((await text(p, '#more')).includes('Version 9.0 is ready'), 'right after it the box has not started again yet');
    await p.evaluate(() => { store.set('tried', Object.assign(store.get('tried'), {at: Date.now() - 1e9})); draw(); });
    check((await text(p, '#more')).includes('The box went back from version 9.0 by itself. Try again?'), 'a box that went back to the version from before is noticed');
  });

  await part('sign-in no longer valid', async () => {
    const web = await page({colorScheme: 'dark'});
    await web.goto(`http://127.0.0.1:${SRV}/macros/s/TEST/exec`);
    await web.fill('#l-pw', 'Solar-2026');
    await web.click('#login .main');
    await web.waitForSelector('#hero');
    const other = JSON.parse((await google('POST', URL_, JSON.stringify({action: 'login', password: 'Solar-2026'}))).text);
    const r = JSON.parse((await google('POST', URL_, JSON.stringify({action: 'password', token: other.token, old: 'Solar-2026', password: 'Solar-2027'}))).text);
    check(r.ok, 'the password is changed on another phone');
    world.home = false;
    await p.goto(HOME);
    check(await until(async () => (await text(p, '#page')).includes('Not at home? Sign in to your server'), 20000), 'the app asks to sign in again');
    check(await p.inputValue('#srv') === URL_, 'and still knows the server');
    await p.click('[data-do=away]');
    await p.fill('#l-pw', 'Solar-2027');
    await p.click('#login .main');
    check(await pill(p, 'Internet', 'min ago'), 'signed in with the new password');
    await web.reload();
    check(await until(async () => (await text(web, '#page')).includes('Sign in')), 'the web page too');
  });

  await part('other ways in', async () => {
    world.internet = false;
    await p.goto(HOME);
    check(await until(async () => (await text(p, '#pill')) === 'No internet' && (await text(p, '#story')).includes('Check the internet of this phone'), 20000), 'without any network it says so');
    await shot(p, 'a7-offline');
    world.internet = world.home = true;
    check(await pill(p, 'Live', 'Internet', 'min ago'), 'and recovers');
    await tab(p, 'more');
    await p.click('[data-do=find]');
    await p.waitForSelector('[data-do="found:0"]');
    world.deaf = true;  // some routers do not pass on a call to everybody
    await p.click('[data-do=find]');
    await p.waitForSelector('#addr');
    await p.fill('#addr', 'http://192.168.1.5/');
    await p.click('[data-do=byaddress]');
    check(await until(async () => (await text(p, '#toast')).includes('No box answers')), 'a wrong address');
    await p.fill('#addr', 'http://192.168.1.77/');
    await p.click('[data-do=byaddress]');
    check(await pill(p, 'Live'), 'a typed address');
    await tab(p, 'more');
    await p.click('[data-do=find]');
    await p.click('[data-do=demo]');
    check(await pill(p, 'Demo'), 'the demo');
    check(world.remembered.ip === '192.168.1.77' && world.remembered.token, 'which forgets nothing');
  });
});
