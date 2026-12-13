#!/usr/bin/env python3
"""Puts cloud/dashboard.html (the owner's web dashboard) into cloud/EcoSafarFleet.gs, so the
owner pastes one file only. Run after editing the dashboard:  python3 tool/build_dashboard.py"""
import base64
import json
import pathlib

root = pathlib.Path(__file__).resolve().parent.parent
html = (root / 'cloud/dashboard.html').read_text()
logo = 'data:image/png;base64,' + base64.b64encode((root / 'cloud/mark96.png').read_bytes()).decode()
html = html.replace('%%LOGO%%', logo)


def jk_defs():
    """BMS settings and switches (labels, units, limits) taken from the car app's lib/bms/jk_protocol.dart,
    so the web dashboard always offers the same ones as the apps."""
    import re
    src = (root / 'lib/bms/jk_protocol.dart').read_text()

    def calls(name):
        out, i = [], 0
        while True:
            i = src.find(name + '(', i)
            if i < 0:
                return out
            j, depth = i + len(name), 0
            for k in range(j, len(src)):
                if src[k] == '(':
                    depth += 1
                elif src[k] == ')':
                    depth -= 1
                    if depth == 0:
                        out.append(src[j + 1:k])
                        break
            i = k

    def named(body, key, default=None):
        m = re.search(key + r": ('([^']*)'|[-\d.]+|true|false)", body)
        if not m:
            return default
        v = m.group(1)
        return m.group(2) if v.startswith("'") else (v == 'true' if v in ('true', 'false') else float(v))

    params = []
    for b in calls('JkParam'):
        m = re.match(r"\s*'(\w+)', '([^']*)', '([^']*)'", b)
        if not m:
            continue
        mn, mx = named(b, 'min'), named(b, 'max')
        if mn is None or mx is None:
            continue
        # defaults as in the JkParam constructor: unit 'V', 3 decimals
        params.append({'key': m.group(1), 'label': m.group(2), 'group': m.group(3), 'unit': named(b, 'unit', 'V'),
                       'min': mn, 'max': mx, 'dec': int(named(b, 'decimals', 3)), 'ro': bool(named(b, 'readOnly', False)),
                       'help': named(b, 'help', '')})
    switches = []
    for b in calls('JkSwitch'):
        m = re.match(r"\s*'(\w+)', '([^']*)'", b)
        if m:
            switches.append({'key': m.group(1), 'label': m.group(2), 'help': named(b, 'help', '')})
    assert len(params) >= 25 and len(switches) >= 3, (len(params), len(switches))
    assert "this.unit = 'V'" in src and 'this.decimals = 3' in src, 'JkParam defaults changed: update tool/build_dashboard.py'
    return json.dumps({'params': params, 'switches': switches}, ensure_ascii=True)


html = html.replace('%%JKDEFS%%', jk_defs())
assert '/*' not in html and '*/' not in html, 'no block comments in the dashboard (they break pasting on a phone)'
START = '// ==== DASHBOARD PAGE (made by tool/build_dashboard.py from cloud/dashboard.html, do not edit here) ===='
END = '// ==== END OF DASHBOARD PAGE ===='
lines = ',\n'.join('    ' + json.dumps(l, ensure_ascii=True) for l in html.split('\n'))
block = f"{START}\nfunction dashboardHtml_() {{\n  return [\n{lines},\n  ].join('\\n');\n}}\n{END}"
gs_path = root / 'cloud/EcoSafarFleet.gs'
gs = gs_path.read_text()
if START in gs:
    a, b = gs.index(START), gs.index(END) + len(END)
    gs = gs[:a] + block + gs[b:]
else:
    gs = gs.rstrip('\n') + '\n\n' + block + '\n'
gs_path.write_text(gs)
print(f'dashboard: {len(html)} characters, {html.count(chr(10)) + 1} lines put into EcoSafarFleet.gs')
