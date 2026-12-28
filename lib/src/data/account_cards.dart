// What the Riot account cards show: player card, level, rank, plus your own
// nickname and pin. Kept on this device per Riot account.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../riot/riot_client.dart';

class AccountCard {
  AccountCard({this.nick = '', this.pinned = false, this.card = '', this.title = '', int? level, this.tier, this.at, this.xp})
      : level = level == null || level <= 0 ? null : level;
  final String nick, card, title;
  final bool pinned;
  /// Null until Riot gives a real level (never 0).
  final int? level, tier;
  final DateTime? at;
  /// Level, XP into it and the XP of recent matches (account-xp).
  final AccountXp? xp;

  AccountCard copyWith({String? nick, bool? pinned, String? card, String? title, int? level, int? tier, DateTime? at, AccountXp? xp}) =>
      AccountCard(nick: nick ?? this.nick, pinned: pinned ?? this.pinned, card: card ?? this.card, title: title ?? this.title, level: level ?? this.level, tier: tier ?? this.tier, at: at ?? this.at, xp: xp ?? this.xp);

  Map<String, dynamic> toJson() => {'nick': nick, 'pinned': pinned, 'card': card, 'title': title, 'level': level, 'tier': tier, 'at': at?.toIso8601String(), if (xp != null) 'xp': xp!.toJson()};
  factory AccountCard.fromJson(Map j) => AccountCard(
        nick: '${j['nick'] ?? ''}', pinned: j['pinned'] == true, card: '${j['card'] ?? ''}', title: '${j['title'] ?? ''}',
        level: (j['level'] as num?)?.toInt(), tier: (j['tier'] as num?)?.toInt(), at: DateTime.tryParse('${j['at'] ?? ''}'),
        xp: j['xp'] is Map ? AccountXp.fromSaved(j['xp'] as Map) : null);

  String get wideArt => card.isEmpty ? '' : 'https://media.valorant-api.com/playercards/$card/wideart.png';
  String get smallArt => card.isEmpty ? '' : 'https://media.valorant-api.com/playercards/$card/smallart.png';
}

class AccountCards extends ChangeNotifier {
  AccountCards._();
  static final AccountCards instance = AccountCards._();
  static const _key = 'valowish_riot_cards_v1';

  final Map<String, AccountCard> _m = {};
  final Set<String> _busy = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      final j = jsonDecode(p.getString(_key) ?? '{}') as Map;
      for (final e in j.entries) {
        if (e.value is Map) _m['${e.key}'] = AccountCard.fromJson(e.value as Map);
      }
    } catch (_) {}
    notifyListeners();
  }

  AccountCard of(String puuid) => _m[puuid] ?? AccountCard();
  bool busy(String puuid) => _busy.contains(puuid);

  /// Riot didn't answer a moment ago: a screen that redraws doesn't ask again by itself.
  bool resting(String puuid) => DateTime.now().difference(_failed[puuid] ?? DateTime(2000)).inMinutes < 10;
  final Map<String, DateTime> _failed = {};

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode({for (final e in _m.entries) e.key: e.value.toJson()}));
  }

  Future<void> update(String puuid, AccountCard Function(AccountCard) f) async {
    _m[puuid] = f(of(puuid));
    notifyListeners();
    await _save();
  }

  /// Player card, level and rank from Riot (needs a working sign-in).
  Future<String?> refresh(RiotClient client, RiotAccount a) async {
    if (a.needsSignIn || !_busy.add(a.puuid)) return null;
    notifyListeners();
    try {
      final lo = await client.loadout(a);
      final id = (lo['Identity'] as Map?) ?? const {};
      int? tier;
      AccountXp? xp;
      try {
        xp = await client.accountXp(a);
      } catch (_) {}
      try {
        final act = await client.currentAct(a);
        tier = (await client.rank(a, act.actId)).tier;
      } catch (_) {}
      await update(a.puuid, (c) => c.copyWith(card: '${id['PlayerCardID'] ?? c.card}', title: '${id['PlayerTitleID'] ?? c.title}', level: (xp != null && xp.level > 0) ? xp.level : (id['AccountLevel'] as num?)?.toInt() ?? c.level, tier: tier ?? c.tier, at: DateTime.now(), xp: xp));
      return null;
    } catch (e) {
      _failed[a.puuid] = DateTime.now();
      return 'Couldn\'t read ${a.riotId}: $e';
    } finally {
      _busy.remove(a.puuid);
      notifyListeners();
    }
  }
}
