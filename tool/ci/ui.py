#!/usr/bin/env python3
"""Drives the real APK on an emulator: setup wizard, every screen, demo mode,
background check. Saves screenshots to shots/. Exits 1 on any crash."""
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PKG = 'pk.ecosafar.ecosafar_drive'
API = sys.argv[1] if len(sys.argv) > 1 else '?'
problems = []


def adb(*a, binary=False):
    r = subprocess.run(['adb', *a], capture_output=True)
    return r.stdout if binary else r.stdout.decode(errors='replace')


def alive():
    return adb('shell', 'pidof', PKG).strip() != ''


def shot(name):
    open(f'shots/{name}.png', 'wb').write(adb('exec-out', 'screencap', '-p', binary=True))
    print(f'  [shot] {name}  alive={alive()}')


def dump():
    for _ in range(4):
        out = adb('exec-out', 'uiautomator', 'dump', '/dev/tty')
        i, j = out.find('<?xml'), out.rfind('</hierarchy>')
        if i >= 0 and j > i:
            try:
                return ET.fromstring(out[i:j + len('</hierarchy>')])
            except ET.ParseError:
                pass
        time.sleep(1)
    return None


def nodes():
    r = dump()
    return [] if r is None else list(r.iter('node'))


def center(n):
    b = [int(x) for x in re.findall(r'-?\d+', n.get('bounds', '0,0,0,0'))]
    return (b[0] + b[2]) // 2, (b[1] + b[3]) // 2


def label(n):
    return ((n.get('text') or '') + ' | ' + (n.get('content-desc') or '')).strip()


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


def tap(text, timeout=20, bottom=False, required=True):
    n = find(text, timeout, bottom)
    if n is None:
        print(f'  !! not found: {text}')
        labels = [label(x) for x in nodes() if label(x) != '|']
        print(f'     screen has {len(labels)} labelled nodes: ' + ' ;; '.join(l.replace(chr(10), ' ') for l in labels[:40]))
        if required:
            problems.append(f'not found: {text}')
        return False
    x, y = center(n)
    adb('shell', 'input', 'tap', str(x), str(y))
    print(f'  tap "{text}" at {x},{y}')
    time.sleep(1.5)
    return True


def fields():
    fs = [n for n in nodes() if n.get('class') == 'android.widget.EditText']
    fs.sort(key=lambda n: center(n)[1])
    return fs


def type_field(index, text):
    fs = fields()
    if index >= len(fs):
        print(f'  !! field {index} missing ({len(fs)} fields)')
        problems.append(f'field {index} missing')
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
        print(f'!!! APP NOT RUNNING after: {step}')
        problems.append(f'crash after {step}')
        return False
    return True


def main():
    print(f'== Android API {API} ==')
    adb('shell', 'am', 'start', '-W', '-n', f'{PKG}/.MainActivity')
    time.sleep(1.2)
    shot('01_splash')
    time.sleep(5)
    if not check('launch'):
        return
    shot('02_welcome')
    # ---- setup wizard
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
    tap('Finish', bottom=True)
    time.sleep(4)
    if not check('finish setup'):
        return
    shot('09_home_empty')
    # ---- demo mode through admin page
    tap('More', bottom=True)
    shot('10_more')
    tap('BMS connection')
    shot('11_bms_page')
    tap('Start demo')
    time.sleep(2)
    adb('shell', 'input', 'keyevent', '4')
    time.sleep(1)
    tap('Home', bottom=True)
    time.sleep(18)
    check('demo running')
    shot('12_home_demo')
    adb('shell', 'input', 'swipe', '540', '1800', '540', '700', '400')
    time.sleep(1.5)
    shot('13_home_demo_scrolled')
    tap('Battery', bottom=True)
    time.sleep(2)
    shot('14_battery_live')
    adb('shell', 'input', 'swipe', '540', '1800', '540', '600', '400')
    time.sleep(1.5)
    shot('15_battery_cells')
    tap('Health')
    time.sleep(2)
    shot('16_battery_health')
    tap('BMS settings')
    time.sleep(1.5)
    shot('17_bms_settings')
    tap('Trips', bottom=True)
    time.sleep(2)
    shot('18_trips')
    time.sleep(60)
    tap('Charging', bottom=True)
    time.sleep(3)
    shot('19_charging')
    tap('More', bottom=True)
    shot('20_more_demo')
    tap('Diagnostics')
    time.sleep(1)
    shot('21_diagnostics')
    adb('shell', 'input', 'keyevent', '4')
    check('screens')
    # ---- background: press home, the service must keep the app alive
    adb('shell', 'input', 'keyevent', '3')
    time.sleep(20)
    svc = adb('shell', 'dumpsys', 'activity', 'services', PKG)
    print('  service running in background:', 'LoggerService' in svc, ' isForeground:', 'isForeground=true' in svc)
    if not alive():
        problems.append('process died in background')
    adb('shell', 'am', 'start', '-n', f'{PKG}/.MainActivity')
    time.sleep(4)
    check('reopen')
    shot('22_reopen')


try:
    main()
finally:
    print('== PROBLEMS ==' if problems else '== NO PROBLEMS ==')
    for p in problems:
        print(' -', p)
sys.exit(1 if any(p.startswith('crash') or 'died' in p for p in problems) else 0)
