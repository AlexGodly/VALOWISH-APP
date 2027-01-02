// VALOWISH 43.1: print numbers. Every copy of a card that is made gets the next
// number of that card ("#3 of 48") and keeps it when it is sold, traded or
// given. The server only counts how many there are; the numbers of your copies
// are in your own data, next to the cards.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_data.dart';
import 'card_book.dart';
import 'card_rules.dart';
import 'json_util.dart';

/// What a copy is worth next to a plain one: low numbers are worth more, once
/// 10 copies exist, and the more copies there are, the more a low number
/// stands out. Number 1 up to twice, 2 to 10 up to 1.5 times, 11 to 100 up to
/// 1.1 times.
double printBonus(int number, int total) {
  if (number < 1 || number > 100 || total < 10) return 1;
  final grow = math.min(1.0, math.log(total) / math.ln10 / 3);
  return 1 + (number == 1 ? 1.0 : number <= 10 ? 0.5 : 0.1) * grow;
}

final _tag = RegExp(r'#(\d{1,9})$');

/// A card on its way to someone carries its number: "card#3".
(String, int?) splitPrint(String id) {
  final m = _tag.firstMatch(id);
  return m == null ? (id, null) : (id.substring(0, m.start), int.parse(m.group(1)!));
}

String withPrint(String id, int? number) => number == null ? id : '$id#$number';

/// Plain card ids with the numbers the server sends next to them
/// ({"card": [3, 17]}).
List<String> taggedCards(Iterable<String> ids, Object? prints) {
  final left = {for (final e in asMap(prints).entries) e.key: [for (final x in asList(e.value)) if (x is num) x.toInt()]};
  return [
    for (final id in ids) (left[id]?.isNotEmpty ?? false) ? withPrint(id, left[id]!.removeAt(0)) : id,
  ];
}

extension PrintBook on CardBook {
  /// A saved part as it is, not a copy: this runs for every card you have.
  Map _part(String k) => raw[k] is Map ? raw[k] as Map : const {};

  /// The numbers of your copies, the lowest first. Copies still waiting for
  /// theirs aren't in it.
  List<int> prints(String id) {
    final l = [for (final x in asList(_part('prints')[id])) if (x is num) x.toInt()]..sort();
    final n = count(id);
    return l.length > n ? l.sublist(0, n) : l;
  }

  /// How many copies were ever made, as far as this device knows (only kept
  /// for cards you have a low number of).
  int printTotal(String id) => (_part('printTotals')[id] as num?)?.toInt() ?? 0;

  /// What your copies' low numbers add to a card worth [price] each.
  int printExtra(String id, int price) {
    final t = printTotal(id);
    return t < 10 ? 0 : [for (final n in prints(id)) ((printBonus(n, t) - 1) * price).round()].fold(0, (a, b) => a + b);
  }

  /// The copy that leaves next: the one picked on the card's page, or the one
  /// with the highest number. Null while it has no number yet.
  int? nextOut(String id) {
    final l = prints(id), picked = Prints.picked[id];
    if (picked != null && l.contains(picked)) return picked;
    return l.length < count(id) || l.isEmpty ? null : l.last;
  }
}

/// Gets numbers for the cards that don't have one yet.
class Prints extends ChangeNotifier {
  Prints._();
  static final Prints instance = Prints._();

  /// The copy picked on a card's page, for what you do with it next.
  static final Map<String, int> picked = {};

  /// The card whose page is open gets its numbers first.
  static String open = '';

  final Map<String, int> _totals = {};
  Timer? _soon;
  bool _busy = false, _off = false;
  Object? _last;

  /// Looks a moment later, so opening many packs asks once. [ready]: signed in
  /// and in sync, so two devices don't number the same card; [still]: signed in
  /// while it goes on (its own saves are on their way then).
  void look(AppData d, bool Function() ready, bool Function() still) {
    if (_off || _busy || _soon != null || identical(d.root['cardBook'], _last)) return;
    _soon = Timer(const Duration(seconds: 4), () async {
      _soon = null;
      if (!ready()) return;
      _busy = true;
      try {
        await _settle(d, still);
        if (CardBook(d).unnumbered(1).isEmpty) _last = d.root['cardBook'];
      } on PostgrestException catch (e) {
        // Not on the server (yet): not asked again until the next start.
        if (e.code == 'PGRST202') _off = true;
      } catch (_) {
      } finally {
        _busy = false;
      }
    });
  }

  Future<void> _settle(AppData d, bool Function() ready) async {
    final db = Supabase.instance.client, book = CardBook(d);
    if (book.raw['printsIn'] != true) {
      // What you had before 43.1 was numbered by the date you got it.
      final old = asMap(await db.rpc('vw_print_claim'));
      final m = book.raw, p = Map<String, dynamic>.from(asMap(m['prints']));
      for (final e in old.entries) {
        p[e.key] = {...asList(p[e.key]), ...asList(e.value)}.toList();
      }
      m['prints'] = p;
      m['printsIn'] = true;
      book.putAll(m);
    }
    // 250 cards a question, and one save for a thousand of them.
    final all = book.unnumbered(40000).entries.toList();
    final gain = <String, (int, int)>{};
    void keep() {
      if (gain.isEmpty) return;
      final m = book.raw, p = Map<String, dynamic>.from(asMap(m['prints'])), t = Map<String, dynamic>.from(asMap(m['printTotals']));
      for (final e in gain.entries) {
        final (n, k) = e.value;
        p[e.key] = [...asList(p[e.key]), for (var i = n - k + 1; i <= n; i++) i];
        if (n >= 10 && asList(p[e.key]).any((x) => x is num && x <= 100)) t[e.key] = n;
      }
      m['prints'] = p;
      m['printTotals'] = t;
      book.putAll(m);
      gain.clear();
      notifyListeners();
    }

    try {
      for (var i = 0; i < all.length && ready(); i += 250) {
        final need = Map.fromEntries(all.skip(i).take(250));
        final r = asMap(await db.rpc('vw_print_take', params: {'cards': need}));
        for (final e in need.entries) {
          final n = (r[e.key] as num?)?.toInt();
          if (n == null) continue;
          _totals[e.key] = n;
          gain[e.key] = (n, e.value);
        }
        if (i == 0 || gain.length >= 1000) keep();
      }
    } finally {
      keep();
    }
  }

  int? total(String id) => _totals[id];

  /// How many copies exist now, for a card's page.
  Future<void> ask(AppData d, String id) async {
    if (_off) return;
    try {
      final r = asMap(await Supabase.instance.client.rpc('vw_print_totals', params: {'ids': [id]}));
      final n = (r[id] as num?)?.toInt() ?? 0;
      if (n == _totals[id]) return;
      _totals[id] = n;
      final book = CardBook(d);
      if (n >= 10 && book.prints(id).any((x) => x <= 100) && (n - book.printTotal(id)) * 10 >= n) book.putRaw('printTotals', book.rawMap('printTotals')..[id] = n);
      notifyListeners();
    } catch (_) {
      // The page shows the number without the total.
    }
  }
}

extension PrintNeeds on CardBook {
  /// Cards with copies that have no number yet, the oldest first, at most
  /// [most] of them. Banned cards wait.
  Map<String, int> unnumbered(int most) {
    final p = asMap(raw['prints']), got = gotDates, out = <(String, int)>[];
    for (final e in cards.entries) {
      final k = e.value - asList(p[e.key]).length;
      if (k > 0 && !CardRules.instance.banned(e.key)) out.add((e.key, math.min(k, 200)));
    }
    out.sort((a, b) => a.$1 == Prints.open ? -1 : b.$1 == Prints.open ? 1 : '${got[a.$1] ?? '9'}'.compareTo('${got[b.$1] ?? '9'}'));
    return {for (final x in out.take(most)) x.$1: x.$2};
  }
}
