"""Builds the engine for a real ESP32 and ESP32-S3 and runs it on Espressif's emulator against the pretend inverter.
usage: run.py <qemu-system-xtensa> <pio> <work folder>"""
import json, os, re, subprocess, sys, threading, time
qemu, pio, work = sys.argv[1:4]
here = os.path.dirname(os.path.abspath(__file__))
env = dict(os.environ, PLATFORMIO_BUILD_DIR=work + '/emu')
b = subprocess.run([pio, 'run', '-d', here], env=env, capture_output=True, text=True)
assert b.returncode == 0, b.stdout[-3000:] + b.stderr[-2000:]
home = os.path.expanduser(os.environ.get('PLATFORMIO_CORE_DIR', '~/.platformio')) + '/packages/'
for chip, boot in ('esp32', '0x1000'), ('esp32s3', '0x0'):
    d = f'{work}/emu/{chip}/'
    subprocess.run([sys.executable.replace('python3', 'python') if not os.path.exists(os.path.dirname(pio) + '/python') else os.path.dirname(pio) + '/python',
                    home + 'tool-esptoolpy/esptool.py', '--chip', chip, 'merge_bin', '-o', f'{work}/{chip}.bin', '--fill-flash-size', '4MB', '--flash_mode', 'dio', '--flash_size', '4MB',
                    boot, d + 'bootloader.bin', '0x8000', d + 'partitions.bin', '0xe000', home + 'framework-arduinoespressif32/tools/partitions/boot_app0.bin', '0x10000', d + 'firmware.bin'],
                   check=True, stdout=subprocess.DEVNULL)
subprocess.run(['g++', '-std=c++17', '-DSIM_THREADS', '-DSIM_NET', '-I', here + '/../sim', '-o', work + '/pretend', here + '/pretend.cpp', '-lpthread'], check=True)

failed = 0
def check(ok, what):
    global failed
    failed += not ok
    print(('  ok    ' if ok else '  FAIL  ') + what, flush=True)

def one(chip, kind, port, talks):
    inverter = subprocess.Popen([work + '/pretend', str(port), kind])
    time.sleep(0.3)
    flash = f'{work}/flash-{chip}-{kind}.bin'
    open(flash, 'wb').write(open(f'{work}/{chip}.bin', 'rb').read())
    line = ['-serial', f'tcp:127.0.0.1:{port}']
    q = subprocess.Popen([qemu, '-nographic', '-machine', chip, '-drive', f'file={flash},if=mtd,format=raw', '-serial', 'stdio',
                          *(line if chip == 'esp32s3' else ['-serial', 'null', *line]), '-monitor', 'none', '-nic', 'none'], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    lines, kind = [], f'{chip}, {kind}'
    threading.Thread(target=lambda: [lines.append(l.decode(errors='replace').rstrip()) for l in q.stdout], daemon=True).start()
    def ask(text, starts, wait=15):
        n = len(lines)
        q.stdin.write((text + '\n').encode()); q.stdin.flush()
        end = time.time() + wait
        while time.time() < end:
            for l in lines[n:]:
                if l.startswith(starts): return l
            time.sleep(0.05)
        return ''
    def state():
        l = ask('state', 'state {')
        return json.loads(l[6:]) if l else {}
    try:
        time.sleep(2)
        s, end = {}, time.time() + 40
        while time.time() < end and not s.get('live'): s = state(); time.sleep(1)
        check(s.get('talks') == talks, f'{kind}: found, speaks {s.get("talks")}')
        check(s.get('live', {}).get('loadW') == 751 and s['live']['solarW'] == 1905, f'{kind}: reads {s.get("live", {}).get("loadW")} W used, {s.get("live", {}).get("solarW")} W solar')
        got, end = [], time.time() + 25
        while time.time() < end and not got:
            l = ask('settings', 'settings {')
            got = json.loads(l[9:])['list'] if l else []
            time.sleep(1)
        check(len(got) >= 26, f'{kind}: {len(got)} settings')
        for i, v, want in (('output', 2, 'done'), ('output', 2, 'same'), ('floatV', 55, 'done'), ('floatV', 60, 'over'), ('charger', 3, 'done')):
            a = ask(f'set {i} {v}', 'ANSWER')
            check(a.split()[1:2] == [want], f'{kind}: {i} {v} -> {a[7:]}')
        time.sleep(6)
        s = state()
        time.sleep(0.3)
        m = [l for l in lines if l.startswith('MEMORY')][-1]
        n = list(map(int, re.findall(r'\d+', m)))
        check(s.get('linked') and n[2] > 1500 and n[3] > 1500, f'{kind}: {m[7:]}')
        # the emulator itself sometimes stumbles while the second core starts, before any of our code runs
        since = next(i for i, l in enumerate(lines) if l.startswith('state {'))
        check(not any(re.search(r'Guru|abort|panic|watchdog|rst:0x', l) for l in lines[since:]), f'{kind}: no crash')
    finally:
        q.kill(); inverter.kill()
        if failed: print('\n'.join(lines[-25:]))

ts = [threading.Thread(target=one, args=a) for a in (('esp32', 'max2', 5571, 'PI30'), ('esp32', 'infini', 5572, 'PI18'), ('esp32s3', 'max2', 5573, 'PI30'))]
[t.start() for t in ts]; [t.join() for t in ts]
sys.exit(1 if failed else 0)
