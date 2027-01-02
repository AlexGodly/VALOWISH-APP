// Tries the shortcut script on a real Windows machine (see .github/workflows/try.yml).
import 'dart:io';

import '../lib/src/platform/shortcut_script.dart';

Future<void> main(List<String> a) async {
  final exe = a[0], icon = '${a[1]},0', dir = a[2];
  final r = await Process.run('powershell', shortcutArgs(shortcutScript(exe, icon, extra: dir)));
  stdout.writeln('out: ${r.stdout}\nerr: ${r.stderr}');
  final got = shortcutResult('${r.stdout}');
  stdout.writeln(got);
  if (got == null || got.$1 != int.parse(a[3]) || got.$2 != 0) exit(1);
}
