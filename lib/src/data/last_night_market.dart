// The last Night Market each Riot account had, kept on this device so the
// Night Market tab can show it (with "waiting for the next Night Market") after
// it ends, when "Always show the Night Market tab" is on.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../riot/riot_client.dart';

class SavedNightMarket {
  SavedNightMarket(this.offers, this.endsAt);
  final List<StoreOffer> offers;
  final DateTime endsAt;
  bool get ended => DateTime.now().isAfter(endsAt);
}

class LastNightMarket extends ChangeNotifier {
  LastNightMarket._();
  static final LastNightMarket instance = LastNightMarket._();
  final Map<String, SavedNightMarket?> _cache = {};
  final Set<String> _loading = {};

  String _key(String puuid) => 'valowish_last_night_$puuid';

  SavedNightMarket? of(String puuid) {
    if (!_cache.containsKey(puuid) && _loading.add(puuid)) _load(puuid);
    return _cache[puuid];
  }

  Future<void> _load(String puuid) async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key(puuid));
      if (raw == null) {
        _cache[puuid] = null;
      } else {
        final j = jsonDecode(raw) as Map;
        _cache[puuid] = SavedNightMarket([
          for (final o in (j['offers'] as List? ?? const []).whereType<Map>())
            StoreOffer('${o['itemId']}', (o['cost'] as num?)?.toInt() ?? 0,
                discountedCost: (o['discountedCost'] as num?)?.toInt(), discountPercent: (o['discountPercent'] as num?)?.toInt()),
        ], DateTime.tryParse('${j['endsAt']}') ?? DateTime(2000));
      }
    } catch (_) {
      _cache[puuid] = null;
    }
    _loading.remove(puuid);
    notifyListeners();
  }

  /// Saves the Night Market Riot just sent (once per market).
  Future<void> remember(String puuid, Storefront store) async {
    if (store.nightMarket.isEmpty || store.nightMarketSecondsLeft == null) return;
    final ends = store.fetchedAt.add(Duration(seconds: store.nightMarketSecondsLeft!));
    final cur = _cache[puuid];
    if (cur != null && cur.offers.map((o) => o.itemId).join() == store.nightMarket.map((o) => o.itemId).join()) return;
    _cache[puuid] = SavedNightMarket(store.nightMarket, ends);
    // Called while the store builds: tell listeners afterwards.
    Future.microtask(notifyListeners);
    final p = await SharedPreferences.getInstance();
    await p.setString(_key(puuid), jsonEncode({
      'endsAt': ends.toUtc().toIso8601String(),
      'offers': [
        for (final o in store.nightMarket)
          {'itemId': o.itemId, 'cost': o.cost, 'discountedCost': o.discountedCost, 'discountPercent': o.discountPercent},
      ],
    }));
  }
}
