// The finished app on an Android emulator, with the real firmware (live.cpp) on the computer as its box.
//   node emulator.js <the program made from live.cpp> <the app, .apk> <folder for screenshots>
// The emulator reaches the computer at 10.0.2.2, and the box has to be at port 80 there, like a real one.
const {_android} = require('playwright'), {execFileSync, spawn} = require('child_process'), fs = require('fs'), http = require('http'), path = require('path');
const [, , program, apk, shots] = process.argv, PORT = 80, APP = 'pk.ecosafar.inverter', STORE = path.join(shots, '..', 'emulator.store');
let good = 0, bad = 0;
const check = (ok, what) => { ok ? good++ : bad++; console.log((ok ? '  ok    ' : '  FAIL  ') + what); if (!ok) shot('failed-' + bad); return ok; };
const wait = ms => new Promise(r => setTimeout(r, ms));
const until = async (f, ms = 30000) => { for (const end = Date.now() + ms; Date.now() < end; await wait(400)) { const v = await Promise.race([f().catch(() => null), wait(end - Date.now()).then(() => null)]); if (v) return v; } return null; };  // Android may freeze an app that is not on the screen, then its page answers nothing
const adb = (...a) => execFileSync('adb', a, {encoding: 'utf8', maxBuffer: 1 << 26});
const shell = (...a) => adb('shell', ...a);
const get = url => new Promise((y, n) => http.get({port: PORT, path: url}, r => { let d = ''; r.on('data', c => { d += c; }); r.on('end', () => y(d)); }).on('error', n));
const post = (url, data) => new Promise((y, n) => { const q = http.request({port: PORT, method: 'POST', path: url, headers: {'X-Pin': '2468', 'Content-Type': 'application/x-www-form-urlencoded', 'Content-Length': data.length}}, r => { r.resume(); r.on('end', y); }); q.on('error', n); q.end(data); });
const state = async () => JSON.parse(await get('/api/state'));
const tell = line => get('/sim?line=' + encodeURIComponent(line));
const shot = name => { try { fs.writeFileSync(path.join(shots, name + '.png'), execFileSync('adb', ['exec-out', 'screencap', '-p'], {maxBuffer: 1 << 26})); } catch (e) { console.log('  no picture ' + name); } };

(async () => {
  fs.mkdirSync(shots, {recursive: true});
  fs.rmSync(STORE, {force: true});
  let over = false, log = '', box;
  const boxOn = () => { box = spawn(program, ['twin', '5'], {env: Object.assign({}, process.env, {SIM_PORT: String(PORT), SIM_IP: '10.0.2.2', SIM_SERVER: '1', SIM_STORE: STORE}), stdio: ['pipe', 'ignore', 'pipe']}); box.stderr.on('data', d => { log += d; }); box.on('exit', () => over || setTimeout(boxOn, 700)); };  // it starts again after an update
  boxOn();
  try {
    await until(() => get('/api/state'));
    await post('/api/setup', 'ssid=Home&pass=secret12');
    await tell('grid on');
    // Just after the first start Play services renew themselves, and Android then ends every app that shows a web page, ours too.
    // On a phone one opens it again, here it would end the test.
    console.log('  ' + shell('pm disable-user --user 0 com.google.android.gms || true').trim());
    shell('settings', 'put', 'global', 'heads_up_notifications_enabled', '0');  // the other apps now complain, on top of ours
    shell('settings', 'put', 'global', 'hide_error_dialogs', '1');  // a slow computer: "Pixel Launcher isn't responding" would cover the app
    shell('am', 'broadcast', '-a', 'android.intent.action.CLOSE_SYSTEM_DIALOGS');  // it may be there already
    adb('install', '-r', apk);
    const api = +shell('getprop', 'ro.build.version.sdk');
    if (api >= 33) shell('pm', 'grant', APP, 'android.permission.POST_NOTIFICATIONS');
    // Now and then the emulator's Wi-Fi comes up and carries nothing, so that no app could find a box in it. Off and on again, as on a phone.
    const wifi = async () => / 0% packet loss/.test(shell('ping', '-c', '1', '-W', '2', '-I', 'wlan0', '10.0.2.2'));
    for (let i = 0; i < 4 && !(await until(wifi, 20000)); i++) {
      console.log('  the Wi-Fi of the emulator does not work yet:\n' + shell('ip addr show wlan0; ip route show table wlan0; cmd wifi status | head -5; true'));
      shell('svc', 'wifi', 'disable');
      await wait(3000);
      shell('svc', 'wifi', 'enable');
    }
    shell('logcat -G 16M || true');  // enough for the whole test
    adb('logcat', '-c');
    const [device] = await _android.devices();
    device.setDefaultTimeout(60000);
    const open = async () => {  // the newest page: Android builds the window anew when the phone's look changes
      shell('am', 'start', '-W', '-n', APP + '/.MainActivity');
      const any = await (await device.webView({pkg: APP})).page(), p = await until(async () => any.context().pages().filter(x => !x.isClosed()).pop());
      await p.emulateMedia({colorScheme: null, reducedMotion: null, forcedColors: null, contrast: null});  // or Playwright makes every page a light one
      return p;
    };
    const text = async (p, sel) => (await p.textContent(sel)).replace(/\s+/g, ' ').trim();
    const focus = () => (shell('dumpsys', 'window').match(/mCurrentFocus=.*/g) || []).join(' '), onTop = () => focus().includes(APP);
    const back = async () => { if (!(await until(async () => onTop(), 10000))) console.log('  the app is not on top: ' + focus()); shell('input', 'keyevent', 'KEYCODE_BACK'); };

    let p = await open();
    check(await until(async () => (await text(p, '#page')).includes('My inverter10.0.2.2')), `Android ${api}: the app starts and finds the box in the Wi-Fi by itself`);
    shot('1-find');
    await p.click('[data-do="found:0"]');
    check(await until(async () => (await text(p, '#pill')) === 'Live'), 'shows the inverter live');
    const now = await state();
    check(Math.abs(parseInt(await text(p, '#v-batt')) - now.live.soc) <= 1, 'the same battery as in the inverter');
    await wait(4000);
    shot('2-now');
    const edges = await p.evaluate(() => [getComputedStyle(document.documentElement).getPropertyValue('--st'), getComputedStyle(document.documentElement).getPropertyValue('--sb')].map(parseFloat));
    check(edges[0] > 10 && edges[0] < 80 && edges[1] >= 0, 'the page knows the status bar and the navigation bar: ' + edges);

    await p.click('#quick [data-do="open:output"]');
    await p.click('[data-do="choose:0"]');
    await p.click('[data-do=save]');
    await p.waitForSelector('#pinbox[open]');
    await p.fill('#pin', '2468');
    shot('3-pin');
    await p.click('#pinform .main');
    check(await until(async () => (await text(p, '#sheet')).includes('The inverter confirms it')), 'a setting is changed with the PIN');
    check(JSON.parse(await get('/api/settings')).list.find(x => x.id === 'output').v === 0, 'and the inverter has it');
    shot('4-changed');
    check(await until(async () => !(await p.$('#sheet[open]'))), 'after which the sheet closes by itself');
    await p.click('#quick [data-do="open:output"]');
    await p.waitForSelector('#sheet[open]');
    await back();
    check(await until(async () => !(await p.$('#sheet[open]'))), 'back closes a sheet');
    await wait(1500);
    check(onTop(), 'and not the app');
    await p.click('#nav [data-do="tab:energy"]');
    check(await until(async () => (await p.locator('#p1 path').count()) > 3), 'the curve of today');
    await wait(1500);
    shot('5-energy');
    shell('settings', 'put', 'system', 'accelerometer_rotation', '0');
    shell('settings', 'put', 'system', 'user_rotation', '1');
    await until(() => p.evaluate(() => innerWidth > innerHeight));
    await wait(2000);
    check(await p.evaluate(() => innerWidth > innerHeight && document.documentElement.scrollWidth <= innerWidth && !!document.querySelector('#p1')), 'turned sideways, on the same page');
    shot('6-sideways');
    shell('settings', 'put', 'system', 'user_rotation', '0');
    await until(() => p.evaluate(() => innerWidth < innerHeight));
    await wait(1000);
    await p.click('#nav [data-do="tab:set"]');
    await p.click('#nav [data-do="tab:more"]');
    await p.evaluate(() => document.querySelector('[data-do="notify:gridOff"]').scrollIntoView({block: 'center'}));
    await wait(500);
    shot('7-more');
    await back();
    check(await until(async () => !!(await p.$('#hero'))), 'back goes to the first page');
    await back();
    check(await until(async () => !onTop()), 'and then leaves the app');

    // the alerts, with the app behind the home screen
    // Android has only a few places for work in the background. Google's apps wait in them for the Play services, which are switched off
    // above, and then ours would stand in the queue for minutes.
    const jobState = (id = 1) => shell(`cmd jobscheduler get-job-state ${APP} ${id} || true`).trim().replace(/\s+/g, ' ');
    const job = async (id = 1) => {
      if (id === 1) shell('cmd', 'jobscheduler', 'run', '-f', APP, '1');
      const others = new Set();
      for (let i = 0; i < 30 && /pending/.test(jobState(id)); i++) {
        for (const [, other] of shell('dumpsys', 'jobscheduler', APP).matchAll(/PackageStats\{\d+-([\w.]+)#/g))
          if (other !== APP) { others.add(other); shell(`cmd jobscheduler timeout ${other} || true`); }
        await wait(500);
      }
      if (others.size) console.log('  made room for the look for alerts: ' + [...others].join(', '));
    };
    check(/JOB #u0a\d+\/1[^\d]/.test(shell('dumpsys', 'jobscheduler', APP)), 'Android will look for alerts by itself');
    await job();
    await wait(4000);
    const before = (await state()).events;
    await tell('grid off');
    await until(async () => (await state()).events > before);
    // Android 14: Playwright keeps the page awake there, so it learns of it before Android looks. The owner has not seen it all the same.
    // Android 15 and newer: by now the app has no network any more, and gets it back only for its look.
    await wait(6000);
    await job();
    const told = () => shell('dumpsys', 'notification', '--noredact'), look = () => (shell('logcat -d -s EcoInverter:I').match(/looked for news.*/g) || ['no look']).pop();
    const grid = await until(async () => /The grid went off at \d/.test(told()));
    check(grid, `a notification when the grid goes: ${look()}, ${jobState()}`);
    shell('cmd', 'statusbar', 'expand-notifications');
    await wait(2500);
    shot('8-notification');
    const touched = await until(async () => {  // the other apps put more and more into the list, so it can move under the finger
      shell('uiautomator', 'dump', '/data/local/tmp/ui.xml');
      const at = /The grid went off[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/.exec(shell('cat', '/data/local/tmp/ui.xml'));
      if (at) shell('input', 'tap', String(+at[1] + +at[3] >> 1), String(+at[2] + +at[4] >> 1));
      if (at && await until(async () => onTop(), 8000)) return true;
      shell('cmd', 'statusbar', 'expand-notifications');
      return false;
    }, 60000);
    if (!touched) shell('cmd', 'statusbar', 'collapse');
    check(touched && await until(async () => (await text(p, '#alerts')).includes('grid')), 'a touch on it opens the alerts');
    await tell('grid on');
    await wait(2000);
    shot('9-alerts');

    // the widget: the app asks for it, the phone puts it on the home screen
    const find = what => { shell('uiautomator', 'dump', '/data/local/tmp/ui.xml'); const n = (shell('cat', '/data/local/tmp/ui.xml').match(/<node [^>]*>/g) || []).find(x => what.test(x)), b = n && /bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/.exec(n); return b && [+b[1] + +b[3] >> 1, +b[2] + +b[4] >> 1].map(String); };
    const tap = at => at && shell('input', 'tap', ...at);
    await p.click('#nav [data-do="tab:more"]');
    await p.click('[data-do=widget]');
    const add = await until(async () => find(/text="Add[^>]*clickable="true"/i));
    shot('10-add');
    tap(add);
    await wait(2000);
    shell('input', 'keyevent', 'KEYCODE_HOME');
    check(add && await until(async () => find(/text="[^"]*\d\D{0,3}%/)) && find(/text="My inverter"/), 'the widget stands on the home screen, with the numbers');
    shot('11-widget');
    await tell('soc 43');
    await until(async () => (await state()).live.soc === 43);
    const arrow = await until(async () => find(/content-desc="Look again"/));
    tap(arrow);
    await wait(1000);
    await job(2);
    check(arrow && await until(async () => find(/text="[^"]*43\D{0,3}%/)), `a touch on its arrow brings the new ones: ${jobState(2)}`);
    shot('12-again');
    tap(await until(async () => find(/text="My inverter"/)));
    check(await until(async () => onTop()), 'a touch on the widget opens the app');

    // light and dark, and a new version for the box
    shell('cmd', 'uimode', 'night', 'yes');
    await until(async () => p.isClosed());
    p = await open();
    check(await until(async () => (await text(p, '#pill')) === 'Live'), 'still there after a change to dark');
    check(await p.evaluate(() => matchMedia('(prefers-color-scheme:dark)').matches), 'the page is dark too, like the phone: ' + shell('cmd', 'uimode', 'night').trim());
    await p.click('#nav [data-do="tab:set"]');
    await wait(1500);
    shot('13-dark');
    const r = JSON.parse((await p.evaluate(() => native('sendFirmware', S.link.base, '2468', 'esp32'))).text);
    check(r.ok && r.code === 'done' && /update of 1\d{6} bytes/.test(log), 'the app updates the box: ' + (log.match(/update of \d+ bytes/) || ['nothing'])[0]);
    check(await until(async () => (await state()).setup), 'which starts again with its settings');
    await p.click('#nav [data-do="tab:now"]');
    check(await until(async () => (await text(p, '#pill')) === 'Live', 60000), 'and the app finds it again');

    // from here on nothing keeps the page awake, as on a phone
    await device.close();
    const asked = async () => +(await tell('')), often = async () => { const n = await asked(); await wait(12000); return await asked() - n; };
    let n;
    check(await until(async () => (n = await often()) > 2, 40000), `on the screen the app asks the box every few seconds: ${n} times in 12 s`);
    shell('input', 'keyevent', 'KEYCODE_HOME');
    await until(async () => !onTop());
    check(await until(async () => (n = await often()) === 0, 40000), `behind the home screen it lets the box and the phone rest: ${n} times`);  // more than one look at it, as Android may just be looking for alerts
    shell('am', 'start', '-W', '-n', APP + '/.MainActivity');
    check(await until(async () => (n = await often()) > 2, 40000), `and goes on when it is opened again: ${n} times`);

    const lines = adb('logcat', '-d', '-s', 'ActivityManager:I', 'AndroidRuntime:E', 'DEBUG:F', 'chromium:I').split('\n'), ours = lines.map(l => (l.match(/Start proc (\d+):pk\.ecosafar/) || [])[1]).filter(Boolean);
    const crashes = lines.filter(l => (/ (AndroidRuntime|DEBUG) *:/.test(l) && l.includes(APP)) || (l.includes('Uncaught') && ours.includes(l.split(/\s+/)[2])));
    check(ours.length && !crashes.length, 'no crash and no script error ' + crashes.slice(0, 5).join(' | '));
  } catch (e) {
    check(false, e.stack);
  } finally {
    over = true;
    if (box) box.kill();
  }
  if (bad) {
    const all = adb('logcat', '-d');
    fs.writeFileSync(path.join(shots, 'logcat.txt'), all);
    console.log(all.split('\n').filter(l => /ecosafar|chromium|AndroidRuntime/.test(l)).slice(-80).join('\n'));
  }
  console.log(`${good} of ${good + bad} checks passed`);
  process.exit(bad ? 1 : 0);
})();
