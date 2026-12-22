// VALOWISH 9.0 on Windows, macOS and Linux: closing the window keeps VALOWISH in
// the tray (menu bar on Mac), so Riot messages and friend alerts keep coming.
// Tray menu: Open VALOWISH, Quit. Off in Settings → Notifications: closing quits.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'chat_watch.dart';

class DesktopTray with TrayListener, WindowListener {
  DesktopTray._();
  static final DesktopTray instance = DesktopTray._();

  static bool get supported => !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
  bool _ready = false, _quitting = false;

  Future<void> init() async {
    if (!supported || _ready) return;
    try {
      await windowManager.ensureInitialized();
      windowManager.addListener(this);
      await apply();
      await trayManager.setIcon(Platform.isWindows ? 'assets/branding/valowish-tray.ico' : 'assets/branding/valowish-tray.png');
      if (!Platform.isLinux) await trayManager.setToolTip('VALOWISH');
      await trayManager.setContextMenu(Menu(items: [
        MenuItem(key: 'open', label: 'Open VALOWISH'),
        MenuItem.separator(),
        MenuItem(key: 'quit', label: 'Quit VALOWISH'),
      ]));
      trayManager.addListener(this);
      _ready = true;
    } catch (_) {}
  }

  /// Closing hides to the tray only while "Keep running in the background" is on.
  Future<void> apply() async {
    if (!supported) return;
    try {
      final p = await SharedPreferences.getInstance();
      await windowManager.setPreventClose(SocialNotifyPrefs.background(p));
    } catch (_) {}
  }

  Future<void> _show() async {
    try {
      await windowManager.show();
      await windowManager.focus();
      ChatWatch.instance.appVisible = true;
    } catch (_) {}
  }

  Future<void> _quit() async {
    _quitting = true;
    try {
      await ChatWatch.instance.stop();
      await trayManager.destroy();
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (_) {
      exit(0);
    }
  }

  @override
  void onWindowClose() async {
    if (_quitting) return;
    try {
      if (await windowManager.isPreventClose()) {
        await windowManager.hide();
        ChatWatch.instance.appVisible = false;
      }
    } catch (_) {}
  }

  @override
  void onTrayIconMouseDown() => _show();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'open') _show();
    if (menuItem.key == 'quit') _quit();
  }
}
