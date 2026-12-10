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


def shot(name):
    open(f'shots/{name}.png', 'wb').write(adb('exec-out', 'screencap', '-p', binary=True))
    print(f'  [shot] {name}  alive={alive()}')


def _dump_once():
    out = adb('exec-out', 'uiautomator', 'dump', '/dev/tty', timeout=40)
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


def nodes():
    for _ in range(4):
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
        hits = [n for n in nodes() if t in label(n).lower()]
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


NAV = ['Home', 'Battery', 'Trips', 'Charging', 'More']


def nav(name):
    """Bottom navigation: by its label when the screen can be read, else by position."""
    n = find(name, timeout=6, bottom=True)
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


def type_field(index, text):
    fs = fields()
    if index >= len(fs):
        fail(f'field {index} missing ({len(fs)} fields)')
        return
    x, y = center(fs[index])
    adb('shell', 'input', 'tap', str(x), str(y))
    time.sleep(0.8)
    adb('shell', 'input', 'text', text.replace(' ', '%s'))
    time.sleep(0.6)
    print(f'  typed into field {index}')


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


def fake_jk_log():
    try:
        return open('shots/fake_jk.log').read()
    except OSError:
        return ''


def wait_live(timeout, what):
    """Waits for the Home screen pill 'BMS live' (real frames decoded)."""
    end = time.time() + timeout
    while time.time() < end:
        if has('BMS live', timeout=3):
            print(f'  BMS live ({what}) after {int(timeout - (end - time.time()))} s')
            return True
        time.sleep(3)
    return False


def wizard():
    tap('Start setup')
    shot('03_password')
    type_field(0, 'Eco12345')
    type_field(1, 'Eco12345')
    hide_keyboard()
    tap('Next', bottom=True)
    check('password')
    shot('04_vehicle')
    type_field(0, 'ES-01')
    type_field(2, 'Ahmed Test')
    type_field(3, '03001234567')
    hide_keyboard()
    tap('Next', bottom=True)
    check('vehicle')
    shot('05_cloud')
    hide_keyboard()
    tap('Next', bottom=True)
    shot('06_consent')
    tap('I agree')
    check('consent')
    shot('07_permissions')
    tap('Next', bottom=True)
    shot('08_connect')
    if BLE:
        tap('Search for BMS')
        if not tap('JK-PB2A16S20P', timeout=30):
            fail('BLE: simulated JK BMS not found by the search')
        else:
            ok = has('Cells', timeout=60)  # the wizard shows SOC / Voltage / Cells once data decodes
            shot('08b_connected')
            if not ok:
                fail('BLE: no live data in the setup wizard within 60 s')
    tap('Finish', bottom=True)
    time.sleep(4)


def screens(tag):
    nav('Battery')
    time.sleep(2)
    shot(f'{tag}_battery_live')
    swipe_up()
    shot(f'{tag}_battery_cells')
    tap('Health', required=False)
    time.sleep(2)
    shot(f'{tag}_battery_health')
    swipe_up()
    shot(f'{tag}_battery_health2')
    tap('BMS settings', required=False)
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
    nav('More')
    time.sleep(1.5)
    shot(f'{tag}_more')
    check(f'{tag} screens')


def main():
    global W, H
    m = re.search(r'(\d+)x(\d+)', adb('shell', 'wm', 'size'))
    if m:
        W, H = int(m.group(1)), int(m.group(2))
    print(f'== Android API {API}  screen {W}x{H}  ble={BLE} ==')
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
    if not (has('Waiting for the battery', 10) or has('Range', 5) or has('% battery', 5)):
        fail(f'home screen not reached after setup: {screen_text()[:800]}')
        return
    shot('09_home')

    if BLE:
        if not wait_live(60, 'after setup'):
            fail('BLE: home never showed "BMS live"')
        shot('10_home_live')
        swipe_up()
        shot('11_home_live_scrolled')
        screens('20')
        tap('BMS connection')
        time.sleep(1.5)
        if not has('two FFE1', timeout=8):
            fail('BLE: the app did not report the two-channel (new) JK module')
        shot('30_bms_page_connected')
        back()
        tap('Diagnostics', required=False)
        time.sleep(1.5)
        shot('31_diagnostics')
        back()
        nav('Home')
        # Background: the link must stay up with the app closed.
        before = fake_jk_log().count('streaming cell frames')
        adb('shell', 'input', 'keyevent', '3')
        time.sleep(45)
        svc = adb('shell', 'dumpsys', 'activity', 'services', PKG)
        print('  service running in background:', 'LoggerService' in svc, ' isForeground:', 'isForeground=true' in svc)
        if not alive():
            fail('process died in background')
        log = fake_jk_log()
        after = log.count('streaming cell frames')
        print(f'  fake BMS progress lines while in background: {before} -> {after}')
        if after <= before or log.rfind('disconnected') > log.rfind('streaming cell frames'):
            fail('BLE: link did not stay up in the background')
        adb('shell', 'am', 'start', '-n', f'{PKG}/.MainActivity')
        time.sleep(3)
        check('reopen')
        shot('32_reopen_live')
        # Reconnect: the BMS disappears, then comes back. The app must reconnect alone.
        subprocess.run(['bash', '-c', 'pkill -f fake_jk.py; sleep 1'])
        print('  simulated BMS switched off')
        time.sleep(20)
        shot('33_bms_gone')
        subprocess.Popen(['bash', '-c', 'python3 tool/ci/fake_jk.py --transport android-netsim --profile new '
                                        '--seconds 1500 >> shots/fake_jk.log 2>&1'])
        print('  simulated BMS switched on again')
        if not wait_live(150, 'after the BMS came back'):
            fail('BLE: did not reconnect by itself within 150 s')
        shot('34_reconnected')
        check('reconnect')
    else:
        nav('More')
        shot('10_more')
        tap('BMS connection')
        shot('11_bms_page')
        tap('Start demo')
        time.sleep(1)
        back()
        nav('Home')
        time.sleep(15)
        check('demo running')
        if not has('Demo', timeout=5):
            fail('demo: the top bar does not say Demo')
        shot('12_home_demo')
        swipe_up()
        shot('13_home_demo_scrolled')
        screens('20')
        nav('Home')
        time.sleep(40)  # let the demo finish a trip
        shot('30_home_demo_later')
        nav('Trips')
        time.sleep(2)
        shot('31_trips_after_demo')
        nav('More')
        tap('Diagnostics', required=False)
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


try:
    main()
except Exception as e:  # a bug in this script must not hide app problems
    fail(f'test script error: {e!r}')
finally:
    print('== PROBLEMS ==' if problems else '== NO PROBLEMS ==')
    for p in problems:
        print(' -', p)
sys.exit(1 if problems else 0)
