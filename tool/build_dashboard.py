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
