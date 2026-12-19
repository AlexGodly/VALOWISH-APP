import '../engine/engine.dart';
import 'app_data.dart';
import 'catalog.dart';
import 'bundle_book.dart';
import 'pass_book.dart';
import 'prices.dart';

/// Your own price for [it], if you set one.
num? customPriceOf(AppData d, Item it) {
  final custom = d.prices[it.id];
  final n = custom is num ? custom : num.tryParse('${custom ?? ''}');
  return custom != null && n != null && n.isFinite && n >= 0 ? n : null;
}

/// The real price: your own, then Riot's, then op.gg's. Null when nobody knows
/// it (shown as "Price unknown" and left out of totals) — never a guess.
num? priceOf(AppData d, Item it) => customPriceOf(d, it) ?? PriceBook.instance.price(it.id);

/// Price text for a card: "1,775 VP", or where it comes from when it has no
/// price: "Battle pass skin", "Limited edition", "Standard skin". Accessories
/// without a price show nothing (they're never "Price unknown").
String priceLabel(AppData d, Item it) {
  final p = priceOf(d, it);
  if (p != null) return '${fmt(p)} VP';
  // Bundles: Riot's price as a VALOWISH player's store showed it, else the bundle price list.
  if (it.kind == 'bundles') {
    final real = BundleBook.instance.of(it.id)?.price ?? 0;
    final listed = PriceBook.instance.bundlePrice(it.name);
    return real > 0 ? '${fmt(real)} VP' : listed != null ? '${fmt(listed)} VP' : 'Price unknown';
  }
  return noPriceLabel(it);
}

/// What to show instead of a price ('' for accessories).
String noPriceLabel(Item it) => switch (PriceBook.instance.availability(it, passOf: PassBook.instance.passOf, agentOf: PassBook.instance.agentOf, passesKnown: PassBook.instance.loaded)) {
      Availability.battlePass => 'Battle pass skin',
      Availability.agent => "${PassBook.instance.agentOf(it.id)}'s weapon",
      Availability.limited => 'Limited edition',
      Availability.standard => 'Standard skin',
      Availability.accessory => '',
      Availability.notSold => 'Not sold',
      Availability.store => 'Price unknown',
    };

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
