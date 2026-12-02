import '../engine/engine.dart';
import 'app_data.dart';
import 'catalog.dart';

/// The website's simPrice(): your own price first, then the edition price, then 1,275 VP.
num? priceOf(AppData d, Item it) {
  final custom = d.prices[it.id];
  final n = custom is num ? custom : num.tryParse('${custom ?? ''}');
  if (custom != null && n != null && n.isFinite && n >= 0) return n;
  if (it.kind == 'skins') {
    final r = d.rarityPrices[it.edition];
    return r is num ? r : 1275;
  }
  return null;
}

String skinCollection(Item it) {
  final n = it.name, w = it.weapon;
  return w.isNotEmpty && n.toLowerCase().endsWith(' ${w.toLowerCase()}') ? n.substring(0, n.length - w.length).trim() : '';
}

List<String> _uniq(Iterable<String> x) {
  final seen = <String>{};
  return [for (final s in x) if (seen.add(s)) s];
}

/// Everything the decision engine needs, built from your data and the catalog.
EngineContext buildContext(AppData d, Catalog c, List<String> store) {
  final wanted = _uniq([...d.priority, ...d.wishlist]).where((i) => !i.contains(':')).toList();
  final items = <String, EngineItem>{};
  final orders = <String, List<String>>{};
  return EngineContext(
    store: store.where((s) => s.isNotEmpty).toList(),
    owned: d.owned.toSet(),
    ownedSkins: d.owned.where((i) => !i.contains(':')).toList(),
    wanted: wanted,
    vp: d.vp,
    purchases: d.purchases,
    tiers: d.tiers,
    item: (id) => items.putIfAbsent(id, () {
      final it = c.item(id);
      final p = priceOf(d, it);
      return EngineItem(id: id, name: it.name, weapon: it.weapon, edition: it.edition, collection: skinCollection(it),
          priceKnown: p != null, price: p ?? 0, known: it.weapon.isNotEmpty);
    }),
    weaponType: weaponType,
    weaponOrder: (w) => orders.putIfAbsent(w, () => _uniq([
          ...d.priorityForWeapon(w, (i) => c.item(i).weapon),
          ...d.wishlist.where((i) => !i.contains(':') && c.item(i).weapon == w),
        ])),
  );
}

Evaluation runEngine(AppData d, Catalog c, List<String> store) => evaluate(d.activePreset, buildContext(d, c, store));
