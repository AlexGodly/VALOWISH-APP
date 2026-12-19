// "In my stores": every time an item was offered to you, in the daily store,
// the Night Market or a featured bundle, with the price you saw. Read from
// your synced store purchase history (preferences.storeChecks, shared with
// the website) and, for a Riot account, this device's Shop History.
import 'app_data.dart';
import 'bridge.dart';
import 'bundle_book.dart';
import 'catalog.dart';
import 'json_util.dart';
import 'shop_history.dart';

class Sighting {
  Sighting(this.date, this.where, this.price, {this.was, this.off, this.bundle});
  /// UTC day yyyy-mm-dd.
  final String date;
  /// daily · night · bundle · accessory (the accessory store, priced in KC)
  final String where;
  final int? price, was, off;
  /// The bundle id, for a bundle sighting.
  final String? bundle;
  DateTime get day => DateTime.parse('${date}T00:00:00Z');
}

class StoreSightings {
  StoreSightings(this.all);
  final List<Sighting> all;

  List<Sighting> within(int days) {
    final from = DateTime.now().toUtc().subtract(Duration(days: days));
    return all.where((x) => !x.day.isBefore(DateTime.utc(from.year, from.month, from.day))).toList();
  }

  int count(String where) => all.where((x) => x.where == where).length;
  Sighting? get last => all.isEmpty ? null : all.first;
  Sighting? get first => all.isEmpty ? null : all.last;
  Sighting? get lowest {
    Sighting? best;
    for (final x in all) {
      if (x.price == null) continue;
      if (best == null || x.price! < best.price!) best = x;
    }
    return best;
  }
}

/// Every sighting of [it], newest first.
StoreSightings storeSightings(AppData d, Catalog catalog, Item it, {String? puuid}) {
  final out = <String, Sighting>{};
  final normal = priceOf(d, it)?.round();
  void add(Sighting x) => out.putIfAbsent('${x.date}|${x.where}|${x.bundle ?? ''}', () => x);
  // Accessory ids can be spelled flex: or flexes:.
  final alt = it.id.startsWith('flex:') ? 'flexes:${it.id.substring(5)}' : it.id.startsWith('flexes:') ? 'flex:${it.id.substring(7)}' : it.id;
  bool same(String id) => id == it.id || id == alt;
  for (final c in d.storeChecks) {
    final date = '${c['date'] ?? ''}';
    if (date.length != 10) continue;
    if (asList(c['items']).map((x) => '$x').contains(it.id)) add(Sighting(date, 'daily', normal));
    for (final n in asList(c['night']).whereType<Map>()) {
      if ('${n['id']}' == it.id) add(Sighting(date, 'night', (n['price'] as num?)?.round(), was: (n['was'] as num?)?.round(), off: (n['off'] as num?)?.round()));
    }
    // The accessory store (Kingdom Credits).
    for (final a in asList(c['accessories'])) {
      final id = a is Map ? '${a['id']}' : '$a';
      if (same(id)) add(Sighting(date, 'accessory', a is Map ? (a['kc'] as num?)?.round() : null));
    }
    for (final b in asList(c['bundles']).whereType<Map>()) {
      for (final i in asList(b['items']).whereType<Map>()) {
        if ('${i['id']}' == it.id) {
          final p = (i['price'] as num?)?.round();
          add(Sighting(date, 'bundle', p == null || p <= 0 ? null : p, was: (i['was'] as num?)?.round(), bundle: '${b['id']}'));
        }
      }
    }
  }
  if (puuid != null && puuid.isNotEmpty) {
    for (final day in ShopHistory.instance.days(puuid)) {
      if (day.daily.contains(it.id)) add(Sighting(day.date, 'daily', normal));
      if (day.night.contains(it.id)) add(Sighting(day.date, 'night', null));
      if (day.accessories.any(same)) add(Sighting(day.date, 'accessory', null));
      for (final b in day.bundles) {
        final real = BundleBook.instance.of(b);
        if (real == null) continue;
        for (final i in real.items) {
          if (catalog.idForRiot(i.kind, i.item) == it.id) add(Sighting(day.date, 'bundle', i.price > 0 ? i.price : null, was: i.basePrice > 0 ? i.basePrice : null, bundle: b));
        }
      }
    }
  }
  final list = out.values.toList()..sort((a, b) => b.date.compareTo(a.date));
  return StoreSightings(list);
}
