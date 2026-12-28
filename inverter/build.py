"""Puts the app (app/) into one page and hands it to everyone who shows it:
the ESP32 (EcoInverter/page.h), the server (cloud/EcoInverter.gs) and the phone app (android/.../assets/index.html).
usage: python3 inverter/build.py          writes them
       python3 inverter/build.py --check  only looks whether they are up to date (CI)"""
import base64, gzip, hashlib, json, pathlib, re, sys

HERE = pathlib.Path(__file__).resolve().parent
APP = HERE / 'app'
SERVER = HERE / 'cloud' / 'EcoInverter.gs'


def with_page(script, page):
    return re.sub(r"(// PAGE START.*?\n).*?(// PAGE END)", lambda m: m[1] + f"const PAGE = '{page}';\n" + m[2], script, flags=re.S)


def page():
    font = lambda w: base64.b64encode((APP / 'fonts' / f'Barlow-{w}.woff2').read_bytes()).decode()
    css = (APP / 'style.css').read_text().replace('%%FONT500%%', font('Medium')).replace('%%FONT600%%', font('SemiBold'))
    css = re.sub(r'\s*\n\s*', '', re.sub(r'/\*.*?\*/', '', css, flags=re.S))
    js = '\n'.join(p.read_text() for p in sorted((APP / 'js').glob('*.js')))
    js = re.sub(r'^\s*//.*\n', '', js, flags=re.M)  # whole-line comments
    js = re.sub(r'^[ \t]+', '', js, flags=re.M)
    # the server's script travels in the app, which puts itself into it: "Copy the script" in 70-more.js
    js = js.replace('%%SCRIPT%%', json.dumps(with_page(SERVER.read_text(), ''), ensure_ascii=False))
    assert '</script' not in js and '<!--' not in js
    return (APP / 'index.html').read_text().replace('%%CSS%%', css).replace('%%JS%%', js)


def pack(html):
    # Another Python packs the same page into slightly different bytes. As long as the page is the same, the old ones stay.
    old = HERE / 'EcoInverter' / 'page.h'
    m = old.exists() and re.search(r'PAGE\[\] PROGMEM = \{([\d,\s]+)\}', old.read_text())
    if m:
        packed = bytes(map(int, m[1].split(',')))
        try:
            if gzip.decompress(packed) == html:
                return packed
        except (OSError, EOFError, ValueError):
            pass
    return gzip.compress(html, 9, mtime=0)


def outputs():
    html = page()
    packed = pack(html.encode())
    tag = hashlib.sha256(packed).hexdigest()[:12]
    rows = [','.join(map(str, packed[i:i + 40])) for i in range(0, len(packed), 40)]
    yield HERE / 'EcoInverter' / 'page.h', (
        '// Made by ../build.py from ../app: do not edit.\n#pragma once\n#include <pgmspace.h>\n'
        f'#define PAGE_TAG "\\"{tag}\\""\nstatic const uint8_t PAGE[] PROGMEM = {{\n' + ',\n'.join(rows) + '};\n')
    b64 = base64.b64encode(packed).decode()
    yield SERVER, with_page(SERVER.read_text(), "' +\n  '".join(b64[i:i + 1000] for i in range(0, len(b64), 1000)))
    if '--check' not in sys.argv:  # not kept in git, see android/README.md
        yield HERE / 'android' / 'app' / 'src' / 'main' / 'assets' / 'index.html', html


stale = []
for path, text in outputs():
    if path.exists() and path.read_text() == text:
        continue
    stale.append(str(path.relative_to(HERE)))
    if '--check' not in sys.argv:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
print(f'page {len(page()) // 1024} KB, packed {len(gzip.compress(page().encode(), 9)) // 1024} KB;', 'written: ' + ', '.join(stale) if stale else 'all up to date')
if stale and '--check' in sys.argv:
    sys.exit('Run python3 inverter/build.py and commit the result.')
