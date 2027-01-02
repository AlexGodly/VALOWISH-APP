// VALOWISH 41.0: the tags on the shop's sections. NEW: something changed there
// since you last opened it. FREE SPIN: today's free spin is waiting.
import 'dart:async';
import 'dart:convert';

import '../data/card_book.dart';
import '../data/json_util.dart';
import '../data/monthly_packs.dart' show monthKey, weekKey;
import '../data/store_prefs.dart';
import 'wheel_reel.dart';

/// Raise a section's number when an update changes what it offers: everyone
/// then sees NEW there once.
const kShopRevision = <String, int>{'rip': 1, 'singles': 1, 'cases': 1, 'crates': 1, 'packages': 1, 'jackpot': 1, 'vault': 1};

class ShopNews {
  ShopNews._();

  /// What a section has now. The same text as last time: nothing new.
  static String stamp(CardBook book, String tab) {
    final games = '${book.activeGames.length}${book.animeOn ? 'a' : ''}';
    final now = switch (tab) {
      'store' || 'drops' => CardBook.dayKey(),
      'night' => CardBook.nightKey(),
      'vault' => vaultPeriod().open ? vaultPeriod().id : '',
      'rip' || 'singles' || 'cases' || 'crates' => '${monthKey()} ${weekKey()} $games',
      'packages' || 'jackpot' => '${weekKey()} $games',
      'packs' => '${monthKey()} $games',
      'collection' => '${book.unique}',
      _ => '',
    };
    final rev = kShopRevision[tab];
    return rev == null ? now : '$now r$rev';
  }

  static Map<String, dynamic> _seen() {
    try {
      return asMap(jsonDecode(StorePrefs.instance.get<String>('shop.seen')));
    } catch (_) {
      return {};
    }
  }

  /// '' for nothing, 'NEW', 'FREE SPIN' or how many free spins you have.
  static Map<String, String> tags(CardBook book, List<String> tabs) {
    final seen = _seen(), first = seen.isEmpty;
    return {
      for (final t in tabs)
        t: () {
          if (t == 'wheel' || t == 'reel') {
            if (book.freeLeft(t)) return 'FREE SPIN';
            final n = book.extraSpins;
            return n > 0 ? '$n free' : '';
          }
          if (t == 'earn') return book.checkIn.claimed ? '' : 'CHECK IN';
          final now = stamp(book, t);
          // A closed Night Market or Vault has nothing new.
          return now.isEmpty || first || seen[t] == now ? '' : 'NEW';
        }(),
    };
  }

  /// [tab] is open: it isn't new any more. The first time, everything counts
  /// as seen, so nobody starts with a tag on every section.
  static void seen(CardBook book, String tab) {
    final had = _seen();
    final next = {...had};
    if (had.isEmpty) {
      for (final t in const ['store', 'drops', 'night', 'vault', 'rip', 'singles', 'cases', 'crates', 'packages', 'jackpot', 'packs', 'collection']) {
        next[t] = stamp(book, t);
      }
    }
    final now = stamp(book, tab);
    if (had.isNotEmpty && had[tab] == now) return;
    next[tab] = now;
    unawaited(StorePrefs.instance.put('shop.seen', jsonEncode(next)));
  }
}
