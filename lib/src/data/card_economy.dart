// 26.0: card values move, like a football card game's market. Every card's
// value is its base price times a daily index:
//  - a slow random walk that's the same for everyone (seeded by the card and
//    the day, so it drifts up and down and keeps coming back towards its base),
//  - times market demand: sales in the last 7 days push it up, many copies
//    listed push it down (read once a day from the market, nothing copied).
// 43.0: values move more from day to day. The index stays between ×0.4 and ×3.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'big_store.dart';

class CardEconomy extends ChangeNotifier {
  CardEconomy._();
  static final CardEconomy instance = CardEconomy._();

  /// card id → (sales in 7 days, listed now).
  Map<String, (int, int)> _demand = const {};
  final Map<String, double> _cache = {};
  int _cacheDay = -1;
  bool _loading = false;

  static int _day(DateTime t) => t.toUtc().millisecondsSinceEpoch ~/ 86400000;

  static int _hash(String s, int d) {
    var h = 0x811c9dc5 ^ d;
    for (final c in s.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0x7fffffff;
    }
    return h;
  }

  /// A noise value in -1..1 for a card on a day.
  static double _noise(String id, int d) => (_hash(id, d * 7919) % 20001) / 10000 - 1;

  /// The random-walk part on day [d]: 30 days of drift that pulls back to 1.
  static double _walk(String id, int d) {
    var v = 0.0;
    for (var k = d - 30; k <= d; k++) {
      v = v * 0.9 + _noise(id, k) * 0.13;
    }
    return math.exp(v);
  }

  double _demandFactor(String id) {
    final x = _demand[id];
    if (x == null) return 1;
    final f = 1 + 0.06 * math.min(x.$1, 15) - 0.02 * math.min(x.$2, 20);
    return f.clamp(0.7, 1.9);
  }

  /// Today's index for a card (×0.4 to ×3).
  double index(String id) {
    final d = _day(DateTime.now());
    if (d != _cacheDay) {
      _cache.clear();
      _cacheDay = d;
    }
    return _cache.putIfAbsent(id, () => (_walk(id, d) * _demandFactor(id)).clamp(0.4, 3.0));
  }

  /// How much the value moved since yesterday, as a fraction (+0.04 = +4%).
  double change(String id) {
    final d = _day(DateTime.now());
    final y = (_walk(id, d - 1) * _demandFactor(id)).clamp(0.4, 3.0);
    return index(id) / y - 1;
  }

  /// The last [days] daily values (oldest first), as indexes.
  List<double> history(String id, {int days = 14}) {
    final d = _day(DateTime.now());
    return [for (var k = d - days + 1; k <= d; k++) (_walk(id, k) * _demandFactor(id)).clamp(0.4, 3.0)];
  }

  /// Loads market demand once a day (kept on the device).
  Future<void> load({bool force = false}) async {
    if (_loading) return;
    _loading = true;
    try {
      final p = await SharedPreferences.getInstance();
      final today = _day(DateTime.now());
      if (!force && p.getInt('eco.day') == today) {
        _set(BigStore.instance.getString('eco.demand'));
        return;
      }
      if (_demand.isEmpty) _set(BigStore.instance.getString('eco.demand'));
      final r = await Supabase.instance.client.rpc('vw_economy_demand');
      final s = jsonEncode(r is Map ? r : const {});
      await BigStore.instance.setString('eco.demand', s);
      await p.setInt('eco.day', today);
      _set(s);
    } catch (_) {
      // Offline or the market isn't reachable: values still move with the walk.
    } finally {
      _loading = false;
    }
  }

  void _set(String? s) {
    if (s == null) return;
    try {
      final m = jsonDecode(s);
      if (m is! Map) return;
      _demand = {
        for (final e in m.entries)
          if (e.value is List && (e.value as List).length >= 2) '${e.key}': (((e.value as List)[0] as num).toInt(), ((e.value as List)[1] as num).toInt()),
      };
      _cache.clear();
      notifyListeners();
    } catch (_) {}
  }
}
