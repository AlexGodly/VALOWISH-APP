// Crash recorder: keeps the last errors on this device (never uploaded) so a
// crash can be looked at and sent along with a bug report.
//
// Two kinds of entries:
//  * errors Dart sees (a screen failing to build, a request throwing);
//  * "closed unexpectedly": the app was open in the foreground and the next
//    launch finds it never got to close or go to the background. That is
//    what a hard crash (or the system killing it for memory) looks like.
// Each entry has the version, platform, the screen you were on and the last
// things you did (breadcrumbs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'dart:ui' show AppExitResponse;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/big_store.dart';
import '../data/perf.dart' show freeMb, perfMode, phoneRamMb;
import '../config.dart';
import 'alerts.dart';
import '../data/rewards.dart';

class CrashEntry {
  CrashEntry({required this.at, required this.kind, required this.message, required this.stack, required this.screen,
      required this.trail, required this.version, required this.platform});
  final DateTime at;
  final String kind; // 'error' | 'closed'
  final String message, stack, screen, version, platform;
  final List<String> trail;

  bool get closed => kind == 'closed';

  Map<String, dynamic> toJson() => {'at': at.toIso8601String(), 'kind': kind, 'message': message, 'stack': stack,
        'screen': screen, 'trail': trail, 'version': version, 'platform': platform};
  factory CrashEntry.fromJson(Map j) => CrashEntry(
        at: DateTime.tryParse('${j['at']}') ?? DateTime.now(),
        kind: '${j['kind'] ?? 'error'}',
        message: '${j['message'] ?? ''}',
        stack: '${j['stack'] ?? ''}',
        screen: '${j['screen'] ?? ''}',
        trail: [for (final t in (j['trail'] as List? ?? const [])) '$t'],
        version: '${j['version'] ?? ''}',
        platform: '${j['platform'] ?? ''}',
      );

  /// Plain text for a bug report.
  String report() => [
        'VALOWISH $version · $platform',
        '${at.toLocal()}',
        closed ? 'The app closed unexpectedly' : 'Error',
        if (screen.isNotEmpty) 'Screen: $screen',
        message,
        if (stack.isNotEmpty) '\n$stack',
        if (trail.isNotEmpty) '\nLast actions:\n${trail.map((t) => '  $t').join('\n')}',
      ].join('\n');
}

class CrashLog extends ChangeNotifier with WidgetsBindingObserver {
  CrashLog._();
  static final CrashLog instance = CrashLog._();

  static const _key = 'valowish_crash_log_v1', _openKey = 'valowish_open_session_v1', _max = 30;
  SharedPreferences? _prefs;
  List<CrashEntry> entries = [];
  final List<String> _trail = [];
  String screen = '';

  /// Set when the last session ended in a crash; the app mentions it once.
  CrashEntry? lastSessionCrash;

  String get _platform => kIsWeb ? 'web' : '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    try {
      entries = [for (final j in (jsonDecode(BigStore.instance.getString(_key) ?? '[]') as List).whereType<Map>()) CrashEntry.fromJson(j)];
    } catch (_) {
      entries = [];
    }
    // The last session was still open in the foreground: it never closed normally.
    final open = _prefs!.getString(_openKey);
    if (open != null) {
      try {
        final j = jsonDecode(open) as Map;
        final e = CrashEntry(
          at: DateTime.tryParse('${j['at']}') ?? DateTime.now(),
          kind: 'closed',
          message: 'VALOWISH closed while it was open (a crash, or the system ended it).'
              '${j['mem'] is num ? '\nMemory: ${j['mem']} MB' : ''}'
              '${j['free'] is num ? ', the phone had ${j['free']} MB free of ${j['ram']}' : ''}'
              '${'${j['mode'] ?? ''}'.isEmpty ? '' : '\nPerformance: ${j['mode']}'}',
          stack: '',
          screen: '${j['screen'] ?? ''}',
          trail: [for (final t in (j['trail'] as List? ?? const [])) '$t'],
          version: '${j['version'] ?? kAppVersionLabel}',
          platform: '${j['platform'] ?? _platform}',
        );
        _add(e);
        lastSessionCrash = e;
        if (!kIsWeb && Platform.isAndroid) _why(e);
      } catch (_) {}
    }
    WidgetsBinding.instance.addObserver(this);
    _markOpen(true);
  }

  /// 39.1: what Android itself wrote down about the crash: its reason
  /// (Android 11 and newer) and the last lines of the native crash log, which
  /// an app may read for itself. Added to the report a moment after the start.
  Future<void> _why(CrashEntry e) async {
    final out = <String>[];
    try {
      final r = await const MethodChannel('valowish/device').invokeMethod<String>('lastExit');
      if (r != null && r.isNotEmpty) out.add('Android says: $r');
    } catch (_) {}
    try {
      final r = await Process.run('logcat', ['-d', '-v', 'time', '-b', 'crash', '-t', '200']).timeout(const Duration(seconds: 6));
      out.addAll(crashLines('${r.stdout}'));
    } catch (_) {}
    if (out.isEmpty) return;
    final i = entries.indexOf(e);
    if (i < 0) return;
    final j = e.toJson()..['stack'] = out.join('\n');
    final full = CrashEntry.fromJson(j);
    entries = [...entries]..[i] = full;
    if (identical(lastSessionCrash, e)) lastSessionCrash = full;
    BigStore.instance.setString(_key, jsonEncode([for (final x in entries) x.toJson()]));
    notifyListeners();
  }

  /// The useful lines of Android's crash log: the signal, the message and the
  /// first steps of the last crash in it.
  static List<String> crashLines(String log) {
    final l = [for (final x in log.split('\n')) x.trimRight()];
    var from = l.lastIndexWhere((x) => x.contains('*** ***') || x.contains('FATAL EXCEPTION'));
    if (from < 0) return const [];
    final keep = RegExp(r'signal \d|Abort message|#\d\d|FATAL EXCEPTION|Exception|Error|^.*AndroidRuntime.*\bat ');
    return [for (final x in l.skip(from)) if (keep.hasMatch(x)) x.length > 220 ? x.substring(0, 220) : x].take(24).toList();
  }

  /// Records what you're doing, so a crash report shows the steps before it.
  void breadcrumb(String what) {
    _trail.add('${_time(DateTime.now())} $what');
    if (_trail.length > 25) _trail.removeAt(0);
    _markOpen(true);
  }

  void setScreen(String name) {
    if (screen == name) return;
    screen = name;
    breadcrumb('opened $name');
  }

  static String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  bool _updating = false;

  /// 30.0.1: an update is being installed, which closes the app on purpose:
  /// don't report it as "closed unexpectedly".
  void updating() {
    breadcrumb('installing an update');
    _updating = true;
    _prefs?.remove(_openKey);
  }

  void _markOpen(bool open) {
    final p = _prefs;
    if (p == null) return;
    if (_updating && open) return;
    if (open) {
      p.setString(_openKey, jsonEncode({'at': DateTime.now().toIso8601String(), 'screen': screen, 'trail': _trail,
          'version': kAppVersionLabel, 'platform': _platform, if (!kIsWeb) 'mem': ProcessInfo.currentRss >> 20, if (phoneRamMb > 0) ...{'free': freeMb(), 'ram': phoneRamMb}, 'mode': perfMode()}));
    } else {
      p.remove(_openKey);
    }
  }

  /// Closing the window (desktop) is a normal exit, not a crash.
  @override
  Future<AppExitResponse> didRequestAppExit() async {
    breadcrumb('closed the app');
    _markOpen(false);
    return AppExitResponse.exit;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // In the background the system may end the app at any time: that's not a crash.
    _markOpen(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) AccountAlerts.instance.markOpened();
  }

  /// 38.0: the phone is short on memory, the most common reason it ends an app.
  @override
  void didHaveMemoryPressure() => breadcrumb('the phone is low on memory');

  void record(Object error, StackTrace? stack, {String? context}) {
    final msg = '$error';
    // Images that fail to download are expected (shown as "no artwork").
    if (msg.contains('NetworkImageLoadException') || msg.contains('HttpException: Invalid statusCode')) return;
    _add(CrashEntry(
      at: DateTime.now(),
      kind: 'error',
      message: context == null ? msg : '$context: $msg',
      stack: _shortStack(stack),
      screen: screen,
      trail: List.of(_trail),
      version: kAppVersionLabel,
      platform: _platform,
    ));
  }

  static String _shortStack(StackTrace? s) {
    if (s == null) return '';
    final lines = '$s'.split('\n').where((l) => l.trim().isNotEmpty).toList();
    return lines.take(18).join('\n');
  }

  void _add(CrashEntry e) {
    // The same error over and over (e.g. every frame) is kept once.
    if (entries.isNotEmpty && entries.first.message == e.message && e.at.difference(entries.first.at).inSeconds.abs() < 30) return;
    entries = [e, ...entries].take(_max).toList();
    BigStore.instance.setString(_key, jsonEncode([for (final x in entries) x.toJson()]));
    notifyListeners();
  }

  void clear() {
    entries = [];
    lastSessionCrash = null;
    BigStore.instance.remove(_key);
    notifyListeners();
  }

  /// No connection (no internet, a host that can't be looked up, a sign-in
  /// refresh that will retry): expected on phones, not a crash to report.
  static bool expectedOffline(Object error) {
    final type = error.runtimeType.toString();
    if (type == 'AuthRetryableFetchException' || type == 'SocketException' || type == 'ClientException') return true;
    final text = '$error';
    return text.contains('Failed host lookup') || text.contains('SocketException') || text.contains('Connection closed before full header');
  }

  /// Hooks into Flutter so every uncaught error is recorded (and still printed).
  void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      if (!expectedOffline(details.exception)) record(details.exception, details.stack, context: details.context?.toDescription());
      if (previous != null) {
        previous(details);
      } else {
        FlutterError.presentError(details);
      }
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      if (!expectedOffline(error)) record(error, stack);
      return true; // handled: keep the app running
    };
  }
}

/// Follows which screen you're on (for crash reports).
class CrashRouteObserver extends NavigatorObserver {
  String _name(Route r) => r.settings.name ?? r.runtimeType.toString().replaceAll(RegExp(r'<.*>'), '');
  @override
  void didPush(Route route, Route? previousRoute) {
    CrashLog.instance.breadcrumb('open ${_name(route)}');
    // 42.1: every page you open earns a little, the ones added later too.
    if (previousRoute != null) Rewards.instance.page();
  }
  @override
  void didPop(Route route, Route? previousRoute) => CrashLog.instance.breadcrumb('close ${_name(route)}');
}
