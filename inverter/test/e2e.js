// The real app in a browser, the real firmware (live.cpp) and the real server script (google.js) together.
//   node inverter/test/e2e.js <the program made from live.cpp> [folder for screenshots]
const fs = require('fs'), os = require('os'), path = require('path'), {load} = require('./google');

require('./stage')(48, async ({BOX, SRV, URL_, check, wait, until, fetchIt, box, tell, google, page, shot, text, tab, pin, part, sky}) => {
  const person = async options => {
    const p = await page(options);
    await p.route('https://script.google.com/**', async r => { const a = await google(r.request().method(), r.request().url(), r.request().postData()); await r.fulfill({status: a.status, body: a.text, headers: {'Access-Control-Allow-Origin': '*', 'Content-Type': 'text/plain'}}); });
    return p;
  };
  const p = await person();

  if (!await part('first start', async () => {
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
  })) return;
  await part('live view', async () => {
    await tell('grid on');
    check(await until(async () => (await text(p, '#pill')) === 'Live'), 'says Live');
    const s = JSON.parse((await fetchIt(BOX, 'GET', '/api/state')).text);
    const shown = await text(p, '#hero');
    check(s.live.loadW > 100 && shown.includes(s.live.soc + ' %'), 'battery level as in the inverter');
    check(/units/.test(await text(p, '#todaybox')) && (/Rs/.test(await text(p, '#todaybox')) || s.today[1] < 100), 'energy of today and savings');
    check(await until(async () => (await text(p, '#quick')).includes('SBU') && (await text(p, '#quick')).includes('CSO')), 'the two main settings');
    check((await text(p, '#readings')).includes('342 V') || s.live.solarW === 0, 'both solar inputs');
    await shot(p, '03-now');
  });

  await part('what it says while the wires are connected', async () => {
    const cases = [['nn', 'No wire is felt'], ['ln', 'Pin 32 feels its wire, pin 33 feels nothing'], ['nl', 'Pin 33 feels its wire, pin 32 feels nothing'], ['rn', 'Pin 32 feels a wire, but no voltage'],
      ['rl', 'the resistor is probably in the wrong wire'], ['lr', 'Pin 33 feels a wire, but no voltage'], ['hn', 'Pin 32 has a positive voltage'], ['nh', 'Pin 33 has a positive voltage'], ['ll', 'Both wires are felt, but the inverter does not answer'],
      ['ll', 'not in a language this box knows', true], ['hn', 'not in a language this box knows', true], ['ln', 'pin 33 feels nothing', true], ['nn', 'No wire is felt', true]];
    const said = await p.evaluate(list => list.map(([ab, , heard]) => {
      S.state = Object.assign({}, S.state, {ever: false, wires: {pins: [32, 33], a: ab[0], b: ab[1], heard: !!heard}});
      finder();
      return $('#finder p').textContent + '|' + [...document.querySelectorAll('#finder .wires .good')].length;
    }), cases);
    const wrong = cases.filter(([ab, words], i) => !said[i].includes(words) || +said[i].split('|')[1] !== ab.split('l').length - 1);
    check(!wrong.length, 'the right advice for every way the wires can be ' + wrong.join(' ; '));
    check(await until(async () => !(await p.$('#finder'))), 'which goes when the inverter is there');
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
    const hour = +new Date().toLocaleString('en-GB', {hour: '2-digit', hourCycle: 'h23', timeZone: 'Asia/Karachi'});
    check(await until(async () => (await p.locator('#p1 path').count()) > 5), 'the curve of today');
    check(await p.locator('#p1 .off').count() > 0 || hour < 10, 'hours without grid are shaded');  // the first of the day is at nine
    await p.click('[data-do="step:-1"]');
    check(await until(async () => (await text(p, '#when')) === 'Yesterday' && (await text(p, '#sums')).includes('Solar made') && await p.isVisible('#p1')), 'yesterday');
    const b = await p.locator('#p1').boundingBox();
    await p.mouse.move(b.x + b.width * 0.55, b.y + 60);
    check(await until(async () => /\d+:\d\d (am|pm).*Solar.*W.*Home.*W/.test(await text(p, '#keys'))), 'a moment can be read');
    await shot(p, '10-energy');
    await p.click('[data-do="span:month"]');
    check(await until(async () => (await p.locator('#p1 .day').count()) >= 1), 'the month');
    await p.click('[data-do=table]');
    check(await p.locator('#table tbody tr').count() >= 1, 'as a table');
  });

  await part('the home, the sun, the battery', async () => {
    const kept = async () => JSON.parse((await fetchIt(BOX, 'GET', '/api/settings')).text).home;
    await tab(p, 'now');
    check(await until(async () => (await text(p, '#sunbox')).includes('Choose the town')), 'asks for the town');
    check(!sky.asked.length, 'and no weather before that');
    await p.click('#sunbox .btn');
    await shot(p, '10a-home');
    await p.selectOption('#f-place', 'Lahore');
    for (const [k, v] of [['kw', '4600'], ['ah', '200'], ['price', '55'], ['limit', '200'], ['bill', '5']]) await p.fill('#f-' + k, v);
    await p.click('#form .main');
    check(await until(async () => (await text(p, '#toast')).includes('Saved')), 'saved');
    const home = await kept();
    check(['price=55', 'ah=200', 'kw=4.6', 'place=Lahore', 'lat=31.56', 'lon=74.35', 'limit=200', 'bill=5'].every(x => `;${home};`.includes(`;${x};`)), 'the box keeps it for every phone: ' + home);
    check(await until(async () => /Tomorrow ?[\d.]+( to [\d.]+)? units/.test(await text(p, '#sunbox')), 20000), 'the sun of tomorrow: ' + await text(p, '#sunbox'));
    check(sky.asked.length === 1 && sky.asked.every(u => !/A1B2C3|eco|inverter|4600|200/i.test(u) && u.includes('latitude=31.56&longitude=74.35')), 'the weather service learns the place and nothing else: ' + sky.asked);
    await p.click('.fig.solar');
    check(await until(async () => /Expected for the whole day|The sun of today is over/.test(await text(p, '#s-day'))), 'the page of the sun');
    await p.click('[data-do="sunday:1"]');
    check(await until(async () => (await text(p, '#s-say')).includes('Expected tomorrow') && (await p.locator('#s-plot .maybe').count()) > 7), 'tomorrow hour by hour');
    check((await text(p, '#s-way')).includes('not known yet'), 'two days are not enough to know which way the panels face, and it says so');
    await shot(p, '10b-sun');
    await p.click('[data-do=washed]');
    check(await until(async () => /washed=\d{10}/.test(await kept())), 'the washing is noted');
    await p.click('.title [data-do="tab:now"]');
    await p.click('.fig.batt');
    check(await until(async () => (await text(p, '#b-size')).includes('Health')), 'the page of the battery');
    check(/If the grid goes now(until|More than a day|A few minutes)/.test(await text(p, '#b-night')) || /has to see the battery full once/.test(await text(p, '#b-night')), 'how long it lasts: ' + await text(p, '#b-until'));
    await p.click('[data-do=water]');
    check(await until(async () => /water=\d{10}/.test(await kept()) && (await text(p, '#b-care')).includes('Water checked today')), 'the water is noted');
    await shot(p, '10c-battery');
    await tab(p, 'now');
    await p.click('[data-do=run]');
    check(await until(async () => /Iron: (Yes|No)/.test(await text(p, '#r-list'))), 'whether the iron can run now');
    await p.fill('#r-w', '9000');
    check(await until(async () => (await text(p, '#r-own')).includes('No, too much at once')), 'too much is too much');
    await shot(p, '10d-run');
    await p.click('[data-do=close]');
    await tab(p, 'energy');
    check(await until(async () => /Units from the grid.*of 200 since/.test(await text(p, '#bill'))), 'the units since the meter was read');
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
    await tab(far, 'now');
    check(await until(async () => /Tomorrow ?[\d.]+( to [\d.]+)? units/.test(await text(far, '#sunbox')) && (await text(far, '#battbox')).includes('Battery'), 40000), 'sun and battery from far away, with what the box was told at home');
    await far.click('.fig.batt');
    await far.click('[data-do=water]');
    check(await until(async () => (await text(far, '#toast')).includes('Noted'), 90000), 'and a note from there reaches the box');
    await shot(far, '13b-far-battery');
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
});
