// VALOWISH 33.0: your Riot data on the website, without signing in to Riot
// again. The website asks one of your own devices (a phone or computer with
// VALOWISH and your Riot account), and that device asks Riot and sends the
// answer back over a live channel.
//
//  • Nothing is saved on a server: messages only pass through.
//  • They're encrypted with a key only your VALOWISH account has.
//  • Your Riot login never leaves your device, and the website can only read:
//    both sides refuse everything that would change something.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:archive/archive.dart' show GZipDecoder, GZipEncoder;
import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart' show AesGcm, Mac, SecretBox, SecretKey;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../data/big_store.dart';
import 'riot_accounts.dart';
import 'riot_client.dart';

/// What the website may ask for: reading only.
bool riotLinkAllows(String method, Uri u) {
  if (u.scheme != 'https') return false;
  final h = u.host, p = u.path;
  if (h.endsWith('.a.pvp.net')) {
    return method == 'GET' || (method == 'POST' && p.startsWith('/store/v3/storefront/')) || (method == 'PUT' && p == '/name-service/v2/players');
  }
  if (h.endsWith('.pp.sgp.pvp.net')) return method == 'GET' && p.startsWith('/mailbox/');
  return h == 'api.account.riotgames.com' && method == 'GET' && p.startsWith('/aliases/');
}

/// Packs a message: JSON, squeezed, encrypted, as text.
class RiotLinkBox {
  RiotLinkBox(String secret)
      : _key = SecretKey(sha256.convert(utf8.encode('vw-riot-key:$secret')).bytes),
        channel = 'vwriot-${sha256.convert(utf8.encode('vw-riot-channel:$secret')).toString().substring(0, 40)}';
  final SecretKey _key;
  final String channel;
  static final _aes = AesGcm.with256bits();
  static List<int> _some(List<int>? x) => x ?? const [];

  Future<String> seal(Map<String, dynamic> m) async {
    final box = await _aes.encrypt(_some(GZipEncoder().encode(utf8.encode(jsonEncode(m)))), secretKey: _key);
    return base64.encode(box.concatenation());
  }

  Future<Map<String, dynamic>?> open(String s) async {
    try {
      final raw = base64.decode(s);
      final box = SecretBox(raw.sublist(12, raw.length - 16), nonce: raw.sublist(0, 12), mac: Mac(raw.sublist(raw.length - 16)));
      final clear = await _aes.decrypt(box, secretKey: _key);
      final j = jsonDecode(utf8.decode(GZipDecoder().decodeBytes(clear)));
      return j is Map ? Map<String, dynamic>.from(j) : null;
    } catch (_) {
      return null; // Not ours, or changed on the way.
    }
  }
}

class RiotLink extends ChangeNotifier {
  RiotLink._();
  static final RiotLink instance = RiotLink._();

  /// Tests: two ends joined directly, without a server.
  @visibleForTesting
  RiotLink.wired(String secret, this._post, {RiotAccounts? riot})
      : _box = RiotLinkBox(secret),
        _joined = true,
        _riot = riot;
  @visibleForTesting
  Future<void> receive(Map p) => _got(p);

  Future<void> Function(Map<String, dynamic> p)? _post;

  static const kSecret = 'riot.link.secret', kOn = 'riotLink.on', _meta = 'riot_link';

  /// Realtime messages stay under Supabase's size limit.
  static const _chunk = 120000;

  final String me = _id();
  static String _id() {
    final r = math.Random.secure();
    return [for (var i = 0; i < 12; i++) r.nextInt(16).toRadixString(16)].join();
  }

  SupabaseClient? _own;
  RealtimeChannel? _ch;
  RiotLinkBox? _box;
  String _secret = '';
  bool _joined = false;
  RiotAccounts? _riot;
  final Map<String, List<String?>> _parts = {};

  /// On a phone or computer: when the website last asked for something.
  DateTime? askedAt;

  // ------------------------------------------------------------ the key

  /// The account's key. The website makes it the first time; the apps only
  /// connect once it exists, so nothing runs for people who never use it.
  static Future<String> secretOf({required bool make}) async {
    final auth = Supabase.instance.client.auth;
    if (auth.currentUser == null) return '';
    final u = (await auth.getUser()).user;
    final s = '${u?.userMetadata?[_meta] ?? ''}';
    if (s.length >= 40 || !make) return s;
    final r = math.Random.secure();
    final fresh = base64Url.encode([for (var i = 0; i < 32; i++) r.nextInt(256)]);
    await auth.updateUser(UserAttributes(data: {_meta: fresh}));
    return fresh;
  }

  Future<void> _join(String secret) async {
    if (secret == _secret && _ch != null) return;
    await stop();
    if (secret.isEmpty) return;
    _secret = secret;
    final box = _box = RiotLinkBox(secret);
    final client = _own ??= SupabaseClient(kSupabaseUrl, kSupabaseKey);
    final ch = _ch = client.channel(box.channel, opts: const RealtimeChannelConfig(self: false));
    _post = (p) => ch.sendBroadcastMessage(event: 'm', payload: p);
    ch
      ..onBroadcast(event: 'm', callback: (m) => _got(m['payload'] is Map ? m['payload'] as Map : m))
      ..subscribe((status, _) {
        if (!identical(ch, _ch)) return;
        final on = status == RealtimeSubscribeStatus.subscribed;
        if (on == _joined) return;
        _joined = on;
        if (on) _riot != null ? _hello() : unawaited(_send({'t': 'hi'}));
        notifyListeners();
      });
  }

  /// Tells the website this device is leaving.
  Future<void> goodbye() => _send({'t': 'bye', 'h': me});

  Future<void> stop() async {
    final ch = _ch;
    if (ch == null) return;
    if (_riot != null && _joined) await goodbye();
    _ch = null;
    _post = null;
    _box = null;
    _secret = '';
    _joined = false;
    _parts.clear();
    try {
      await _own?.removeChannel(ch);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _send(Map<String, dynamic> m) async {
    final box = _box, post = _post;
    if (box == null || post == null) return;
    final s = await box.seal(m);
    final id = _id(), n = (s.length / _chunk).ceil();
    for (var k = 0; k < n; k++) {
      try {
        await post({'i': id, 'k': k, 'n': n, 'd': s.substring(k * _chunk, math.min(s.length, (k + 1) * _chunk))});
      } catch (_) {}
    }
  }

  Future<void> _got(Map p) async {
    final id = '${p['i']}', n = (p['n'] as num?)?.toInt() ?? 0, k = (p['k'] as num?)?.toInt() ?? 0, d = p['d'];
    if (n < 1 || n > 60 || k < 0 || k >= n || d is! String) return;
    var text = d;
    if (n > 1) {
      if (_parts.length > 40) _parts.remove(_parts.keys.first);
      final l = _parts.putIfAbsent(id, () => List.filled(n, null));
      if (l.length != n) return;
      l[k] = d;
      if (l.contains(null)) return;
      _parts.remove(id);
      text = l.join();
    }
    final m = await _box?.open(text);
    if (m == null) return;
    _riot != null ? _asked(m) : _answered(m);
  }

  // ------------------------------------------------------------ phone or computer

  /// This device answers for its Riot accounts from now on.
  Future<void> host(RiotAccounts riot, String secret) async {
    _riot = riot;
    await _join(secret);
  }

  /// Tells an open website which accounts are here (again when they change).
  void _hello() {
    final r = _riot;
    if (r == null || !_joined) return;
    unawaited(_send({
      't': 'host',
      'h': me,
      'a': [
        for (final a in r.accounts)
          if (!a.linked && !a.needsSignIn) {'puuid': a.puuid, 'gameName': a.gameName, 'tagLine': a.tagLine, 'region': a.region},
      ],
    }));
  }

  String _told = '';
  void accountsChanged() {
    final now = [for (final a in _riot?.accounts ?? const <RiotAccount>[]) '${a.puuid}${a.needsSignIn}'].join(',');
    if (now == _told) return;
    _told = now;
    _hello();
  }

  int _busy = 0;
  final List<Completer<void>> _line = [];

  Future<void> _asked(Map<String, dynamic> m) async {
    if (m['t'] == 'hi') return _hello();
    if (m['t'] != 'ask' || m['h'] != me) return;
    askedAt = DateTime.now();
    notifyListeners();
    // Four at a time, like the app itself: Riot limits quick requests.
    if (_busy >= 4) {
      final c = Completer<void>();
      _line.add(c);
      await c.future;
    }
    _busy++;
    final out = <String, dynamic>{'t': 'answer', 'id': m['id']};
    try {
      final r = _riot!;
      final a = r.byId('${m['p']}');
      final method = '${m['m']}', uri = Uri.parse('${m['u']}');
      if (a == null || a.linked) throw RiotException('That Riot account isn\'t on this device any more.');
      if (!riotLinkAllows(method, uri)) throw RiotException(kReadOnly);
      final req = http.Request(method, uri)..headers.addAll(await r.client.headersFor(a));
      if (m['b'] is String && method != 'GET') req.body = m['b'] as String;
      final res = await http.Response.fromStream(await r.client.httpClient.send(req));
      out
        ..['s'] = res.statusCode
        ..['b'] = utf8.decode(res.bodyBytes, allowMalformed: true);
    } on RiotException catch (e) {
      out['e'] = e.message;
    } catch (_) {
      out['e'] = 'Your device couldn\'t reach Riot. Check its connection.';
    } finally {
      _busy--;
      if (_line.isNotEmpty) _line.removeAt(0).complete();
    }
    await _send(out);
  }

  // ------------------------------------------------------------ the website

  static const kReadOnly = 'The website only shows your Riot data. Change this in the VALOWISH app.';
  static const kOpenApp = 'Open VALOWISH on your phone or computer to load this. Your Riot login stays there.';

  /// Devices that are answering now, and the accounts each one has.
  final Map<String, List<Map>> _hosts = {};
  final Map<String, Completer<Map<String, dynamic>>> _waiting = {};
  void Function(List<RiotAccount> accounts)? onAccounts;
  bool get live => _hosts.isNotEmpty;
  DateTime? _quiet;
  Completer<void>? _someone;

  /// The website looks for your devices.
  Future<void> look() async {
    if (_ch == null) await _join(await secretOf(make: true));
  }

  /// Asks again, after opening the app on a device.
  Future<void> again() async {
    _quiet = null;
    _post == null ? await look() : await _send({'t': 'hi'});
  }

  void _answered(Map<String, dynamic> m) {
    switch (m['t']) {
      case 'host':
        _hosts['${m['h']}'] = [for (final x in m['a'] as List? ?? const []) if (x is Map) x];
        _quiet = null;
        _someone?.complete();
        _someone = null;
        final seen = <String>{};
        onAccounts?.call([
          for (final h in _hosts.values)
            for (final a in h)
              if (seen.add('${a['puuid']}')) RiotAccount.linkedTo('${a['puuid']}', '${a['gameName']}', '${a['tagLine']}', '${a['region']}'),
        ]);
        notifyListeners();
      case 'bye':
        if (_hosts.remove('${m['h']}') != null) notifyListeners();
      case 'answer':
        _waiting.remove('${m['id']}')?.complete(m);
    }
  }

  String? _hostFor(String puuid) => _hosts.entries.where((e) => e.value.any((a) => a['puuid'] == puuid)).firstOrNull?.key;

  /// One request through your device. Null when none of them answers.
  Future<Map<String, dynamic>?> ask(String puuid, String method, Uri u, String body) async {
    var h = _hostFor(puuid);
    if (h == null) {
      final q = _quiet;
      if (q != null && DateTime.now().difference(q).inSeconds < 20) return null;
      final wait = _someone ??= Completer<void>();
      await again();
      await wait.future.timeout(const Duration(seconds: 6), onTimeout: () {});
      h = _hostFor(puuid);
      if (h == null) {
        _quiet = DateTime.now();
        return null;
      }
    }
    final id = _id();
    final c = _waiting[id] = Completer<Map<String, dynamic>>();
    await _send({'t': 'ask', 'h': h, 'id': id, 'p': puuid, 'm': method, 'u': '$u', if (body.isNotEmpty) 'b': body});
    try {
      return await c.future.timeout(const Duration(seconds: 25));
    } on TimeoutException {
      _waiting.remove(id);
      // Closed without saying so.
      if (_hosts.remove(h) != null) notifyListeners();
      return null;
    }
  }
}

/// The website's connection to Riot: through your own device, or the copy this
/// browser kept from last time.
class RiotLinkHttp extends http.BaseClient {
  RiotLinkHttp({http.Client? inner, RiotLink? link})
      : _inner = inner ?? http.Client(),
        _link = link ?? RiotLink.instance;
  final RiotLink _link;
  final http.Client _inner;
  static const _keep = 'riot.link.copy.';
  final Map<String, Future<(int, String)>> _open = {};

  static bool _riot(Uri u) => u.host.endsWith('.pvp.net') || u.host.endsWith('.riotgames.com');

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!_riot(request.url)) return _inner.send(request);
    if (!riotLinkAllows(request.method, request.url)) throw RiotException(RiotLink.kReadOnly);
    final puuid = (request.headers['Authorization'] ?? request.headers['authorization'] ?? '').replaceFirst('Bearer ${RiotAccount.kLinked}', '');
    final body = request is http.Request ? request.body : '';
    final key = '$puuid|${request.method}|${request.url}|$body';
    final (status, text) = await (_open[key] ??= _load(key, puuid, request.method, request.url, body).whenComplete(() {
      _open.remove(key);
    }));
    return http.StreamedResponse(Stream.value(utf8.encode(text)), status, request: request, headers: const {'content-type': 'application/json; charset=utf-8'});
  }

  Future<(int, String)> _load(String key, String puuid, String method, Uri u, String body) async {
    final r = await _link.ask(puuid, method, u, body);
    if (r != null && r['e'] == null) {
      final s = (r['s'] as num?)?.toInt() ?? 502, b = '${r['b'] ?? ''}';
      if (s == 200) await _save(key, u, b);
      return (s, b);
    }
    final old = await _saved(key);
    if (old != null) return (200, old);
    throw RiotException('${r?['e'] ?? RiotLink.kOpenApp}');
  }

  static String _k(String key) => '$_keep${sha256.convert(utf8.encode(key)).toString().substring(0, 24)}';

  /// Keeps the latest answers in this browser (not live matches or big ones).
  Future<void> _save(String key, Uri u, String b) async {
    if (b.length > 90000 || u.host.startsWith('glz-')) return;
    try {
      final p = await SharedPreferences.getInstance();
      final k = _k(key);
      final all = (p.getStringList('riot.link.copies') ?? [])..remove(k);
      all.add(k);
      while (all.length > 60) {
        await BigStore.instance.remove(all.removeAt(0));
      }
      await BigStore.instance.setString(k, jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'b': b}));
      await p.setStringList('riot.link.copies', all);
    } catch (_) {} // The browser is full or blocks storage.
  }

  Future<String?> _saved(String key) async {
    try {
      final j = jsonDecode(BigStore.instance.getString(_k(key)) ?? '') as Map;
      return agedCopy('${j['b']}', (DateTime.now().millisecondsSinceEpoch - (j['at'] as num)) ~/ 1000);
    } catch (_) {
      return null;
    }
  }

  /// Forgets every kept answer (you logged out).
  static Future<void> forget() async {
    final p = await SharedPreferences.getInstance();
    for (final k in p.getStringList('riot.link.copies') ?? const <String>[]) {
      await BigStore.instance.remove(k);
    }
    await p.remove('riot.link.copies');
  }
}

/// A kept answer [seconds] later: its countdowns moved on. Null when a store in
/// it has refreshed since, so an old store never shows as today's.
String? agedCopy(String body, int seconds) {
  final j = jsonDecode(body);
  if (j is! Map || j['SkinsPanelLayout'] is! Map) return body;
  final left = ((j['SkinsPanelLayout'] as Map)['SingleItemOffersRemainingDurationInSeconds'] as num?)?.toInt() ?? 0;
  if (left <= seconds) return null;
  void walk(dynamic x) {
    if (x is Map) {
      for (final k in x.keys.toList()) {
        final v = x[k];
        if (v is num && '$k'.contains('Remaining') && '$k'.endsWith('InSeconds')) {
          x[k] = math.max(0, v.toInt() - seconds);
        } else {
          walk(v);
        }
      }
    } else if (x is List) {
      x.forEach(walk);
    }
  }

  walk(j);
  return jsonEncode(j);
}
