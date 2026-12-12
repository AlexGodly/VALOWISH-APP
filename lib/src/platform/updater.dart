import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import 'notifications.dart';

/// Whether a release tag (`valowish-app-v1.2.0.32`) is newer than [current],
/// comparing the numbers in order (a missing number counts as 0).
bool isNewerVersion(String tag, String current) {
  List<int> parts(String v) =>
      RegExp(r'\d+').allMatches(v.replaceFirst(RegExp(r'^[^\d]*'), '').split('-').first).map((m) => int.parse(m[0]!)).toList();
  final a = parts(tag), b = parts(current);
  if (a.isEmpty) return false;
  for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Checks GitHub for a newer VALOWISH release: on launch (at most every 12 hours)
/// and from Settings. A newer one shows a banner and, once, a notification.
class Updater extends ChangeNotifier {
  String latestTag = '', latestName = '', url = '', notes = '';
  /// Direct download for this platform (APK, Setup.exe, DMG, AppImage), if the release has one.
  String asset = '';
  String? message;
  bool checking = false;
  /// Android in-app install: 0–100 while downloading, null when idle.
  int? progress;
  String installError = '';
  SharedPreferences? _prefs;

  /// Show the update popup once per launch for a version you haven't skipped.
  bool popupShown = false;
  bool get popupWanted => available && !popupShown && _prefs?.getString('update.skipped') != latestTag;
  Future<void> skip() async {
    await _prefs?.setString('update.skipped', latestTag);
    notifyListeners();
  }

  static String _assetFor(List assets) {
    String pick(bool Function(String n) ok) {
      for (final a in assets.whereType<Map>()) {
        final n = '${a['name'] ?? ''}';
        if (ok(n)) return '${a['browser_download_url'] ?? ''}';
      }
      return '';
    }
    if (kIsWeb) return '';
    if (Platform.isAndroid) return pick((n) => n.endsWith('-Android.apk'));
    if (Platform.isWindows) return pick((n) => n.endsWith('Setup.exe'));
    if (Platform.isMacOS) return pick((n) => n.endsWith('.dmg'));
    if (Platform.isLinux) return pick((n) => n.endsWith('.AppImage'));
    return '';
  }

  /// Android: downloads the new APK and opens the system installer.
  Future<void> installAndroid() async {
    if (asset.isEmpty || progress != null) return;
    progress = 0;
    installError = '';
    notifyListeners();
    try {
      OtaUpdate().execute(asset, destinationFilename: 'VALOWISH-update.apk').listen((e) {
        switch (e.status) {
          case OtaStatus.DOWNLOADING:
            progress = int.tryParse('${e.value}') ?? progress;
          case OtaStatus.INSTALLING:
          case OtaStatus.INSTALLATION_DONE:
            progress = null;
          default:
            progress = null;
            installError = 'Update failed (${e.status.name}${(e.value ?? '').isEmpty ? '' : ': ${e.value}'}). Try the download page.';
        }
        notifyListeners();
      }, onError: (Object err) {
        progress = null;
        installError = 'Update failed: $err';
        notifyListeners();
      });
    } catch (err) {
      progress = null;
      installError = 'Update failed: $err';
      notifyListeners();
    }
  }

  bool get available => latestTag.isNotEmpty && isNewerVersion(latestTag, kAppVersionLabel);
  bool get bannerVisible => available && _prefs?.getString('update.dismissed') != latestTag;

  Future<void> startup() async {
    _prefs = await SharedPreferences.getInstance();
    latestTag = _prefs!.getString('update.tag') ?? '';
    latestName = _prefs!.getString('update.name') ?? '';
    url = _prefs!.getString('update.url') ?? '';
    notes = _prefs!.getString('update.notes') ?? '';
    asset = _prefs!.getString('update.asset') ?? '';
    notifyListeners();
    final last = _prefs!.getInt('update.checked') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - last > 12 * 3600000) await check(quiet: true);
  }

  Future<void> check({bool quiet = false}) async {
    _prefs ??= await SharedPreferences.getInstance();
    checking = true;
    if (!quiet) message = null;
    notifyListeners();
    try {
      final r = await http.get(Uri.parse('https://api.github.com/repos/AlexGodly/VALOWISH-APP/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
      latestTag = '${j['tag_name'] ?? ''}';
      latestName = '${j['name'] ?? latestTag}';
      url = '${j['html_url'] ?? '$kRepoUrl/releases/latest'}';
      notes = '${j['body'] ?? ''}';
      asset = _assetFor(j['assets'] is List ? j['assets'] as List : const []);
      await _prefs!.setString('update.notes', notes);
      await _prefs!.setString('update.asset', asset);
      await _prefs!.setString('update.tag', latestTag);
      await _prefs!.setString('update.name', latestName);
      await _prefs!.setString('update.url', url);
      await _prefs!.setInt('update.checked', DateTime.now().millisecondsSinceEpoch);
      message = available ? 'Newer version available: $latestName' : 'You have the latest version ($kAppVersionLabel).';
      if (available && _prefs!.getString('update.notified') != latestTag) {
        await _prefs!.setString('update.notified', latestTag);
        await AppNotifications.instance.show('update', 'VALOWISH update available', '$latestName is out. Open VALOWISH to get it.');
      }
    } catch (_) {
      message = 'Could not check for updates (offline?).';
    }
    checking = false;
    notifyListeners();
  }

  Future<void> dismiss() async {
    await _prefs?.setString('update.dismissed', latestTag);
    notifyListeners();
  }
}
