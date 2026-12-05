// Shop History: every store VALOWISH sees for a Riot account, kept on this device.
// Daily offers by day, plus the Night Market, featured bundles and accessories
// that were on sale that day. Feeds the calendar, the statistics and the
// "Seen N times" lines on skin pages.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// One recorded store day.
class ShopDay {
  ShopDay({required this.date, required this.daily, this.night = const [], this.bundles = const [], this.accessories = const [],
      this.how = 'app', this.at});
  /// UTC day, yyyy-mm-dd (the store resets at 00:00 UTC).
  final String date;
  final List<String> daily, night, bundles, accessories;
  /// 'app' (opened in VALOWISH) or 'auto' (background check at reset).
  final String how;
  final DateTime? at;

  DateTime get day => DateTime.parse('${date}T00:00:00Z');

  Map<String, dynamic> toJson() => {'date': date, 'daily': daily, if (night.isNotEmpty) 'night': night,
        if (bundles.isNotEmpty) 'bundles': bundles, if (accessories.isNotEmpty) 'accessories': accessories, 'how': how,
        if (at != null) 'at': at!.toIso8601String()};
  factory ShopDay.fromJson(Map j) => ShopDay(
        date: '${j['date']}',
        daily: [for (final x in (j['daily'] as List? ?? const [])) '$x'],
        night: [for (final x in (j['night'] as List? ?? const [])) '$x'],
        bundles: [for (final x in (j['bundles'] as List? ?? const [])) '$x'],
        accessories: [for (final x in (j['accessories'] as List? ?? const [])) '$x'],
        how: '${j['how'] ?? 'app'}',
        at: DateTime.tryParse('${j['at'] ?? ''}'),
      );
}

String utcDay(DateTime t) {
  final u = t.toUtc();
  return '${u.year.toString().padLeft(4, '0')}-${u.month.toString().padLeft(2, '0')}-${u.day.toString().padLeft(2, '0')}';
}

class ShopStats {
  ShopStats({required this.days, required this.offers, required this.unique, required this.wishlistHits, required this.hitDays,
      required this.byWeapon, required this.byEdition, required this.mostSeen, required this.app, required this.auto});
  final int days, offers, unique, wishlistHits, hitDays, app, auto;
  final Map<String, int> byWeapon, byEdition;
  final List<MapEntry<String, int>> mostSeen;
  double get hitRate => days == 0 ? 0 : hitDays / days;
}

class ShopHistory extends ChangeNotifier {
  ShopHistory._();
  static final ShopHistory instance = ShopHistory._();

  final Map<String, Map<String, ShopDay>> _byAccount = {};
  final Set<String> _loaded = {};

  Future<File> _file(String puuid) async => File('${(await getApplicationSupportDirectory()).path}/shop_history_$puuid.json');

  Future<void> load(String puuid) async {
    if (puuid.isEmpty || _loaded.contains(puuid)) return;
    _loaded.add(puuid);
    try {
      final f = await _file(puuid);
      if (await f.exists()) {
        final list = jsonDecode(await f.readAsString()) as List;
        _byAccount[puuid] = {for (final j in list.whereType<Map>()) '${j['date']}': ShopDay.fromJson(j)};
      }
    } catch (e) {
      debugPrint('Shop history unreadable: $e');
    }
    notifyListeners();
  }

  @visibleForTesting
  void seed(String puuid, List<ShopDay> days) {
    _loaded.add(puuid);
    _byAccount[puuid] = {for (final d in days) d.date: d};
  }

  /// Days newest first.
  List<ShopDay> days(String puuid) {
    final m = _byAccount[puuid];
    if (m == null) return const [];
    return m.values.toList()..sort((a, b) => b.date.compareTo(a.date));
  }

  ShopDay? on(String puuid, String date) => _byAccount[puuid]?[date];

  /// Saves today's store (merging with what's already recorded for the day).
  Future<void> record(String puuid, ShopDay day) async {
    if (puuid.isEmpty || day.daily.isEmpty) return;
    await load(puuid);
    final m = _byAccount.putIfAbsent(puuid, () => {});
    final old = m[day.date];
    m[day.date] = ShopDay(
      date: day.date,
      daily: day.daily,
      night: day.night.isNotEmpty ? day.night : (old?.night ?? const []),
      bundles: {...?old?.bundles, ...day.bundles}.toList(),
      accessories: day.accessories.isNotEmpty ? day.accessories : (old?.accessories ?? const []),
      how: old?.how ?? day.how,
      at: old?.at ?? day.at ?? DateTime.now(),
    );
    notifyListeners();
    try {
      await (await _file(puuid)).writeAsString(jsonEncode([for (final d in m.values) d.toJson()]));
    } catch (_) {}
  }

  /// How often a skin was in the daily store, and the last day.
  ({int count, String? last, String? first}) seen(String puuid, String skin, {String? before}) {
    var count = 0;
    String? last, first;
    for (final d in days(puuid)) {
      if (before != null && d.date.compareTo(before) >= 0) continue;
      if (d.daily.contains(skin) || d.night.contains(skin)) {
        count++;
        last ??= d.date;
        first = d.date;
      }
    }
    return (count: count, last: last, first: first);
  }

  /// Statistics for days in [from, to] (inclusive, UTC dates).
  ShopStats stats(String puuid, {String? from, String? to, Set<String> wishlist = const {}, String Function(String id)? weaponOf,
      String Function(String id)? editionOf}) {
    final picked = days(puuid).where((d) => (from == null || d.date.compareTo(from) >= 0) && (to == null || d.date.compareTo(to) <= 0)).toList();
    var offers = 0, hits = 0, hitDays = 0, app = 0, auto = 0;
    final counts = <String, int>{}, byWeapon = <String, int>{}, byEdition = <String, int>{};
    for (final d in picked) {
      offers += d.daily.length;
      if (d.how == 'auto') {
        auto++;
      } else {
        app++;
      }
      var hit = false;
      for (final s in d.daily) {
        counts[s] = (counts[s] ?? 0) + 1;
        if (wishlist.contains(s)) {
          hits++;
          hit = true;
        }
        final w = weaponOf?.call(s) ?? '';
        if (w.isNotEmpty) byWeapon[w] = (byWeapon[w] ?? 0) + 1;
        final e = editionOf?.call(s) ?? '';
        if (e.isNotEmpty) byEdition[e] = (byEdition[e] ?? 0) + 1;
      }
      if (hit) hitDays++;
    }
    final most = counts.entries.where((e) => e.value > 1).toList()..sort((a, b) => b.value.compareTo(a.value));
    return ShopStats(days: picked.length, offers: offers, unique: counts.length, wishlistHits: hits, hitDays: hitDays,
        byWeapon: byWeapon, byEdition: byEdition, mostSeen: most.take(10).toList(), app: app, auto: auto);
  }
}
