// VALOWISH 34.0 on Windows, macOS and Linux: the window itself. VALOWISH's own
// title bar instead of the system's, windowed / full screen / full screen
// windowed with Alt+Enter, and which graphics card Windows uses.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../data/store_prefs.dart';
import 'minimize_web.dart' if (dart.library.ffi) 'minimize_io.dart';

class AppWindow extends ChangeNotifier with WindowListener {
  AppWindow._();
  static final AppWindow instance = AppWindow._();

  static bool get supported => !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
  static const modes = [
    ('windowed', 'Windowed', 'A normal window you can move and resize.'),
    ('full', 'Full screen', 'Covers the whole screen. Like in games, it steps aside when you switch to another app.'),
    ('borderless', 'Full screen windowed', 'Covers the whole screen and stays there while you use another app or screen.'),
  ];

  /// Shows a short note (set by the app).
  static void Function(String text)? say;

  bool _ready = false, maximized = false, full = false;
  bool? _bar;
  String _mode = 'windowed';

  /// What Alt+Enter goes to and comes back from.
  String _lastFull = 'full';

  bool get showBar => supported && _bar == true && !full;
  StorePrefs get _p => StorePrefs.instance;

  /// Before the first picture, so the system's bar is never seen.
  Future<void> init() async {
    if (!supported || _ready) return;
    try {
      await windowManager.ensureInitialized();
      windowManager.addListener(this);
      _ready = true;
      await _applyBar();
      maximized = await windowManager.isMaximized();
      HardwareKeyboard.instance.addHandler(_key);
      _p.addListener(_changed);
    } catch (_) {
      _bar = false;
    }
  }

  /// The way you left it, once the window is on the screen.
  Future<void> restore() async {
    if (!_ready) return;
    await _applyMode();
  }

  void _changed() {
    _applyBar();
    _applyMode();
  }

  Future<void> _applyBar() async {
    final own = _p.on('window.bar');
    if (_bar == own) return;
    _bar = own;
    try {
      await windowManager.setTitleBarStyle(own ? TitleBarStyle.hidden : TitleBarStyle.normal, windowButtonVisibility: !own);
    } catch (_) {
      _bar = false;
    }
    notifyListeners();
  }

  Future<void> _applyMode() async {
    final m = _p.get<String>('window.mode');
    if (m == _mode) return;
    _mode = m;
    if (m != 'windowed') _lastFull = m;
    try {
      await windowManager.setFullScreen(m != 'windowed');
      // Windows doesn't say when it happened, so it's set here.
      _set(fs: m != 'windowed');
      if (m != 'windowed') say?.call('Alt+Enter or F11 leaves full screen');
    } catch (_) {}
  }

  void toggleFull() => _p.put('window.mode', _p.get<String>('window.mode') == 'windowed' ? _lastFull : 'windowed');

  bool _key(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final enter = e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter;
    if ((enter && HardwareKeyboard.instance.isAltPressed) || e.logicalKey == LogicalKeyboardKey.f11) {
      toggleFull();
      return true;
    }
    return false;
  }

  Future<void> minimize() => windowManager.minimize();
  Future<void> close() => windowManager.close();
  Future<void> toggleMaximize() async => await windowManager.isMaximized() ? windowManager.unmaximize() : windowManager.maximize();

  @override
  void onWindowMaximize() => _set(max: true);
  @override
  void onWindowUnmaximize() => _set(max: false);
  @override
  void onWindowEnterFullScreen() => _set(fs: true);
  @override
  void onWindowLeaveFullScreen() {
    _set(fs: false);
    // Left another way (the green button on a Mac): the setting follows.
    if (_mode != 'windowed') {
      _mode = 'windowed';
      _p.put('window.mode', 'windowed');
    }
  }

  @override
  void onWindowBlur() async {
    if (!full || _mode != 'full' || !Platform.isWindows) return;
    try {
      minimizeWindow(await windowManager.getId());
    } catch (_) {}
  }

  void _set({bool? max, bool? fs}) {
    maximized = max ?? maximized;
    full = fs ?? full;
    notifyListeners();
  }
}

/// Which graphics card Windows gives VALOWISH: Windows' own setting (Settings ›
/// Display › Graphics), for this app only.
class GraphicsCard {
  static bool get supported => !kIsWeb && Platform.isWindows;
  static const choices = [
    ('auto', 'Let Windows choose', 'The normal setting.'),
    ('fast', 'High performance', 'The dedicated card (NVIDIA, AMD or Intel Arc), if this PC has one. Uses more power.'),
    ('save', 'Power saving', 'The graphics built into the processor. Better for a laptop on battery, and leaves the big card to your game.'),
  ];
  static const _path = r'HKCU\Software\Microsoft\DirectX\UserGpuPreferences';

  /// True when Windows took it. Used from the next start of VALOWISH.
  static Future<bool> set(String choice) async {
    if (!supported) return false;
    final exe = Platform.resolvedExecutable;
    try {
      final r = choice == 'auto'
          ? await Process.run('reg', ['delete', _path, '/v', exe, '/f'])
          : await Process.run('reg', ['add', _path, '/v', exe, '/t', 'REG_SZ', '/d', 'GpuPreference=${choice == 'fast' ? 2 : 1};', '/f']);
      // Nothing to remove is fine too.
      final ok = r.exitCode == 0 || choice == 'auto';
      if (ok) await StorePrefs.instance.put('perf.gpu', choice);
      return ok;
    } catch (_) {
      return false;
    }
  }

  static Future<List<String>>? _names;

  /// The cards in this PC.
  static Future<List<String>> names() => _names ??= () async {
        if (!supported) return const <String>[];
        try {
          final r = await Process.run('powershell', ['-NoProfile', '-Command', '(Get-CimInstance Win32_VideoController).Name']).timeout(const Duration(seconds: 12));
          return [for (final x in '${r.stdout}'.split('\n')) if (x.trim().isNotEmpty) x.trim()];
        } catch (_) {
          return const <String>[];
        }
      }();
}
