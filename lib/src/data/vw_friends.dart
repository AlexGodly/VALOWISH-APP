import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_data.dart';
import 'json_util.dart';
import 'people.dart';

/// VALOWISH friends with requests (9.0): Friends, Incoming and Sent.
/// One tiny row per request on the server; names and pictures are read live
/// from each user's own data (nothing copied).
class VwFriends extends ChangeNotifier {
  VwFriends._();
  static final VwFriends instance = VwFriends._();

  List<Map> friends = const [], incoming = const [], sent = const [], blocked = const [];
  bool loading = false, loaded = false;
  String? error;
  DateTime? _at;

  SupabaseClient get _db => Supabase.instance.client;
  bool get signedIn {
    try {
      return _db.auth.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  String _u(Map m) => '${m['username'] ?? ''}';
  bool isFriend(String u) => friends.any((m) => _u(m) == u);
  bool isIncoming(String u) => incoming.any((m) => _u(m) == u);
  bool isSent(String u) => sent.any((m) => _u(m) == u);
  bool isBlocked(String u) => blocked.any((m) => _u(m) == u);

  /// Loads the three lists (at most every 20 s unless forced).
  Future<void> load({bool force = false, AppData? migrateFrom}) async {
    if (!signedIn) {
      friends = incoming = sent = blocked = const [];
      loaded = true;
      notifyListeners();
      return;
    }
    if (!force && _at != null && DateTime.now().difference(_at!).inSeconds < 20) return;
    loading = true;
    notifyListeners();
    try {
      if (migrateFrom != null) await _migrate(migrateFrom);
      final r = asMap(await _db.rpc('vw_friends'));
      friends = [for (final x in asList(r['friends'])) if (x is Map) x];
      incoming = [for (final x in asList(r['incoming'])) if (x is Map) x];
      sent = [for (final x in asList(r['sent'])) if (x is Map) x];
      blocked = [for (final x in asList(r['blocked'])) if (x is Map) x];
      error = null;
      for (final x in [...friends, ...incoming, ...sent, ...blocked]) {
        People.instance.learn('${x['username']}', name: '${x['name'] ?? ''}', pfp: '${x['pfp'] ?? ''}', badge: '${asList(x['badges']).firstOrNull ?? ''}');
      }
      _at = DateTime.now();
    } catch (e) {
      error = 'Friends couldn\'t be loaded. Check your connection.';
    }
    loading = false;
    loaded = true;
    notifyListeners();
  }

  /// 8.x kept a one-way list; each name becomes a sent request, once.
  Future<void> _migrate(AppData d) async {
    final old = [for (final x in asList(d.root['vwFriends'])) '$x'];
    if (old.isEmpty) return;
    for (final u in old) {
      try {
        await _db.rpc('vw_friend_send', params: {'username': u});
      } catch (_) {
        return; // Server not ready: keep the list and try again later.
      }
    }
    d.root.remove('vwFriends');
    d.save();
  }

  /// 'sent', 'accepted', 'missing', 'self', 'limit', 'blocked' or 'login'.
  Future<String> send(String username) async {
    final r = '${await _db.rpc('vw_friend_send', params: {'username': username.trim().toLowerCase().replaceFirst('@', '')})}';
    await load(force: true);
    return r;
  }

  Future<void> answer(String username, bool accept) async {
    await _db.rpc('vw_friend_answer', params: {'username': username, 'accept': accept});
    await load(force: true);
  }

  Future<void> remove(String username) async {
    await _db.rpc('vw_friend_remove', params: {'username': username});
    await load(force: true);
  }

  /// 38.0: blocks or unblocks. Blocking also ends the friendship, open trades and
  /// invites. 'ok', 'missing', 'self', 'limit' or 'login'.
  Future<String> block(String username, bool on) async {
    final r = '${await _db.rpc('vw_block', params: {'username': username.toLowerCase(), 'block': on})}';
    await load(force: true);
    return r;
  }
}
