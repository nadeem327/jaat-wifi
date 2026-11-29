import os
import re

BASE = "android/app/src/main"

# --- 1. kotlin package dir dhundo (MainActivity.kt ke through) ---
kt_dir = None
for root, dirs, files in os.walk(os.path.join(BASE, "kotlin")):
    if "MainActivity.kt" in files:
        kt_dir = root
        break
if not kt_dir:
    raise SystemExit("ERROR: MainActivity.kt not found")
pkg = os.path.relpath(kt_dir, os.path.join(BASE, "kotlin")).replace(os.sep, ".")
print("package =", pkg)

def write_kt(src_name, dst_name, src_content):
    src = "scripts/" + src_name
    if not os.path.exists(src):
        raise SystemExit("ERROR: " + src + " not found")
    content = open(src).read()
    content = re.sub("com\\.jaatwifi\\.exp", pkg, content)
    dst = os.path.join(kt_dir, dst_name)
    open(dst, "w").write(content)
    print("wrote", dst)

# --- 2. QuickReplyReceiver.kt (native BroadcastReceiver) ---
write_kt("QuickReplyReceiver.kt", "QuickReplyReceiver.kt", "")

# --- 3. JaatChatPlugin.kt (FlutterPlugin — channel har engine par) ---
write_kt("JaatChatPlugin.kt", "JaatChatPlugin.kt", "")

# --- 3b. Update installer plugin (in-app APK download ke baad install prompt) ---
write_kt("JaatUpdatePlugin.kt", "JaatUpdatePlugin.kt", "")

# --- 4. MainActivity.kt mein plugin register karo ---
# ⚠️ ASLI SABAQ: GeneratedPluginRegistrant.java par bharosa NAHI kar sakte —
# Flutter Gradle plugin build ke dauran usay REGENERATE karta hai, injection
# overwrite ho jati hai → MissingPluginException (2 din ka masla). MainActivity
# ka configureFlutterEngine kabhi overwrite nahi hota. Main isolate (FGS ki
# wajah se hamesha zinda) isi channel tak pahunchta hai.
main = os.path.join(kt_dir, "MainActivity.kt")
if not os.path.exists(main):
    raise SystemExit("ERROR: MainActivity.kt not found")
m = open(main).read()
if "configureFlutterEngine" not in m:
    if "import io.flutter.embedding.engine.FlutterEngine" not in m:
        m = m.replace(
            "import io.flutter.embedding.android.FlutterActivity",
            "import io.flutter.embedding.android.FlutterActivity\nimport io.flutter.embedding.engine.FlutterEngine",
            1)
    override = (
        "\n    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {\n"
        "        super.configureFlutterEngine(flutterEngine)\n"
        "        flutterEngine.plugins.add(JaatChatPlugin())\n"
        "        flutterEngine.plugins.add(JaatUpdatePlugin())\n"
        "    }\n")
    # case 1: `class MainActivity : FlutterActivity()` (no braces, default)
    m2 = re.search(r'class MainActivity\s*:\s*FlutterActivity\s*\(\s*\)\s*$', m, re.MULTILINE)
    if m2:
        m = m[:m2.end()] + " {" + override + "}" + m[m2.end():]
    else:
        # case 2: `class MainActivity : FlutterActivity() {` (braces already)
        m3 = re.search(r'class MainActivity\s*:\s*FlutterActivity\s*\(\s*\)\s*\{', m)
        if not m3:
            raise SystemExit("ERROR: MainActivity class pattern not found")
        m = m[:m3.end()] + override + m[m3.end():]
    open(main, "w").write(m)
    print("MainActivity patched:", main)
else:
    print("MainActivity already has configureFlutterEngine")

# --- 5. AndroidManifest.xml mein receiver ---
# fln (flutter_local_notifications) receivers — plugin ka manifest inhe declare
# nahi karta (v17+), isliye app ke manifest mein khud add karna padta hai. Inke
# baghair notification ka Reply action koi receiver nahi dhoondta -> bg callback
# kabhi fire nahi hota -> quick-reply message kabhi nahi jata (sirf "sent" dikhta
# hai, deliver nahi hota).
fln_recv = (
    '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver" />\n'
    '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />\n'
    '        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">\n'
    '            <intent-filter>\n'
    '                <action android:name="android.intent.action.BOOT_COMPLETED"/>\n'
    '                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>\n'
    '                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>\n'
    '                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>\n'
    '            </intent-filter>\n'
    '        </receiver>\n'
)
man = os.path.join(BASE, "AndroidManifest.xml")
if not os.path.exists(man):
    raise SystemExit("ERROR: AndroidManifest.xml not found")
s = open(man).read()
if ".QuickReplyReceiver" not in s:
    s = s.replace("</application>",
        '        <receiver android:name=".QuickReplyReceiver" android:exported="false" />\n' +
        fln_recv +
        '    </application>')
    open(man, "w").write(s)
    print("manifest receivers added (QuickReply + fln)")
else:
    if "com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver" not in s:
        s = s.replace("</application>",
            fln_recv + '    </application>')
        open(man, "w").write(s)
        print("manifest fln receivers added")
    else:
        print("manifest receivers already present")

# --- 6. Location permissions (radar / signal map) ---
# Radar ke liye har 3 min GPS chahiye — foreground service process zinda rakhti
# hai, lekin permission manifest mein honi chahiye. Background permission Android
# 10+ ke liye (user ko Settings > Always allow karna pad sakta hai).
for perm in (
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_BACKGROUND_LOCATION",
    "android.permission.FOREGROUND_SERVICE_REMOTE_MESSAGING",
    "android.permission.FOREGROUND_SERVICE_LOCATION",
    "android.permission.REQUEST_INSTALL_PACKAGES",
):
    if ('android:name="%s"' % perm) not in s:
        s = s.replace("<application",
                      '    <uses-permission android:name="%s"/>\n    <application' % perm,
                      1)

# flutter_foreground_task ka service app manifest mein declare hona chahiye.
# Android 14+ par runtime serviceTypes tabhi match karte hain jab yahan type likhe ho.
fg_service = "com.pravera.flutter_foreground_task.service.ForegroundService"
if fg_service not in s:
    s = s.replace("</application>",
        '        <service android:name="%s"\n'
        '            android:foregroundServiceType="remoteMessaging"\n'
        '            android:exported="false" />\n'
        '    </application>' % fg_service)

# --- 7. FileProvider for in-app update install prompt ---
provider = (
    '        <provider android:name="androidx.core.content.FileProvider"\n'
    '            android:authorities="${applicationId}.fileprovider"\n'
    '            android:exported="false"\n'
    '            android:grantUriPermissions="true">\n'
    '            <meta-data android:name="android.support.FILE_PROVIDER_PATHS"\n'
    '                android:resource="@xml/file_paths" />\n'
    '        </provider>\n'
)
if "androidx.core.content.FileProvider" not in s:
    s = s.replace("</application>", provider + "    </application>")
    print("manifest FileProvider added")

xml_dir = os.path.join(BASE, "res/xml")
os.makedirs(xml_dir, exist_ok=True)
fp = os.path.join(xml_dir, "file_paths.xml")
open(fp, "w").write(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<paths>\n'
    '    <cache-path name="update_cache" path="." />\n'
    '</paths>\n'
)
print("wrote", fp)

open(man, "w").write(s)
print("manifest location + foreground-service permissions/service added/verified")

print("DONE")
