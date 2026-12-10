"""Turns the generated Flutter Android project into EcoSafar Drive.

Run after `flutter create . --platforms android --org pk.ecosafar --project-name ecosafar_drive`.
Adds the background service, boot receiver, permissions, icons and dark splash.
"""
import pathlib
import re
import shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
MAIN = ROOT / 'android' / 'app' / 'src' / 'main'
PKG = MAIN / 'kotlin' / 'pk' / 'ecosafar' / 'ecosafar_drive'


def copy_tree(src: pathlib.Path, dst: pathlib.Path):
    for p in src.rglob('*'):
        if p.is_file():
            t = dst / p.relative_to(src)
            t.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(p, t)


# 1. Kotlin sources (replaces the template MainActivity)
PKG.mkdir(parents=True, exist_ok=True)
for f in (ROOT / 'tool' / 'android' / 'kotlin').glob('*.kt'):
    shutil.copy(f, PKG / f.name)
java = MAIN / 'java'
if java.exists():
    for j in java.rglob('MainActivity.java'):
        j.unlink()

# 2. Resources: icons, splash, theme, notification icon
copy_tree(ROOT / 'tool' / 'android' / 'res', MAIN / 'res')
copy_tree(ROOT / 'android_res', MAIN / 'res')

# 3. Manifest
man = MAIN / 'AndroidManifest.xml'
s = man.read_text()
perms = [
    'android.permission.INTERNET',
    'android.permission.ACCESS_NETWORK_STATE',
    'android.permission.BLUETOOTH_SCAN',
    'android.permission.BLUETOOTH_CONNECT',
    'android.permission.ACCESS_FINE_LOCATION',
    'android.permission.ACCESS_COARSE_LOCATION',
    'android.permission.ACCESS_BACKGROUND_LOCATION',
    'android.permission.FOREGROUND_SERVICE',
    'android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE',
    'android.permission.FOREGROUND_SERVICE_LOCATION',
    'android.permission.POST_NOTIFICATIONS',
    'android.permission.WAKE_LOCK',
    'android.permission.RECEIVE_BOOT_COMPLETED',
    'android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
]
block = ''.join(f'    <uses-permission android:name="{p}" />\n' for p in perms)
block += '    <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />\n'
block += '    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />\n'
block += '    <uses-feature android:name="android.hardware.bluetooth_le" android:required="false" />\n'
if 'BLUETOOTH_CONNECT' not in s:
    s = s.replace('<application', block + '    <application', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="EcoSafar Drive"', s, count=1)
s = s.replace('android:name="${applicationName}"', 'android:name=".App"', 1)
components = '''        <service
            android:name=".LoggerService"
            android:exported="false"
            android:foregroundServiceType="connectedDevice|location" />
        <receiver android:name=".BootReceiver" android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
            </intent-filter>
        </receiver>
'''
if 'LoggerService' not in s:
    s = s.replace('</application>', components + '    </application>', 1)
queries = '''
        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="https" /></intent>
        <intent><action android:name="android.intent.action.DIAL" /><data android:scheme="tel" /></intent>
        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="tel" /></intent>'''
if 'android:scheme="tel"' not in s:
    if '<queries>' in s:
        s = s.replace('<queries>', '<queries>' + queries, 1)
    else:
        s = s.replace('</manifest>', '    <queries>' + queries + '\n    </queries>\n</manifest>', 1)
man.write_text(s)

# 4. Kotlin new enough for the plugins
for name in ['settings.gradle', 'settings.gradle.kts']:
    p = ROOT / 'android' / name
    if p.exists():
        t = p.read_text()

        def bump(m):
            major, minor = (int(x) for x in m.group(2).split('.')[:2])
            return m.group(1) + ('1.9.24' if (major, minor) < (1, 9) else m.group(2)) + m.group(3)

        t = re.sub(r'(org\.jetbrains\.kotlin\.android"?\)?\s*version\s*"?)([0-9.]+)("?)', bump, t)
        p.write_text(t)

print('Android project patched')
print(s)
