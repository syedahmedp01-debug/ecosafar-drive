"""Turns the generated Flutter Android project in admin/ into EcoSafar Admin.

Run inside admin/ after `flutter create . --platforms android --org pk.ecosafar --project-name ecosafar_admin`.
"""
import os
import pathlib
import re
import shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
ADMIN = ROOT / 'admin'
MAIN = ADMIN / 'android' / 'app' / 'src' / 'main'


def copy_tree(src: pathlib.Path, dst: pathlib.Path):
    for p in src.rglob('*'):
        if p.is_file():
            t = dst / p.relative_to(src)
            t.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(p, t)


# splash colours, theme and the network config are the same as EcoSafar Drive; the icons are the Admin app's own
copy_tree(ROOT / 'android_res', MAIN / 'res')
for sub in ['values', 'values-night', 'values-v31', 'values-night-v31', 'drawable', 'drawable-v21', 'xml',
            'mipmap-anydpi-v26']:
    src = ROOT / 'tool' / 'android' / 'res' / sub
    if src.exists():
        copy_tree(src, MAIN / 'res' / sub)
# ... but the widget on the home screen and the shortcuts are only the driver app's
for p in (MAIN / 'res').rglob('*.xml'):
    if re.match(r'(car_widget|widget_|ic_go_|ic_mark_|shortcuts|strings)', p.name):
        p.unlink()
copy_tree(ADMIN / 'brand' / 'res', MAIN / 'res')

# the notification icon is named only in the Dart code: keep it when unused files are removed
(MAIN / 'res' / 'raw').mkdir(parents=True, exist_ok=True)
(MAIN / 'res' / 'raw' / 'keep.xml').write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n<resources xmlns:tools="http://schemas.android.com/tools" '
    'tools:keep="@drawable/ic_stat_ecosafar" />\n')

man = MAIN / 'AndroidManifest.xml'
s = man.read_text()
if 'POST_NOTIFICATIONS' not in s:  # alerts while the app is closed
    s = s.replace('<application', '<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />\n    <application', 1)
if 'RECORD_AUDIO' not in s:  # speaking a question to the AI
    s = s.replace('<application', '<uses-permission android:name="android.permission.RECORD_AUDIO" />\n'
                  '    <uses-feature android:name="android.hardware.microphone" android:required="false" />\n    <application', 1)
if 'android.permission.INTERNET' not in s:
    s = s.replace('<application', '<uses-permission android:name="android.permission.INTERNET" />\n'
                  '    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />\n    <application', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="EcoSafar Admin"', s, count=1)
if 'networkSecurityConfig' not in s:
    s = s.replace('<application', '<application android:networkSecurityConfig="@xml/network_security_config"', 1)
queries = '''
        <intent><action android:name="android.speech.RecognitionService" /></intent>
        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="https" /></intent>
        <intent><action android:name="android.intent.action.DIAL" /><data android:scheme="tel" /></intent>
        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="tel" /></intent>'''
if 'android:scheme="tel"' not in s:
    if '<queries>' in s:
        s = s.replace('<queries>', '<queries>' + queries, 1)
    else:
        s = s.replace('</manifest>', '    <queries>' + queries + '\n    </queries>\n</manifest>', 1)
if 'EnableImpeller' not in s:
    s = s.replace('</application>',
                  '        <meta-data android:name="io.flutter.embedding.android.EnableImpeller" android:value="false" />\n'
                  '    </application>', 1)
man.write_text(s)

# same EcoSafar signing key as the customer app (private GitHub secret), else the debug key
store = os.environ.get('ECOSAFAR_STORE_FILE', '')
pw = os.environ.get('ECOSAFAR_STORE_PASSWORD', '')
groovy = ADMIN / 'android' / 'app' / 'build.gradle'
kts = ADMIN / 'android' / 'app' / 'build.gradle.kts'
if store and pw and pathlib.Path(store).exists():
    if groovy.exists():
        g = groovy.read_text()
        cfg = (f'    signingConfigs {{\n        release {{\n            storeFile file("{store}")\n'
               f'            storePassword System.getenv("ECOSAFAR_STORE_PASSWORD")\n            storeType "pkcs12"\n'
               f'            keyAlias "ecosafar"\n            keyPassword System.getenv("ECOSAFAR_STORE_PASSWORD")\n'
               f'        }}\n    }}\n\n    buildTypes {{')
        g = g.replace('    buildTypes {', cfg, 1)
        g = re.sub(r'signingConfig\s*=?\s*signingConfigs\.debug', 'signingConfig = signingConfigs.release', g)
        groovy.write_text(g)
    elif kts.exists():
        g = kts.read_text()
        cfg = (f'    signingConfigs {{\n        create("release") {{\n            storeFile = file("{store}")\n'
               f'            storePassword = System.getenv("ECOSAFAR_STORE_PASSWORD")\n            storeType = "pkcs12"\n'
               f'            keyAlias = "ecosafar"\n            keyPassword = System.getenv("ECOSAFAR_STORE_PASSWORD")\n'
               f'        }}\n    }}\n\n    buildTypes {{')
        g = g.replace('    buildTypes {', cfg, 1)
        g = g.replace('signingConfigs.getByName("debug")', 'signingConfigs.getByName("release")')
        kts.write_text(g)
    print('Admin: signing with the EcoSafar release key')
# the notification plugin needs Java 8+ library desugaring
if groovy.exists():
    g = groovy.read_text()
    if 'coreLibraryDesugaringEnabled' not in g:
        g = re.sub(r'(compileOptions\s*\{)', r'\1\n        coreLibraryDesugaringEnabled true', g, count=1)
        g += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
        groovy.write_text(g)
elif kts.exists():
    g = kts.read_text()
    if 'isCoreLibraryDesugaringEnabled' not in g:
        g = re.sub(r'(compileOptions\s*\{)', r'\1\n        isCoreLibraryDesugaringEnabled = true', g, count=1)
        g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
        kts.write_text(g)

# Kotlin new enough for the plugins
for name in ['settings.gradle', 'settings.gradle.kts']:
    p = ADMIN / 'android' / name
    if p.exists():
        t = p.read_text()

        def bump(m):
            major, minor = (int(x) for x in m.group(2).split('.')[:2])
            return m.group(1) + ('1.9.24' if (major, minor) < (1, 9) else m.group(2)) + m.group(3)

        t = re.sub(r'(org\.jetbrains\.kotlin\.android"?\)?\s*version\s*"?)([0-9.]+)("?)', bump, t)
        p.write_text(t)

print('Admin Android project patched')
