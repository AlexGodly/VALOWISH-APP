import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../ui/app_icon.dart';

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
      final done = File('${(await getApplicationSupportDirectory()).path}/icons/shortcut.txt');
      // Changing shortcuts takes a moment, so only when it isn't done already.
      final was = await done.exists() ? await done.readAsString() : '';
      if (was == name) return;
      await _shortcuts(name.isEmpty ? '${Platform.resolvedExecutable},0' : '${await _file(name)},0');
      await done.parent.create(recursive: true);
      await done.writeAsString(name);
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

/// The icon of every VALOWISH shortcut of this copy of the app: desktop, Start
/// menu and taskbar pin. Shortcuts that aren't there are not made.
Future<void> _shortcuts(String icon) async {
  String q(String s) => "'${s.replaceAll("'", "''")}'";
  final script = [
    r'$sh = New-Object -ComObject WScript.Shell',
    '\$exe = ${q(Platform.resolvedExecutable)}',
    r"$dirs = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'), [Environment]::GetFolderPath('Programs'), (Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'))",
    r"foreach ($d in $dirs) { if ($d -and (Test-Path $d)) { Get-ChildItem -Path $d -Filter 'VALOWISH*.lnk' -Recurse -ErrorAction SilentlyContinue | ForEach-Object { try { $l = $sh.CreateShortcut($_.FullName); if ($l.TargetPath -ieq $exe) { "
        '\$l.IconLocation = ${q(icon)}; '
        r'$l.Save() } } catch {} } } }',
    'ie4uinit.exe -show',
  ].join('\n');
  await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', script]).timeout(const Duration(seconds: 30));
}
