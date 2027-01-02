// VALOWISH 46.0: the Windows script that gives every VALOWISH shortcut the
// picked icon. On its own, so it can be tried on a real Windows machine.
import 'dart:convert';

/// Changes the icon of every shortcut that opens [exe]: desktop, Start menu and
/// taskbar pin. Prints "ok=(changed) failed=(not changed)". [extra] is one more
/// folder to look in.
String shortcutScript(String exe, String icon, {String extra = ''}) {
  String q(String s) => "'${s.replaceAll("'", "''")}'";
  return [
    r'$ErrorActionPreference = "SilentlyContinue"',
    r'$sh = New-Object -ComObject WScript.Shell',
    '\$exe = ${q(exe)}',
    '\$icon = ${q(icon)}',
    '\$extra = ${q(extra)}',
    r'$pins = Join-Path $env:APPDATA "Microsoft\Internet Explorer\Quick Launch"',
    r'$dirs = @([Environment]::GetFolderPath("Desktop"), [Environment]::GetFolderPath("CommonDesktopDirectory"), [Environment]::GetFolderPath("Programs"), [Environment]::GetFolderPath("CommonPrograms"), $pins, $extra)',
    r'$ok = 0; $failed = 0; $paths = @()',
    r'foreach ($d in $dirs) { if ($d -and (Test-Path -LiteralPath $d)) { foreach ($f in (Get-ChildItem -LiteralPath $d -Filter "*.lnk" -Recurse -Force)) {',
    r'  $l = $sh.CreateShortcut($f.FullName); $t = [string]$l.TargetPath',
    // A pin can still point to the folder an older VALOWISH was in.
    r'  $mine = ($t -ieq $exe) -or ($f.Name -like "VALOWISH*" -and $t -like "*\VALOWISH.exe" -and -not (Test-Path -LiteralPath $t))',
    r'  if (-not $mine) { continue }',
    r'  if ($t -ine $exe) { $l.TargetPath = $exe; $l.WorkingDirectory = Split-Path $exe }',
    r'  $l.IconLocation = $icon',
    r'  try { $l.Save() } catch {}',
    r'  if ($sh.CreateShortcut($f.FullName).IconLocation -ieq $icon) { $ok++; $paths += $f.FullName } else { $failed++ }',
    r'} } }',
    // Windows keeps showing the old picture until it is told.
    r'''Add-Type -Namespace Vw -Name Shell -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern void SHChangeNotify(int e, uint f, string a, IntPtr b); [DllImport("shell32.dll", EntryPoint = "SHChangeNotify")] public static extern void All(int e, uint f, IntPtr a, IntPtr b);' ''',
    r'foreach ($p in $paths) { [Vw.Shell]::SHChangeNotify(0x2000, 0x1005, $p, [IntPtr]::Zero) }',
    r'[Vw.Shell]::All(0x08000000, 0x1000, [IntPtr]::Zero, [IntPtr]::Zero)',
    r'ie4uinit.exe -show',
    r'Write-Output "ok=$ok failed=$failed"',
  ].join('\n');
}

/// How PowerShell takes a script whole, quotes included.
List<String> shortcutArgs(String script) => [
      '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', //
      base64Encode([for (final c in script.codeUnits) ...[c & 255, c >> 8]]),
    ];

/// What the script printed: (changed, not changed), null when it didn't finish.
(int, int)? shortcutResult(String out) {
  final m = RegExp(r'ok=(\d+) failed=(\d+)').firstMatch(out);
  return m == null ? null : (int.parse(m[1]!), int.parse(m[2]!));
}
