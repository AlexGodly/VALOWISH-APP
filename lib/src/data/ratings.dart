// Community ratings: 1–5 stars and a short review per item, one per VALOWISH
// VALOWISH account and one per Riot account (riot_key), shared by everyone (Supabase table `ratings`, summary view
// `rating_summary`). Read without an account; rating needs one.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RatingSummary {
  const RatingSummary(this.average, this.count);
  final double average;
  final int count;
}

class Review {
  Review(this.stars, this.text, this.author, this.at, {this.mine = false});
  final double stars;
  final String text, author;
  final DateTime? at;
  final bool mine;
}

class Ratings extends ChangeNotifier {
  Ratings._();
  static final Ratings instance = Ratings._();

  final Map<String, RatingSummary> _sum = {};
  bool loaded = false, unavailable = false;
  Future<void>? _loading;

  SupabaseClient? get _c {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  RatingSummary? of(String id) => _sum[id];

  /// Your own stars per item: rated by your VALOWISH account or by the Riot
  /// account you're using (one vote each).
  final Map<String, double> mine = {};
  String _mineFor = '';
  Future<void>? _mineLoading;

  /// A Riot account's anonymous key on ratings (a hash, never the account id).
  static String riotKey(String puuid) => sha256.convert(utf8.encode('valowish-rating:${puuid.toLowerCase()}')).toString().substring(0, 40);

  bool rated(String id) => mine.containsKey(id);

  /// Loads which items you already rated (VALOWISH account and, if given, Riot account).
  Future<void> loadMine({String? riotPuuid, bool force = false}) {
    final c = _c;
    final me = c?.auth.currentUser?.id;
    final key = '${me ?? ''}|${riotPuuid ?? ''}';
    if (!force && key == _mineFor && _mineLoading != null) return _mineLoading!;
    _mineFor = key;
    return _mineLoading = () async {
      mine.clear();
      if (c == null) return;
      try {
        if (me != null) {
          final rows = await c.from('ratings').select('item_id,stars').eq('user_id', me).limit(5000);
          for (final r in rows) {
            mine['${r['item_id']}'] = ((r['stars'] as num?) ?? 0).toDouble();
          }
        }
        if (riotPuuid != null && riotPuuid.isNotEmpty) {
          final rows = await c.from('ratings').select('item_id,stars').eq('riot_key', riotKey(riotPuuid)).limit(5000);
          for (final r in rows) {
            mine.putIfAbsent('${r['item_id']}', () => ((r['stars'] as num?) ?? 0).toDouble());
          }
        }
      } catch (_) {}
      notifyListeners();
    }();
  }

  /// Every item's average (a small table: one row per rated item).
  Future<void> load({bool force = false}) {
    if (_loading != null && !force) return _loading!;
    return _loading = () async {
      final c = _c;
      if (c == null) {
        unavailable = true;
        return;
      }
      try {
        final rows = await c.from('rating_summary').select('item_id,average,count');
        _sum
          ..clear()
          ..addAll({
            for (final r in rows)
              '${r['item_id']}': RatingSummary(((r['average'] as num?) ?? 0).toDouble(), ((r['count'] as num?) ?? 0).toInt()),
          });
        loaded = true;
        unavailable = false;
      } catch (_) {
        unavailable = true;
      }
      notifyListeners();
    }();
  }

  /// Reviews of one item, newest first (yours marked).
  Future<List<Review>> reviews(String id) async {
    final c = _c;
    if (c == null) return const [];
    final me = c.auth.currentUser?.id;
    final rows = await c.from('ratings').select('user_id,stars,review,author,updated_at').eq('item_id', id).order('updated_at', ascending: false).limit(40);
    return [
      for (final r in rows)
        Review(((r['stars'] as num?) ?? 0).toDouble(), '${r['review'] ?? ''}', '${r['author'] ?? ''}', DateTime.tryParse('${r['updated_at'] ?? ''}'),
            mine: me != null && r['user_id'] == me),
    ];
  }

  /// One vote per VALOWISH account, and one per Riot account ([riotPuuid]):
  /// rating again changes your vote instead of adding one.
  Future<void> rate(String id, double stars, String review, String author, {String? riotPuuid}) async {
    // Half stars: 0.5 to 5 in steps of 0.5.
    stars = ((stars * 2).round() / 2).clamp(0.5, 5.0);
    final c = _c;
    final me = c?.auth.currentUser?.id;
    if (c == null || me == null) throw StateError('Sign in to your VALOWISH account to rate.');
    final key = riotPuuid == null || riotPuuid.isEmpty ? null : riotKey(riotPuuid);
    final row = {
      'item_id': id,
      'user_id': me,
      'stars': stars,
      'review': review.trim().length > 280 ? review.trim().substring(0, 280) : review.trim(),
      'author': author,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      if (key != null) 'riot_key': key,
    };
    try {
      await c.from('ratings').upsert(row);
    } on PostgrestException catch (e) {
      if (e.code == '23505') throw StateError('This Riot account already rated this item from another VALOWISH account.');
      if (e.code == '22P02' || e.code == '23514') {
        // The cloud doesn't take half stars yet: round to a whole star.
        await c.from('ratings').upsert(row..['stars'] = stars.round().clamp(1, 5));
        mine[id] = stars.roundToDouble();
        await load(force: true);
        return;
      }
      if (e.code == '42703' || e.code == 'PGRST204') {
        // The riot_key column isn't there yet: rate per VALOWISH account only.
        await c.from('ratings').upsert(row..remove('riot_key'));
      } else {
        rethrow;
      }
    }
    mine[id] = stars;
    await load(force: true);
  }

  Future<void> remove(String id) async {
    final c = _c;
    final me = c?.auth.currentUser?.id;
    if (c == null || me == null) return;
    await c.from('ratings').delete().eq('item_id', id).eq('user_id', me);
    mine.remove(id);
    await load(force: true);
  }
}
