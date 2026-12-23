// VALOWISH 9.0: the live in-match board (kills, deaths, assists, credits, weapon,
// shield, ult points) from the optional VALOWISH Overwolf add-on on Windows.
//
// Riot keeps these numbers inside the game during a match; only Overwolf's game
// events read them. The add-on sends them:
//   • to VALOWISH on the same PC, over 127.0.0.1:47391 (never leaves the computer);
//   • to your phone through a Supabase Realtime broadcast on a channel named
//     after your private live code: messages pass through, nothing is stored.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_data.dart';
import 'json_util.dart';

class BoardPlayer {
  BoardPlayer(Map j)
      : puuid = '${j['player_id'] ?? ''}'.toLowerCase(),
        name = '${j['name'] ?? ''}',
        agent = '${j['character'] ?? ''}',
        team = int.tryParse('${j['team'] ?? ''}') ?? -1,
        teammate = j['teammate'] == true || '${j['teammate']}' == 'true',
        isLocal = j['is_local'] == true || '${j['is_local']}' == 'true',
        alive = j['alive'] != false && '${j['alive']}' != 'false',
        kills = int.tryParse('${j['kills'] ?? ''}') ?? 0,
        deaths = int.tryParse('${j['deaths'] ?? ''}') ?? 0,
        assists = int.tryParse('${j['assists'] ?? ''}') ?? 0,
        money = int.tryParse('${j['money'] ?? ''}'),
        shield = int.tryParse('${j['shield'] ?? ''}') ?? 0,
        weapon = '${j['weapon'] ?? ''}',
        spike = j['spike'] == true || '${j['spike']}' == 'true',
        ult = int.tryParse('${j['ult_points'] ?? ''}') ?? 0,
        ultMax = int.tryParse('${j['ult_max'] ?? ''}') ?? 0;
  final String puuid, name, agent, weapon;
  final int team, kills, deaths, assists, shield, ult, ultMax;
  final int? money;
  final bool teammate, isLocal, alive, spike;

  /// Shield as Overwolf reports it: 1 light (25), 2 heavy (50), 4 regen (25).
  String get shieldLabel => switch (shield) { 1 => 'LIGHT', 2 => 'HEAVY', 4 => 'REGEN', _ => '' };
  int get shieldPoints => switch (shield) { 1 || 4 => 25, 2 => 50, _ => 0 };
}

class LiveBoard extends ChangeNotifier {
  LiveBoard._();
  static final LiveBoard instance = LiveBoard._();
  static const port = 47391;

  final Map<String, BoardPlayer> players = {};
  int round = 0, won = 0, lost = 0;
  int? ping;
  String phase = '', map = '', mode = '', me = '', matchId = '', source = '';
  DateTime? at;

  HttpServer? _server;
  RealtimeChannel? _channel;
  String _channelCode = '';
  String Function()? _code;

  /// Data newer than 30 seconds.
  bool get live => at != null && DateTime.now().difference(at!).inSeconds < 30;
  /// The add-on talked to this PC in the last two minutes.
  DateTime? addonSeen;
  bool get addonConnected => addonSeen != null && DateTime.now().difference(addonSeen!).inMinutes < 2;

  BoardPlayer? of(String puuid) => live ? players[puuid.toLowerCase()] : null;

  void apply(Map raw, {required String from}) {
    final j = raw['payload'] is Map ? raw['payload'] as Map : raw;
    final list = asList(j['players']);
    if (list.isEmpty && j['round'] == null) return;
    players
      ..clear()
      ..addEntries([for (final p in list.whereType<Map>()) MapEntry('${p['player_id'] ?? p['name']}'.toLowerCase(), BoardPlayer(p))]);
    round = int.tryParse('${j['round'] ?? ''}') ?? round;
    final sc = asMap(j['score']);
    won = int.tryParse('${sc['won'] ?? ''}') ?? won;
    lost = int.tryParse('${sc['lost'] ?? ''}') ?? lost;
    ping = int.tryParse('${j['ping'] ?? ''}') ?? ping;
    phase = '${j['phase'] ?? phase}';
    map = '${j['map'] ?? map}';
    mode = '${j['mode'] ?? mode}';
    me = '${j['me'] ?? me}'.toLowerCase();
    matchId = '${j['match'] ?? matchId}';
    source = from;
    at = DateTime.now();
    notifyListeners();
  }

  void clear() {
    players.clear();
    at = null;
    notifyListeners();
  }

  /// Desktop (Windows mostly): listen for the add-on on this PC only.
  Future<void> startLocal(String Function() code) async {
    _code = code;
    if (kIsWeb || _server != null || !(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) return;
    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
      _server!.listen(_handle, onError: (_) {});
    } catch (_) {
      _server = null;
    }
  }

  /// 11.0: stops listening for the add-on on this PC (Use the add-on is off).
  Future<void> stopLocal() async {
    final sv = _server;
    _server = null;
    addonSeen = null;
    try {
      await sv?.close(force: true);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _handle(HttpRequest r) async {
    final res = r.response;
    res.headers
      ..set('Access-Control-Allow-Origin', '*')
      ..set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
      ..set('Access-Control-Allow-Headers', 'Content-Type')
      ..contentType = ContentType.json;
    try {
      if (r.method == 'OPTIONS') {
        res.statusCode = 204;
      } else if (r.method == 'GET') {
        addonSeen = DateTime.now();
        res.write(jsonEncode({'app': 'VALOWISH', 'code': _code?.call() ?? ''}));
        notifyListeners();
      } else if (r.method == 'POST' && r.uri.path == '/live') {
        final body = await utf8.decoder.bind(r).join();
        if (body.length < 200000) {
          final j = jsonDecode(body);
          if (j is Map) {
            addonSeen = DateTime.now();
            if (j['players'] != null || j['round'] != null) apply(j, from: 'pc');
            if (j['ended'] == true) clear();
          }
        }
        res.write(jsonEncode({'ok': true, 'code': _code?.call() ?? ''}));
      } else {
        res.statusCode = 404;
      }
    } catch (_) {
      res.statusCode = 400;
    }
    await res.close();
  }

  /// Phones and other devices: follow the board the add-on relays, while Live is open.
  void listenRemote(String code) {
    if (code.isEmpty || code == _channelCode) return;
    stopRemote();
    try {
      _channelCode = code;
      _channel = Supabase.instance.client.channel('vwlive-$code')
        ..onBroadcast(event: 'board', callback: (m) => apply(m, from: 'relay'))
        ..subscribe();
    } catch (_) {
      _channel = null;
      _channelCode = '';
    }
  }

  void stopRemote() {
    final c = _channel;
    _channel = null;
    _channelCode = '';
    if (c != null) {
      try {
        Supabase.instance.client.removeChannel(c);
      } catch (_) {}
    }
  }
}

/// Your private live code (synced in your own VALOWISH data): the add-on uses it
/// to relay the board to your phone. Anyone without it can't follow your games.
String liveCode(AppData d) {
  final cur = '${d.root['liveCode'] ?? ''}';
  if (cur.length >= 12) return cur;
  const chars = 'abcdefghjkmnpqrstuvwxyz23456789';
  final r = Random.secure();
  final code = List.generate(16, (_) => chars[r.nextInt(chars.length)]).join();
  d.root['liveCode'] = code;
  d.save();
  return code;
}
