#!/usr/bin/env python3
"""Brand the platform folders that `flutter create` generates in CI.

Run after:  flutter create --platforms=<platform> --org com.alexgodly --project-name valowish .
Sets the app name to "VALOWISH", the full version label, Android's INTERNET
permission and the VALOWISH icon everywhere. Fails loudly if a template file it
expects has changed shape.
"""
import os
import pathlib
import re
import shutil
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


DISCORD_APP_ID = "1585024799388864735"

DISCORD_MANIFEST = f"""
        <!-- 10.0: Discord status on phones (Discord Social SDK): link sign-in returns here. -->
        <activity android:name="com.discord.socialsdk.AuthenticationActivity" android:exported="true" tools:node="merge">
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="discord-{DISCORD_APP_ID}" />
            </intent-filter>
        </activity>
        <!-- VALOWISH uses no Discord voice: drop the SDK's microphone service. -->
        <service android:name="com.discord.socialsdk.ForegroundService" tools:node="remove" />
"""

DISCORD_PERMISSIONS_REMOVED = ("RECORD_AUDIO", "FOREGROUND_SERVICE_MICROPHONE", "MODIFY_AUDIO_SETTINGS", "BLUETOOTH", "BLUETOOTH_CONNECT")

MAIN_ACTIVITY = """package com.alexgodly.valowish

import android.app.ActivityManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /** 39.1: Flutter's new renderer is unsteady on the graphics drivers of older
     *  phones and of Huawei: those draw with the classic one (Skia). */
    private val classicRenderer: Boolean
        get() = Build.VERSION.SDK_INT <= Build.VERSION_CODES.Q ||
            Build.MANUFACTURER.equals("HUAWEI", true) || Build.MANUFACTURER.equals("HONOR", true)

    override fun getFlutterEngineFlags(): List<String> =
        super.getFlutterEngineFlags() + (if (classicRenderer) listOf("--enable-impeller=false") else emptyList())

    /** 39.1: why Android ended the app last time, for the crash report. */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "valowish/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "renderer" -> result.success(if (classicRenderer) "classic" else "new")
                "lastExit" -> result.success(lastExit())
                "icon" -> result.success(setIcon(call.arguments as? String ?: ""))
                else -> result.notImplemented()
            }
        }
    }

    /** 41.0: the icon on the home screen. Each one is an alias of this screen in the
     *  manifest; the picked one is turned on first, then the others off. */
    private fun setIcon(name: String): Boolean {
        return try {
            val pm = packageManager
            val all = pm.getPackageInfo(packageName, PackageManager.GET_ACTIVITIES or PackageManager.MATCH_DISABLED_COMPONENTS)
                .activities.orEmpty().map { it.name }.filter { it == "$packageName.MainActivity" || it.startsWith("$packageName.Icon_") }
            val want = if (name.isEmpty()) "$packageName.MainActivity" else "$packageName.Icon_$name"
            if (want !in all) return false
            fun put(cls: String, on: Boolean) {
                val c = ComponentName(packageName, cls)
                val now = pm.getComponentEnabledSetting(c)
                val isOn = now == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
                    (now == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT && cls.endsWith(".MainActivity"))
                if (isOn != on) pm.setComponentEnabledSetting(
                    c,
                    if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP
                )
            }
            put(want, true)
            all.filter { it != want }.forEach { put(it, false) }
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun lastExit(): String {
        if (Build.VERSION.SDK_INT < 30) return ""
        return try {
            val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            val e = am.getHistoricalProcessExitReasons(packageName, 0, 1).firstOrNull() ?: return ""
            val why = when (e.reason) {
                2 -> "Android ended it (signal ${e.status})"
                3 -> "the phone ran out of memory"
                4 -> "a crash in the app"
                5 -> "a crash in native code (signal ${e.status})"
                6 -> "it stopped answering"
                9 -> "it used too much of the phone"
                10, 11 -> "closed by the user"
                else -> "reason ${e.reason}"
            }
            "$why${if (e.description.isNullOrBlank()) "" else ": ${e.description}"}, ${e.rss / 1024} MB"
        } catch (_: Throwable) {
            ""
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // 10.0: Discord's Social SDK opens its sign-in from this screen.
        try {
            com.discord.socialsdk.DiscordSocialSdkInit.setEngineActivity(this)
        } catch (_: Throwable) {
        }
        super.onCreate(savedInstanceState)
    }
}
"""

VALOWISH_APPLICATION = """package com.alexgodly.valowish

import android.app.Application

/** 10.0: loads Discord's Social SDK from Java when the app process starts (also for
 *  the background service, which can start without a screen), so its Java side is ready
 *  before VALOWISH reaches it through dart:ffi. */
class ValowishApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        try {
            System.loadLibrary("discord_partner_sdk")
        } catch (_: Throwable) {
        }
    }
}
"""


def discord_android():
    """Wires the unlocked Discord SDK (android/app/libs/discord_partner_sdk.aar) into the app."""
    aar = ROOT / "android/app/libs/discord_partner_sdk.aar"
    if not aar.exists():
        print("Discord SDK not unlocked: building without phone Discord status")
        return
    def gradle(text):
        if "discord_partner_sdk.aar" in text:
            return text
        return text.rstrip() + '\n\ndependencies {\n    implementation(files("libs/discord_partner_sdk.aar"))\n}\n'
    edit("android/app/build.gradle.kts", gradle)
    def manifest(text):
        if 'xmlns:tools=' not in text:
            text = text.replace('xmlns:android="http://schemas.android.com/apk/res/android"',
                                'xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools"', 1)
        for perm in DISCORD_PERMISSIONS_REMOVED:
            if f'android.permission.{perm}" tools:node="remove"' not in text:
                text = re.sub(r"(<manifest[^>]*>)", rf'\1\n    <uses-permission android:name="android.permission.{perm}" tools:node="remove"/>', text, count=1)
        if ".ValowishApplication" not in text:
            m = re.search(r"<application[^>]*>", text, re.S)
            if not m:
                sys.exit("AndroidManifest.xml has no <application> for ValowishApplication")
            tag = m.group(0)
            if re.search(r'android:name="[^"]*"', tag):
                new = re.sub(r'android:name="[^"]*"', 'android:name=".ValowishApplication"', tag, count=1)
            else:
                new = tag.replace("<application", '<application android:name=".ValowishApplication"', 1)
            text = text[:m.start()] + new + text[m.end():]
        if "socialsdk.AuthenticationActivity" not in text:
            text, n = re.subn(r"(<application[^>]*>)", lambda m: m.group(1) + DISCORD_MANIFEST, text, count=1)
            if n != 1:
                sys.exit("AndroidManifest.xml has no <application> for the Discord SDK")
        return text
    edit("android/app/src/main/AndroidManifest.xml", manifest)
    for kt in (ROOT / "android/app/src/main").rglob("MainActivity.kt"):
        kt.write_text(MAIN_ACTIVITY, encoding="utf-8")
        (kt.parent / "ValowishApplication.kt").write_text(VALOWISH_APPLICATION, encoding="utf-8")
    print("Discord SDK wired into Android")


def android_icons():
    """41.0: the icons to pick for the home screen (tool/app_icons.py), as light
    vector drawings. The launcher entry stays named .MainActivity, so icons people
    already have on their home screen keep working; the screen itself becomes
    .VwActivity and each icon is an alias of it."""
    import app_icons
    res = ROOT / "android/app/src/main/res"
    path = ROOT / "android/app/src/main/AndroidManifest.xml"
    text = path.read_text(encoding="utf-8")
    if ".VwActivity" in text:
        return
    launcher = re.search(r"\s*<intent-filter>\s*<action android:name=\"android.intent.action.MAIN\"\s*/>\s*<category android:name=\"android.intent.category.LAUNCHER\"\s*/>\s*</intent-filter>", text)
    if not launcher or 'android:name=".MainActivity"' not in text:
        sys.exit("AndroidManifest.xml: no launcher entry to make icons for")
    for kt in (ROOT / "android/app/src/main").rglob("MainActivity.kt"):
        code = kt.read_text(encoding="utf-8")
        (kt.parent / "VwActivity.kt").write_text(code.replace("class MainActivity", "class VwActivity", 1), encoding="utf-8")
        kt.unlink()
    text = text.replace(launcher.group(0), "", 1).replace('android:name=".MainActivity"', 'android:name=".VwActivity"', 1)
    open_it = ('\n            <intent-filter>\n                <action android:name="android.intent.action.MAIN"/>\n'
               '                <category android:name="android.intent.category.LAUNCHER"/>\n            </intent-filter>')
    alias = ('\n        <activity-alias android:name=".{}" android:targetActivity=".VwActivity" android:exported="true" '
             'android:enabled="{}" android:icon="{}" android:label="' + NAME + '">' + open_it + "\n        </activity-alias>")
    out = alias.format("MainActivity", "true", "@mipmap/ic_launcher")

    ns = 'xmlns:android="http://schemas.android.com/apk/res/android" xmlns:aapt="http://schemas.android.com/aapt"'
    def fill(pair):
        return ('<aapt:attr name="android:fillColor"><gradient android:type="linear" android:startX="0" android:startY="0" android:endX="0" android:endY="128" '
                f'android:startColor="{pair[0]}" android:endColor="{pair[1]}"/></aapt:attr>')
    def vector(m, v, scale, tile=""):
        off = round(128 * (1 - scale) / 2, 3)
        layers = "".join(f'<path android:fillType="evenOdd" android:pathData="{d}">{fill(c)}</path>' for d, c in ((m[4], v[3]), (m[3], v[2])))
        return (f'<vector {ns} android:width="108dp" android:height="108dp" android:viewportWidth="128" android:viewportHeight="128">{tile}'
                f'<group android:scaleX="{scale}" android:scaleY="{scale}" android:translateX="{off}" android:translateY="{off}">{layers}</group></vector>\n')
    plain, round_ = res / "drawable", res / "drawable-anydpi-v26"
    plain.mkdir(parents=True, exist_ok=True)
    round_.mkdir(parents=True, exist_ok=True)
    for v in app_icons.VARIANTS:
        (plain / f"vwbg_{v[0]}.xml").write_text(
            f'<shape xmlns:android="http://schemas.android.com/apk/res/android"><gradient android:angle="270" android:startColor="{v[4][0]}" android:endColor="{v[4][1]}"/></shape>\n', encoding="utf-8")
    for m, v in app_icons.every():
        n = f"{m[0]}_{v[0]}"
        (plain / f"vwfg_{n}.xml").write_text(vector(m, v, 0.42), encoding="utf-8")
        tile = f'<path android:pathData="M28 0 H100 A28 28 0 0 1 128 28 V100 A28 28 0 0 1 100 128 H28 A28 28 0 0 1 0 100 V28 A28 28 0 0 1 28 0 Z">{fill(v[4])}</path>'
        (plain / f"vwicon_{n}.xml").write_text(vector(m, v, 0.62, tile), encoding="utf-8")
        (round_ / f"vwicon_{n}.xml").write_text(
            f'<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@drawable/vwbg_{v[0]}"/>'
            f'<foreground android:drawable="@drawable/vwfg_{n}"/><monochrome android:drawable="@drawable/vwfg_{n}"/></adaptive-icon>\n', encoding="utf-8")
        out += alias.format(f"Icon_{n}", "false", f"@drawable/vwicon_{n}")
    path.write_text(text.replace("</application>", out + "\n    </application>", 1), encoding="utf-8")
    print("Android icons to pick:", len(app_icons.every()))


# iPhones follow the picked theme with two pictures, not four: each one is a full 1024 px file.
IOS_VARIANTS = {"theme", "classic", "coral", "inverse", "gold", "violet", "ocean", "mono", "theme_light"}


def ios_icons():
    """41.0: the same icons for iPhone, as alternate icons of the app."""
    import app_icons
    sets = ROOT / "ios/Runner/Assets.xcassets"
    for m, v in app_icons.every(IOS_VARIANTS):
        d = sets / f"vw-{m[0]}-{v[0]}.appiconset"
        d.mkdir(parents=True, exist_ok=True)
        app_icons.picture(m, v, 1024).convert("RGB").quantize(128).convert("RGB").save(d / "icon.png", optimize=True)
        (d / "Contents.json").write_text('{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}\n', encoding="utf-8")
    def project(text):
        if "ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS" in text:
            return text
        text, n = re.subn(r"(\n\s*)(ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;)", r"\1\2\1ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES;", text)
        if n < 1:
            sys.exit("ios project has no AppIcon setting")
        return text
    edit("ios/Runner.xcodeproj/project.pbxproj", project)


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

IOS_MIN = "15.1"  # the Discord Social SDK needs iOS 15.1


def ios_min_target():
    """Raise the iPhone minimum so the Discord SDK's pod can install."""
    import re
    pbx = "ios/Runner.xcodeproj/project.pbxproj"
    if os.path.exists(pbx):
        t = open(pbx).read()
        t = re.sub(r"IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;", f"IPHONEOS_DEPLOYMENT_TARGET = {IOS_MIN};", t)
        open(pbx, "w").write(t)
    pod = "ios/Podfile"
    if os.path.exists(pod):
        t = open(pod).read()
        t = re.sub(r"^#?\s*platform :ios, '[0-9.]+'", f"platform :ios, '{IOS_MIN}'", t, flags=re.M)
        if "platform :ios" not in t:
            t = f"platform :ios, '{IOS_MIN}'\n" + t
        if "IPHONEOS_DEPLOYMENT_TARGET" not in t:
            t = t.replace("flutter_additional_ios_build_settings(target)",
                          "flutter_additional_ios_build_settings(target)\n"
                          "    target.build_configurations.each do |config|\n"
                          f"      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '{IOS_MIN}'\n"
                          "    end")
        open(pod, "w").write(t)
    else:
        open(pod, "w").write(PODFILE.replace("@MIN@", IOS_MIN))


PODFILE = """platform :ios, '@MIN@'
ENV['COCOAPODS_DISABLE_STATS'] = 'true'

project 'Runner', {
  'Debug' => :debug,
  'Profile' => :release,
  'Release' => :release,
}

def flutter_root
  generated_xcode_build_settings_path = File.expand_path(File.join('..', 'Flutter', 'Generated.xcconfig'), __FILE__)
  unless File.exist?(generated_xcode_build_settings_path)
    raise "#{generated_xcode_build_settings_path} must exist. Run flutter pub get first"
  end
  File.foreach(generated_xcode_build_settings_path) do |line|
    matches = line.match(/FLUTTER_ROOT\\=(.*)/)
    return matches[1].strip if matches
  end
  raise "FLUTTER_ROOT not found in #{generated_xcode_build_settings_path}"
end

require File.expand_path(File.join('packages', 'flutter_tools', 'bin', 'podhelper'), flutter_root)

flutter_ios_podfile_setup

target 'Runner' do
  use_frameworks!
  flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '@MIN@'
    end
  end
end
"""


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


def ios_discord_scheme(text):
    """10.0: Discord's link sign-in comes back to VALOWISH through discord-<app id>://."""
    scheme = f"discord-{DISCORD_APP_ID}"
    if scheme in text:
        return text
    entry = (f"\t<key>CFBundleURLTypes</key>\n\t<array>\n\t\t<dict>\n\t\t\t<key>CFBundleURLSchemes</key>\n"
             f"\t\t\t<array>\n\t\t\t\t<string>{scheme}</string>\n\t\t\t</array>\n\t\t</dict>\n\t</array>\n")
    if "<key>CFBundleURLTypes</key>" in text:
        return text.replace("<key>CFBundleURLSchemes</key>\n\t\t\t<array>", f"<key>CFBundleURLSchemes</key>\n\t\t\t<array>\n\t\t\t\t<string>{scheme}</string>", 1)
    return text.replace("</dict>\n</plist>", entry + "</dict>\n</plist>", 1)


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
    # 11.2: browsers keep an old favicon (Flutter's) for months under the same
    # name, so the icons get the build number in their address and the SVG logo.
    ver = re.search(r"^version:\s*\S+\+(\d+)", (ROOT / "pubspec.yaml").read_text(encoding="utf-8"), re.M)
    v = ver.group(1) if ver else "1"
    text = re.sub(r'\s*<link rel="icon"[^>]*>', "", text)
    text = text.replace("</head>", f'  <link rel="icon" type="image/svg+xml" href="valowish-icon.svg?v={v}">\n  <link rel="icon" type="image/png" sizes="64x64" href="favicon.png?v={v}">\n  <link rel="shortcut icon" href="favicon.png?v={v}">\n</head>', 1)
    text = re.sub(r'<link rel="apple-touch-icon" href="[^"]*">', f'<link rel="apple-touch-icon" href="icons/Icon-192.png?v={v}">', text, count=1)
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
        shutil.copy(BRAND / "favicon.svg", web / "valowish-icon.svg")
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
        discord_android()
        android_icons()
    if "ios" in platforms:
        edit("ios/Runner/Info.plist", ios_plist)
        edit("ios/Runner/Info.plist", ios_discord_scheme)
        ios_min_target()
        ios_icons()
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
