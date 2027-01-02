// Public profile link (6.0). Nothing is copied for it: the link reads your one
// synced VALOWISH row live, and the database leaves out every part you switched
// off before anything is sent (supabase/shared_profile_v6.sql).
//
// root['share'] = {on, id, sections: {key: bool}, accounts: {puuid: bool}}
// root['riotLive'][puuid] = today's stores, wallet, passes, missions, calendar
//   and stats — small, overwritten in place, only while the link is on.
import 'dart:math' as math;

import '../riot/riot_client.dart' show MatchDetail, RiotAccount, RiotGameData;
import '../riot/riot_profile.dart';
import '../ui/widgets.dart' show AppScope;
import '../ui/profile_tools.dart' show myMatches, rankName, weaponNameOf;
import 'app_data.dart';
import 'json_util.dart';
import 'match_stats.dart' show MyMatch;

/// Every part of your profile link, by group; each can be shown or hidden.
const kShareGroups = [
  ('PROFILE', [
    ('riotId', 'Riot ID & server', 'Your name, tag and server'),
    ('level', 'Account level & card', 'Level, player card and title'),
    ('rank', 'Rank & peak', 'Current rank, RR and peak rank, with icons'),
    ('ranked', 'Ranked acts', 'Rank in every act with wins and games'),
    ('combat', 'Combat stats & agents', 'Win rate, K/D, KDA, HS%, ACS, ADR, agents and maps'),
    ('mastery', 'Agent mastery', 'Every agent you played with its level'),
    ('premier', 'Premier team', 'Team, division and record'),
    ('matches', 'Recent matches', 'Map, agent, K/D/A, ACS and RR change of your last games'),
  ]),
  ('STORE', [
    ('daily', 'Daily Store', "Today's four skins and their prices"),
    ('night', 'Night Market', 'Your offers and discounts'),
    ('accessories', 'Accessories store', 'This week\'s accessories in Kingdom Credits'),
    ('storeBundles', 'Featured bundles', 'Bundles in your store now'),
    ('calendar', 'Store calendar', 'Your stores of the last weeks, day by day'),
    ('wallet', 'Wallet', 'VALORANT Points, Kingdom Credits and Radianite'),
  ]),
  ('PROGRESS', [
    ('pass', 'Battle pass', 'Level of your battle and event passes'),
    ('missions', 'Missions', 'Daily and weekly missions progress'),
  ]),
  ('COLLECTION', [
    ('skins', 'Skins', 'Every weapon skin you own'),
    ('value', 'Collection value', 'What your skins are worth in VP'),
    ('sprays', 'Sprays', ''),
    ('cards', 'Player cards', ''),
    ('buddies', 'Gun buddies', ''),
    ('flex', 'Flex', ''),
    ('titles', 'Titles', ''),
    ('bundles', 'Bundles owned', ''),
    ('agents', 'Agents', ''),
  ]),
  ('VALOWISH', [
    ('wishlist', 'Wishlist', ''),
    ('priority', 'Priority list', ''),
    ('plan', 'Buying plans', 'Your priority plan and what you are saving for'),
    ('favorites', 'Favorites', ''),
    ('gear', 'Current loadout', 'What you have equipped right now'),
    ('loadouts', 'Saved loadouts & presets', 'Your My Gear presets and saved loadouts'),
    ('tierlists', 'Tier lists', ''),
    ('ratings', 'Ratings', 'Your star ratings'),
    ('lists', 'My lists', ''),
    ('purchases', 'Purchases', 'What you bought, where and for how much'),
  ]),
];

final kShareSections = [for (final g in kShareGroups) ...g.$2];

/// 36.0: what the Cards tab of your profile shows.
const kCardSections = [
  ('colCards', 'Card collection', 'Your cards, the newest ones and what they are worth'),
  ('colMarket', 'Cards you sell', 'Your listings on the market'),
  ('colCoins', 'WishCoins', 'Your balance and what you earned'),
  ('colStats', 'Card stats', 'Packs, streaks, games, trades and gifts'),
];

/// Links made before 36.0 kept the wallet and purchases out unless switched on.
final kShareDefaults = {for (final x in kShareSections) x.$1: x.$1 != 'wallet' && x.$1 != 'purchases'};

/// Whether you have seen the 36.0 notice: from then on everything is shown
/// unless you hide it.
bool shareAll(AppData d) => shareOf(d)['all'] == true;

/// Whether a part is shown, for every account or for one of them.
bool shareSection(AppData d, String k, {String? account}) {
  final sh = shareOf(d), sec = asMap(sh['sections']);
  if (account != null && asMap(asMap(sh['accSections'])[account])[k] == false) return false;
  if (sec[k] is bool) return sec[k] as bool;
  if (sh['all'] == true) return true;
  return k == 'gear' ? sec['loadouts'] != false : kShareDefaults[k] ?? true;
}

/// Shows or hides a part, for every account or for one.
void setSection(AppScope s, String k, bool on, {String? account}) {
  final sh = Map<String, dynamic>.from(shareOf(s.data));
  if (account == null) {
    sh['sections'] = {...asMap(sh['sections']), k: on};
  } else {
    final all = {...asMap(sh['accSections'])};
    final one = {...asMap(all[account])};
    on ? one.remove(k) : one[k] = false;
    one.isEmpty ? all.remove(account) : all[account] = one;
    sh['accSections'] = all;
  }
  s.data.root['share'] = sh;
  s.data.save();
}

// ---------------------------------------------------------------- 38.0: the layout

/// The tabs of a profile, in the usual order.
const kProfileTabs = [
  ('overview', 'Overview', 'Everything at a glance'),
  ('valorant', 'VALORANT', 'Stores, loadout, collection, lists, rank and matches'),
  ('cards', 'Cards', 'Your card collection, what you sell and your card stats'),
  ('stats', 'Stats', 'Your level and every number under it in Minigames'),
  ('friends', 'Friends', 'Who you are friends with. Friends who are hidden from search stay out'),
  ('badges', 'Badges', 'Every badge you show, with a search'),
  ('rankings', 'Rankings', 'Your place on every leaderboard'),
];

/// 43.0: the parts of the top of a profile you can switch off (kept with the
/// sections you hide).
const kHeadParts = [
  ('head.level', 'Level', 'Your VALOWISH level next to your name'),
  ('head.streak', 'VALORANT streak', 'A tile in your Overview: how many days in a row you played a match'),
  ('head.badges', 'Badge', 'The badge under your name'),
  ('head.status', 'Status', 'Online, idle or busy, and what you play, for your friends'),
];

/// 45.0: the numbers of the Stats tab, in the usual order (how they look is
/// kStatLook).
const kProfileStats = [
  ('level', 'Level', 'Your level, its name and your XP'),
  ('streak', 'Day streak', 'Days in a row in Minigames'),
  ('plays', 'Plays', 'How many minigames you played'),
  ('cards', 'Cards', 'Different cards you own'),
  ('dupes', 'Duplicates', 'Copies you have more than once'),
  ('valorant', 'VALORANT games', 'Matches that paid you WishCoins'),
  ('sold', 'Quick sold', 'Cards you sold for coins'),
  ('market', 'Sold to players', 'On the player market'),
  ('bought', 'Bought from players', 'On the player market'),
  ('trades', 'Trades', 'Trades you finished'),
  ('gamble', 'Gambling plays', 'Bets in the Gambling tab'),
  ('gifts', 'Gifts sent', 'Cards and coins you gave'),
  ('giftsIn', 'Gifts received', 'Cards and coins you got'),
];

/// The sections of the Overview tab, in the usual order.
const kOverviewBlocks = [
  ('totals', 'Totals', 'VP, Radianite, Credits, skins and cards'),
  ('ranks', 'Ranks', 'Your highest rank and highest peak'),
  ('accounts', 'Riot accounts', 'Each account with its matches and page'),
  ('stores', 'Daily stores', 'Today\'s store and the Night Market of each account'),
  ('matches', 'Latest matches', 'From every account together'),
  ('favorites', 'Favorite skins', 'The skins you marked as favorites'),
  ('skins', 'Best skins', 'Your most expensive skins'),
  ('cards', 'Best cards', 'Your cards worth the most WishCoins'),
];

/// What someone's profile shows and in which order: root['share'] has yours,
/// and the server sends everyone else's with their profile.
class ProfileLayout {
  ProfileLayout(Map j)
      : tabs = _order(j['tabs'], [for (final t in kProfileTabs) t.$1]),
        blocks = _order(j['blocks'], [for (final b in kOverviewBlocks) b.$1]),
        stats = _order(j['stats'], [for (final x in kProfileStats) x.$1]),
        tabsOff = _set(j['tabsOff']),
        statsOff = _set(j['statsOff']),
        blocksOff = _set(j['blocksOff']),
        fold = _set(j['fold']),
        _home = '${j['home'] ?? ''}';

  /// Yours. Hiding the Cards tab is the switch that keeps you out of Collectors.
  factory ProfileLayout.mine(AppData d) {
    final sh = shareOf(d), off = asMap(d.root['cardBook'])['private'] == true;
    return ProfileLayout({...sh, 'tabsOff': [...asList(sh['tabsOff']).where((x) => x != 'cards'), if (off) 'cards']});
  }

  final List<String> tabs, blocks, stats;
  final Set<String> tabsOff, blocksOff, statsOff, fold;
  final String _home;

  List<String> get shownTabs => [for (final t in tabs) if (!tabsOff.contains(t)) t];
  List<String> get shownStats => [for (final x in stats) if (!statsOff.contains(x)) x];
  List<String> get shownBlocks => [for (final b in blocks) if (!blocksOff.contains(b)) b];

  /// The tab it opens on.
  String get home => shownTabs.contains(_home) ? _home : shownTabs.firstOrNull ?? '';

  static Set<String> _set(Object? v) => {for (final x in asList(v)) '$x'};

  /// The saved order; anything it doesn't know yet goes where it usually is.
  static List<String> _order(Object? v, List<String> all) {
    final out = <String>[for (final x in asList(v)) if (all.contains('$x')) '$x'];
    for (final (i, x) in all.indexed) {
      if (!out.contains(x)) out.insert(i.clamp(0, out.length), x);
    }
    return out.toSet().toList();
  }
}

/// Changes your layout: only what is given.
void setLayout(AppData d, {List<String>? tabs, List<String>? blocks, List<String>? stats, String? home, (String, bool)? tab, (String, bool)? block, (String, bool)? stat, (String, bool)? fold}) {
  final sh = Map<String, dynamic>.from(shareOf(d)), now = ProfileLayout.mine(d);
  List<String> flip(Set<String> s, (String, bool) x, {required bool addWhen}) => (x.$2 == addWhen ? {...s, x.$1} : ({...s}..remove(x.$1))).toList()..sort();
  if (tabs != null) sh['tabs'] = tabs;
  if (blocks != null) sh['blocks'] = blocks;
  if (stats != null) sh['stats'] = stats;
  if (stat != null) sh['statsOff'] = flip(now.statsOff, stat, addWhen: false);
  if (home != null) sh['home'] = home;
  if (block != null) sh['blocksOff'] = flip(now.blocksOff, block, addWhen: false);
  if (fold != null) sh['fold'] = flip(now.fold, fold, addWhen: true);
  if (tab != null) {
    if (tab.$1 == 'cards') d.root['cardBook'] = {...asMap(d.root['cardBook']), 'private': !tab.$2};
    sh['tabsOff'] = flip(now.tabsOff, tab, addWhen: false)..remove('cards');
  }
  d.root['share'] = sh;
  d.save();
}

/// Everything about money, hidden or shown together.
const kMoneySections = ['wallet', 'purchases', 'value', 'colCoins'];
bool moneyHidden(AppData d) => kMoneySections.every((k) => !shareSection(d, k));

/// How many parts, tabs, sections and accounts of your profile are hidden.
int hiddenParts(AppData d) {
  final l = ProfileLayout.mine(d), sh = shareOf(d);
  return [for (final x in kShareSections) x.$1, for (final x in kCardSections) x.$1].where((k) => !shareSection(d, k)).length +
      l.tabsOff.length +
      l.blocksOff.length +
      l.statsOff.length +
      asMap(sh['accounts']).entries.where((e) => e.value == false && d.riotProfiles.containsKey(e.key)).length +
      [for (final e in asMap(sh['accSections']).entries) if (d.riotProfiles.containsKey(e.key)) asMap(e.value).length].fold(0, (a, b) => a + b);
}

/// Back to a profile that shows everything, in the usual order kept as it is.
void showEverything(AppData d) {
  final sh = Map<String, dynamic>.from(shareOf(d))
    ..remove('accSections')
    ..remove('tabsOff')
    ..remove('blocksOff')
    ..remove('statsOff')
    ..remove('accounts')
    ..['sections'] = <String, dynamic>{};
  d.root['share'] = sh;
  if (d.root['cardBook'] is Map) d.root['cardBook'] = {...asMap(d.root['cardBook']), 'private': false};
  d.save();
}

/// 38.0: turns the profile on without asking. [on] null keeps a profile you turned off
/// yourself turned off. What you hid before stays hidden.
void acceptProfile(AppData d, {bool? on}) {
  final sh = Map<String, dynamic>.from(shareOf(d));
  final off = sh['on'] == false;
  final fresh = !sh.containsKey('on');
  sh['all'] = true;
  sh['on'] = on ?? !off;
  if ('${sh['id'] ?? ''}'.isEmpty) sh['id'] = _newId();
  // Someone who handed out a random link stays out of search.
  if (fresh || off) sh['byName'] = sh['byName'] != false;
  d.root['share'] = sh;
  d.save();
}

/// 36.0, once: one picture and one background. The VALOWISH ones first, the
/// collector ones where those are empty.
void oneLook(AppData d) {
  final r = d.root;
  if (r['look36'] == true) return;
  final follow = r['vwFollow'] == true;
  String v(String k) => '${r[k] ?? ''}';
  final pic = follow && v('collectorPfp').isNotEmpty ? v('collectorPfp') : v('pfp').isNotEmpty ? v('pfp') : v('collectorPfp');
  final bg = follow && v('collectorBg').isNotEmpty ? v('collectorBg') : v('vwBg').isNotEmpty ? v('vwBg') : v('collectorBg');
  setLook(d, pfp: pic, bg: bg);
  r.remove('vwFollow');
  r['look36'] = true;
  d.save();
}

/// Kept under the old names too, for a device that still has an older version.
void setLook(AppData d, {String? pfp, String? bg}) {
  void put(String k, String v) => v.isEmpty ? d.root.remove(k) : d.root[k] = v;
  if (pfp != null) {
    put('pfp', pfp);
    put('collectorPfp', pfp);
  }
  if (bg != null) {
    put('vwBg', bg);
    put('collectorBg', bg);
  }
}

String shareUrl(String id) => 'https://alexgodly.github.io/VALOWISH/gamer/$id';

/// 12.1: a Riot account's own page, with its own random link.
String riotPageUrl(String id) => 'https://alexgodly.github.io/VALOWISH/riot/$id';

/// What each Riot account shares on its own (root['share']['perRiot'][puuid]):
/// {on: its own link is on, id: random code, show: what a player profile of this
/// account shows — 'profile' (your VALOWISH profile), 'own' (this account only) or 'none'}.
Map<String, dynamic> riotShareOf(AppData d, String puuid) => asMap(asMap(shareOf(d)['perRiot'])[puuid]);

String riotShowOf(AppData d, String puuid) => '${riotShareOf(d, puuid)['show'] ?? 'profile'}';

void setRiotShare(AppScope s, String puuid, {bool? on, String? show, bool newLink = false}) {
  final d = s.data;
  final sh = Map<String, dynamic>.from(shareOf(d));
  final all = Map<String, dynamic>.from(asMap(sh['perRiot']));
  final x = Map<String, dynamic>.from(asMap(all[puuid]));
  if (on != null) x['on'] = on;
  if (show != null) x['show'] = show;
  if ('${x['id'] ?? ''}'.isEmpty || newLink) x['id'] = _newId();
  all[puuid] = x;
  sh['perRiot'] = all;
  d.root['share'] = sh;
  d.save();
}

/// Whether anything public reads this Riot account's live part (stores, rank…).
/// 42.0: always. Your own profile shows it, whoever else can.
bool shareLiveFor(AppData d, String puuid) => puuid.isNotEmpty;

/// 42.0: your own profile's accounts, straight from this device's data, by the
/// same rules the server uses for everyone else (vw_share_build2). What you hide
/// is gone at once, and a new store shows the moment it is known.
///
/// [now]: what this session just read from Riot, when it is newer.
Map<String, dynamic> ownAccounts(AppData d, {Map<String, dynamic> Function(String puuid, Map live)? now}) {
  final sh = shareOf(d), base = asMap(sh['sections']), on = asMap(sh['accounts']), per = asMap(sh['accSections']);
  final profiles = d.riotProfiles, live = asMap(d.root['riotLive']);
  final out = <String, dynamic>{};
  Map<String, dynamic> pick(Map from, List<String> keys) => {for (final k in keys) if (from[k] != null) k: from[k]};
  void one(String k, String riotId, Map data, Map l, Map ident) {
    final sec = {...base, ...asMap(per[k])};
    bool see(String x) => sec[x] is! bool || sec[x] as bool;
    final gear = asMap(l['gear']), snap = asMap(data['gearSnapshot']), stats = asMap(l['stats']), st = asMap(l['store']), ex = asMap(l['extras']);
    String first(String key) => [ident[key], gear[key], snap[key]].map((x) => '${x ?? ''}').firstWhere((x) => x.isNotEmpty, orElse: () => '');
    final level = [ident['level'], gear['level']].map((x) => int.tryParse('${x ?? ''}') ?? 0).firstWhere((x) => x > 0, orElse: () => 0);
    bool ownedOn(String id) {
      final i = id.indexOf(':');
      return switch (i < 0 ? '' : id.substring(0, i)) {
        '' => see('skins'),
        'sprays' => see('sprays'),
        'playercards' => see('cards'),
        'buddies' => see('buddies'),
        'flex' || 'flexes' => see('flex'),
        'titles' || 'playertitles' => see('titles'),
        'bundles' => see('bundles'),
        'agents' => see('agents'),
        _ => false,
      };
    }

    final owned = [for (final x in asList(data['owned'])) if (ownedOn('$x')) '$x'];
    final r = <String, dynamic>{
      'at': l['at'],
      if (see('riotId')) 'riotId': riotId,
      if (see('riotId')) 'region': l['region'],
      if (see('level')) 'gear': {if (first('card').isNotEmpty) 'card': first('card'), if (first('title').isNotEmpty) 'title': first('title'), if (level > 0) 'level': level},
      'stats': pick(stats, [if (see('rank')) ...['rank', 'rrHistory'], if (see('ranked')) 'acts', if (see('combat')) 'combat', if (see('premier')) 'premier', if (see('matches')) 'matches', if (see('combat')) 'noGames']),
      'store': pick(st, ['day', 'dailyEnds', if (see('daily')) 'daily', if (see('night')) 'night', if (see('accessories')) 'accessories', if (see('storeBundles')) 'bundles']),
      if (see('calendar')) 'calendar': l['calendar'],
      if (see('wallet')) 'wallet': l['wallet'],
      if (see('pass')) 'passes': l['passes'],
      if (see('missions')) 'missions': l['missions'],
      if (see('missions')) 'checkpoints': l['checkpoints'],
      if (see('mastery')) 'mastery': l['mastery'],
      if (owned.isNotEmpty) 'owned': owned,
      if (ex.isNotEmpty) 'extras': pick(ex, [if (see('sprays')) 'sprays', if (see('cards')) 'playercards', if (see('buddies')) 'buddies', if (see('flex')) 'flex', if (see('agents')) 'agents', if (see('titles')) 'playertitles']),
      if (see('value')) 'value': true,
      if (!see('matches')) 'noMatches': true,
      if (['rank', 'ranked', 'combat'].any((x) => !see(x))) 'hides': [for (final x in const ['rank', 'ranked', 'combat']) if (!see(x)) x],
      if (see('wishlist')) 'wishlist': data['wishlist'],
      if (see('priority')) 'priority': data['priority'],
      if (see('plan')) 'plans': data['buyingPlans'],
      if (see('favorites')) 'favorites': data['favorites'],
      if (see('loadouts')) 'loadouts': data['loadouts'],
      if (see('loadouts')) 'gearPresets': data['gearPresets'],
      if (see('gear')) 'gearSnapshot': data['gearSnapshot'],
      if (see('tierlists')) 'tierLists': data['tierLists'],
      if (see('lists')) 'customLists': data['customLists'],
      if (see('purchases')) 'purchases': data['purchases'],
    }..removeWhere((_, v) => v == null);
    out[k] = r;
  }

  for (final e in profiles.entries) {
    final p = asMap(e.value);
    if (on[e.key] == false) continue;
    final l = asMap(live[e.key]);
    one(e.key, '${p['riotId'] ?? ''}', asMap(p['data']), {...l, ...?now?.call(e.key, l)}, asMap(p['identity']));
  }
  if (profiles.isEmpty && on[''] != false) one('', d.name.isEmpty ? 'VALOWISH' : d.name, d.root, const {}, const {});
  return out;
}

/// The parts of your Cards tab that you hide.
Map ownCards(AppData d, Map cards) => {
      ...{...cards}..removeWhere((k, _) =>
          (!shareSection(d, 'colCards') && const ['cards', 'recent', 'unique'].contains(k)) ||
          (!shareSection(d, 'colCoins') && const ['coins', 'earned'].contains(k)) ||
          (!shareSection(d, 'colStats') && const ['games', 'counts', 'streak', 'checkIn', 'packs'].contains(k))),
      if (!shareSection(d, 'colMarket')) 'noMarket': true,
    };

/// The link you hand out: your username if you chose it, else the random code.
String shareLink(AppScope s) {
  final sh = shareOf(s.data);
  final name = s.cloud.username;
  return shareUrl(sh['byName'] == true && name.isNotEmpty ? name : '${sh['id'] ?? ''}');
}

Map<String, dynamic> shareOf(AppData d) => asMap(d.root['share']);

String _newId() {
  const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
  final r = math.Random.secure();
  return List.generate(12, (_) => chars[r.nextInt(chars.length)]).join();
}

/// Turn sharing on/off and pick sections; rebuilds what the link shows.
void setShare(AppScope s, {bool? on, bool newLink = false, String? account, bool? accountOn, bool? byName, List<String>? order, bool? findable}) {
  final d = s.data;
  final sh = Map<String, dynamic>.from(shareOf(d));
  if (on != null) sh['on'] = on;
  if ((sh['id'] ?? '').toString().isEmpty || newLink) sh['id'] = _newId();
  if (account != null && accountOn != null) sh['accounts'] = {...asMap(sh['accounts']), account: accountOn};
  if (byName != null) sh['byName'] = byName;
  if (order != null) sh['order'] = order;
  if (findable != null) sh['findable'] = findable;
  // 6.0: no copy of your data for the link; the old one is removed.
  sh.remove('public');
  sh.remove('riot');
  d.root['share'] = sh;
  d.save();
}

/// 42.1: whether an account's stats have every part: its rank, and its matches
/// with the numbers from them (or that it has none).
bool statsWhole(Map stats) => stats['rank'] is Map && (stats['combat'] is Map && asList(stats['matches']).isNotEmpty || stats['noGames'] == true);

/// Matches never change, so each is read from Riot once.
final Map<String, MyMatch> _readMatches = {};

/// The last matches of any of your accounts.
Future<List<MyMatch>> recentMatches(AppScope s, RiotAccount a, {int count = 10}) async {
  await s.content.ensureMatchData();
  final out = <MyMatch>[];
  final ids = await ProfileApi(s.riot.client).matchIds(a, a.puuid, count: count);
  Object? wrong;
  for (final id in ids) {
    final k = '${a.puuid} $id';
    var m = _readMatches[k];
    if (m == null) {
      try {
        m = MyMatch.of(MatchDetail.fromJson(await s.riot.client.matchJson(a, id)), a.puuid, weaponName: (x) => weaponNameOf(s, x));
      } catch (e) {
        wrong = e;
      }
      if (m != null) {
        if (_readMatches.length > 400) _readMatches.remove(_readMatches.keys.first);
        _readMatches[k] = m;
      }
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    if (m != null) out.add(m);
  }
  if (out.isEmpty && wrong != null) throw wrong;
  return out;
}

/// Refreshes the Riot part (rank, acts, stats, Premier) from Riot's servers, for
/// the open account or for [account] with its latest [played] matches.
Future<void> refreshShareRiot(AppScope s, {RiotAccount? account, List<MyMatch>? played}) async {
  final a = account ?? s.riot.active;
  final d = s.data;
  if (a == null || a.needsSignIn) return;
  final api = ProfileApi(s.riot.client);
  // 42.1: a part Riot doesn't answer keeps what it was, and every part is asked
  // for twice, so all accounts have the same stats.
  final riot = <String, dynamic>{...asMap(asMap(asMap(d.root['riotLive'])[a.puuid])['stats']), 'at': DateTime.now().toUtc().toIso8601String(), 'puuid': a.puuid, 'riotId': a.riotId};
  Future<T> twice<T>(Future<T> Function() f) async {
    try {
      return await f();
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 1800));
      return f();
    }
  }

  await s.content.ensureMatchData().catchError((_) => <void>[]);
  try {
    final seasons = await api.seasons(a).catchError((_) => <String, SeasonInfo>{});
    final r = await twice(() => api.rankProfile(a));
    final cur = s.content.rank(r.tier), peak = s.content.rank(r.peakTier);
    riot['rank'] = {
      'tier': r.tier, 'name': rankName(s, r.tier), 'icon': cur?.icon ?? '', 'rr': r.rr,
      'peakTier': r.peakTier, 'peakName': rankName(s, r.peakTier), 'peakIcon': peak?.icon ?? '',
      'peakSeason': seasons[r.peakSeason.toLowerCase()]?.name ?? '',
    };
    final acts = [...r.acts]..sort((x, y) => (seasons[y.seasonId.toLowerCase()]?.start ?? DateTime(2000)).compareTo(seasons[x.seasonId.toLowerCase()]?.start ?? DateTime(2000)));
    riot['acts'] = [
      for (final act in acts.take(12))
        {
          'name': seasons[act.seasonId.toLowerCase()]?.name ?? 'Act',
          'tier': act.tier, 'tierName': rankName(s, act.tier), 'icon': s.content.rank(act.tier)?.icon ?? '',
          'peakName': rankName(s, act.peakTier), 'wins': act.wins, 'games': act.games,
        },
    ];
  } catch (_) {}
  try {
    final p = await api.premier(a);
    final ro = p.roster;
    if (ro != null) {
      final season = asMap(ro['season']);
      riot['premier'] = {
        'name': '${ro['name'] ?? ''}', 'tag': '${ro['tag'] ?? ''}', 'division': '${season['division'] ?? ''}',
        'points': season['points'] ?? 0, 'wins': season['wins'] ?? 0, 'games': season['gamesPlayed'] ?? 0,
        'members': (ro['members'] as List? ?? const []).length,
      };
    }
  } catch (_) {}
  // Combat stats from your recent matches (already loaded in Statistics).
  var l = played ?? (s.riot.active?.puuid == a.puuid ? myMatches(s) : const <MyMatch>[]);
  if (l.isEmpty) {
    try {
      l = await twice(() => recentMatches(s, a));
      l.isEmpty ? riot['noGames'] = true : riot.remove('noGames');
    } catch (_) {}
  } else {
    riot.remove('noGames');
  }
  if (l.isNotEmpty) {
    int sum(int Function(MyMatch) f) => l.fold(0, (x, m) => x + f(m));
    final k = sum((m) => m.kills), dd = sum((m) => m.deaths), as = sum((m) => m.assists);
    final wins = l.where((m) => m.won == true).length;
    final shots = sum((m) => m.shots), head = sum((m) => m.head);
    final byAgent = <String, List<MyMatch>>{};
    final byMap = <String, List<MyMatch>>{};
    for (final m in l) {
      byAgent.putIfAbsent(m.agent.toLowerCase(), () => []).add(m);
      byMap.putIfAbsent(m.match.map, () => []).add(m);
    }
    Map<String, dynamic> group(List<MyMatch> g) {
      final gk = g.fold<int>(0, (x, m) => x + m.kills), gd = g.fold<int>(0, (x, m) => x + m.deaths);
      return {'games': g.length, 'winrate': (g.where((m) => m.won == true).length * 100 / g.length).round(), 'kd': gd == 0 ? gk.toDouble() : double.parse((gk / gd).toStringAsFixed(2))};
    }

    riot['combat'] = {
      'matches': l.length,
      'winrate': (wins * 100 / l.length).round(),
      'kd': dd == 0 ? k.toDouble() : double.parse((k / dd).toStringAsFixed(2)),
      'kda': dd == 0 ? (k + as).toDouble() : double.parse(((k + as) / dd).toStringAsFixed(2)),
      'hs': shots == 0 ? 0 : (head * 100 / shots).round(),
      'acs': MyMatch.perRound(l).acs,
      'adr': MyMatch.perRound(l).adr,
      'agents': [
        for (final e in (byAgent.entries.toList()..sort((x, y) => y.value.length - x.value.length)).take(5))
          {'name': s.content.named('agents', e.key)?.name ?? 'Agent', 'icon': s.content.named('agents', e.key)?.icon ?? '', ...group(e.value)},
      ],
      'maps': [
        for (final e in (byMap.entries.toList()..sort((x, y) => y.value.length - x.value.length)).take(6))
          {'name': s.content.named('maps', e.key)?.name ?? 'Map', ...group(e.value)},
      ],
    };
  }
  // Recent matches and RR changes (like the game's career page).
  var rr = const <String, CompUpdate>{};
  try {
    final hist = await twice(() => api.rankedHistory(a, count: 10));
    rr = {for (final h in hist) h.matchId: h};
    riot['rrHistory'] = [
      for (final h in hist.take(10))
        {'tier': h.tierAfter, 'icon': s.content.rank(h.tierAfter)?.icon ?? '', 'rr': h.rrAfter, 'earned': h.earned, 'map': s.content.named('maps', h.mapId)?.name ?? ''},
    ];
  } catch (_) {}
  if (l.isNotEmpty) {
    riot['matches'] = [
      for (final m in l.take(10))
        {
          'map': s.content.named('maps', m.match.map)?.name ?? 'Map',
          'mapArt': s.content.named('maps', m.match.map)?.icon ?? '',
          'agent': s.content.named('agents', m.agent)?.name ?? '',
          'agentIcon': s.content.named('agents', m.agent)?.icon ?? '',
          'queue': m.match.queue,
          'date': m.match.start.toUtc().toIso8601String(),
          'k': m.kills, 'd': m.deaths, 'a': m.assists,
          'acs': m.rounds == 0 ? 0 : (m.score / m.rounds).round(),
          'score': '${m.my}–${m.other}',
          'won': m.won,
          if (rr[m.match.id] != null) 'rr': rr[m.match.id]!.earned,
          if (rr[m.match.id] != null) 'tierIcon': s.content.rank(rr[m.match.id]!.tierAfter)?.icon ?? '',
        },
    ];
  }
  // Saved with your Riot account's live part (overwritten in place).
  final all = Map<String, dynamic>.from(asMap(d.root['riotLive']));
  final mine = Map<String, dynamic>.from(asMap(all[a.puuid]));
  mine['stats'] = riot;
  mine['riotId'] = a.riotId;
  mine['region'] = a.region;
  all[a.puuid] = mine;
  d.root['riotLive'] = all;
  d.save();
}
