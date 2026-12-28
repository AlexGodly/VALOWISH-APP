// VALOWISH 40.0: someone's place by level among every player, asked when it
// shows and kept for ten minutes.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'json_util.dart';
import 'people.dart' show cleanUser;

typedef LevelPlace = ({int rank, int total});

class LevelRanks {
  LevelRanks._();
  static final Map<String, (Future<LevelPlace?>, DateTime)> _known = {};

  /// Tests answer for the server here.
  @visibleForTesting
  static Future<Object?> Function(String username)? ask;

  static Future<LevelPlace?> of(String username) {
    final u = cleanUser(username), k = _known[u];
    if (u.isEmpty) return Future.value();
    if (k != null && DateTime.now().difference(k.$2).inMinutes < 10) return k.$1;
    if (_known.length > 200) _known.clear();
    final f = () async {
      try {
        final r = asMap(ask != null ? await ask!(u) : await Supabase.instance.client.rpc('vw_level_rank', params: {'uname': u}));
        final n = (r['rank'] as num?)?.toInt() ?? 0;
        return n <= 0 ? null : (rank: n, total: (r['total'] as num?)?.toInt() ?? n);
      } catch (_) {
        _known.remove(u);
        return null;
      }
    }();
    _known[u] = (f, DateTime.now());
    return f;
  }
}
