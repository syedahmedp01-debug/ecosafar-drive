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
SRC = ROOT / 'tool' / 'android' / 'kotlin'
REQUIRED = ['CarWidget.kt', 'NetWatch.kt', 'CarCompanion.kt', 'Revive.kt', 'PhoneHealth.kt', 'NativeGps.kt', 'Radios.kt', 'App.kt', 'MainActivity.kt', 'LoggerService.kt', 'BootReceiver.kt', 'NativeBridge.kt', 'Alerts.kt',
            'CrashLog.kt', 'BleLink.kt', 'BleChannel.kt']
missing = [f for f in REQUIRED if not (SRC / f).exists()]
if missing:
    raise SystemExit(f'Missing native sources {missing}: the manifest would point to classes that do not exist.')
if not (ROOT / 'tool' / 'android' / 'res' / 'drawable' / 'ic_stat_ecosafar.xml').exists():
    raise SystemExit('Missing tool/android/res resources')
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
copy_tree(ROOT / 'android_res_drive', MAIN / 'res')  # Drive's own icons: the EcoSafar wordmark only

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
    'android.permission.POST_PROMOTED_NOTIFICATIONS',  # Android 16: charging as a "live update"
    'android.permission.WAKE_LOCK',
    'android.permission.RECEIVE_BOOT_COMPLETED',
    'android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
    # companion device (the car's BMS): Android lifts battery limits and wakes the app near the car
    'android.permission.REQUEST_COMPANION_RUN_IN_BACKGROUND',
    'android.permission.REQUEST_COMPANION_USE_DATA_IN_BACKGROUND',
    'android.permission.REQUEST_COMPANION_START_FOREGROUND_SERVICES_FROM_BACKGROUND',
]
block = ''.join(f'    <uses-permission android:name="{p}" />\n' for p in perms)
block += '    <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />\n'
block += '    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />\n'
block += '    <uses-feature android:name="android.hardware.bluetooth_le" android:required="false" />\n'
block += '    <uses-feature android:name="android.software.companion_device_setup" android:required="false" />\n'
if 'BLUETOOTH_CONNECT' not in s:
    s = s.replace('<application', block + '    <application', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="EcoSafar Drive"', s, count=1)
s = s.replace('android:name="${applicationName}"', 'android:name=".App"', 1)
if 'networkSecurityConfig' not in s:
    s = s.replace('<application', '<application android:networkSecurityConfig="@xml/network_security_config"', 1)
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
        <receiver android:name=".ReviveReceiver" android:exported="false" />
        <receiver android:name=".CarWidget" android:exported="false" android:label="@string/w_name">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/car_widget_info" />
        </receiver>
        <service
            android:name=".SyncJob"
            android:exported="false"
            android:permission="android.permission.BIND_JOB_SERVICE" />
'''
if 'LoggerService' not in s:
    s = s.replace('</application>', components + '    </application>', 1)
if 'android.app.shortcuts' not in s:  # long press on the app's icon
    s, n = re.subn(r'(<activity\b(?:(?!</activity>).)*?)(</activity>)',
                   r'\1    <meta-data android:name="android.app.shortcuts" android:resource="@xml/shortcuts" />\n        \2', s, count=1, flags=re.S)
    assert n == 1, 'no activity in the manifest'
if 'EnableImpeller' not in s:
    s = s.replace('</application>',
                  '        <meta-data android:name="io.flutter.embedding.android.EnableImpeller" android:value="false" />\n'
                  '    </application>', 1)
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

# 4. Signing: use the private EcoSafar key when the build provides it (GitHub secret),
#    otherwise Flutter's default debug key.
import os
store = os.environ.get('ECOSAFAR_STORE_FILE', '')
pw = os.environ.get('ECOSAFAR_STORE_PASSWORD', '')
alias = os.environ.get('ECOSAFAR_KEY_ALIAS', 'ecosafar')
groovy = ROOT / 'android' / 'app' / 'build.gradle'
kts = ROOT / 'android' / 'app' / 'build.gradle.kts'
if store and pw and pathlib.Path(store).exists():
    if groovy.exists():
        g = groovy.read_text()
        cfg = (f'    signingConfigs {{\n        release {{\n            storeFile file("{store}")\n'
               f'            storePassword System.getenv("ECOSAFAR_STORE_PASSWORD")\n            storeType "pkcs12"\n            keyAlias "{alias}"\n'
               f'            keyPassword System.getenv("ECOSAFAR_STORE_PASSWORD")\n        }}\n    }}\n\n    buildTypes {{')
        g = g.replace('    buildTypes {', cfg, 1)
        g = re.sub(r'signingConfig\s*=?\s*signingConfigs\.debug', 'signingConfig = signingConfigs.release', g)
        groovy.write_text(g)
    elif kts.exists():
        g = kts.read_text()
        cfg = (f'    signingConfigs {{\n        create("release") {{\n            storeFile = file("{store}")\n'
               f'            storePassword = System.getenv("ECOSAFAR_STORE_PASSWORD")\n            storeType = "pkcs12"\n            keyAlias = "{alias}"\n'
               f'            keyPassword = System.getenv("ECOSAFAR_STORE_PASSWORD")\n        }}\n    }}\n\n    buildTypes {{')
        g = g.replace('    buildTypes {', cfg, 1)
        g = g.replace('signingConfigs.getByName("debug")', 'signingConfigs.getByName("release")')
        kts.write_text(g)
    print('Signing with the EcoSafar release key')
else:
    print('No signing secret: using the debug key')

# 5. Android 6.0+ (the Bluetooth code uses the LE transport API from Android 6)
for p in [groovy, kts]:
    if p.exists():
        t = p.read_text()
        t = t.replace('minSdk = flutter.minSdkVersion', 'minSdk = 23')
        t = t.replace('minSdkVersion flutter.minSdkVersion', 'minSdkVersion 23')
        if 'minSdk = 23' not in t and 'minSdkVersion 23' not in t:
            raise SystemExit('Could not set minSdk 23 in ' + p.name)
        p.write_text(t)

# 6. Kotlin new enough for the plugins
for name in ['settings.gradle', 'settings.gradle.kts']:
    p = ROOT / 'android' / name
    if p.exists():
        t = p.read_text()

        def bump(m):
            major, minor = (int(x) for x in m.group(2).split('.')[:2])
            return m.group(1) + ('1.9.24' if (major, minor) < (1, 9) else m.group(2)) + m.group(3)

        t = re.sub(r'(org\.jetbrains\.kotlin\.android"?\)?\s*version\s*"?)([0-9.]+)("?)', bump, t)
        p.write_text(t)

# 7. Google's one-tap "Turn on location" dialog (Radios.kt). The geolocator plugin already
#    brings this library; the app module needs it on its own compile path too.
for p in [groovy, kts]:
    if p.exists():
        t = p.read_text()
        if 'play-services-location' not in t:
            t += '\ndependencies {\n    implementation("com.google.android.gms:play-services-location:21.3.0")\n}\n'
            p.write_text(t)

# 8. Target Android 16 (API 36), as Google Play requires for new apps and updates.
#    Pinned, so a newer Flutter template (Android 17) does not change app behaviour unnoticed.
for p in [groovy, kts]:
    if p.exists():
        t = p.read_text()
        t = re.sub(r'targetSdk(Version)?\s*=?\s*flutter\.targetSdkVersion', 'targetSdk = 36', t)
        assert 'targetSdk = 36' in t, 'could not set targetSdk 36 in ' + p.name
        p.write_text(t)

print('Android project patched')
