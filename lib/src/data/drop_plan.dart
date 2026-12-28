// VALOWISH 40.0: today's limited drop, the same for every player. It is worked
// out from the date, unless an admin picked the cards of the day; then those
// come with how many are left, in the same small answer.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'card_book.dart';
import 'catalog.dart';
import 'json_util.dart';
import 'tcg_book.dart';

typedef DropCardInfo = ({String id, int stock, int? price});

class DropPlan extends ChangeNotifier {
  DropPlan._();
  static final DropPlan instance = DropPlan._();

  String day = '';
  Map<String, dynamic> _plan = const {}, sold = const {};
  bool loaded = false;
  DateTime? _at;
  Future<void>? _busy;

  /// Tests answer for the server here.
  @visibleForTesting
  Future<Map> Function(String day)? ask;

  /// Asked when the drop is on screen, at most once a minute.
  Future<void> load({bool force = false}) {
    final d = CardBook.dayKey();
    if (!force && loaded && day == d && _at != null && DateTime.now().difference(_at!).inSeconds < 60) return Future.value();
    return _busy ??= _load(d).whenComplete(() => _busy = null);
  }

  Future<void> _load(String d) async {
    try {
      final r = asMap(ask != null ? await ask!(d) : await Supabase.instance.client.rpc('vw_drop_today', params: {'d': d}));
      _plan = asMap(r['plan']);
      sold = asMap(r['sold']);
      _at = DateTime.now();
    } catch (_) {
      if (day != d) {
        _plan = const {};
        sold = const {};
      }
    }
    day = d;
    loaded = true;
    notifyListeners();
  }

  /// The cards an admin picked for today, or null for the usual drop.
  List<DropCardInfo>? picked(bool tcg) => day == CardBook.dayKey() ? readDrop(_plan[tcg ? 'games' : 'valorant']) : null;

  /// Today's cards. The card games they need start loading.
  List<DropCardInfo> today(Catalog c, {bool tcg = false}) {
    final p = picked(tcg);
    if (p != null) {
      for (final x in p) {
        if (x.id.startsWith('tcg:')) TcgBook.instance.ensure(tcgGameOf(x.id));
      }
      return [for (final x in p) if (!x.id.startsWith('tcg:') || TcgBook.instance.loaded(tcgGameOf(x.id))) x];
    }
    return usualDrop(c, tcg: tcg);
  }

  int soldOf(String id) => (asMap(sold[id])['n'] as num?)?.toInt() ?? 0;
  bool mine(String id) => asMap(sold[id])['me'] == true;
}

/// A saved list of cards; null when there is none.
List<DropCardInfo>? readDrop(Object? raw) {
  final l = <DropCardInfo>[
    for (final x in asList(raw))
      if (x is Map && '${x['id'] ?? ''}'.isNotEmpty) (id: '${x['id']}', stock: (x['stock'] as num?)?.toInt() ?? 1, price: (x['price'] as num?)?.toInt()),
  ];
  return l.isEmpty ? null : l;
}

/// The drop of a day when no admin changed it.
List<DropCardInfo> usualDrop(Catalog c, {bool tcg = false, DateTime? at}) =>
    [for (final x in tcg ? tcgDropItems(at) : dropItems(c, at)) (id: x.id, stock: x.stock, price: null)];
