#!/usr/bin/env python3
"""Brand the platform folders that `flutter create` generates in CI.

Run after:  flutter create --platforms=<platform> --org com.alexgodly --project-name valowish .
Sets the app name to "VALOWISH", the full version label, Android's INTERNET
permission and the VALOWISH icon everywhere. Fails loudly if a template file it
expects has changed shape.
"""
import pathlib
import re
import sys

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
BRAND = ROOT / "assets/branding"
NAME = "VALOWISH"
BG = "#080B12"


def app_label():
    m = re.search(r"kAppVersionLabel = '([0-9.]+)'", (ROOT / "lib/src/config.dart").read_text(encoding="utf-8"))
    if not m:
        sys.exit("kAppVersionLabel not found in lib/src/config.dart")
    return m.group(1)


def edit(path, fn, required=True):
    p = ROOT / path
    if not p.exists():
        if required:
            sys.exit(f"Missing generated file: {path}")
        return
    before = p.read_text(encoding="utf-8")
    after = fn(before)
    if after != before:
        p.write_text(after, encoding="utf-8")


# ---- Android ----

NOTIFICATION_RECEIVERS = """
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
"""


CLIPBOARD_PROVIDER = """
        <provider
            android:name="com.superlist.super_native_extensions.DataProvider"
            android:authorities="com.alexgodly.valowish.SuperClipboardDataProvider"
            android:exported="true"
            android:grantUriPermissions="true" />
"""


OTA_PROVIDER = """
        <provider
            android:name="sk.fourq.otaupdate.OtaUpdateFileProvider"
            android:authorities="${applicationId}.ota_update_provider"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/ota_filepaths" />
        </provider>
        <receiver android:name="sk.fourq.otaupdate.InstallResultReceiver" android:exported="false">
            <intent-filter>
                <action android:name="${applicationId}.ACTION_INSTALL_COMPLETE"/>
            </intent-filter>
        </receiver>
"""

OTA_PATHS = """<?xml version="1.0" encoding="utf-8"?>
<paths xmlns:android="http://schemas.android.com/apk/res/android">
    <files-path name="internal_apk_storage" path="ota_update/"/>
</paths>
"""


FOREGROUND_SERVICE = """
        <service
            android:name="com.pravera.flutter_foreground_task.service.ForegroundService"
            android:foregroundServiceType="remoteMessaging"
            android:exported="false" />
"""


def android_manifest(text):
    for perm in ("INTERNET", "POST_NOTIFICATIONS", "RECEIVE_BOOT_COMPLETED", "REQUEST_INSTALL_PACKAGES", "FOREGROUND_SERVICE",
                 "FOREGROUND_SERVICE_REMOTE_MESSAGING", "WAKE_LOCK", "REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"):
        if f"android.permission.{perm}" not in text:
            text = re.sub(r"(<manifest[^>]*>)", rf'\1\n    <uses-permission android:name="android.permission.{perm}"/>', text, count=1)
    # Saving the store image to the gallery on Android 9 and older.
    if "WRITE_EXTERNAL_STORAGE" not in text:
        text = re.sub(r"(<manifest[^>]*>)", r'\1\n    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="29"/>', text, count=1)
    if "requestLegacyExternalStorage" not in text:
        text = re.sub(r"(<application)", r'\1 android:requestLegacyExternalStorage="true"', text, count=1)
    # Copying the store image to the clipboard (super_clipboard).
    if "SuperClipboardDataProvider" not in text:
        text, n = re.subn(r"(<application[^>]*>)", lambda m: m.group(1) + CLIPBOARD_PROVIDER, text, count=1)
        if n != 1:
            sys.exit("AndroidManifest.xml has no <application> element for the clipboard provider")
    # In-app update: download the new APK and open the installer (ota_update).
    if "OtaUpdateFileProvider" not in text:
        text, n = re.subn(r"(<application[^>]*>)", lambda m: m.group(1) + OTA_PROVIDER, text, count=1)
        if n != 1:
            sys.exit("AndroidManifest.xml has no <application> element for the update provider")
    # 9.0: Riot messages and friend alerts while the app is closed (flutter_foreground_task).
    if "flutter_foreground_task.service.ForegroundService" not in text:
        text, n = re.subn(r"(<application[^>]*>)", lambda m: m.group(1) + FOREGROUND_SERVICE, text, count=1)
        if n != 1:
            sys.exit("AndroidManifest.xml has no <application> element for the background service")
    # The store-reset reminder (flutter_local_notifications) needs its receivers.
    if "ScheduledNotificationReceiver" not in text:
        text, n = re.subn(r"(<application[^>]*>)", lambda m: m.group(1) + NOTIFICATION_RECEIVERS, text, count=1)
        if n != 1:
            sys.exit("AndroidManifest.xml has no <application> element")
    text, n = re.subn(r'android:label="[^"]*"', f'android:label="{NAME}"', text, count=1)
    if n != 1:
        sys.exit("AndroidManifest.xml has no android:label to set")
    return text


SIGNING_PROPS = """
val valowishKeystoreProperties = Properties()
val valowishKeystoreFile = rootProject.file("key.properties")
if (valowishKeystoreFile.exists()) {
    FileInputStream(valowishKeystoreFile).use { valowishKeystoreProperties.load(it) }
}
"""

SIGNING_CONFIG = """
    signingConfigs {
        create("valowishRelease") {
            if (valowishKeystoreFile.exists()) {
                keyAlias = valowishKeystoreProperties.getProperty("keyAlias")
                keyPassword = valowishKeystoreProperties.getProperty("keyPassword")
                storeFile = file(valowishKeystoreProperties.getProperty("storeFile"))
                storePassword = valowishKeystoreProperties.getProperty("storePassword")
            }
        }
    }
"""


def android_desugaring(text):
    """flutter_local_notifications needs core library desugaring."""
    if "isCoreLibraryDesugaringEnabled" not in text:
        text, n = re.subn(r"(compileOptions\s*\{)", r"\1\n        isCoreLibraryDesugaringEnabled = true", text, count=1)
        if n != 1:
            sys.exit("android/app/build.gradle.kts has no compileOptions block")
    if "desugar_jdk_libs" not in text:
        text = text.rstrip() + '\n\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    return text


def android_gradle(text):
    """Full version label in App info; the permanent signing key when CI has it."""
    text = android_desugaring(text)
    label = app_label()
    text, n = re.subn(r"versionName\s*=\s*flutter\.versionName", f'versionName = "{label}"', text)
    if n == 0 and f'versionName = "{label}"' not in text:
        sys.exit("android/app/build.gradle.kts has no versionName")
    if "valowishRelease" in text:
        return text
    m = re.search(r"^plugins\s*\{.*?^\}\s*$", text, re.S | re.M)
    if not m:
        sys.exit("android/app/build.gradle.kts has no plugins block")
    text = text[:m.end()] + "\n" + SIGNING_PROPS + text[m.end():]
    text = "import java.io.FileInputStream\nimport java.util.Properties\n\n" + text
    text, n = re.subn(r"^android\s*\{\s*$", "android {" + SIGNING_CONFIG.rstrip("\n"), text, count=1, flags=re.M)
    if n != 1:
        sys.exit("android/app/build.gradle.kts has no android block")
    text, n = re.subn(
        r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
        'signingConfig = if (valowishKeystoreFile.exists()) signingConfigs.getByName("valowishRelease") '
        'else signingConfigs.getByName("debug")',
        text, count=1)
    if n != 1:
        sys.exit("android/app/build.gradle.kts release buildType has no debug signingConfig to replace")
    return text


def patch_plugins_for_agp():
    """Newer Android Gradle Plugin refuses plugins that still ask for the old
    'proguard-android.txt' (flutter_inappwebview_android does). Point them at the
    optimizing file instead, in the pub cache copy this build uses."""
    import json
    cfg = ROOT / ".dart_tool/package_config.json"
    if not cfg.exists():
        sys.exit("Run flutter pub get before prepare_platforms.py")
    for pkg in json.loads(cfg.read_text(encoding="utf-8")).get("packages", []):
        uri = pkg.get("rootUri", "")
        if not uri.startswith("file://"):
            continue
        root = pathlib.Path(uri[len("file://"):])
        for name in ("build.gradle", "build.gradle.kts"):
            g = root / "android" / name
            if g.exists():
                t = g.read_text(encoding="utf-8")
                fixed = t.replace("'proguard-android.txt'", "'proguard-android-optimize.txt'").replace('"proguard-android.txt"', '"proguard-android-optimize.txt"')
                # Old plugins (super_native_extensions) still compile against android-31,
                # which newer AndroidX libraries refuse: build them against 36.
                fixed = re.sub(r"(compileSdk(?:Version)?\s*=?\s*)(\d+)", lambda m: m.group(1) + ("36" if int(m.group(2)) < 34 else m.group(2)), fixed)
                if fixed != t:
                    g.write_text(fixed, encoding="utf-8")
                    print("Patched", pkg.get("name"), "for the current Android Gradle Plugin")
        # Cargokit (Rust builds for the clipboard plugins) still calls project.exec,
        # which Gradle 9 removed. Run the commands through ExecOperations instead.
        ck = root / "cargokit" / "gradle" / "plugin.gradle"
        if ck.exists():
            t = ck.read_text(encoding="utf-8")
            if "ExecOperations" not in t:
                fixed = t.replace(
                    "abstract class CargoKitBuildTask extends DefaultTask {",
                    "abstract class CargoKitBuildTask extends DefaultTask {\n\n"
                    "    @javax.inject.Inject\n"
                    "    abstract org.gradle.process.ExecOperations getExecOps()\n", 1)
                fixed = fixed.replace(
                    "project.exec {\n                commandLine 'chmod', '+x', path\n            }",
                    "execOps.exec { spec -> spec.commandLine('chmod', '+x', path.toString()) }")
                fixed = re.sub(
                    r"project\.exec \{\n(\s*)executable path\n",
                    r"execOps.exec { spec ->\n\1spec.executable path.toString()\n", fixed)
                fixed = re.sub(r"\n(\s*)args \"build-gradle\"", r'\n\1spec.args "build-gradle"', fixed)
                fixed = re.sub(r"\n(\s*)environment \"CARGOKIT_", r'\n\1spec.environment "CARGOKIT_', fixed)
                if "project.exec" in fixed:
                    sys.exit(f"Could not patch {ck}")
                ck.write_text(fixed, encoding="utf-8")
                print("Patched cargokit in", pkg.get("name"), "for Gradle 9")


# ---- iOS / Mac ----

def ios_plist(text):
    for key in ("CFBundleDisplayName", "CFBundleName"):
        text, n = re.subn(rf"(<key>{key}</key>\s*<string>)[^<]*(</string>)", rf"\g<1>{NAME}\g<2>", text, count=1)
        if n != 1:
            sys.exit(f"Info.plist has no {key}")
    # Saving the store image to Photos.
    for key, why in (("NSPhotoLibraryAddUsageDescription", "VALOWISH saves your store image to Photos."),
                     ("NSPhotoLibraryUsageDescription", "VALOWISH saves your store image to Photos.")):
        if key not in text:
            text, n = re.subn(r"(<dict>)", rf"\1\n\t<key>{key}</key>\n\t<string>{why}</string>", text, count=1)
            if n != 1:
                sys.exit("Info.plist has no <dict>")
    return text


def macos_appinfo(text):
    text, n = re.subn(r"^PRODUCT_NAME = .*$", f"PRODUCT_NAME = {NAME}", text, count=1, flags=re.M)
    if n != 1:
        sys.exit("macos AppInfo.xcconfig has no PRODUCT_NAME")
    return re.sub(r"^PRODUCT_COPYRIGHT = .*$", "PRODUCT_COPYRIGHT = Copyright © Alex Godly", text, flags=re.M)


def macos_entitlements(text):
    """Not a Mac App Store app: network access for the catalog and cloud sync."""
    if "com.apple.security.network.client" not in text:
        text, n = re.subn(r"(</dict>\s*</plist>)", "\t<key>com.apple.security.network.client</key>\n\t<true/>\n\\1", text, count=1)
        if n != 1:
            sys.exit("macos entitlements: no closing dict")
    # The store image is saved to Pictures (or Downloads).
    for key in ("com.apple.security.files.pictures.read-write", "com.apple.security.files.downloads.read-write"):
        if key not in text:
            text, n = re.subn(r"(</dict>\s*</plist>)", f"\t<key>{key}</key>\n\t<true/>\n\\1", text, count=1)
            if n != 1:
                sys.exit("macos entitlements: no closing dict")
    return text


# ---- Windows / Linux ----

def windows_cmake(text):
    text, n = re.subn(r'set\(BINARY_NAME "[^"]*"\)', f'set(BINARY_NAME "{NAME}")', text, count=1)
    if n != 1:
        sys.exit("windows/CMakeLists.txt has no BINARY_NAME")
    # flutter_local_notifications_windows still includes <experimental/coroutine>,
    # which newer Visual Studio refuses unless this is defined (for every plugin).
    flag = "add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)"
    if flag not in text:
        text, n = re.subn(r'(add_definitions\(-DUNICODE -D_UNICODE\))', r'\1\n' + flag, text, count=1)
        if n != 1:
            text, n = re.subn(r'(project\([^)]*\)\n)', r'\1' + flag + '\n', text, count=1)
        if n != 1:
            sys.exit("windows/CMakeLists.txt: no place for the coroutine flag")
    return text


def windows_main(text):
    text, n = re.subn(r'window\.Create\(L"[^"]*"', f'window.Create(L"{NAME}"', text, count=1)
    if n != 1:
        sys.exit("windows/runner/main.cpp has no window title")
    # flutter_inappwebview_windows crashes while the process tears down ("A fail fast
    # exception occurred" every time the window closes). Everything is saved by then,
    # so end the process right after the message loop, before plugin cleanup runs.
    if "TerminateProcess" not in text:
        text, n = re.subn(r"(\n\s*)::CoUninitialize\(\);",
                          r"\1// Skip plugin teardown (see tool/prepare_platforms.py).\1::TerminateProcess(::GetCurrentProcess(), EXIT_SUCCESS);\1::CoUninitialize();",
                          text, count=1)
        if n != 1:
            sys.exit("windows/runner/main.cpp has no CoUninitialize to put the exit before")
    return text


def windows_rc(text):
    label = app_label()
    numbers = ",".join(str(int(p)) for p in (label.split(".") + ["0"] * 4)[:4])
    text = re.sub(r'(VALUE "(?:ProductVersion|FileVersion)", )[^\n]*', rf'\g<1>"{label}"', text)
    text = re.sub(r"^(\s*(?:FILEVERSION|PRODUCTVERSION)\s+).*$", rf"\g<1>{numbers}", text, flags=re.M)
    for field in ("FileDescription", "InternalName", "ProductName"):
        text = re.sub(rf'(VALUE "{field}", )"[^"]*"', rf'\1"{NAME}"', text)
    text = re.sub(r'(VALUE "OriginalFilename", )"[^"]*"', rf'\1"{NAME}.exe"', text)
    text = re.sub(r'(VALUE "CompanyName", )"[^"]*"', r'\1"Alex Godly"', text)
    text = re.sub(r'(VALUE "LegalCopyright", )"[^"]*"', r'\1"Copyright (C) Alex Godly"', text)
    return text


def linux_cmake(text):
    text, n = re.subn(r'set\(BINARY_NAME "[^"]*"\)', 'set(BINARY_NAME "valowish")', text, count=1)
    if n != 1:
        sys.exit("linux/CMakeLists.txt has no BINARY_NAME")
    return re.sub(r'set\(APPLICATION_ID "[^"]*"\)', 'set(APPLICATION_ID "com.alexgodly.valowish")', text, count=1)


def linux_window(text):
    text, n = re.subn(r'(gtk_(?:header_bar|window)_set_title\([^,]+,\s*)"[^"]*"', rf'\1"{NAME}"', text)
    if n < 1:
        sys.exit("linux my_application.cc has no window title")
    return text


def web_index(text):
    text = re.sub(r"<title>[^<]*</title>", f"<title>{NAME} — web app</title>", text, count=1)
    text = re.sub(r'<meta name="description" content="[^"]*">', '<meta name="description" content="VALOWISH by Alex Godly: your VALORANT store history, collection, lists and profile in the browser.">', text, count=1)
    text = re.sub(r'<meta name="apple-mobile-web-app-title" content="[^"]*">', f'<meta name="apple-mobile-web-app-title" content="{NAME}">', text, count=1)
    if 'name="theme-color"' not in text:
        text = text.replace("<head>", f'<head>\n  <meta name="theme-color" content="{BG}">', 1)
    return text


def web_manifest(text):
    import json
    m = json.loads(text)
    m.update({"name": NAME, "short_name": NAME, "description": "Your VALORANT store, collection and profile from every Riot account.",
              "background_color": BG, "theme_color": BG})
    return json.dumps(m, indent=2) + "\n"


# ---- Icons ----

def icons():
    # The website's own logo: favicon.svg (rounded tile) and valowish-mark.svg (the W insignia).
    rounded = Image.open(BRAND / "valowish-icon-1024.png").convert("RGBA")
    square = Image.open(BRAND / "valowish-square-1024.png").convert("RGB")
    foreground = Image.open(BRAND / "valowish-adaptive-foreground-432.png").convert("RGBA")
    res = ROOT / "android/app/src/main/res"
    for density, size in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        out = res / f"mipmap-{density}/ic_launcher.png"
        if out.parent.exists():
            rounded.resize((size, size), Image.Resampling.LANCZOS).save(out)
            fg_size = round(size * 108 / 48)
            foreground.resize((fg_size, fg_size), Image.Resampling.LANCZOS).save(res / f"mipmap-{density}/ic_launcher_foreground.png")
    if res.exists():
        (res / "mipmap-anydpi-v26").mkdir(parents=True, exist_ok=True)
        (res / "mipmap-anydpi-v26/ic_launcher.xml").write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <background android:drawable="@color/ic_launcher_background" />\n'
            '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
            '</adaptive-icon>\n', encoding="utf-8")
        (res / "values").mkdir(parents=True, exist_ok=True)
        (res / "values/ic_launcher_background.xml").write_text(
            f'<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="ic_launcher_background">{BG}</color>\n</resources>\n',
            encoding="utf-8")
    for folder, img in (("ios/Runner/Assets.xcassets/AppIcon.appiconset", square),
                        ("macos/Runner/Assets.xcassets/AppIcon.appiconset", rounded)):
        p = ROOT / folder
        if p.exists():
            for png in p.glob("*.png"):
                img.resize(Image.open(png).size, Image.Resampling.LANCZOS).save(png)
    if (ROOT / "linux").exists():
        rounded.resize((256, 256), Image.Resampling.LANCZOS).save(ROOT / "linux/valowish.png")
    # 10.0: the web app shows the VALOWISH icon, not Flutter's (favicon, PWA icons).
    web = ROOT / "web"
    if web.exists():
        rounded.resize((64, 64), Image.Resampling.LANCZOS).save(web / "favicon.png")
        (web / "icons").mkdir(exist_ok=True)
        for size in (192, 512):
            rounded.resize((size, size), Image.Resampling.LANCZOS).save(web / f"icons/Icon-{size}.png")
            square.resize((size, size), Image.Resampling.LANCZOS).save(web / f"icons/Icon-maskable-{size}.png")
    ico = ROOT / "windows/runner/resources/app_icon.ico"
    if ico.parent.exists():
        rounded.save(ico, sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])


def main():
    platforms = set(sys.argv[1:])
    if not platforms:
        sys.exit("usage: prepare_platforms.py android|ios|windows|macos|linux ...")
    if "android" in platforms:
        patch_plugins_for_agp()
        edit("android/app/src/main/AndroidManifest.xml", android_manifest)
        xml = ROOT / "android/app/src/main/res/xml"
        xml.mkdir(parents=True, exist_ok=True)
        (xml / "ota_filepaths.xml").write_text(OTA_PATHS)
        edit("android/app/build.gradle.kts", android_gradle)
    if "ios" in platforms:
        edit("ios/Runner/Info.plist", ios_plist)
    if "windows" in platforms:
        edit("windows/CMakeLists.txt", windows_cmake)
        edit("windows/runner/main.cpp", windows_main)
        edit("windows/runner/Runner.rc", windows_rc, required=False)
    if "macos" in platforms:
        edit("macos/Runner/Configs/AppInfo.xcconfig", macos_appinfo)
        edit("macos/Runner/DebugProfile.entitlements", macos_entitlements)
        edit("macos/Runner/Release.entitlements", macos_entitlements)
    if "web" in platforms:
        edit("web/index.html", web_index)
        edit("web/manifest.json", web_manifest)
    if "linux" in platforms:
        edit("linux/CMakeLists.txt", linux_cmake)
        cc = "linux/runner/my_application.cc" if (ROOT / "linux/runner/my_application.cc").exists() else "linux/my_application.cc"
        edit(cc, linux_window)
    icons()
    print("Platform folders branded as", NAME, "for", ", ".join(sorted(platforms)))


if __name__ == "__main__":
    main()
