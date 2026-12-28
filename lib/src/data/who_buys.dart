// VALOWISH 39.0: "Who should buy it": for one skin, every Riot account of yours:
// owns it, has it in its store or Night Market today, and has the VP for it.
import 'json_util.dart';

class Buyer {
  const Buyer({required this.puuid, required this.name, this.owns = false, this.where = '', this.price, this.vp, this.known = false});
  final String puuid, name;
  final bool owns;

  /// daily, night, bundle, or '' when it isn't in its store today.
  final String where;
  final num? price;
  final int? vp;

  /// Today's store of this account was read.
  final bool known;

  bool get offered => where.isNotEmpty && !owns;

  /// How much VP is missing for it, 0 when there's enough, null when unknown.
  int? missing(num? normal) {
    final p = price ?? normal;
    if (p == null || vp == null) return null;
    return p <= vp! ? 0 : (p - vp!).round();
  }
}

/// An account's place in the store of [store] (the way your profile keeps it).
(String, num?) offerIn(Map store, String skin, {String bundle = '', DateTime? now}) {
  final t = now ?? DateTime.now();
  bool on(String k) => DateTime.tryParse('${store[k] ?? ''}')?.isAfter(t) == true;
  if (on('nightEnds')) {
    for (final x in asList(store['night']).map(asMap)) {
      if ('${x['id']}' == skin) return ('night', x['price'] as num?);
    }
  }
  if (on('dailyEnds')) {
    for (final x in asList(store['daily']).map(asMap)) {
      if ('${x['id']}' == skin) return ('daily', x['price'] as num?);
    }
    if (bundle.isNotEmpty && asList(store['bundles']).map(asMap).any((x) => '${x['id']}' == bundle)) return ('bundle', null);
  }
  return ('', null);
}

/// The best choice first: can buy it now for the least, then in its store but
/// short of VP (the least missing first), then the ones it isn't offered to
/// (most VP first), then the accounts that have it.
List<Buyer> rankBuyers(List<Buyer> l, {num? normal}) {
  int group(Buyer b) => b.owns ? 3 : !b.offered ? 2 : b.missing(normal) == 0 ? 0 : 1;
  num price(Buyer b) => b.price ?? normal ?? 0;
  return [...l]..sort((a, b) {
      final g = group(a).compareTo(group(b));
      if (g != 0) return g;
      return switch (group(a)) {
        0 => price(a) != price(b) ? price(a).compareTo(price(b)) : (b.vp ?? 0).compareTo(a.vp ?? 0),
        1 => (a.missing(normal) ?? 1 << 30).compareTo(b.missing(normal) ?? 1 << 30),
        _ => (b.vp ?? -1).compareTo(a.vp ?? -1),
      };
    });
}
