// Community ratings: 1–5 stars and a short review per item, one per VALOWISH
// account, shared by everyone (Supabase table `ratings`, summary view
// `rating_summary`). Read without an account; rating needs one.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RatingSummary {
  const RatingSummary(this.average, this.count);
  final double average;
  final int count;
}

class Review {
  Review(this.stars, this.text, this.author, this.at, {this.mine = false});
  final int stars;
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
        Review(((r['stars'] as num?) ?? 0).toInt(), '${r['review'] ?? ''}', '${r['author'] ?? ''}', DateTime.tryParse('${r['updated_at'] ?? ''}'),
            mine: me != null && r['user_id'] == me),
    ];
  }

  Future<void> rate(String id, int stars, String review, String author) async {
    final c = _c;
    final me = c?.auth.currentUser?.id;
    if (c == null || me == null) throw StateError('Sign in to your VALOWISH account to rate.');
    await c.from('ratings').upsert({
      'item_id': id,
      'user_id': me,
      'stars': stars.clamp(1, 5),
      'review': review.trim().length > 280 ? review.trim().substring(0, 280) : review.trim(),
      'author': author,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    await load(force: true);
  }

  Future<void> remove(String id) async {
    final c = _c;
    final me = c?.auth.currentUser?.id;
    if (c == null || me == null) return;
    await c.from('ratings').delete().eq('item_id', id).eq('user_id', me);
    await load(force: true);
  }
}
