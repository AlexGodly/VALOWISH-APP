// VALOWISH 35.0: Minigames notifications: gifts, trades, sales, gift codes,
// drops from VALOWISH and party invites.
//
// The server only sends an empty "look now" ping (Supabase Realtime); the app
// then takes what is waiting for it, so WishCoins change on screen the moment
// someone sends you some. The history is a short list in your own synced data.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../platform/notifications.dart';
import 'app_data.dart';
import 'card_book.dart';
import 'json_util.dart';
import 'prints.dart';
import 'online.dart';
import 'people.dart';
import 'perf.dart';
import 'store_prefs.dart';
import 'tab_layout.dart';
import 'vw_friends.dart';

/// The kinds: id, name, what it is about.
const kNoticeKinds = [
  ('trade', 'Trade offers', 'Someone offers you a trade, or answers yours'),
  ('gift', 'Gifts from players', 'WishCoins, cards, tokens and their message'),
  ('sold', 'Market sales', 'Which card was bought, by whom and for how much'),
  ('code', 'Gift codes', 'What you got from a code'),
  ('drop', 'Drops from VALOWISH', 'Messages, codes and prizes sent to you'),
  ('party', 'Party invites', 'Someone wants to play with you'),
  ('friend', 'Friend requests', 'Someone wants to add you, or accepted your request'),
];

class Notice {
  Notice(this.m);
  final Map<String, dynamic> m;
  String get id => '${m['id']}';
  String get kind => '${m['k']}';
  String get from => '${m['from'] ?? ''}';
  String get title => '${m['title'] ?? ''}';
  String get body => '${m['body'] ?? ''}';
  DateTime get at => DateTime.fromMillisecondsSinceEpoch((m['at'] as num?)?.toInt() ?? 0);
  int get coins => (m['coins'] as num?)?.toInt() ?? 0;
  List<String> get cards => [for (final x in asList(m['cards'])) '$x'];
  Map<String, int> get tokens => {for (final e in asMap(m['tokens']).entries) e.key: (e.value as num?)?.toInt() ?? 0};
  bool get read => m['read'] == true;
}

/// An invite is worth answering for ten minutes.
const kInviteMinutes = 10;

/// 42.0: "X accepted your friend request" once per person, the newest one: older
/// versions wrote it down again after every update.
List<Map<String, dynamic>> onceEach(List<Map<String, dynamic>> l) {
  final had = <String>{};
  return [
    for (final x in l)
      if (x['k'] != 'friend' || x['from'] == null || had.add('${x['from']} ${x['title']}')) x,
  ];
}

class Notices extends ChangeNotifier {
  Notices._();
  static final Notices instance = Notices._();

  AppData? _data;
  String _uid = '', user = '';
  bool _front = true;
  RealtimeChannel? _mine, _all;
  Timer? _soon;
  DateTime? _last;
  Future<void>? _busy;

  /// Offers waiting for your answer, and your own waiting for theirs.
  List<Map<String, dynamic>> trades = const [];
  List<Map<String, dynamic>> drops = const [];
  bool loaded = false;

  /// Shows a banner (set by the app).
  void Function(Notice n)? onNew;

  /// The invites you can still answer.
  List<Notice> get invites => [for (final n in all) if (n.kind == 'party' && n.m['code'] != null && n.m['answer'] == null && DateTime.now().difference(n.at).inMinutes < kInviteMinutes) n];

  /// 43.0: friends who ask to join your party, and you can still let in.
  List<Notice> get asks => [for (final n in all) if (n.kind == 'party' && n.m['ask'] != null && n.m['code'] == null && n.m['answer'] == null && DateTime.now().difference(n.at).inMinutes < kInviteMinutes) n];

  /// Someone let you into their party (set by the app).
  void Function(Notice n)? onEnter;

  SupabaseClient get _db => Supabase.instance.client;
  bool get ready => _data != null && _uid.isNotEmpty;

  static bool kindOn(String kind) => StorePrefs.instance.on('notice.on') && StorePrefs.instance.on('notice.$kind');

  // ---------------------------------------------------------------- history

  List<Notice> get all => [for (final x in onceEach([for (final x in asList(_data?.root['notices'])) if (x is Map) asMap(x)])) Notice(x)];
  List<Notice> of(String kind) => [for (final n in all) if (n.kind == kind) n];

  int get _dropSeen => (_data?.root['dropSeen'] as num?)?.toInt() ?? 0;
  Set<String> get _tradeSeen => {for (final x in asList(_data?.root['tradeSeen'])) '$x'};
  Set<String> get _friendSeen => {for (final x in asList(_data?.root['friendSeen'])) '$x'};
  bool friendNew(Map f) => !_friendSeen.contains('${f['username']}');
  bool dropNew(Map d) => ((d['id'] as num?)?.toInt() ?? 0) > _dropSeen;
  bool tradeNew(Map t) => t['incoming'] == true && !_tradeSeen.contains('${t['id']}');
  bool claimable(Map d) => asMap(d['reward']).isNotEmpty && d['claimed'] != true && !ended(d);
  static bool ended(Map d) => DateTime.tryParse('${d['expires'] ?? ''}')?.isBefore(DateTime.now()) ?? false;

  /// Everything you haven't looked at (muted kinds don't count).
  int unread([String? kind]) {
    if (!ready) return 0;
    var n = 0;
    for (final x in all) {
      if (!x.read && (kind == null || x.kind == kind) && kindOn(x.kind)) n++;
    }
    if ((kind == null || kind == 'trade') && kindOn('trade')) n += trades.where(tradeNew).length;
    if ((kind == null || kind == 'drop') && kindOn('drop')) n += drops.where(dropNew).length;
    if ((kind == null || kind == 'friend') && kindOn('friend')) n += VwFriends.instance.incoming.where(friendNew).length;
    return n;
  }

  void _write(List<Map<String, dynamic>> l) {
    final d = _data;
    if (d == null) return;
    d.root['notices'] = onceEach(l).take(100).toList();
    d.save();
    notifyListeners();
  }

  Notice add(String kind, Map<String, dynamic> m, {DateTime? at, bool quiet = false}) {
    final t = (at ?? DateTime.now()).millisecondsSinceEpoch;
    final n = Notice({'id': '$t${math.Random().nextInt(9999)}', 'k': kind, 'at': t, ...m}..removeWhere((k, v) => v == null || (v is String && v.isEmpty) || (v is List && v.isEmpty) || (v is Map && v.isEmpty)));
    _write([n.m, for (final x in all) x.m]);
    if (!quiet && kindOn(kind)) _tell(n);
    return n;
  }

  /// Several things at once (you were away) become one banner; an invite comes first.
  List<Notice>? _batch;

  void _tellAll() {
    final l = _batch ?? const <Notice>[];
    _batch = null;
    if (l.isEmpty) return;
    final party = l.where((n) => n.kind == 'party').firstOrNull;
    if (l.length == 1 || party != null) return _tell(party ?? l.first);
    _tell(Notice({'id': 'all${DateTime.now().millisecondsSinceEpoch}', 'k': 'all', 'at': DateTime.now().millisecondsSinceEpoch, 'title': '${l.length} new notifications', 'body': [for (final n in l.take(3)) words(n).$1].join(', ')}));
  }

  void _tell(Notice n) {
    if (_batch != null) {
      _batch!.add(n);
      return;
    }
    if (_front) {
      // 43.0: do not disturb: it waits in the list.
      if (Online.instance.quiet) return;
      onNew?.call(n);
    } else if (StorePrefs.instance.on('notice.system')) {
      final (t, b) = words(n);
      AppNotifications.instance.showMini(n.kind, n.id.hashCode & 0xffff, t, b);
    }
  }

  void change(String id, Map<String, dynamic> with_) => _write([for (final x in all) x.id == id ? {...x.m, ...with_} : x.m]);
  void remove(String id) => _write([for (final x in all) if (x.id != id) x.m]);

  /// Looked at: a whole tab, or everything.
  void markRead([String? kind]) {
    final d = _data;
    if (d == null || unread(kind) == 0) return;
    if (kind == null || kind == 'drop') {
      final top = drops.fold<int>(_dropSeen, (a, x) => math.max(a, (x['id'] as num?)?.toInt() ?? 0));
      d.root['dropSeen'] = top;
    }
    if (kind == null || kind == 'friend') d.root['friendSeen'] = [for (final f in VwFriends.instance.incoming) '${f['username']}'].take(100).toList();
    if (kind == null || kind == 'trade') d.root['tradeSeen'] = [for (final t in trades) '${t['id']}'].take(100).toList();
    _write([for (final x in all) (kind == null || x.kind == kind) && !x.read ? {...x.m, 'read': true} : x.m]);
  }

  void clear([String? kind]) => _write([for (final x in all) if (kind != null && x.kind != kind) x.m]);

  /// Title and line for a banner or a phone notification.
  static (String, String) words(Notice n) {
    final (t, b) = _words(n);
    // 36.0: people by their name.
    final from = n.from;
    if (from.isEmpty) return (t, b);
    final name = nameOf(from);
    return (t.replaceAll('@$from', name), b.replaceAll('@$from', name));
  }

  static (String, String) _words(Notice n) {
    final what = [
      if (n.coins > 0) '${_n(n.coins)} WishCoins',
      if (n.cards.isNotEmpty) '${n.cards.length} card${n.cards.length == 1 ? '' : 's'}',
      if (n.tokens.values.any((v) => v > 0)) '${n.tokens.values.fold(0, (a, b) => a + b)} tokens',
    ].join(', ');
    return switch (n.kind) {
      'sold' => ('@${n.from} bought ${n.m['name'] ?? 'your card'}', 'You got ${_n(n.coins)} WishCoins'),
      'gift' => ('A gift from @${n.from}', n.body.isNotEmpty ? '$what: "${n.body}"' : what),
      'trade' => (n.title, what.isEmpty ? n.body : 'You got $what'),
      'party' => (n.title, n.body),
      'code' => ('Code ${n.title} redeemed', what.isEmpty ? n.body : what),
      _ => (n.title, n.body),
    };
  }

  static String _n(int v) => v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

  // ---------------------------------------------------------------- live

  bool get _want => _uid.isNotEmpty && (_front || !_phone) && !TabLayout.stopped('VALOWISH', 'notifications');
  bool get _games => minigamesOn() && !TabLayout.off('minigames');
  bool get _phone => kIsWeb || defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  /// Call when the account, the settings or the app's visibility change.
  void sync(AppData data, {required String uid, required String username, bool? front}) {
    _data = data;
    if (front != null) {
      final back = front && !_front;
      _front = front;
      if (back) refresh(force: true);
    }
    if (uid != _uid) {
      _uid = uid;
      user = username;
      trades = const [];
      drops = const [];
      loaded = false;
      _last = null;
      _drop();
      notifyListeners();
    }
    VwFriends.instance
      ..removeListener(_noteSent)
      ..addListener(_noteSent);
    if (!_want) {
      _drop();
      return;
    }
    if (_mine != null) return;
    try {
      _mine = _db.channel('vwu-$_uid')
        ..onBroadcast(event: 'ping', callback: (_) => _ping())
        ..subscribe();
      _all = _db.channel('vwall')
        // Everyone gets this one at once: spread the answers over a few seconds.
        ..onBroadcast(event: 'ping', callback: (_) => Timer(Duration(milliseconds: math.Random().nextInt(5000)), _ping))
        ..subscribe();
    } catch (_) {}
    refresh();
    _peekKey();
  }

  void _drop() {
    _soon?.cancel();
    for (final c in [_mine, _all]) {
      if (c != null) unawaited(_db.removeChannel(c).then((_) {}, onError: (_) {}));
    }
    _mine = _all = null;
  }

  /// At most one look every 1.5 seconds, however many pings arrive.
  void _ping() {
    if (_soon?.isActive ?? false) return;
    _soon = Timer(const Duration(milliseconds: 400), () async {
      await refresh(force: true);
      _soon = Timer(const Duration(milliseconds: 1100), () {});
    });
  }

  Future<void> refresh({bool force = false}) {
    if (!ready) return Future.value();
    if (!force && _last != null && DateTime.now().difference(_last!) < const Duration(minutes: 1)) return Future.value();
    return _busy ??= _refresh().whenComplete(() => _busy = null);
  }

  Future<void> _refresh() async {
    _last = DateTime.now();
    final d = _data!, uid = _uid;
    _batch = [];
    try {
      await _friends(d);
      if (uid != _uid) return;
    } catch (_) {}
    if (!_games) {
      loaded = true;
      notifyListeners();
      _tellAll();
      return;
    }
    try {
      final r = await Future.wait<dynamic>([
        _db.rpc('vw_inbox_take'),
        _db.rpc('vw_trade_list').then<dynamic>((v) => v, onError: (_) => null),
        _db.rpc('vw_casts_mine').then<dynamic>((v) => v, onError: (_) => null),
      ]);
      if (uid != _uid) return;
      _deliver(d, [for (final x in asList(r[0])) if (x is Map) asMap(x)]);
      if (r[1] is List) {
        final before = {for (final t in trades) '${t['id']}'};
        trades = [for (final x in r[1] as List) if (x is Map) asMap(x)];
        for (final t in trades) {
          if (tradeNew(t) && !before.contains('${t['id']}') && kindOn('trade')) {
            _tell(Notice({'id': '${t['id']}', 'k': 'trade', 'at': DateTime.now().millisecondsSinceEpoch, 'from': '${t['from']}', 'title': '@${t['from']} offers you a trade', 'body': 'Tap to see it'}));
          }
        }
      }
      if (r[2] is List) {
        final before = {for (final x in drops) '${x['id']}'};
        drops = [for (final x in r[2] as List) if (x is Map) asMap(x)];
        for (final x in drops) {
          if (dropNew(x) && !before.contains('${x['id']}') && kindOn('drop')) {
            _tell(Notice({'id': '${x['id']}', 'k': 'drop', 'at': DateTime.now().millisecondsSinceEpoch, 'title': '${x['title']}', 'body': '${x['body'] ?? (claimable(x) ? 'Tap to claim it' : '')}'}));
          }
        }
      }
      loaded = true;
      notifyListeners();
    } catch (_) {
      // Offline: it all waits on the server.
    }
    _tellAll();
  }

  /// Remembers who you asked the moment you ask, so their yes is never missed.
  void _noteSent() {
    final d = _data;
    if (d == null || !ready) return;
    final was = [for (final x in asList(d.root['friendSent'])) '$x'];
    final add = [for (final x in VwFriends.instance.sent) if (!was.contains('${x['username']}')) '${x['username']}'];
    if (add.isEmpty) return;
    d.root['friendSent'] = [...was, ...add];
    d.save();
  }

  /// Friend requests: who asked you since you last looked, and who said yes.
  Future<void> _friends(AppData d) async {
    final f = VwFriends.instance;
    final before = {for (final x in f.incoming) '${x['username']}'};
    await f.load(force: true);
    if (f.error != null) return;
    for (final x in f.incoming) {
      final u = '${x['username']}';
      if (friendNew(x) && !before.contains(u) && kindOn('friend')) {
        _tell(Notice({'id': 'f$u', 'k': 'friend', 'at': DateTime.now().millisecondsSinceEpoch, 'from': u, 'title': '@$u wants to be friends', 'body': 'Tap to answer'}));
      }
    }
    final sent = [for (final x in f.sent) '${x['username']}'], was = [for (final x in asList(d.root['friendSent'])) '$x'];
    // 42.0: a yes is told once, on whichever device. The list of who you asked
    // could come back from another device or after an update, and with it the same
    // news. Who was told is kept until you aren't friends anymore.
    final known = d.root['friendTold'] is List, told = {for (final x in asList(d.root['friendTold'])) '$x'};
    for (final u in was) {
      if (sent.contains(u) || !f.isFriend(u) || !told.add(u)) continue;
      // The first time after the update: they have all been told already.
      if (known) add('friend', {'from': u, 'title': '@$u accepted your friend request', 'body': 'You are friends now.'});
    }
    final keep = [for (final u in told) if (f.isFriend(u)) u]..sort(), before2 = [for (final x in asList(d.root['friendTold'])) '$x'];
    final news = !known || keep.length != before2.length || !keep.every(before2.contains);
    if (news || sent.length != was.length || !sent.every(was.contains)) {
      d.root['friendTold'] = keep;
      // Empty, not gone: a key that is missing comes back from the other copy.
      d.root['friendSent'] = sent;
      d.save();
    }
  }

  /// Adds what was waiting to your account and writes it down.
  void _deliver(AppData d, List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return;
    final book = CardBook(d);
    for (final x in rows) {
      final n = (x['coins'] as num?)?.toInt() ?? 0;
      final ids = [for (final c in asList(x['cards'])) '$c'];
      final note = '${x['note'] ?? ''}';
      final info = asMap(x['info']);
      final at = DateTime.tryParse('${x['at'] ?? ''}');
      final from = '${info['from'] ?? RegExp(r'@([a-z0-9_.\-]+)').firstMatch(note)?.group(1) ?? ''}';
      // An admin set your level and WishCoins.
      if (note.startsWith('@admin:set name=')) {
        final n = note.substring(16);
        d.setName(n);
        add('drop', {'title': 'Your name was changed', 'body': n.isEmpty ? 'An admin removed your name. People see your username.' : 'An admin named you $n.'}, at: at);
        continue;
      }
      if (note.startsWith('@admin:set ')) {
        final c = int.tryParse(RegExp(r'coins=(\d+)').firstMatch(note)?.group(1) ?? '');
        final l = int.tryParse(RegExp(r'level=(\d+)').firstMatch(note)?.group(1) ?? '');
        if (c != null && l != null) {
          book.stats.adminSet(c, l);
          add('drop', {'title': 'Your account was updated', 'body': 'An admin set you to level $l with ${_n(c)} WishCoins.'}, at: at);
        }
        continue;
      }
      switch ('${info['t'] ?? ''}') {
        case 'party':
          final fresh = at == null || DateTime.now().difference(at).inMinutes < kInviteMinutes;
          if (fresh && kindOn('party')) {
            // Only the newest invite of each person.
            for (final o in invites) {
              if (o.from == from) remove(o.id);
            }
            final fee = (info['fee'] as num?)?.toInt() ?? 0;
            add('party', {'from': from, 'code': '${info['code']}', 'title': '@$from invites you to play', 'body': '${info['title'] ?? 'A game'} · ${fee == 0 ? 'free entry' : '${_n(fee)} WishCoins entry'}', 'game': '${info['game'] ?? ''}'}, at: at);
          }
          continue;
        case 'ask':
          final fresh = at == null || DateTime.now().difference(at).inMinutes < kInviteMinutes;
          if (fresh && kindOn('party')) {
            for (final o in asks) {
              if (o.from == from) remove(o.id);
            }
            add('party', {'from': from, 'ask': '${info['kind']}', 'title': '@$from asks to join your party', 'body': info['kind'] == 'val' ? 'Your VALORANT party' : 'Your VALOWISH party'}, at: at);
          }
          continue;
        case 'ask_yes':
          final fresh = at == null || DateTime.now().difference(at).inMinutes < kInviteMinutes;
          final n = add('party', {'from': from, 'ask': '${info['kind']}', 'code': '${info['code'] ?? ''}', 'title': '@$from let you into their party', 'body': info['kind'] == 'val' ? 'Code ${info['code']} in VALORANT' : 'A VALOWISH party'}, at: at, quiet: fresh && _front && onEnter != null);
          if (fresh && _front) onEnter?.call(n);
          continue;
        case 'ask_no':
          add('party', {'from': from, 'title': '@$from can\'t take you right now'}, at: at);
          continue;
        case 'ban':
          book.addCards(ids);
          add('drop', {'title': 'A card left the game', 'body': 'You were selling ${ids.length == 1 ? 'a card' : '${ids.length} cards'} that ${ids.length == 1 ? 'was' : 'were'} taken out of the game. You get what ${ids.length == 1 ? 'it is' : 'they are'} worth.'}, at: at);
          continue;
        case 'party_no':
          add('party', {'from': from, 'title': '@$from can\'t join right now', 'read': true}, at: at);
          continue;
      }
      if (n > 0 && note.startsWith('Sold')) {
        book.stats.earn(n, note, xp: 1500 + n * 2, boost: false);
        book.stats.bump('market');
      } else if (n > 0) {
        book.stats.transfer(n, note);
      }
      if (ids.isNotEmpty && note.contains('accepted')) {
        book.stats.earn(0, note, xp: 2000 + 500 * ids.length);
        book.stats.bump('trades');
      }
      var tokens = {for (final e in asMap(info['tokens']).entries) e.key: (e.value as num?)?.toInt() ?? 0};
      if (note.startsWith('Gift from')) {
        book.stats.bump('giftsIn');
        // Gifts sent before the server wrote the details down.
        final tk = tokens.isNotEmpty ? null : RegExp(r'^Gift from @[a-z0-9_.\-]+ \[tokens ([a-z:0-9,]+)\]').firstMatch(note)?.group(1);
        if (tk != null) tokens = {for (final y in tk.split(',')) if (y.contains(':')) y.split(':').first: int.tryParse(y.split(':').last) ?? 0};
        if (tokens.isNotEmpty) book.takeTokens(tokens);
      }
      book.addCards(taggedCards(ids, info['prints']));
      if (note.startsWith('Sold')) {
        final name = '${info['name'] ?? RegExp(r'^Sold (.+) to @').firstMatch(note)?.group(1) ?? 'your card'}';
        add('sold', {'from': from, 'name': name, 'card': info['card'], 'coins': n}, at: at);
      } else if (note.startsWith('Gift from')) {
        final msg = '${info['msg'] ?? RegExp(r'^Gift from @[a-z0-9_.\-]+(?: \[[^\]]*\])?: (.+)$').firstMatch(note)?.group(1) ?? ''}';
        add('gift', {'from': from, 'coins': n, 'cards': ids, 'tokens': tokens, 'body': msg}, at: at);
      } else {
        final yes = note.contains('accepted');
        add('trade', {'from': from, 'ok': yes, 'title': yes ? '@$from accepted your trade' : '@$from said no to your trade', 'body': yes ? '' : 'Your cards and WishCoins are back.', 'coins': n, 'cards': ids, 'gave': asList(info['gave']), 'gaveCoins': info['gaveCoins']}, at: at);
      }
    }
  }

  // ---------------------------------------------------------------- phones, while closed

  /// The background service asks with this key, which can do nothing else.
  Future<void> _peekKey() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final p = await SharedPreferences.getInstance();
      final on = StorePrefs.instance.on('notice.on') && StorePrefs.instance.on('notice.system');
      if (!on) {
        await p.remove('notice.peek');
        return;
      }
      if (p.getString('notice.peekFor') != _uid || (p.getString('notice.peek') ?? '').isEmpty) {
        final k = await _db.rpc('vw_peek_key');
        if (k is! String || k.isEmpty) return;
        await p.setString('notice.peek', k);
        await p.setString('notice.peekFor', _uid);
      }
      await p.setString('notice.off', [for (final k in kNoticeKinds) if (!StorePrefs.instance.on('notice.${k.$1}')) k.$1].join(','));
    } catch (_) {}
  }

  void settingsChanged() {
    notifyListeners();
    _peekKey();
  }
}
