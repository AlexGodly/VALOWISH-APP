import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../config.dart' show kAppVersionLabel;
import '../ui/app_icon.dart';
import 'shortcut_script.dart';

final List<String> places = [
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) 'window',
  if (Platform.isWindows) 'shortcut',
  if (Platform.isAndroid || Platform.isIOS) 'phone',
  'discord',
];

const _android = MethodChannel('valowish/device'), _apple = MethodChannel('valowish/icon');

Future<void> put(String place, String name, {required bool first}) async {
  switch (place) {
    case 'phone':
      if (Platform.isAndroid) {
        await _android.invokeMethod('icon', name.replaceFirst('-', '_'));
      } else {
        // The app comes with one dark and one light "Theme" icon on iPhone.
        final n = name.replaceFirst('theme_valorant', 'theme').replaceFirst('theme_dark', 'theme');
        await _apple.invokeMethod('home', n.isEmpty ? '' : 'vw-$n');
      }
    case 'window':
      if (name.isEmpty && first) return;
      if (Platform.isMacOS) {
        await _apple.invokeMethod('dock', name.isEmpty ? null : await iconPixels(512));
        return;
      }
      if (name.isEmpty) {
        final own = '${File(Platform.resolvedExecutable).parent.path}/data/flutter_assets/assets/branding/valowish-tray.${Platform.isWindows ? 'ico' : 'png'}';
        await windowManager.setIcon(own);
        await trayManager.setIcon(own);
        return;
      }
      final f = await _file(name);
      await windowManager.setIcon(f);
      await trayManager.setIcon(f);
    case 'shortcut':
      // 46.0: an update writes new shortcuts with VALOWISH's own icon, so this is
      // done again after each one, and again until every shortcut has it.
      final done = File('${(await getApplicationSupportDirectory()).path}/icons/shortcuts.txt');
      final was = await done.exists() ? await done.readAsString() : '';
      if (name.isEmpty && was.isEmpty && first) return;
      final now = '$name $kAppVersionLabel';
      if (was == now) return;
      final r = await _shortcuts(name.isEmpty ? '${Platform.resolvedExecutable},0' : '${await _file(name)},0');
      await done.parent.create(recursive: true);
      await done.writeAsString(r != null && r.$1 > 0 && r.$2 == 0 ? now : 'again');
  }
}

/// The picked icon as a file. Its name says which one it is: Windows keeps the
/// old picture when a file changes under the same name.
Future<String> _file(String name) async {
  final f = File('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}icons${Platform.pathSeparator}$name.${Platform.isWindows ? 'ico' : 'png'}');
  if (await f.exists()) return f.path;
  await f.parent.create(recursive: true);
  await f.writeAsBytes(Platform.isWindows
      ? packIco({for (final n in const [16, 20, 24, 32, 48, 64]) n: await iconPixels(n, png: false)}, await iconPixels(256))
      : await iconPixels(256));
  return f.path;
}

/// The icon of every VALOWISH shortcut of this copy of the app. Shortcuts that
/// aren't there are not made.
Future<(int, int)?> _shortcuts(String icon) async {
  final r = await Process.run('powershell', shortcutArgs(shortcutScript(Platform.resolvedExecutable, icon))).timeout(const Duration(seconds: 60));
  return shortcutResult('${r.stdout}');
}
