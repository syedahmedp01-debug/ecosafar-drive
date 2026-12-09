"""Adds Bluetooth/GPS permissions and the app name to the generated Android project."""
import re, pathlib

man = pathlib.Path('android/app/src/main/AndroidManifest.xml')
s = man.read_text()
perms = '''
    <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30"/>
    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30"/>
    <uses-permission android:name="android.permission.BLUETOOTH_SCAN"/>
    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT"/>
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_LOCATION"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.WAKE_LOCK"/>
    <uses-feature android:name="android.hardware.bluetooth_le" android:required="true"/>
'''
if 'BLUETOOTH_SCAN' not in s:
    s = s.replace('<application', perms + '    <application', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="EcoSafar Drive"', s, count=1)
man.write_text(s)

# Make sure Kotlin is new enough for the plugins.
for name in ['android/settings.gradle', 'android/settings.gradle.kts']:
    p = pathlib.Path(name)
    if p.exists():
        t = p.read_text()
        def bump(m):
            ver = m.group(2)
            major, minor = (int(x) for x in ver.split('.')[:2])
            return m.group(1) + ('1.9.24' if (major, minor) < (1, 9) else ver) + m.group(3)
        t = re.sub(r'(org\.jetbrains\.kotlin\.android"?\)?\s*version\s*"?)([0-9.]+)("?)', bump, t)
        p.write_text(t)
print('Android project patched')
