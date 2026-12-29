import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'big_store.dart';
import '../config.dart';
import 'app_data.dart';
import 'json_util.dart';
import 'merge.dart';

/// Cloud sync with the website's `valowish_data` row: same table, same data,
/// same rules (optimistic locking on updated_at, three-way merge, never
/// silently wiping a large part of the cloud copy).
class CloudSync extends ChangeNotifier {
  CloudSync(this.data);
  final AppData data;

  static Future<void> init() => Supabase.initialize(url: kSupabaseUrl, publishableKey: kSupabaseKey);
  SupabaseClient get _c => Supabase.instance.client;

  User? user;
  String status = 'local'; // local | checking | synced | pending | offline | conflict
  String message = 'Saved on this device. Log in to sync with the website.';
  String lastSync = '';
  Map<String, dynamic>? conflictRemote;
  String? _conflictStamp;
  bool _allowLargeRemoval = false;
  Timer? _debounce, _retry;
  int _retryCount = 0;
  Future<void> _serial = Future.value();
  StreamSubscription<AuthState>? _sub;

  static const _metaPrefix = 'valowish_app_sync_v1_';
  static const _accountPrefix = 'valowish_app_account_v1_';
  static const _activeAccountKey = 'valowish_app_last_account_v1';

  AppLifecycleListener? _life;

  void attach() {
    data.onLocalChange = requestSync;
    // Coming back to the app (often with the connection back) syncs right away.
    _life ??= AppLifecycleListener(onResume: () {
      if (user != null && status != 'synced') {
        _retryCount = 0;
        _queue();
      }
    });
    user = _c.auth.currentUser;
    _sub = _c.auth.onAuthStateChange.listen((s) {
      final u = s.session?.user;
      if (u != null && u.id != user?.id) {
        _activate(u);
      } else if (u == null && user != null) {
        _detach();
      }
    }, onError: (Object e) {
      // Offline or a dropped connection while refreshing the sign-in: Supabase
      // retries by itself and you stay signed in, so this isn't an error.
    });
    if (user != null) _activate(user!);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _debounce?.cancel();
    _retry?.cancel();
    _life?.dispose();
    super.dispose();
  }

  // Accounts are a username and a password. Supabase needs an email-shaped login, so a
  // username is stored as username@users.valowish.app (never emailed). A real email is
  // optional; older accounts still log in with their email. Same rules as the website.
  static const userDomain = 'users.valowish.app';
  static String authEmailFor(String login) {
    final l = login.trim();
    return l.contains('@') ? l : '${l.toLowerCase()}@$userDomain';
  }

  static bool validUsername(String u) => RegExp(r'^[a-z0-9_.]{3,20}$').hasMatch(u);

  String get username {
    final u = user;
    if (u == null) return '';
    final n = u.userMetadata?['username'];
    if (n is String && n.isNotEmpty) return n;
    final e = u.email ?? '';
    return e.endsWith('@$userDomain') ? e.substring(0, e.length - userDomain.length - 1) : e;
  }

  /// Your name, shown above your username (optional, up to 30 characters).
  String get displayName {
    final n = user?.userMetadata?['display_name'];
    return n is String ? n.trim() : '';
  }

  Future<String?> changeDisplayName(String name) async {
    final n = name.trim();
    if (n.length > 30) return 'Up to 30 characters.';
    try {
      final r = await _c.auth.updateUser(UserAttributes(data: {'display_name': n}));
      user = r.user ?? user;
      notifyListeners();
      return null;
    } on AuthException catch (x) {
      return x.message;
    }
  }

  String get contactEmail {
    final c = user?.userMetadata?['contact_email'];
    if (c is String) return c;
    final e = user?.email ?? '';
    return e.endsWith('@$userDomain') ? '' : e;
  }

  Future<String?> signIn(String login, String password) async {
    try {
      await _c.auth.signInWithPassword(email: authEmailFor(login), password: password);
      return null;
    } on AuthException catch (e) {
      return e.message.toLowerCase().contains('invalid') ? 'Wrong username or password.' : e.message;
    } catch (e) {
      return 'Could not log in: $e';
    }
  }

  Future<String?> signUp(String login, String password, {String contactEmail = ''}) async {
    final u = login.trim().toLowerCase();
    if (!validUsername(u)) return 'Pick a username of 3–20 letters, numbers, _ or .';
    if (password.length < 6) return 'Use at least six characters for the password.';
    try {
      final r = await _c.auth.signUp(email: authEmailFor(u), password: password, data: {'username': u, 'contact_email': contactEmail.trim()});
      if (r.session == null) return await signIn(u, password);
      return null;
    } on AuthException catch (e) {
      return e.message.toLowerCase().contains('registered') ? 'That username is taken.' : e.message;
    } catch (e) {
      return 'Could not create the account: $e';
    }
  }

  Future<String?> changeUsername(String name) async {
    final u = name.trim().toLowerCase();
    if (!validUsername(u)) return '3–20 letters, numbers, _ or .';
    // Done in the database: Supabase would otherwise try to email the old address
    // (which fails for usernames, and for accounts made with an email before 1.8).
    try {
      final r = '${await _c.rpc('change_username', params: {'new_username': u})}';
      if (r == 'taken') return 'That username is taken.';
      if (r == 'invalid') return '3–20 letters, numbers, _ or .';
      if (r == 'not_signed_in') return 'Log in again first.';
      final fresh = await _c.auth.refreshSession();
      user = fresh.user ?? _c.auth.currentUser ?? user;
      notifyListeners();
      return null;
    } on PostgrestException catch (e) {
      return 'Could not change the username right now (${e.code ?? e.message}).';
    } catch (e) {
      return 'Could not change the username: $e';
    }
  }

  Future<String?> changeContactEmail(String email) async {
    final e = email.trim();
    if (e.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) return 'That email doesn\'t look right.';
    try {
      final r = await _c.auth.updateUser(UserAttributes(data: {'contact_email': e}));
      user = r.user ?? user;
      notifyListeners();
      return null;
    } on AuthException catch (x) {
      return x.message;
    }
  }

  Future<String?> changePassword(String password) async {
    if (password.length < 6) return 'At least six characters.';
    try {
      await _c.auth.updateUser(UserAttributes(password: password));
      return null;
    } on AuthException catch (e) {
      return e.message;
    }
  }

  Future<void> signOut() async {
    await _c.auth.signOut();
    _detach();
  }

  void _detach() {
    _debounce?.cancel();
    _retry?.cancel();
    user = null;
    conflictRemote = null;
    status = 'local';
    message = 'Signed out. Changes stay on this device until you log in.';
    notifyListeners();
  }

  /// One saved copy per account on this device, like the website.
  void _selectAccountLocal(User u) {
    final p = data.prefs;
    if (p == null) return;
    final previous = p.getString(_activeAccountKey);
    if (previous != null && previous != u.id) {
      BigStore.instance.setString('$_accountPrefix$previous', jsonEncode(data.root));
      final saved = BigStore.instance.getString('$_accountPrefix${u.id}');
      data.replace(saved != null ? jsonDecode(saved) as Map<String, dynamic> : blankData());
    }
    p.setString(_activeAccountKey, u.id);
  }

  void _activate(User u) {
    user = u;
    _selectAccountLocal(u);
    status = 'checking';
    message = 'Restoring your saved VALOWISH cloud data…';
    notifyListeners();
    _queue();
  }

  void requestSync() {
    if (user == null) return;
    status = conflictRemote != null ? 'conflict' : 'pending';
    notifyListeners();
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), _queue);
  }

  Future<void> syncNow() => _queue();

  /// 42.0: called after this device saved something new to the cloud.
  void Function()? onSaved;

  /// Another device saved: takes it, after a look at the time of the last save
  /// (a few bytes), so nothing is downloaded twice.
  Future<void> pull() async {
    final u = user;
    if (u == null || conflictRemote != null) return;
    if (status == 'synced') {
      try {
        final r = await _c.from('valowish_data').select('updated_at').eq('user_id', u.id).maybeSingle();
        if (r != null && r['updated_at'] == _stamp) return;
      } catch (_) {
        return;
      }
    }
    await _queue();
  }

  /// The save this device has.
  String _stamp = '';

  Future<void> _queue() {
    final op = _serial.then((_) async {
      if (user == null || conflictRemote != null) return;
      try {
        await _roundTrip(0);
        _retryCount = 0;
      } catch (e) {
        status = 'offline';
        // No internet, or the cloud is down: nothing is lost, it all waits on the device.
        message = 'Offline: your changes are saved on this device and sync on their own when the connection is back.';
        debugPrint('VALOWISH sync: $e');
        _retry?.cancel();
        final wait = Duration(seconds: [2, 4, 8, 16, 32, 60][_retryCount.clamp(0, 5)]);
        _retryCount++;
        _retry = Timer(wait, _queue);
      }
      notifyListeners();
    });
    _serial = op.catchError((_) {});
    return op;
  }

  Map<String, dynamic>? _baseline(String uid) {
    final raw = BigStore.instance.getString('$_metaPrefix$uid');
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  void _saveBaseline(String uid, Map<String, dynamic> d, String stamp) {
    _stamp = stamp;
    lastSync = DateTime.now().toUtc().toIso8601String();
    BigStore.instance.setString('$_metaPrefix$uid', jsonEncode({'data': payloadOf(d), 'updated_at': stamp, 'confirmed_at': lastSync}));
  }

  Future<Map<String, dynamic>?> _readRow(String uid) async {
    final r = await _c.from('valowish_data').select('data,updated_at').eq('user_id', uid).maybeSingle();
    return r;
  }

  Future<String?> _writeRow(String uid, String? stamp, Map<String, dynamic> desired) async {
    final when = DateTime.now().toUtc().toIso8601String();
    try {
      final Map<String, dynamic>? r;
      if (stamp != null) {
        r = await _c.from('valowish_data').update({'data': desired, 'updated_at': when}).eq('user_id', uid).eq('updated_at', stamp).select('updated_at').maybeSingle();
      } else {
        r = await _c.from('valowish_data').insert({'user_id': uid, 'data': desired, 'updated_at': when}).select('updated_at').maybeSingle();
      }
      return r?['updated_at'] as String?;
    } on PostgrestException catch (e) {
      if (e.code == '23505') return null;
      rethrow;
    }
  }

  static bool hasContent(Map<String, dynamic> v) {
    final x = payloadOf(v), b = payloadOf(blankData());
    if (x['riotProfiles'] is Map && (x['riotProfiles'] as Map).isNotEmpty) return true;
    for (final k in ['wishlist', 'owned', 'priority', 'favorites', 'history', 'loadouts', 'goals', 'buyingPlans']) {
      if ((x[k] as List).isNotEmpty) return true;
    }
    for (final k in ['prices', 'notes', 'tags', 'priorityViews']) {
      if ((x[k] as Map).isNotEmpty) return true;
    }
    return x['vp'] != b['vp'] || x['name'] != b['name'] || !sameData(x['rarityPrices'], b['rarityPrices']);
  }

  @visibleForTesting
  static ({int removed, int total}) lossOf(Map<String, dynamic> remote, Map<String, dynamic> desired) => _loss(remote, desired);

  static ({int removed, int total}) _loss(Map<String, dynamic> remote, Map<String, dynamic> desired) {
    // 36.0: you said the lists without a Riot account can go.
    // 42.1: also when an older device brought them back since, or this device
    // would never sync again.
    if (desired['listsGone'] != null && asMap(desired['riotProfiles']).isNotEmpty) return (removed: 0, total: 0);
    var removed = 0, total = 0;
    for (final k in ['wishlist', 'owned', 'priority', 'favorites']) {
      final keep = asIds(desired[k]).toSet(), r = asIds(remote[k]);
      total += r.length;
      removed += r.where((i) => !keep.contains(i)).length;
    }
    for (final k in ['buyingPlans', 'loadouts', 'goals']) {
      String idOf(dynamic x) => x is Map ? '${x['id']}' : 'null';
      final keep = ((desired[k] as List?) ?? const []).map(idOf).toSet(), r = (remote[k] as List?) ?? const [];
      total += r.length;
      removed += r.where((x) => !keep.contains(idOf(x))).length;
    }
    return (removed: removed, total: total);
  }

  Future<void> _roundTrip(int depth) async {
    final u = user;
    if (u == null) return;
    if (depth > 4) throw StateError('cloud kept changing during save');
    final stored = _baseline(u.id);
    final base = stored?['data'] is Map ? payloadOf(stored!['data'] as Map<String, dynamic>) : null;
    final row = await _readRow(u.id);
    if (user?.id != u.id) return; // An account switch must never write another account's data.
    final remote = row?['data'] is Map ? payloadOf(Map<String, dynamic>.from(row!['data'] as Map)) : null;
    final stamp = row?['updated_at'] as String?;
    final local = payloadOf(data.root);

    if (remote == null) {
      final written = await _writeRow(u.id, null, local);
      if (written == null) return _roundTrip(depth + 1);
      _saveBaseline(u.id, local, written);
      onSaved?.call();
      _done('Cloud backup saved');
      return;
    }
    if (sameData(local, remote)) {
      _saveBaseline(u.id, remote, stamp!);
      _done('All changes saved');
      return;
    }
    if (base != null && sameData(local, base)) {
      data.replace(remote);
      _saveBaseline(u.id, remote, stamp!);
      _done('Updated from the cloud');
      return;
    }
    var desired = local;
    if ((base != null && !sameData(remote, base)) || (base == null && hasContent(local) && hasContent(remote))) {
      final preferLocal = data.lastLocalEdit.isNotEmpty &&
          (DateTime.tryParse(stamp ?? '') == null || DateTime.parse(data.lastLocalEdit).isAfter(DateTime.parse(stamp!)));
      final merged = merge3(base ?? payloadOf(blankData()), local, remote, '', preferLocal ? 'local' : 'remote');
      desired = payloadOf(merged.value as Map<String, dynamic>);
      if (!sameData(payloadOf(data.root), desired)) data.replace(desired);
    } else if (base == null && !hasContent(local)) {
      data.replace(remote);
      _saveBaseline(u.id, remote, stamp!);
      _done('Cloud data restored on this device');
      return;
    }
    if (desired['listsGone'] != null && asMap(desired['riotProfiles']).isNotEmpty) data.keepOld(remote);
    final loss = _loss(remote, desired);
    if (!_allowLargeRemoval && loss.removed >= 10 && loss.removed * 4 > loss.total) {
      conflictRemote = remote;
      _conflictStamp = stamp;
      status = 'conflict';
      message = 'Sync paused: this device would remove ${loss.removed} of ${loss.total} saved items from your cloud data.';
      notifyListeners();
      return;
    }
    _allowLargeRemoval = false;
    final written = await _writeRow(u.id, stamp, desired);
    if (written == null) return _roundTrip(depth + 1);
    _saveBaseline(u.id, desired, written);
    onSaved?.call();
    _done(sameData(payloadOf(data.root), desired) ? 'All changes saved' : 'More changes are waiting to save');
  }

  void _done(String msg) {
    conflictRemote = null;
    status = 'synced';
    message = msg;
    notifyListeners();
  }

  /// Resolve a paused sync: keep this device's copy, or take the cloud's.
  Future<void> resolveConflict({required bool keepDevice}) async {
    final remote = conflictRemote, u = user;
    if (remote == null || u == null) return;
    if (keepDevice) {
      _allowLargeRemoval = true;
    } else {
      data.replace(remote);
      if (_conflictStamp != null) _saveBaseline(u.id, remote, _conflictStamp!);
    }
    conflictRemote = null;
    await _queue();
  }
}
