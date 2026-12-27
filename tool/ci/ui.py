#!/usr/bin/env python3
"""Drives the real APK on an emulator and fails the build when something is wrong.

  ui.py <api> [--ble]

Without --ble: setup wizard, demo mode, every screen, background check.
With --ble a simulated JK BMS (tool/ci/fake_jk.py) is on the emulator's
Bluetooth: the app must find it, connect, show live data, keep receiving in
the background and reconnect by itself after the BMS goes away and comes back.

Screenshots go to shots/. Exit code 1 = a gate failed (see == PROBLEMS ==).
"""
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PKG = 'pk.ecosafar.ecosafar_drive'
API = sys.argv[1] if len(sys.argv) > 1 else '?'
BLE = '--ble' in sys.argv
problems = []
W, H = 1080, 2400


def adb(*a, binary=False, timeout=60):
    try:
        r = subprocess.run(['adb', *a], capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return b'' if binary else ''
    return r.stdout if binary else r.stdout.decode(errors='replace')


def alive():
    return adb('shell', 'pidof', PKG).strip() != ''


def fail(msg):
    print(f'  !! PROBLEM: {msg}')
    problems.append(msg)


EVIDENCE = {'seen_alive': False, 'saved': False}


def evidence(why):
    """The app is gone: keep Android's own record of what happened before anything else
    (a restart later in the test would wipe the log)."""
    if EVIDENCE['saved']:
        return
    EVIDENCE['saved'] = True
    parts = [f'== {why} ==',
             '== system_server starts: ' + adb('shell', 'getprop', 'sys.system_server.start_count', timeout=20).strip(),
             '== exit-info ==', adb('shell', 'dumpsys', 'activity', 'exit-info', PKG, timeout=60)[:20000],
             '== dropbox ==', adb('shell', 'dumpsys', 'dropbox', '--print', timeout=90)[-60000:],
             '== crash log ==', adb('logcat', '-d', '-b', 'crash', timeout=60)[-30000:],
             '== log ==', adb('logcat', '-d', '-b', 'all', '-t', '6000', timeout=90)]
    open('shots/evidence.txt', 'w').write('\n'.join(parts))
    lines = [l for l in parts[3].splitlines() if 'reason' in l.lower()][:8]
    print(f'  (app gone: saved Android\'s record to evidence.txt) ' + ' | '.join(x.strip() for x in lines)[:600])


def shot(name):
    open(f'shots/{name}.png', 'wb').write(adb('exec-out', 'screencap', '-p', binary=True))
    a = alive()
    print(f'  [shot] {name}  alive={a}')
    if a:
        EVIDENCE['seen_alive'] = True
    elif EVIDENCE['seen_alive']:
        evidence(f'app not running at {name}')


BUSY = False  # set once live data streams: screens never go idle, so do not try to read them


def _dump_once():
    out = adb('exec-out', 'uiautomator', 'dump', '/dev/tty', timeout=15)
    i, j = out.find('<?xml'), out.rfind('</hierarchy>')
    if i >= 0 and j > i:
        try:
            return ET.fromstring(out[i:j + len('</hierarchy>')])
        except ET.ParseError:
            return None
    return None


def label(n):
    return ((n.get('text') or '') + ' | ' + (n.get('content-desc') or '')).strip()


def center(n):
    b = [int(x) for x in re.findall(r'-?\d+', n.get('bounds', '0,0,0,0'))]
    return (b[0] + b[2]) // 2, (b[1] + b[3]) // 2


def nodes(attempts=2):
    for _ in range(attempts):
        r = _dump_once()
        if r is None:
            time.sleep(1)
            continue
        ns = list(r.iter('node'))
        # System "isn't responding" dialogs (slow CI emulators): press Wait.
        if any("isn't responding" in label(n) for n in ns):
            wait = [n for n in ns if (n.get('text') or '') == 'Wait']
            if wait:
                x, y = center(wait[0])
                adb('shell', 'input', 'tap', str(x), str(y))
                print('  (dismissed a system "not responding" dialog)')
                time.sleep(1.5)
                continue
        return ns
    return []


def screen_text():
    return ' ;; '.join(label(n).replace('\n', ' ') for n in nodes() if label(n) != '|')


def find(text, timeout=20, bottom=False):
    end = time.time() + timeout
    t = text.lower()
    while time.time() < end:
        hits = [n for n in nodes(1) if t in label(n).lower()]
        if hits:
            hits.sort(key=lambda n: center(n)[1], reverse=bottom)
            return hits[0]
        time.sleep(1)
    return None


def has(text, timeout=20):
    return find(text, timeout) is not None


def tap_xy(x, y, what=''):
    adb('shell', 'input', 'tap', str(x), str(y))
    print(f'  tap {what} at {x},{y}')
    time.sleep(1.5)


def tap(text, timeout=20, bottom=False, required=True):
    n = find(text, timeout, bottom)
    if n is None:
        print(f'  !! not found: {text}')
        print(f'     screen: {screen_text()[:1500]}')
        if required:
            fail(f'not found: {text}')
        return False
    x, y = center(n)
    tap_xy(x, y, f'"{text}"')
    return True


def tap_exact(text, timeout=10):
    """Taps the lowest element whose text or description is exactly `text`."""
    end = time.time() + timeout
    while time.time() < end:
        hits = [n for n in nodes(1) if text in ((n.get('text') or '').strip(), (n.get('content-desc') or '').strip())]
        if hits:
            hits.sort(key=lambda n: center(n)[1], reverse=True)
            tap_xy(*center(hits[0]), f'"{text}" (exact)')
            return True
        time.sleep(1)
    print(f'  !! not found (exact): {text}')
    return False


NAV = ['Home', 'Battery', 'Trips', 'Charging', 'More']


def nav(name):
    """Bottom navigation: by its label when the screen can be read, else by position."""
    n = None if BUSY else find(name, timeout=6, bottom=True)
    if n is not None and center(n)[1] > H * 0.85:
        tap_xy(*center(n), f'nav {name}')
        return
    i = NAV.index(name)
    tap_xy(int(W * (2 * i + 1) / 10), H - 150, f'nav {name} (by position)')


def back():
    adb('shell', 'input', 'keyevent', '4')
    time.sleep(1.2)


def fields():
    fs = [n for n in nodes() if n.get('class') == 'android.widget.EditText']
    fs.sort(key=lambda n: center(n)[1])
    return fs


def type_field(index, text, verify=True, clear=False):
    """Types into the index-th text field. Retypes when the text did not land
    (slow emulators sometimes drop key events)."""
    for attempt in range(3):
        fs = fields()
        if index >= len(fs):
            time.sleep(1)
            continue
        b = [int(v) for v in re.findall(r'-?\d+', fs[index].get('bounds', '0,0,0,0'))]
        # tap near the right end, so the cursor lands after any text already there
        adb('shell', 'input', 'tap', str(max(b[0] + 10, b[2] - 40)), str((b[1] + b[3]) // 2))
        time.sleep(0.8)
        if attempt > 0 or clear:
            # empty the field whatever the cursor position (prefilled links are ~100 chars)
            adb('shell', 'input', 'keyevent', 'KEYCODE_MOVE_END')
            adb('shell', 'input', 'keyevent', *(['KEYCODE_DEL'] * (len(text) + 160)))
            adb('shell', 'input', 'keyevent', *(['KEYCODE_FORWARD_DEL'] * (len(text) + 160)))
        if attempt < 2:
            adb('shell', 'input', 'text', text.replace(' ', '%s'))
        else:  # the emulator swallows letters when it is busy: one by one
            for ch in text:
                adb('shell', 'input', 'text', '%s' if ch == ' ' else ch)
                time.sleep(0.15)
        time.sleep(0.8)
        if not verify:
            print(f'  typed into field {index}')
            return True
        fs = fields()
        if index < len(fs) and text in (fs[index].get('text') or ''):
            print(f'  typed into field {index}')
            return True
        print(f'  field {index} does not show the text yet, retyping')
    fail(f'could not type into field {index}')
    return False


def next_step(expect, button='Next'):
    """Presses the wizard button until the next step's title shows."""
    for attempt in range(3):
        hide_keyboard()
        tap(button, bottom=True, required=False)
        if has(expect, timeout=8):
            return True
        print(f'  "{expect}" not shown yet (try {attempt + 1})')
    fail(f'wizard did not reach "{expect}"')
    return False


def hide_keyboard():
    if 'mInputShown=true' in adb('shell', 'dumpsys', 'input_method'):
        adb('shell', 'input', 'keyevent', '4')
        time.sleep(1)


def check(step):
    if not alive():
        fail(f'crash: app not running after {step}')
        return False
    if has('could not start', timeout=1):
        fail(f'start error screen after {step}: {screen_text()[:600]}')
        return False
    return True


def swipe_up():
    adb('shell', 'input', 'swipe', str(W // 2), str(int(H * 0.75)), str(W // 2), str(int(H * 0.3)), '400')
    time.sleep(1.5)


def to_top():
    """A tab keeps its place: back to its beginning."""
    for _ in range(4):
        adb('shell', 'input', 'swipe', str(W // 2), str(int(H * 0.3)), str(W // 2), str(int(H * 0.85)), '250')
        time.sleep(0.5)
    time.sleep(0.8)


def scroll_tap(text, required=True, swipes=6):
    """Scrolls down until `text` is on the screen (above the bottom bar), then taps it."""
    for _ in range(swipes):
        n = find(text, timeout=5)
        if n is not None and center(n)[1] < H * 0.86:
            tap_xy(*center(n), f'"{text}"')
            return True
        swipe_up()
    print(f'  !! not found: {text}')
    print(f'     screen: {screen_text()[:1500]}')
    if required:
        fail(f'not found: {text}')
    return False


def fake_jk_log():
    try:
        return open('shots/fake_jk.log').read()
    except OSError:
        return ''


def log_lines(pattern):
    """App log lines (Dart 'flutter' tag and the native Bluetooth link) matching pattern.
    Data checks use the log, not the screen: a screen that updates every second
    never looks 'idle' to uiautomator, so it cannot be read reliably."""
    out = adb('logcat', '-d', '-s', 'flutter:*', 'EcoSafarBle:*', timeout=40)
    return [l for l in out.splitlines() if re.search(pattern, l)]


def wait_log(pattern, timeout, after=0, what=''):
    """Waits until more than `after` log lines match. Returns the count (0 = timed out)."""
    t0 = time.time()
    while time.time() - t0 < timeout:
        n = len(log_lines(pattern))
        if n > after:
            print(f'  log "{pattern}" seen ({what}) after {int(time.time() - t0)} s')
            return n
        time.sleep(3)
    return 0


def wait_live(timeout, what, after=0):
    return wait_log(r'BMS: live frames=', timeout, after, what)


def server_state():
    import json
    import urllib.request
    try:
        return json.loads(urllib.request.urlopen('http://127.0.0.1:8787/state', timeout=10).read())
    except Exception as e:  # noqa
        return {'error': str(e)}


ADMIN = 'pk.ecosafar.ecosafar_admin'
ANAV = ['Fleet', 'Map', 'Customers', 'Alerts', 'Settings']
OWNER_PW = 'Owner-Pass-1'


def srv_post(body):
    import json
    import urllib.request
    req = urllib.request.Request('http://127.0.0.1:8787/exec', data=json.dumps(body).encode(),
                                 headers={'Content-Type': 'application/json'})
    try:
        return json.loads(urllib.request.urlopen(req, timeout=20).read())
    except Exception as e:  # noqa
        return {'ok': False, 'error': str(e)}


def owner(action, **args):
    return srv_post({'action': action, 'password': OWNER_PW, **args})


def seed_customer():
    """The owner's side, straight on the test server: owner password + customer ES-01. Returns its key."""
    if not srv_post({'action': 'hello'}).get('hasPassword'):
        print('  test server: owner password', srv_post({'action': 'setup', 'password': OWNER_PW}))
    r = owner('saveCustomer', customer={'vehicle': 'ES-01', 'name': 'Ahmed Test', 'phone': '03001234567',
                                        'cells': 24, 'ah': 305, 'cost': 450000})
    if not r.get('ok'):
        r = owner('customers')
    owner('settings', settings={'site': 'https://example.pages.dev'})  # the website is connected: the app offers links
    keys = [c['key'] for c in r.get('customers', []) if c.get('vehicle') == 'ES-01']
    print('  test server: customer ES-01, key', keys[0] if keys else r)
    return keys[0] if keys else None


def admin_nav(name):
    n = find(name, timeout=6, bottom=True)
    if n is not None and center(n)[1] > H * 0.85:
        tap_xy(*center(n), f'admin nav {name}')
    else:
        i = ANAV.index(name)
        tap_xy(int(W * (2 * i + 1) / 10), H - 150, f'admin nav {name} (by position)')


def admin_app():
    """The owner's app: connect to the (test) cloud, create the owner password, see the car."""
    print('== EcoSafar Admin ==')
    adb('shell', 'am', 'start', '-n', f'{ADMIN}/.MainActivity')
    time.sleep(5)
    if adb('shell', 'pidof', ADMIN).strip() == '':
        fail('admin: app not running after launch')
        return
    shot('40_admin_start')
    if not has('Server link', timeout=8):
        tap('Change server', timeout=15)
    type_field(0, 'http://10.0.2.2:8787/exec', clear=True)
    hide_keyboard()
    tap('Continue')
    if has('Create the owner password', timeout=25):
        shot('41_admin_password')
        type_field(0, OWNER_PW, verify=False)
        type_field(1, OWNER_PW, verify=False)
        hide_keyboard()
        tap('Create and open')
    elif has('Owner password', timeout=5):  # set already (the test created customer ES-01 on the server)
        shot('41_admin_password')
        for attempt in range(3):  # a hidden field can't be checked: slow emulators drop letters, so retype
            if attempt > 0 and not fields():
                break  # it is open: only the old "wrong password" message was still there
            type_field(0, OWNER_PW, verify=False, clear=attempt > 0)
            hide_keyboard()
            tap('Open', bottom=True)
            if not has('Wrong password', timeout=12):
                break
            print('  admin: wrong password (letters dropped while typing), typing again')
    else:
        fail('admin: no password screen: ' + screen_text()[:300])
        return
    if not wait_log(r'ADMIN: fleet [1-9]\d* cars', 40, what='admin fleet'):
        fail('admin: fleet list did not load: ' + ' | '.join(l[-100:] for l in log_lines('ADMIN:')[-3:]))
        return
    time.sleep(2)
    shot('42_admin_fleet')
    if not tap('ES-01', timeout=15):
        return
    if not wait_log(r'ADMIN: vehicle ES-01', 40, what='admin vehicle page'):
        fail('admin: vehicle page did not load')
    time.sleep(4)
    shot('43_admin_vehicle')
    swipe_up()
    shot('44_admin_vehicle2')
    swipe_up()
    shot('45_admin_vehicle3')
    adb('shell', 'input', 'swipe', str(W // 2), str(int(H * 0.3)), str(W // 2), str(int(H * 0.9)), '300')
    adb('shell', 'input', 'swipe', str(W // 2), str(int(H * 0.3)), str(W // 2), str(int(H * 0.9)), '300')
    time.sleep(1)
    before = len(log_lines(r'ADMIN: route'))
    # the button sits under the live box and car control: scroll until it is on screen
    for _ in range(5):
        n = find("Today's route", timeout=4)
        if n is not None and center(n)[1] < H * 0.85:
            break
        swipe_up()
    if tap("Today's route", timeout=10, required=False):
        if not wait_log(r'ADMIN: route [1-9]', 40, after=before, what='admin route with GPS points'):
            fail('admin: today\'s route has no GPS points')
        time.sleep(4)
        shot('46_admin_route')
        back()
    back()
    admin_nav('Map')
    time.sleep(5)
    shot('47_admin_map')
    admin_nav('Alerts')
    time.sleep(2)
    shot('48_admin_alerts')
    # Customers: ES-01 with its key, add ES-02 (the server makes its key)
    before = len(log_lines(r'ADMIN: customers'))
    admin_nav('Customers')
    if not wait_log(r'ADMIN: customers [1-9]', 30, after=before, what='admin customers'):
        fail('admin: customers did not load')
    time.sleep(2)
    shot('49_admin_customers')
    if tap('Add customer', timeout=10, required=False):
        time.sleep(2)
        type_field(1, 'Bilal Test')
        type_field(2, '03221234567')
        hide_keyboard()
        shot('50_admin_add_customer')
        tap('Save and make key', bottom=True)
        if not wait_log(r'ADMIN: save customer ES-02: ok', 30, what='customer added'):
            fail('admin: adding customer ES-02 failed: ' + ' | '.join(l[-120:] for l in log_lines('ADMIN: save')[-2:]))
        time.sleep(2)
        shot('51_admin_customer_key')
        back()
    else:
        fail('admin: "Add customer" button missing')
    keys = [c.get('key') for c in owner('customers').get('customers', []) if c.get('vehicle') == 'ES-02']
    print('  test server: ES-02 key', keys)
    if not keys:
        fail('admin: ES-02 not on the server')
    admin_nav('Settings')
    time.sleep(2)
    shot('52_admin_settings')
    if tap_exact('Optional'):
        if has('EcoSafar box: Optional', timeout=8):
            shot('53_admin_esp_confirm')
            tap_exact('Save')
        else:
            fail('admin: no confirm dialog after choosing "Optional": ' + screen_text()[:400])
        time.sleep(4)
        esp = owner('customers').get('settings', {}).get('esp')
        print('  test server: EcoSafar box setting =', esp)
        if esp != 'optional':
            fail(f'admin: ESP box setting not saved (server has {esp})')
        shot('54_admin_settings_saved')
    else:
        fail('admin: "Optional" (EcoSafar box) not found: ' + screen_text()[:400])
    if adb('shell', 'pidof', ADMIN).strip() == '':
        fail('admin: app crashed')


def remote_v6_test(drive):
    """EcoSafar's remote help (server v6) on the phone that is with the car: a message, the live
    position, the app log, "refresh data", and "shut down car" / "allow driving" written to the BMS."""
    print('== remote help (server v6) ==')
    v = owner('vehicle', vehicle='ES-01')
    if (v.get('version') or 0) < 6:
        fail(f'v6: the test server is version {v.get("version")}')
        return
    phones = [p for p in v.get('phones', []) if p.get('status') == 'active']
    if not phones:
        fail('v6: no active phone on ES-01')
        return
    dev = phones[0]['id']
    # park the car: no more GPS movement, (almost) no current
    drive.stop.set()
    time.sleep(2.5)
    for _ in range(3):
        adb('emu', 'geo', 'fix', f'{drive.lon:.6f}', f'{drive.lat:.6f}', '540', '8', '0', timeout=10)
        time.sleep(1)
    open('/tmp/fake_jk_idle', 'w').close()
    print('  car parked (GPS still, idle current)')
    print('  message:', owner('message', vehicle='ES-01', text='Test message from EcoSafar', level='warn').get('ok'))
    print('  get log:', owner('command', vehicle='ES-01', type='log', value=True, target=dev).get('ok'))
    print('  refresh:', owner('command', vehicle='ES-01', type='refresh', value=True, target=dev).get('ok'))
    print('  shut down car:', owner('command', vehicle='ES-01', type='shutdown', value=True).get('ok'))
    got = {}
    end = time.time() + 260
    while time.time() < end and len(got) < 5:
        live = owner('live', vehicle='ES-01').get('live', [])
        if live and 'live' not in got:
            got['live'] = {k: live[0].get(k) for k in ('mode', 'spd', 'soc', 'lat')}
        v = owner('vehicle', vehicle='ES-01')
        if v.get('logs') and 'log' not in got:
            got['log'] = v['logs'][0].get('size')
        for c in v.get('commands', []):
            if c.get('type') in ('refresh', 'shutdown') and c.get('status') in ('done', 'failed'):
                got.setdefault(c['type'], f"{c['status']}: {c.get('result')}")
        if 'msg' not in got and log_lines(r'INBOX: \d+ new message'):
            got['msg'] = True
        time.sleep(8)
    print('  results:', got)
    for k, what in [('msg', 'the message did not reach the app'), ('live', 'no live position while watching'),
                    ('log', 'the app log did not arrive'), ('refresh', '"refresh data" was not done'),
                    ('shutdown', '"shut down car" was not done')]:
        if k not in got:
            fail(f'v6: {what}')
    if 'shutdown' in got and not str(got['shutdown']).startswith('done'):
        fail(f"v6: shut down car: {got['shutdown']}")
    if 'setting discharge (register 0x1E) stored: 0' not in fake_jk_log():
        fail('v6: the BMS never got "driving power OFF"')
    # allow driving again
    print('  allow driving:', owner('command', vehicle='ES-01', type='shutdown', value=False).get('ok'))
    done = None
    end = time.time() + 150
    while time.time() < end and done is None:
        time.sleep(8)
        for c in owner('commands', vehicle='ES-01').get('commands', []):
            if c.get('type') == 'shutdown' and c.get('value') is False and c.get('status') in ('done', 'failed'):
                done = f"{c['status']}: {c.get('result')}"
    print('  allow driving:', done)
    if not (done or '').startswith('done') or 'setting discharge (register 0x1E) stored: 1' not in fake_jk_log():
        fail(f'v6: "allow driving" did not switch driving power back on ({done})')
    try:
        os.remove('/tmp/fake_jk_idle')
    except OSError:
        pass
    shot('37_after_remote_help')
    check('remote help v6')


def reboot_test():
    """The phone restarts: EcoSafar Drive must start logging by itself, without being opened
    (this is what a Google Pixel does: no brand "Autostart" switch)."""
    # Like many customers' phones (Xiaomi etc.): location only "while using the app"
    out = adb('shell', 'pm', 'revoke', PKG, 'android.permission.ACCESS_BACKGROUND_LOCATION', timeout=20)
    time.sleep(6)  # Android saves permission changes a moment later; a restart right away can lose them
    perm = [l.strip() for l in adb('shell', 'dumpsys', 'package', PKG, timeout=40).splitlines()
            if 'ACCESS_BACKGROUND_LOCATION: granted' in l]
    print('  background location revoked (customer gave "while using the app" only):',
          (out.strip() or 'ok'), '·', (perm[-1] if perm else 'state not listed'))
    # the restart clears Android's log: keep the app's own lines
    with open('shots/log_before_restart.txt', 'w') as f:
        f.write(adb('logcat', '-d', '-s', 'flutter:*', 'EcoSafar:*', 'EcoSafarBle:*', timeout=60))
    print('  restarting the phone (emulator) ...')
    adb('reboot', timeout=30)
    time.sleep(15)
    try:
        subprocess.run(['adb', 'wait-for-device'], timeout=420)
    except Exception as e:  # noqa
        fail(f'reboot: emulator did not come back ({e})')
        return
    t0 = time.time()
    while time.time() - t0 < 420:
        if adb('shell', 'getprop', 'sys.boot_completed', timeout=20).strip() == '1':
            break
        time.sleep(5)
    else:
        fail('reboot: Android did not finish starting')
        return
    print(f'  Android started again after {time.time() - t0:.0f} s')
    adb('shell', 'input', 'keyevent', '82')  # wake the screen (no PIN on the emulator)
    pid, svc = '', ''
    for _ in range(40):
        pid = adb('shell', 'pidof', PKG).strip()
        svc = adb('shell', 'dumpsys', 'activity', 'services', PKG)
        if pid and 'LoggerService' in svc:
            break
        time.sleep(5)
    print('  after restart: app running', bool(pid), '· logging service', 'LoggerService' in svc,
          '· foreground', 'isForeground=true' in svc)
    boot = adb('logcat', '-d', '-s', 'EcoSafar:*', timeout=40)
    print('  ' + ' | '.join(l.strip()[-100:] for l in boot.splitlines() if 'BOOT' in l or 'RADIOS' in l)[:600])
    if not pid or 'LoggerService' not in svc:
        fail('reboot: EcoSafar Drive did not start by itself after the phone restarted')
        return
    if not wait_log(r'APP: runtime started', 90, what='logging after restart'):
        fail('reboot: the app process started but logging did not')
    if not wait_log(r'APP: started after phone restart', 30, what='restart noticed'):
        fail('reboot: the restart was not recorded (app_start event)')
    shot('90_after_restart')
    gps_after_restart_test()
    radios_test()


def gps_after_restart_test():
    """After a restart without "Allow all the time", location must either keep working by itself, or the
    app must say why (event + alert to the driver) and opening it once must bring GPS back."""
    t0, state = time.time(), ''
    while time.time() - t0 < 200 and not state:
        if log_lines(r'GPS: problem: Location stopped in the background'):
            state = 'problem'
        elif log_lines(r'GPS: first fix'):
            state = 'working'
        else:
            time.sleep(3)
    diag = [l.strip()[-160:] for l in adb('logcat', '-d', '-s', 'EcoSafar:*', timeout=40).splitlines() if 'GPS: started' in l]
    print(f'  location after the restart: {state or "nothing"} after {int(time.time() - t0)} s ·',
          diag[-1] if diag else 'no GPS status line')
    if state == 'working':
        print('  location kept working in the background after the restart (no action needed by the driver)')
    elif state != 'problem':
        fail('gps: after the restart there was neither a position nor a report of why not')
    else:
        seen = 'location stopped' in adb('shell', 'dumpsys', 'notification', '--noredact', timeout=40)
        print('  driver alert "EcoSafar: location stopped" shown =', seen)
        if not seen:
            fail('gps: no alert to the driver about location')
        adb('shell', 'monkey', '-p', PKG, '-c', 'android.intent.category.LAUNCHER', '1', timeout=30)
        time.sleep(8)
        logs = adb('logcat', '-d', '-s', 'EcoSafar:*', timeout=40)
        up = 'service upgraded to location' in logs
        print('  app opened once: service upgraded to location =', up)
        if not up:
            fail('gps: opening the app did not restart location')
        adb('shell', 'input', 'keyevent', 'KEYCODE_HOME')
        time.sleep(3)
        for i in range(6):  # app in the background now: GPS must still arrive
            adb('emu', 'geo', 'fix', f'{73.05 + i * 0.0004:.5f}', '33.70', '540', '8', timeout=20)
            time.sleep(2)
        if not wait_log(r'GPS: first fix', 60, what='GPS arriving with the app in the background'):
            fail('gps: no GPS position with the app in the background after opening it once')
        if not wait_log(r'GPS: problem cleared', 150, what='location problem cleared'):
            fail('gps: the location problem was not cleared')
    adb('shell', 'pm', 'grant', PKG, 'android.permission.ACCESS_BACKGROUND_LOCATION', timeout=20)


def radios_test():
    """App in the background: switching Location or Bluetooth off must raise an alert at once."""
    def note(text):
        return text in adb('shell', 'dumpsys', 'notification', '--noredact', timeout=40)
    for name, off, on, text in [
        ('Location', [['cmd', 'location', 'set-location-enabled', 'false'], ['settings', 'put', 'secure', 'location_mode', '0']],
         [['cmd', 'location', 'set-location-enabled', 'true'], ['settings', 'put', 'secure', 'location_mode', '3']], 'Location is off'),
        ('Bluetooth', [['svc', 'bluetooth', 'disable']], [['svc', 'bluetooth', 'enable']], 'Bluetooth is off'),
    ]:
        for c in off:
            adb('shell', *c, timeout=20)
        seen = False
        for _ in range(10):
            time.sleep(2)
            if note(text):
                seen = True
                break
        print(f'  {name} off: alert shown = {seen}')
        if seen:
            shot(f'91_{name.lower()}_off_alert')
        else:
            fail(f'radios: no "{text}" alert after switching {name} off')
        for c in on:
            adb('shell', *c, timeout=20)
        gone = False
        for _ in range(10):
            time.sleep(2)
            if not note(text):
                gone = True
                break
        print(f'  {name} on again: alert removed = {gone}')
        if not gone:
            fail(f'radios: "{text}" alert stayed after {name} was switched on')


def register():
    """Register step. BLE run: car number + key. Demo run: "Ask EcoSafar to activate", then the owner
    activates the phone on the server and the app must continue by itself."""
    key = seed_customer()
    if not key:
        fail('test server: could not create customer ES-01')
        return False
    tap('Use a different server', timeout=10)
    # these fields hold the real EcoSafar link and key (built into release builds): replace them
    type_field(0, 'http://10.0.2.2:8787/exec', clear=True)
    hide_keyboard()
    type_field(1, 'test-key-123', verify=False, clear=True)
    hide_keyboard()
    if BLE:
        for attempt in range(2):
            if attempt:
                type_field(0, 'http://10.0.2.2:8787/exec', clear=True)
                hide_keyboard()
                type_field(1, 'test-key-123', verify=False, clear=True)
                hide_keyboard()
            type_field(2, 'ES-01', clear=attempt > 0)
            hide_keyboard()
            type_field(3, key, clear=attempt > 0)
            hide_keyboard()
            shot('03_register')
            tap('Register', bottom=True)
            if has('Admin password', timeout=30):
                print('  registered with the key')
                return True
            print('  not registered yet: ' + screen_text()[:300])
        fail('register: the phone did not register with the key: ' + screen_text()[:300])
        return False
    tap('No key? Ask EcoSafar')
    time.sleep(1)
    type_field(2, 'Uncle Test', clear=True)
    hide_keyboard()
    type_field(3, '03110000000', clear=True)
    hide_keyboard()
    type_field(4, 'ES-01', clear=True)
    hide_keyboard()
    shot('03_ask')
    tap('Ask EcoSafar to activate', bottom=True)
    if not has('YOUR CODE', timeout=30):
        fail('register: no waiting screen after asking EcoSafar: ' + screen_text()[:300])
        return False
    shot('03b_waiting')
    pend = [p for p in owner('customers').get('phones', []) if p.get('status') == 'pending']
    if not pend:
        fail('register: the request did not reach the server')
        return False
    print('  owner activates phone with code', pend[0].get('code'), owner('activate', device=pend[0]['id'], vehicle='ES-01').get('ok'))
    if not has('Admin password', timeout=50):
        fail('register: the phone did not continue by itself after the owner activated it')
        return False
    print('  activated by the owner, the app moved on by itself')
    return True


def wizard():
    next_step('Register with EcoSafar', button='Start setup')
    shot('03_register_step')
    if not register():
        return
    shot('03_password')
    for attempt in range(3):
        type_field(0, 'Eco12345', verify=False)
        type_field(1, 'Eco12345', verify=False)
        if next_step('Vehicle & customer') or attempt == 2:
            break
        problems.pop()  # retry the password page before calling it a failure
        for i in (0, 1):  # clear both and type again
            fs = fields()
            if i < len(fs):
                adb('shell', 'input', 'tap', *map(str, center(fs[i])))
                adb('shell', 'input', 'keyevent', 'KEYCODE_MOVE_END')
                adb('shell', 'input', 'keyevent', *(['KEYCODE_DEL'] * 30))
    check('password')
    shot('04_vehicle')
    if not has('Car ES-01', timeout=6):
        fail('vehicle step: the car number from the server is not shown')
    if not has('Ahmed Test', timeout=3):
        fail('vehicle step: the customer name from the server is not filled in')
    next_step('Customer consent')
    shot('06_consent')
    answer = 'I agree' if BLE else "Don't share"  # demo run: nothing to upload
    for _ in range(3):  # small screens: the buttons are below the text
        n = find(answer, timeout=4)
        if n is not None and center(n)[1] < H * 0.88:
            break
        swipe_up()
    tap(answer)  # this button moves on by itself
    check('consent')
    if not has('Permissions', timeout=10):
        fail('wizard did not reach "Permissions"')
    shot('07_permissions')
    next_step('Connect the BMS')
    shot('08_connect')
    fin = find('Finish', timeout=10, bottom=True)
    fin_xy = center(fin) if fin is not None else (int(W * 0.66), H - 230)
    if BLE:
        tap('Search for BMS')
        time.sleep(3)
        shot('08a_search')
        # let the search finish so the list stops moving, then pick the BMS
        has('Search for BMS', timeout=25)
        picked = False
        for attempt in range(3):
            n = find('JK-PB2A16S20P', timeout=20)
            if n is None:
                break
            print(f'  device row: {label(n)!r} bounds {n.get("bounds")}')
            tap_xy(*center(n), '"JK-PB2A16S20P"')
            if wait_log(r'selected JK-PB2A16S20P', 8, what='device picked'):
                picked = True
                break
            print('  tap did not select the device, trying again')
        if not picked:
            # last try: the first row sits right under the search button
            btn = find('Search for BMS', timeout=10)
            if btn is not None:
                b = [int(x) for x in re.findall(r'-?\d+', btn.get('bounds'))]
                tap_xy(W // 2, b[3] + 95, 'first device row (below the button)')
                picked = bool(wait_log(r'selected JK-PB2A16S20P', 8, what='device picked'))
        if not picked:
            fail('BLE: could not pick the simulated JK BMS from the search list')
        elif not wait_live(60, 'in the setup wizard'):
            fail('BLE: no live data in the setup wizard within 60 s')
        global BUSY
        BUSY = True
        time.sleep(2)
        shot('08b_connected')
        ch = log_lines(r'two FFE1 channels')
        print('  ' + (ch[-1].strip() if ch else 'no channel line'))
        if not ch:
            fail('BLE: the app did not use the two-channel (new) JK module layout')
    hide_keyboard()
    tap_xy(*fin_xy, '"Finish"')
    time.sleep(4)


class Drive:
    """Moves the emulator's GPS along a road-like line (~40 km/h), like a car driving in Islamabad."""

    def __init__(self):
        import threading
        self.stop = threading.Event()
        self.t = threading.Thread(target=self.run, daemon=True)

    lat, lon = 33.6844, 73.0479

    def run(self):
        import math
        lat, lon, k = self.lat, self.lon, 0
        while not self.stop.is_set():
            heading = math.radians(40 + 35 * math.sin(k / 40))
            lat += 0.00020 * math.cos(heading)  # about 22 m per 2 s
            lon += 0.00024 * math.sin(heading)
            self.lat, self.lon = lat, lon
            k += 1
            adb('emu', 'geo', 'fix', f'{lon:.6f}', f'{lat:.6f}', '540', '8', '22', timeout=10)  # 22 knots = 40 km/h
            self.stop.wait(2)


def swipe_left():
    y = int(H * 0.22)
    adb('shell', 'input', 'swipe', str(int(W * 0.85)), str(y), str(int(W * 0.12)), str(y), '250')
    time.sleep(1.5)


def tab(name):
    """Battery screen tabs: by label when readable, else swipe to the next tab."""
    n = None if BUSY else find(name, timeout=6)
    if n is not None and center(n)[1] < H * 0.3:
        tap_xy(*center(n), f'tab {name}')
    else:
        print(f'  tab {name}: screen busy, swiping')
        swipe_left()


def screens(tag):
    nav('Battery')
    time.sleep(2)
    shot(f'{tag}_battery_live')
    swipe_up()
    shot(f'{tag}_battery_cells')
    tab('Every percent')
    time.sleep(2)
    shot(f'{tag}_battery_every_percent')
    tab('Health')
    time.sleep(2)
    shot(f'{tag}_battery_health')
    swipe_up()
    shot(f'{tag}_battery_health2')
    tab('BMS settings')
    time.sleep(2)
    shot(f'{tag}_bms_settings')
    nav('Trips')
    time.sleep(2)
    shot(f'{tag}_trips')
    swipe_up()
    shot(f'{tag}_trips2')
    nav('Charging')
    time.sleep(2)
    shot(f'{tag}_charging')
    swipe_up()
    shot(f'{tag}_charging2')
    nav('More')
    time.sleep(1.5)
    shot(f'{tag}_more')
    check(f'{tag} screens')


def pages(tag):
    """The pages behind More (Home moves all the time and can't be read), then the driving display.
    They are closed with the back key."""
    def top():
        adb('shell', 'input', 'swipe', str(W // 2), str(int(H * 0.3)), str(W // 2), str(int(H * 0.85)), '300')
        time.sleep(1.2)

    nav('More')
    time.sleep(1)
    top()
    for text, name in [('What the app found out', 'insights'), ('Where every unit goes', 'energy'),
                       ('Range on the map', 'can_i_reach'), ('Live trip, battery passport', 'share'), ('Savings, CO', 'savings'),
                       ('What is recorded and sent', 'status')]:
        if not tap(text, timeout=12):
            continue
        time.sleep(3)
        shot(f'{tag}_{name}')
        swipe_up()
        shot(f'{tag}_{name}2')
        if not check(name):
            return
        back()
        time.sleep(1)
    nav('Home')
    time.sleep(1)
    top()
    tap_xy(int(W * 0.137), int(H * 0.776), 'Drive view (by position)')
    time.sleep(3)
    shot(f'{tag}_drive_view')
    check('drive view')
    n = find('Got it', timeout=3)  # Android's own hint the first time an app is full screen
    if n is not None:
        tap_xy(*center(n), '"Got it"')
        shot(f'{tag}_drive_view')
    back()
    time.sleep(1.5)


def share_test():
    """A live link and a battery passport, made with the app and opened as the family and a buyer would."""
    print('== share: live link and battery passport ==')
    nav('More')
    time.sleep(1.5)
    to_top()
    if not tap('Live trip, battery passport', timeout=15):
        return
    time.sleep(3)
    shot('29_share')
    if not tap('Share the car live', timeout=25):
        back()
        return
    if not has('Send with WhatsApp', timeout=40):
        fail('share: no link was made: ' + screen_text()[:400])
    shot('29_share_link')
    back()
    time.sleep(1)
    ids = server_state().get('links', [])
    seen = srv_post({'web': 'view', 'id': ids[0]}) if ids else {}
    print('  the family sees:', {k: seen.get(k) for k in ('ok', 'pos', 'name')}, '· links on the server:', len(ids))
    if not seen.get('ok') or not (seen.get('pos') or {}).get('lat'):
        fail(f'share: the live link shows no car: {seen}')
    if scroll_tap('Make the passport', swipes=3):
        ok = has('Switch off', timeout=30)
        time.sleep(1)
        shot('29_passport')
        pid = owner('vehicle', vehicle='ES-01').get('passport')
        facts = srv_post({'web': 'pass', 'id': pid}) if pid else {}
        print('  a buyer sees:', {k: facts.get(k) for k in ('ok', 'pack', 'error')})
        if not ok or not facts.get('ok'):
            fail(f'share: the battery passport does not open: {facts.get("error")}')
    back()
    check('share')


def widget_test(real=False):
    """The car on the phone's home screen: added from the app with Android's own question, then looked at.
    It shows the figures of the [real] car (here the simulated BMS), and never those of the demo."""
    print('== widget on the home screen ==')
    nav('More')
    time.sleep(1.5)
    to_top()
    if not scroll_tap('On the home screen', swipes=4):
        return
    time.sleep(3)
    shot('40_widget_question')
    # older Android: a title "Add to Home screen" and the button "Add automatically"; newer: both have the same words
    for text in ('Add automatically', 'Add to home screen'):
        n = find(text, timeout=4, bottom=True)
        if n is not None:
            tap_xy(*center(n), f'"{text}"')
            break
    else:
        fail('widget: Android did not ask to add it: ' + screen_text()[:300])
    time.sleep(3)
    adb('shell', 'input', 'keyevent', '3')
    time.sleep(3)
    shot('41_widget')
    dump = adb('shell', 'dumpsys', 'appwidget', timeout=40)
    open('shots/appwidget.txt', 'w').write(dump)
    placed = re.search(r'\nWidgets:.*?CarWidget', dump, re.S)  # below "Widgets:" are the ones on a home screen
    print('  widget on the home screen:', bool(placed))
    if not placed:
        fail('widget: it is not on the home screen: ' + screen_text()[:300])
    seen = screen_text()
    print('  it says:', seen[:160])
    if real and not re.search(r'Battery \d{1,3} percent, [1-9]|\b\d{1,3} ;; %.*[1-9]\d* km', seen):
        fail('widget: no battery and range of the car: ' + seen[:300])
    if not real and 'No car ' not in seen:
        fail('widget: the demo must not look like a real car: ' + seen[:300])
    bad = [l for l in adb('logcat', '-d', '-s', 'EcoSafar:*', timeout=40).splitlines() if 'WIDGET:' in l]
    if bad:
        fail('widget: ' + bad[-1][-200:])
    adb('shell', 'am', 'start', '-n', f'{PKG}/.MainActivity')
    time.sleep(3)
    check('widget')


def shortcut_test():
    """A shortcut (long press on the icon) opens its page."""
    adb('shell', 'am', 'start', '-a', 'android.intent.action.VIEW', '-n', f'{PKG}/.MainActivity', '--es', 'page', 'share')
    time.sleep(3)
    shot('42_shortcut_share')
    if not has('On an iPhone or a computer', timeout=12):
        fail('shortcut: the Share page did not open: ' + screen_text()[:300])
    back()
    check('shortcut')


def charging_test():
    """The demo car comes to the charger after some minutes: the notification shows a bar, and from
    Android 16 on it is a live update."""
    print('== charging in the notification ==')
    note, t0 = '', time.time()
    while time.time() - t0 < 560:
        note = adb('shell', 'dumpsys', 'notification', '--noredact', timeout=40)
        if re.search(r'EcoSafar demo.*?Charging', note, re.S):
            break
        time.sleep(10)
    else:
        fail('charging: the demo never showed charging in the notification')
        return
    print(f'  the demo charges, after {time.time() - t0:.0f} s')
    open('shots/notification.txt', 'w').write(note)
    mine = next((r for r in note.split('NotificationRecord(')[1:] if 'pkg=' + PKG in r[:300] and 'EcoSafar demo' in r), '')
    print('  ' + ' | '.join(l.strip()[:120] for l in mine.splitlines() if re.search(r'romot|rogress|ShortCritical|shortCritical|template', l))[:900])
    adb('shell', 'cmd', 'statusbar', 'expand-notifications')
    time.sleep(3)
    shot('43_charging_notification')
    adb('shell', 'cmd', 'statusbar', 'collapse')
    time.sleep(1.5)
    adb('shell', 'input', 'keyevent', '3')
    time.sleep(3)
    shot('44_charging_status_bar')
    if API.isdigit() and int(API) >= 36:
        live = re.search(r'requestPromotedOngoing=\S* ?\(?true', mine) is not None
        print('  live update asked for:', live, '· given:', 'PROMOTED_ONGOING' in mine)
        if not live:
            fail('charging: no live update was asked for on Android 16')
    elif 'progress' not in mine:
        fail('charging: no bar in the notification')
    adb('shell', 'am', 'start', '-n', f'{PKG}/.MainActivity')
    time.sleep(3)
    check('charging notification')


def main():
    global W, H
    m = re.search(r'(\d+)x(\d+)', adb('shell', 'wm', 'size'))
    if m:
        W, H = int(m.group(1)), int(m.group(2))
    print(f'== Android API {API}  screen {W}x{H}  ble={BLE} ==')
    adb('logcat', '-G', '16M')
    # Bluetooth and Location on, as on a customer's phone (the app asks to turn them on otherwise)
    for c in (['svc', 'bluetooth', 'enable'], ['cmd', 'bluetooth_manager', 'enable'],
              ['settings', 'put', 'secure', 'location_mode', '3']):
        adb('shell', *c, timeout=20)
    adb('shell', 'am', 'start', '-n', f'{PKG}/.MainActivity')
    time.sleep(1.6)
    shot('01_splash')
    time.sleep(5)
    if not check('launch'):
        return
    shot('02_welcome')
    wizard()
    if not check('finish setup'):
        return
    if not wait_log(r'APP: runtime started', 20, what='setup finished'):
        fail(f'setup did not finish (no runtime start): {screen_text()[:800]}')
        return
    if log_lines(r'APP: start error'):
        fail('start error: ' + log_lines(r'APP: start error')[-1])
    shot('09_home')

    if BLE:
        drive = Drive()
        drive.t.start()
        print('  simulated driving started (GPS moves every 2 s)')
        time.sleep(3)
        shot('10_home_live')
        swipe_up()
        shot('11_home_live_scrolled')
        screens('20')
        pages('28')
        share_test()
        widget_test(real=True)
        # Change a BMS setting: written over Bluetooth, acknowledged, read back.
        nav('Battery')  # still on the BMS settings tab
        time.sleep(2)
        row = None
        for _ in range(8):
            row = find('Max charge current', timeout=4)
            if row is not None and center(row)[1] < H * 0.8:
                break
            swipe_up()
        if row is None:
            fail('BLE: "Max charge current" not found in BMS settings')
        else:
            tap_xy(*center(row), '"Max charge current"')
            if has('EcoSafar admin', timeout=3):  # locked: unlock with the admin password
                type_field(0, 'Eco12345', verify=False)
                tap('Unlock')
            if has('Write to BMS', timeout=10):
                adb('shell', 'input', 'keyevent', 'KEYCODE_MOVE_END')
                adb('shell', 'input', 'keyevent', *(['KEYCODE_DEL'] * 12))
                adb('shell', 'input', 'text', '150')
                time.sleep(1)
                shot('25_setting_dialog')
                tap('Write to BMS')
                if not wait_log(r'setting maxchg = 150\.0: OK', 25, what='setting written'):
                    fail('BLE: writing a BMS setting did not confirm: '
                         + ' | '.join(l.strip()[-120:] for l in log_lines(r'setting maxchg')[-2:]))
                time.sleep(2)
                shot('26_setting_done')
            else:
                fail('BLE: setting dialog did not open')
        nav('More')
        time.sleep(1.5)
        scroll_tap('BMS connection')
        time.sleep(2)
        shot('30_bms_page_connected')
        back()
        scroll_tap('Diagnostics')
        time.sleep(1.5)
        shot('31_diagnostics')
        back()
        nav('Home')
        # Background: the link must stay up with the app closed.
        live_before = len(log_lines(r'BMS: live frames='))
        fake_before = fake_jk_log().count('streaming cell frames')
        adb('shell', 'input', 'keyevent', '3')
        time.sleep(50)
        svc = adb('shell', 'dumpsys', 'activity', 'services', PKG)
        print('  service running in background:', 'LoggerService' in svc, ' isForeground:', 'isForeground=true' in svc)
        if not alive():
            fail('process died in background')
        live_after = len(log_lines(r'BMS: live frames='))
        log = fake_jk_log()
        fake_after = log.count('streaming cell frames')
        print(f'  in background: app data lines {live_before} -> {live_after}, BMS progress lines {fake_before} -> {fake_after}')
        if live_after <= live_before:
            fail('BLE: no data decoded while the app was in the background')
        if log.rfind('disconnected') > log.rfind('streaming cell frames'):
            fail('BLE: link dropped in the background')
        adb('shell', 'am', 'start', '-n', f'{PKG}/.MainActivity')
        time.sleep(3)
        check('reopen')
        shot('32_reopen_live')
        # the simulated drive has gone on for minutes: its kilometres must be on Home
        km = None
        for _ in range(4):
            m = re.search(r'Distance ([\d.]+)\s*km', screen_text())
            if m:
                km = float(m.group(1))
                break
        print(f'  driven so far: {km} km')
        if km is not None and km < 0.5:
            fail(f'GPS: only {km} km counted after minutes of simulated driving')
        # Reconnect: the BMS disappears, then comes back. The app must reconnect alone.
        opens = len(log_lines(r'data channel open'))
        subprocess.run(['bash', '-c', 'pkill -f fake_jk.py; sleep 1'])
        print('  simulated BMS switched off')
        time.sleep(25)
        shot('33_bms_gone')
        # detached, so it does not hold this script's output pipe open
        subprocess.Popen(['bash', '-c', 'exec python3 tool/ci/fake_jk.py --transport android-netsim --profile new '
                                        '--seconds 600 >> shots/fake_jk.log 2>&1'],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
        print('  simulated BMS switched on again')
        if not wait_log(r'data channel open', 150, after=opens, what='reconnect'):
            fail('BLE: did not reconnect by itself within 150 s')
        else:
            live_now = len(log_lines(r'BMS: live frames='))
            if not wait_live(45, 'after reconnect', after=live_now):
                fail('BLE: reconnected but no data afterwards')
        time.sleep(2)
        shot('34_reconnected')
        check('reconnect')
        remote_v6_test(drive)
        # The older JK Bluetooth module: one FFE1 channel and the 24-cell frame layout.
        subprocess.run(['bash', '-c', 'pkill -f fake_jk.py; sleep 1'])
        subprocess.Popen(['bash', '-c', 'exec python3 tool/ci/fake_jk.py --transport android-netsim --profile old '
                                        '--seconds 600 >> shots/fake_jk.log 2>&1'],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
        print('  older-type simulated BMS switched on (the first one is off)')
        time.sleep(4)
        nav('More')
        time.sleep(1.5)
        scroll_tap('BMS connection')
        time.sleep(1.5)
        lives = len(log_lines(r'BMS: live frames='))
        scroll_tap('Search')
        time.sleep(14)  # let the search finish
        shot('35_old_module_search')
        picked = False
        for attempt in range(3):
            n = find('JK-B2A24S20P', timeout=15)
            if n is None:
                break
            tap_xy(*center(n), '"JK-B2A24S20P"')
            if wait_log(r'selected JK-B2A24S20P', 8, what='older module picked'):
                picked = True
                break
        if not picked:
            fail('BLE: could not pick the older-type simulated BMS')
        else:
            if not wait_log(r'data from handle (\d+), commands to handle \1\s*$', 60, what='single-channel module'):
                fail('BLE: older module (one FFE1 channel) did not open')
            if not wait_log(r'JK-B2A24S20P.*s24', 30, what='24-cell layout detected'):
                fail('BLE: older module layout (24-cell frames) not detected')
            if not wait_live(60, 'older module', after=lives):
                fail('BLE: no live data from the older module')
        time.sleep(2)
        shot('36_old_module_live')
        check('older module')
        # Cloud: the car's data must have reached the (test) EcoSafar server.
        drive.stop.set()
        st = server_state()
        print('  test cloud server:', st)
        if 'ES-01' not in st.get('vehicles', []):
            fail('cloud: the car never appeared on the server')
        if not any(f.endswith('.csv') and '/gps_' in f for f in st.get('files', [])):
            fail('cloud: no GPS file was uploaded')
        if st.get('posts', 0) < 3:
            fail(f'cloud: only {st.get("posts", 0)} uploads')
        admin_app()
        reboot_test()
    else:
        nav('More')
        shot('10_more')
        scroll_tap('BMS connection')
        shot('11_bms_page')
        scroll_tap('Start demo')
        time.sleep(1)
        back()
        nav('Home')
        time.sleep(15)
        check('demo running')
        if not log_lines(r'demo started'):
            fail('demo did not start')
        shot('12_home_demo')
        swipe_up()
        shot('13_home_demo_scrolled')
        screens('20')
        pages('28')
        nav('Home')
        time.sleep(40)  # let the demo finish a trip
        shot('30_home_demo_later')
        nav('Trips')
        time.sleep(2)
        shot('31_trips_after_demo')
        nav('More')
        scroll_tap('Diagnostics')
        time.sleep(1.5)
        shot('32_diagnostics')
        back()
        adb('shell', 'input', 'keyevent', '3')
        time.sleep(25)
        svc = adb('shell', 'dumpsys', 'activity', 'services', PKG)
        print('  service running in background:', 'LoggerService' in svc, ' isForeground:', 'isForeground=true' in svc)
        if not alive():
            fail('process died in background')
        adb('shell', 'am', 'start', '-n', f'{PKG}/.MainActivity')
        time.sleep(4)
        check('reopen')
        shot('33_reopen')
        shortcut_test()
        widget_test()
        charging_test()


try:
    main()
except Exception as e:  # a bug in this script must not hide app problems
    fail(f'test script error: {e!r}')
finally:
    print('== PROBLEMS ==' if problems else '== NO PROBLEMS ==')
    for p in problems:
        print(' -', p)
sys.exit(1 if problems else 0)
