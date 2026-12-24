import 'dart:convert';
import 'dart:io';

/// Reads the Riot Client's lockfile and asks its local API for the session.
Future<({String access, String puuid})?> localRiotSession() async {
  if (!Platform.isWindows) return null;
  final base = Platform.environment['LOCALAPPDATA'];
  if (base == null) return null;
  final f = File('$base\\Riot Games\\Riot Client\\Config\\lockfile');
  if (!await f.exists()) return null;
  try {
    final parts = (await f.readAsString()).trim().split(':');
    if (parts.length < 5) return null;
    final port = parts[2], password = parts[3], scheme = parts[4];
    final client = HttpClient()
      ..badCertificateCallback = ((cert, host, p) => host == '127.0.0.1')
      ..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.getUrl(Uri.parse('$scheme://127.0.0.1:$port/entitlements/v1/token'));
      req.headers.set('Authorization', 'Basic ${base64Encode(utf8.encode('riot:$password'))}');
      final res = await req.close().timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
      final access = '${j['accessToken'] ?? ''}', puuid = '${j['subject'] ?? ''}';
      if (access.isEmpty || puuid.isEmpty) return null;
      return (access: access, puuid: puuid);
    } finally {
      client.close(force: true);
    }
  } catch (_) {
    return null;
  }
}
