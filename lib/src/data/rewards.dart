// VALOWISH 42.1: everything you do earns XP and WishCoins, quietly. Nothing pops
// up: it is in your balance, and the history says what it was for, one line per
// thing a day.
//
// Two ways in, and both already cover what is added later:
//  - what you make: every list, plan, note, setting… in your data is counted by
//    its size, whatever it is. More than ever before is paid; taking things out
//    and putting them back isn't. What was there before 42.1 is paid once.
//  - what you look at: every page that opens, and every player you check.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'app_data.dart';
import 'json_util.dart';
import 'minigames.dart';
import 'perf.dart' show minigamesOn;

/// WishCoins and XP for something you made (a list, a plan, a strat), for one
/// thing in it, for a page, and for a player you checked.
const kMadePays = (100, 1000), kItemPays = (15, 150), kPagePays = (8, 100), kPlayerPays = (40, 400);

/// How much is paid in a day: things made and added, pages, players. The rest of
/// what you added is paid on the next days. The first time everything is.
const kItemsADay = 600, kPagesADay = 80, kPlayersADay = 60, kChangesADay = 60;

/// Not something you did: what the app keeps for itself, or reads from Riot.
const _notYours = {
  'minigames', 'cardBook', 'riotProfiles', 'riotLive', 'notices', 'rewarded', 'history', 'identity', 'gearSnapshot', 'acquired', 'bundleContents', 'worth', 'riotOrder',
  'friendSent', 'friendTold', 'friendSeen', 'dropSeen', 'tradeSeen', 'listsFirst', 'listsGone', 'liveCode', 'name36', 'look36', 'collectorPfp', 'collectorBg',
  'cloudUser', 'levelSnapshot', 'wishedAt',
};

const _names = {
  'wishlist': 'Wishlist',
  'owned': 'Collection',
  'priority': 'Priority list',
  'favorites': 'Favorites',
  'customLists': 'My lists',
  'tierLists': 'Tier lists',
  'loadouts': 'Loadouts',
  'gearPresets': 'My Gear presets',
  'buyingPlans': 'Buying plans',
  'bundleReserve': 'Bundle plans',
  'bundleEdits': 'Bundles you edited',
  'prices': 'Prices you set',
  'tiers': 'Ranks you gave',
  'skinCups': 'Skin cups',
  'storeDraws': 'Store draws',
  'purchases': 'Purchases',
  'playbook': 'Playbook',
  'playbookFolders': 'Playbook',
  'lineups': 'Lineups',
  'share': 'Your profile',
  'pfp': 'Your profile',
  'vwBg': 'Your profile',
  'name': 'Your profile',
  'collectorBgs': 'Backgrounds',
  'badge': 'Your badges',
  'badgeOrder': 'Your badges',
  'badgesOff': 'Your badges',
  'tabPresets': 'Your tabs',
  'preferences': 'Settings',
  'strategy': 'Priority rules',
  'ratings': 'Ratings',
  'friends': 'Friends',
  'settings': 'Settings',
  'notes': 'Notes',
  'monthPlans': 'Month plans',
  'topups': 'VP you added',
  'vp': 'VP you added',
  'rarityPrices': 'Prices you set',
  'storeDecisionRules': 'Store rules',
  'priorityViews': 'Priority views',
  'crosshairLibrary': 'Crosshairs',
};

/// What the history calls it; something new gets its own name in words.
String rewardName(String k) => _names[k] ?? (k.isEmpty ? k : k[0].toUpperCase() + k.substring(1).replaceAllMapped(RegExp(r'([A-Z])'), (m) => ' ${m[1]!.toLowerCase()}'));

/// How many things were made in [v], and how many are in them.
(int, int) sizeOf(Object? v, [int depth = 0]) {
  if (depth > 5) return (0, 0);
  if (v is String) return (0, depth == 0 && v.isNotEmpty ? 1 : 0);
  if (v is List) {
    var made = 0, items = 0;
    for (final x in v) {
      if (x is Map) {
        // A list, a plan, a loadout: itself, and what is inside.
        if (depth == 0) made++;
        for (final y in x.values) {
          if (y is! List && y is! Map) continue;
          final (a, b) = sizeOf(y, depth + 1);
          made += a;
          items += b;
        }
      } else if (x is List) {
        final (a, b) = sizeOf(x, depth + 1);
        made += a;
        items += b;
      } else if (x != null) {
        items++;
      }
    }
    return (made, items);
  }
  if (v is Map) {
    var made = 0, items = 0;
    for (final x in v.values) {
      if (x is Map || x is List) {
        final (a, b) = sizeOf(x, depth + 1);
        made += a;
        items += b;
      } else if (x != null && '$x'.isNotEmpty) {
        items++;
      }
    }
    return (made, items);
  }
  return (0, 0);
}

final Map<String, dynamic> _blank = ensureShape(null);

/// Everything in your data by its kind, over all your accounts.
Map<String, (int, int)> tally(Map root) {
  final out = <String, (int, int)>{};
  // What every profile starts with isn't yours.
  final start = {for (final e in _blank.entries) e.key: sizeOf(e.value)};
  void add(Map m) {
    for (final e in m.entries) {
      final k = '${e.key}';
      if (_notYours.contains(k)) continue;
      final all = sizeOf(e.value), base = start[k] ?? (0, 0), a = math.max(0, all.$1 - base.$1), b = math.max(0, all.$2 - base.$2);
      if (a == 0 && b == 0) continue;
      final was = out[k] ?? (0, 0);
      out[k] = (was.$1 + a, was.$2 + b);
    }
  }

  add(root);
  for (final p in asMap(root['riotProfiles']).values) {
    add(asMap(asMap(p)['data']));
  }
  return out;
}

class Rewards {
  Rewards._();
  static final Rewards instance = Rewards._();

  AppData? _d;
  bool Function() _ready = () => true;
  Timer? _timer;
  bool _dirty = true, _paying = false;
  int _pages = 0;
  final Set<String> _players = {};

  /// What your data looked like at the last look, so a new order or an edited
  /// note counts as well, and what the app writes by itself doesn't.
  int? _print;
  int _counted = 0;
  int _prefs = 0;

  /// Counts that live somewhere else (ratings, friends).
  final Map<String, int Function()> sources = {};

  /// [ready]: your account's data is here, so nothing is paid twice.
  void attach(AppData d, {required bool Function() ready}) {
    _d?.removeListener(_changed);
    _d = d..addListener(_changed);
    _ready = ready;
    _dirty = true;
    _print = null;
    _timer?.cancel();
    // A burst of changes becomes one small save.
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => pay());
  }

  void _changed() {
    if (!_paying) _dirty = true;
  }

  static int _printOf(Map root) {
    Map<String, dynamic> yours(Map m) => {for (final e in m.entries) if (!_notYours.contains('${e.key}')) '${e.key}': e.value};
    return jsonEncode([
      yours(root),
      for (final p in asMap(root['riotProfiles']).values) yours(asMap(asMap(p)['data'])),
    ]).hashCode;
  }

  /// A setting changed.
  void setting() => _prefs++;

  /// A page opened.
  void page() => _pages++;

  /// You looked at a player: their profile, their loadout.
  void player(String id) {
    if (id.isNotEmpty) _players.add('${id.hashCode & 0xffffff}');
  }

  /// Pays what is new since the last time.
  void pay({DateTime? at}) {
    final d = _d;
    if (d == null || !minigamesOn() || !_ready()) return;
    final counted = sources.values.fold(0, (n, f) => n + f());
    if (!_dirty && counted == _counted && _pages == 0 && _prefs == 0 && _players.isEmpty) return;
    _counted = counted;
    _paying = true;
    try {
      _pay(d, at ?? DateTime.now());
      _dirty = false;
    } catch (_) {
      // Never in the way of what you were doing.
    } finally {
      _paying = false;
    }
  }

  void _pay(AppData d, DateTime now) {
    final r = asMap(d.root['rewarded']), marks = asMap(r['m']), first = r['m'] == null;
    final day = now.toIso8601String().substring(0, 10), same = r['day'] == day;
    var items = same ? (r['n'] as num?)?.toInt() ?? 0 : 0, pages = same ? (r['p'] as num?)?.toInt() ?? 0 : 0;
    var changes = same ? (r['c'] as num?)?.toInt() ?? 0 : 0;
    final seen = same ? {for (final x in asList(r['s'])) '$x'} : <String>{};
    final gains = <String, (int, int)>{};
    void gain(String why, int coins, int xp) {
      if (coins <= 0 && xp <= 0) return;
      final was = gains[why] ?? (0, 0);
      gains[why] = (was.$1 + coins, was.$2 + xp);
    }

    final have = tally(d.root);
    for (final e in sources.entries) {
      final n = e.value();
      if (n > 0) have[e.key] = (0, n);
    }
    var moved = false;
    for (final e in have.entries) {
      final m = asList(marks[e.key]);
      final m0 = m.isNotEmpty ? (m[0] as num).toInt() : 0, i0 = m.length > 1 ? (m[1] as num).toInt() : 0;
      var made = math.max(0, e.value.$1 - m0), added = math.max(0, e.value.$2 - i0);
      if (made == 0 && added == 0) continue;
      // The first time this is counted: all of it.
      final whole = !marks.containsKey(e.key);
      if (whole) {
        made = math.min(made, 500);
        added = math.min(added, 5000);
      } else {
        made = math.min(made, math.max(0, (kItemsADay - items) ~/ 5));
        items += made * 5;
        added = math.min(added, math.max(0, kItemsADay - items));
        items += added;
      }
      if (made == 0 && added == 0) continue;
      marks[e.key] = whole ? [e.value.$1, e.value.$2] : [m0 + made, i0 + added];
      moved = true;
      gain(first ? '${rewardName(e.key)}, from before' : rewardName(e.key), made * kMadePays.$1 + added * kItemPays.$1, made * kMadePays.$2 + added * kItemPays.$2);
    }
    final print = _dirty ? _printOf(d.root) : _print;
    final edits = math.min((_print != null && print != _print && !moved ? 1 : 0) + _prefs, math.max(0, kChangesADay - changes));
    _print = print;
    _prefs = 0;
    changes += edits;
    gain('Changing things', edits * kPagePays.$1, edits * kPagePays.$2);
    final open = math.min(_pages, math.max(0, kPagesADay - pages));
    pages += open;
    gain('Looking around VALOWISH', open * kPagePays.$1, open * kPagePays.$2);
    final fresh = [for (final x in _players) if (!seen.contains(x)) x].take(math.max(0, kPlayersADay - seen.length)).toList();
    seen.addAll(fresh);
    gain('Checking players', fresh.length * kPlayerPays.$1, fresh.length * kPlayerPays.$2);
    _pages = 0;
    _players.clear();
    if (gains.isEmpty && !moved && !first) return;
    d.root['rewarded'] = {'m': marks, 'day': day, 'n': items, 'p': pages, 'c': changes, 's': seen.toList()};
    MiniStats(d).earnQuiet([for (final e in gains.entries) (e.key, e.value.$1, e.value.$2)]);
  }
}
