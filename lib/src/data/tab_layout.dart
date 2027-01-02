// VALOWISH 33.0: your own tabs. The dock and the desktop sidebar, and the tabs
// inside each page, in the order you like and without the ones you don't use.
// 34.0: tabs can move to another page, you can make main tabs of your own, and
// keep whole layouts as presets.
// The layout is kept on this device, so a phone and a computer can each have
// their own; presets are kept in your account, so you can equip them anywhere.
import 'dart:convert';

import 'package:flutter/material.dart' show BuildContext, IconData, Icons, InheritedNotifier, ValueNotifier;

import 'store_prefs.dart';

class TabInfo {
  const TabInfo(this.id, this.label, this.icon, {this.extra = false});
  final String id, label;
  final IconData icon;

  /// Off until you add it.
  final bool extra;
}

/// A main tab you made: a name, an icon and the tabs inside it.
class CustomTab {
  const CustomTab(this.id, this.name, this.icon, this.tabs);
  final String id, name, icon, tabs;
  String get page => 'custom:$id';
  IconData get iconData => kTabIcons[icon] ?? Icons.star_outline;
  Map<String, String> toJson() => {'id': id, 'name': name, 'icon': icon, 'tabs': tabs};
}

/// Icons for the tabs you make.
const Map<String, IconData> kTabIcons = {
  'star': Icons.star_outline,
  'heart': Icons.favorite_border,
  'bolt': Icons.bolt,
  'fire': Icons.local_fire_department_outlined,
  'diamond': Icons.diamond_outlined,
  'crown': Icons.workspace_premium_outlined,
  'trophy': Icons.emoji_events_outlined,
  'target': Icons.gps_fixed,
  'shield': Icons.shield_outlined,
  'skull': Icons.dangerous_outlined,
  'game': Icons.sports_esports_outlined,
  'dice': Icons.casino_outlined,
  'cards': Icons.style_outlined,
  'bag': Icons.shopping_bag_outlined,
  'store': Icons.storefront,
  'coin': Icons.toll,
  'wallet': Icons.account_balance_wallet_outlined,
  'box': Icons.inventory_2_outlined,
  'gift': Icons.card_giftcard,
  'chart': Icons.insights,
  'calendar': Icons.calendar_month,
  'map': Icons.map_outlined,
  'explore': Icons.explore_outlined,
  'book': Icons.menu_book_outlined,
  'list': Icons.format_list_bulleted,
  'people': Icons.people_alt_outlined,
  'person': Icons.person_outline,
  'chat': Icons.forum_outlined,
  'music': Icons.music_note_outlined,
  'palette': Icons.palette_outlined,
  'moon': Icons.nightlight_round,
  'sun': Icons.wb_sunny_outlined,
  'rocket': Icons.rocket_launch_outlined,
  'eye': Icons.visibility_outlined,
  'folder': Icons.folder_outlined,
  'grid': Icons.dashboard_outlined,
};

/// Pages listen here, so new tabs show at once.
class TabScope extends InheritedNotifier<ValueNotifier<int>> {
  TabScope({super.key, required super.child}) : super(notifier: TabLayout.version);
}

class TabLayout {
  TabLayout._();
  static final ValueNotifier<int> version = ValueNotifier(0);

  // ---- 40.0: a preset being arranged ----

  /// The layout of a preset you are arranging. While it's there, the editor
  /// reads and writes it, and your real tabs stay as they are.
  static Map<String, dynamic>? _draft;
  static bool get drafting => _draft != null;
  static void beginDraft(Map layout) => _draft = {...standard, ...upgrade(layout)};
  static Map<String, dynamic> endDraft() {
    final d = _draft ?? snapshot();
    _draft = null;
    return d;
  }

  static Map<String, dynamic> get draft => {...?_draft};

  /// Runs [f] on your real tabs, also while a preset is being arranged.
  static T real<T>(T Function() f) {
    final d = _draft;
    _draft = null;
    try {
      return f();
    } finally {
      _draft = d;
    }
  }

  /// Every page and switch a layout is made of, and where it is kept.
  static const _flags = {'tabs.labels': 'labels', 'tabs.hide': 'hide', 'tabs.off': 'off', 'tabs.offInner': 'offInner'};
  static String _text(String key) => _draft != null ? '${_draft![key.substring(5)] ?? ''}' : StorePrefs.instance.get<String>(key);
  static void _keep(String key, String v) {
    if (_draft != null) {
      _draft![key.substring(5)] = v;
      return;
    }
    StorePrefs.instance.put(key, v);
    version.value++;
  }

  /// The switches of a layout ('tabs.labels', 'tabs.hide', 'tabs.off'…).
  static bool flag(String key) => _draft != null ? _draft![_flags[key]] == true : StorePrefs.instance.on(key);
  static void setFlag(String key, bool v) {
    if (_draft != null) {
      _draft![_flags[key]!] = v;
      return;
    }
    StorePrefs.instance.put(key, v);
    version.value++;
  }

  /// The main tabs on your dock or sidebar now.
  static Set<String> get shownNow => real(() => {for (final (id, on) in of('main')) if (on) id});

  /// Pages whose tabs can be arranged ('main' is the dock and the sidebar).
  static const pages = ['main', 'Store', 'Collection', 'Discover', 'Plan', 'Riot', 'VALOWISH', 'Minigames'];

  static const _tools = [
    TabInfo('mygear', 'My Gear', Icons.checkroom),
    TabInfo('tierlists', 'Tier lists', Icons.leaderboard_outlined),
    TabInfo('bundleprog', 'Bundles', Icons.inventory_2_outlined),
    TabInfo('skinlines', 'Skin lines', Icons.collections_bookmark_outlined),
    TabInfo('loadouts', 'Loadouts', Icons.view_quilt_outlined),
    TabInfo('lists', 'My Lists', Icons.playlist_add_check),
    TabInfo('rate', 'Rate everything', Icons.star_rate_outlined),
  ];

  /// 38.0: the order VALOWISH comes with, where it isn't the one below.
  /// Your own order always wins.
  static const _usual = {
    'main': 'store,live,battlepass,riot,valowish,minigames,plan,discover,collection',
    // 43.0: you first, then how you play, then people, then the account itself.
    'Riot': 'myinfo,matches,stats,advanced,tools,friends,inbox,requests,find,accounts,riot,mail,purchases,servers',
    'Collection': 'mygear,owned,wishlist,weapons,favorites,priority,browse,extras,tierlists,bundleprog,skinlines,loadouts,lists,rate',
  };

  /// Every tab there is, so they can be arranged before their page was opened.
  static final Map<String, List<TabInfo>> catalog = {
    'main': [
      const TabInfo('store', 'Store', Icons.storefront),
      const TabInfo('live', 'Live', Icons.sensors),
      const TabInfo('battlepass', 'Battle Pass', Icons.military_tech_outlined),
      const TabInfo('collection', 'Collection', Icons.inventory_2_outlined),
      const TabInfo('discover', 'Discover', Icons.explore_outlined),
      const TabInfo('plan', 'Plan', Icons.event_note_outlined),
      const TabInfo('riot', 'Riot', Icons.sports_esports_outlined),
      const TabInfo('valowish', 'VALOWISH', Icons.person_outline),
      const TabInfo('minigames', 'Minigames', Icons.videogame_asset_outlined),
      for (final t in _tools) TabInfo(t.id, t.label, t.icon, extra: true),
    ],
    'Store': const [
      TabInfo('daily', 'Daily store', Icons.storefront),
      TabInfo('bundles', 'Bundles', Icons.inventory_2_outlined),
      TabInfo('accessories', 'Accessories', Icons.style_outlined),
      TabInfo('night', 'Night Market', Icons.nightlight_round),
      TabInfo('esports', 'Esports', Icons.emoji_events_outlined),
      TabInfo('reviews', 'Store reviews', Icons.task_alt),
      TabInfo('history', 'Store history', Icons.calendar_month),
      TabInfo('purchases', 'Purchases', Icons.receipt_long_outlined),
      TabInfo('spent', 'Money spent', Icons.payments_outlined),
    ],
    'Collection': const [
      TabInfo('owned', 'Locker', Icons.inventory_2_outlined),
      TabInfo('wishlist', 'Wishlist', Icons.favorite_border),
      TabInfo('weapons', 'By weapon', Icons.gps_fixed),
      TabInfo('favorites', 'Favorites', Icons.star_border),
      TabInfo('priority', 'Priority', Icons.format_list_numbered),
      TabInfo('browse', 'All skins', Icons.grid_view),
      TabInfo('extras', 'Accessories', Icons.style_outlined),
      ..._tools,
    ],
    'Discover': const [
      TabInfo('home', 'Discover', Icons.explore_outlined),
      TabInfo('overview', 'Overview', Icons.dashboard_outlined),
      TabInfo('esports', 'Esports', Icons.emoji_events_outlined),
      TabInfo('cups', 'World Cup', Icons.emoji_events),
      TabInfo('draws', 'Store draws', Icons.casino_outlined),
      TabInfo('games', 'Minigames', Icons.sports_esports_outlined),
      TabInfo('picker', 'Skin Picker', Icons.casino),
      TabInfo('taste', 'Taste Sync', Icons.compare_arrows),
      TabInfo('crosshairs', 'Crosshairs', Icons.center_focus_strong_outlined),
      TabInfo('playbook', 'Playbook', Icons.draw_outlined),
      TabInfo('roulette', 'Strat Roulette', Icons.casino_outlined),
      TabInfo('glossary', 'Glossary', Icons.menu_book_outlined),
      TabInfo('errors', 'Error codes', Icons.report_problem_outlined),
      TabInfo('commands', 'Commands', Icons.terminal),
      TabInfo('patch', 'Patch Notes', Icons.article_outlined),
    ],
    'Plan': const [
      TabInfo('priority', 'Priority plan', Icons.format_list_numbered),
      TabInfo('calc', 'Calculator', Icons.calculate_outlined),
      TabInfo('monthly', 'Monthly', Icons.calendar_month),
      TabInfo('simulator', 'Simulator', Icons.science_outlined),
      TabInfo('goals', 'Saving goals', Icons.savings_outlined),
      TabInfo('reserves', 'Bundle reserves', Icons.inventory_2_outlined),
      TabInfo('spent', 'Money spent', Icons.payments_outlined),
      TabInfo('purchases', 'Purchases', Icons.receipt_long_outlined),
      TabInfo('insights', 'Insights', Icons.insights_outlined),
    ],
    'Riot': const [
      TabInfo('myinfo', 'My info', Icons.person_outline),
      TabInfo('riot', 'Riot page', Icons.badge_outlined),
      TabInfo('stats', 'Statistics', Icons.bar_chart),
      TabInfo('advanced', 'Advanced stats', Icons.insights),
      TabInfo('matches', 'Matches', Icons.sports_esports_outlined),
      TabInfo('tools', 'Rank & tools', Icons.military_tech_outlined),
      TabInfo('friends', 'Riot friends', Icons.people_alt_outlined),
      TabInfo('inbox', 'Inbox', Icons.forum_outlined),
      TabInfo('requests', 'Requests', Icons.person_add_alt_1),
      TabInfo('find', 'Find a player', Icons.person_search),
      TabInfo('mail', 'Riot Mail', Icons.mail_outline),
      TabInfo('purchases', 'Purchases', Icons.receipt_long_outlined),
      TabInfo('accounts', 'Riot accounts', Icons.switch_account_outlined),
      TabInfo('servers', 'Server status', Icons.dns_outlined),
    ],
    'VALOWISH': const [
      TabInfo('profile', 'My profile', Icons.person_outline),
      TabInfo('friends', 'Friends', Icons.people_alt_outlined),
      TabInfo('boards', 'Leaderboards', Icons.leaderboard_outlined),
      TabInfo('cards', 'My cards', Icons.style_outlined),
      TabInfo('market', 'Market', Icons.storefront_outlined),
      TabInfo('party', 'Multiplayer', Icons.groups),
      TabInfo('notifications', 'Notifications', Icons.notifications_none),
      TabInfo('badges', 'Badges', Icons.military_tech_outlined),
    ],
    'Minigames': const [
      TabInfo('hub', 'Home', Icons.home_outlined),
      TabInfo('play', 'Minigames', Icons.videogame_asset_outlined),
      TabInfo('shop', 'Shop', Icons.storefront),
      TabInfo('gamble', 'Gambling', Icons.casino_outlined),
      TabInfo('spins', 'Wheel and reel', Icons.album_outlined),
      TabInfo('multi', 'Multiplayer', Icons.groups),
      TabInfo('cards', 'My cards', Icons.style_outlined),
      TabInfo('market', 'Market', Icons.sell_outlined),
      TabInfo('boards', 'Leaderboards', Icons.leaderboard_outlined),
      TabInfo('earn', 'Earn', Icons.savings_outlined),
    ],
  };

  /// Every tab each page has: the list above, then what the page itself says.
  static final Map<String, List<TabInfo>> known = {...catalog};
  static String _key(String page) => 'tabs.$page';

  // ---- 36.0: Profile and Social became Riot and VALOWISH ----

  static const _moved = {'Profile:collector': 'VALOWISH:profile', 'Profile:badges': 'VALOWISH:badges', 'Social:valowish': 'VALOWISH:friends'};

  static String _to36(String saved, {String page = ''}) {
    if (saved.isEmpty) return saved;
    final out = <String>[];
    for (final x in saved.split(',')) {
      final off = x.startsWith('-');
      var id = off ? x.substring(1) : x;
      if (page == 'main') {
        id = id == 'profile' ? 'riot' : id == 'social' ? 'valowish' : id;
      } else {
        id = _moved[id] ?? (id.startsWith('Profile:') ? 'Riot:${id.substring(8)}' : id.startsWith('Social:') ? 'Riot:${id.substring(7)}' : id);
      }
      // The two new main tabs are always there after the update.
      final hide = off && !(page == 'main' && (id == 'riot' || id == 'valowish'));
      if (id.isNotEmpty && !out.any((o) => o == id || o == '-$id')) out.add(hide ? '-$id' : id);
    }
    return out.join(',');
  }

  /// A layout (or a saved preset) from before 36.0, in today's words.
  static Map<String, dynamic> upgrade(Map old) {
    if (!old.containsKey('Profile') && !old.containsKey('Social')) return Map<String, dynamic>.from(old);
    final m = <String, dynamic>{for (final e in old.entries) if (e.key != 'Profile' && e.key != 'Social') '${e.key}': e.value};
    for (final p in const ['main', 'Store', 'Collection', 'Discover', 'Plan']) {
      m[p] = _to36('${old[p] ?? ''}', page: p);
    }
    final gone = {'collector', 'badges', 'valowish'};
    final a = '${old['Profile'] ?? ''}', b = '${old['Social'] ?? ''}';
    String keep(String v, String page) => [
          for (final x in v.split(','))
            if (x.isNotEmpty && !gone.contains(x.replaceFirst('-', ''))) x.replaceFirst('$page:', 'Riot:'),
        ].join(',');
    m['Riot'] = a.isEmpty && b.isEmpty ? '' : _to36([keep(a, 'Profile'), keep(b, 'Social')].where((x) => x.isNotEmpty).join(','));
    m['VALOWISH'] = '';
    try {
      final c = '${old['custom'] ?? ''}';
      m['custom'] = c.isEmpty ? '' : jsonEncode([for (final x in jsonDecode(c) as List) if (x is Map) {...x, 'tabs': _to36('${x['tabs'] ?? ''}')}]);
    } catch (_) {
      m['custom'] = '';
    }
    return m;
  }

  /// This device's own layout, once.
  static void upgradeSaved() {
    final s = StorePrefs.instance;
    if (s.on('tabs.v36')) return;
    final old = <String, dynamic>{
      for (final p in const ['main', 'Store', 'Collection', 'Discover', 'Plan', 'Profile', 'Social']) p: s.get<String>(_key(p)),
      'custom': s.get<String>('tabs.custom'),
    };
    final m = upgrade(old);
    for (final p in pages) {
      s.put(_key(p), '${m[p] ?? ''}');
    }
    s.put('tabs.custom', '${m['custom'] ?? ''}');
    s.put('tabs.v36', true);
    version.value++;
  }

  // ---- your own main tabs ----

  static String _customRaw = '';
  static List<CustomTab> _customs = const [];
  static List<CustomTab> get customs {
    final raw = _text('tabs.custom');
    if (raw != _customRaw) {
      _customRaw = raw;
      try {
        _customs = [
          for (final x in raw.isEmpty ? const [] : jsonDecode(raw) as List)
            if (x is Map && '${x['id'] ?? ''}'.isNotEmpty) CustomTab('${x['id']}', '${x['name'] ?? 'My tab'}', '${x['icon'] ?? 'star'}', '${x['tabs'] ?? ''}'),
        ];
      } catch (_) {
        _customs = const [];
      }
    }
    return _customs;
  }

  static CustomTab? custom(String page) => customs.where((c) => c.page == page).firstOrNull;
  static void _saveCustoms(List<CustomTab> l) {
    _keep('tabs.custom', l.isEmpty ? '' : jsonEncode([for (final c in l) c.toJson()]));
  }

  /// Makes a main tab; answers its page ('custom:…').
  static String addCustom(String name, String icon, [List<String> tabs = const []]) {
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    _saveCustoms([...customs, CustomTab(id, name, icon, tabs.join(','))]);
    return 'custom:$id';
  }

  static void editCustom(String page, String name, String icon) => _saveCustoms([for (final c in customs) c.page == page ? CustomTab(c.id, name, icon, c.tabs) : c]);

  /// Removes a main tab you made. Tabs that were moved into it go back home.
  static void removeCustom(String page) {
    final c = custom(page);
    if (c == null) return;
    for (final (id, _) in of(page)) {
      _home(id);
    }
    _saveCustoms([for (final x in customs) if (x.page != page) x]);
  }

  // ---- names ----

  static List<String> get allPages => [...pages, for (final c in customs) c.page];
  static String pageName(String page) => custom(page)?.name ?? page;

  /// A tab of another page: 'Store:bundles', or 'Main:live' for a whole page.
  static TabInfo? find(String id) {
    final i = id.indexOf(':');
    if (i < 0) return null;
    final page = id.substring(0, i), tab = id.substring(i + 1);
    if (page == 'custom') return null;
    final t = (known[page == 'Main' ? 'main' : page] ?? const <TabInfo>[]).where((t) => t.id == tab).firstOrNull;
    return t == null ? null : TabInfo(id, t.label.split(' · ').first, t.icon);
  }

  /// Where a tab normally lives.
  static String homeOf(String page, String id) => id.contains(':') && !id.startsWith('custom:') ? (id.startsWith('Main:') ? 'main' : id.substring(0, id.indexOf(':'))) : page;

  /// Main tabs that can go inside another page (the others have tabs of their own).
  static bool canMove(String page, String id) => page != 'main' || id == 'live' || id == 'battlepass' || id == 'minigames' || _tools.any((t) => t.id == id);

  // ---- layouts ----

  static List<TabInfo> infos(String page) => [
        ...known[page] ?? const <TabInfo>[],
        if (page == 'main') for (final c in customs) TabInfo(c.page, c.name, c.iconData),
      ];

  static TabInfo? info(String page, String id) => infos(page).where((t) => t.id == id).firstOrNull ?? find(id);

  /// A saved layout: ids in order, hidden ones with a '-' in front.
  static List<(String, bool)> read(String saved, List<TabInfo> all) {
    final ids = {for (final t in all) t.id};
    final out = <(String, bool)>[];
    for (final x in saved.split(',')) {
      final off = x.startsWith('-'), id = off ? x.substring(1) : x;
      if ((ids.contains(id) || find(id) != null) && !out.any((o) => o.$1 == id)) out.add((id, !off));
    }
    // Tabs added by an update go right after the one they normally follow.
    for (var i = 0; i < all.length; i++) {
      if (out.any((o) => o.$1 == all[i].id)) continue;
      final after = i == 0 ? -1 : out.indexWhere((o) => o.$1 == all[i - 1].id);
      out.insert(after + 1, (all[i].id, !all[i].extra));
    }
    return out;
  }

  /// The main tabs of a layout that isn't on now (a preset).
  static List<(String, bool)> readMain(String saved, List<TabInfo> all) => read(saved.isEmpty ? _usual['main']! : saved, all);

  static String _saved(String page) => page.startsWith('custom:') ? custom(page)?.tabs ?? '' : _text(_key(page));
  static String _order(String page) => changed(page) ? _saved(page) : _usual[page] ?? '';
  static List<(String, bool)> of(String page) => read(_order(page), infos(page));
  static void save(String page, List<(String, bool)> l) => _put(page, [for (final x in l) '${x.$2 ? '' : '-'}${x.$1}'].join(','));
  static void reset(String page) => _put(page, '');
  static void _put(String page, String v) {
    if (page.startsWith('custom:')) {
      _saveCustoms([for (final c in customs) c.page == page ? CustomTab(c.id, c.name, c.icon, v) : c]);
      return;
    }
    _keep(_key(page), v);
  }

  static bool changed(String page) => _saved(page).isNotEmpty;

  /// Shows a tab on its own page again.
  static void _home(String id) {
    final home = homeOf('', id);
    if (home.isEmpty) return;
    final own = id.substring(id.indexOf(':') + 1);
    save(home, [for (final x in of(home)) x.$1 == own ? (own, true) : x]);
  }

  /// Moves a tab from one page to another ([to] can be a tab you made).
  static void move(String from, String id, String to) {
    if (from == to) return;
    final foreign = homeOf(from, id) != from;
    final full = foreign ? id : (from == 'main' ? 'Main:$id' : '$from:$id');
    save(from, foreign ? [for (final x in of(from)) if (x.$1 != id) x] : [for (final x in of(from)) x.$1 == id ? (id, false) : x]);
    if (homeOf('', full) == to) {
      _home(full);
    } else {
      save(to, [for (final x in of(to)) if (x.$1 != full) x, (full, true)]);
    }
  }

  /// The other pages a hidden tab is shown on now.
  static List<String> elsewhere(String page, String id) {
    final full = page == 'main' ? 'Main:$id' : '$page:$id';
    return [for (final p in allPages) if (p != page && _saved(p).split(',').contains(full)) pageName(p)];
  }

  /// [tabs] the way you arranged them. Never empty. [make] builds the entry of
  /// a tab that came from another page.
  static List<T> arrange<T>(BuildContext context, String page, List<T> tabs, TabInfo Function(T t) info, {T Function(TabInfo t)? make}) {
    context.dependOnInheritedWidgetOfExactType<TabScope>();
    return real(() => _arrange(page, tabs, info, make));
  }

  static List<T> _arrange<T>(String page, List<T> tabs, TabInfo Function(T t) info, T Function(TabInfo t)? make) {
    final all = [for (final t in tabs) info(t)];
    // A tab that comes and goes (a Riot profile, badges) keeps its place.
    if (!page.startsWith('custom:')) {
      final seen = known[page] ?? const [];
      final names = {for (final x in catalog[page] ?? const <TabInfo>[]) x.id: x};
      final mine = [for (final x in all) if (!x.id.startsWith('custom:')) names[x.id] ?? x];
      if (seen.length != mine.length || Iterable<int>.generate(mine.length).any((i) => seen[i].id != mine[i].id)) {
        final l = [...mine];
        for (var i = 0; i < seen.length; i++) {
          if (l.any((x) => x.id == seen[i].id)) continue;
          final at = i == 0 ? -1 : l.indexWhere((x) => x.id == seen[i - 1].id);
          l.insert(at + 1, seen[i]);
        }
        known[page] = l;
      }
    }
    if (!changed(page) && !_usual.containsKey(page) && !all.any((t) => t.extra)) return tabs;
    final by = {for (var i = 0; i < tabs.length; i++) all[i].id: tabs[i]};
    final out = <T>[];
    for (final (id, on) in read(_order(page), all)) {
      if (!on) continue;
      if (by.containsKey(id)) {
        out.add(by[id] as T);
      } else if (make != null && id.contains(':')) {
        final t = find(id);
        if (t != null) out.add(make(t));
      }
    }
    return out.isEmpty ? tabs : out;
  }

  /// The tab a page opens on: your first one, or the usual one.
  static String start(String page, String usual) => real(() => _start(page, usual));
  static String _start(String page, String usual) {
    if (!changed(page)) return usual;
    for (final x in _saved(page).split(',')) {
      if (x.isNotEmpty && !x.startsWith('-') && (!x.contains(':') || x.startsWith('custom:') || find(x) != null)) return x;
    }
    return usual;
  }

  // ---- hidden tabs switched off completely ----

  static bool _shownMain(String id) => of('main').any((x) => x.$1 == id && x.$2);

  /// True when nothing of a main tab may run: "Turn hidden tabs off" is on, the
  /// tab is hidden, and none of its tabs is shown on another page.
  static bool off(String mainId) => real(() => _off(mainId));

  /// 40.0: the same for a tab inside a page: its main tab is switched off, or
  /// "Turn off hidden inner tabs" is on and it isn't shown anywhere.
  static bool stopped(String page, String id) => real(() {
        if (_off(page.toLowerCase())) return true;
        if (!StorePrefs.instance.on('tabs.offInner')) return false;
        if (of(page).any((x) => x.$1 == id && x.$2)) return false;
        return !allPages.any((p) => p != page && _saved(p).split(',').contains('$page:$id'));
      });

  static bool _off(String mainId) {
    if (!StorePrefs.instance.on('tabs.off') || _shownMain(mainId)) return false;
    final page = pages.where((p) => p.toLowerCase() == mainId).firstOrNull;
    for (final p in allPages) {
      if (p == page) continue;
      if (p != 'main' && !_shownMain(p.startsWith('custom:') ? p : p.toLowerCase())) continue;
      for (final x in _saved(p).split(',')) {
        if (x == 'Main:$mainId' || (page != null && x.startsWith('$page:'))) return false;
      }
    }
    if (mainId == 'minigames') {
      // Discover has the minigames too.
      final d = of('Discover').any((x) => x.$1 == 'games' && x.$2) && _shownMain('discover');
      if (d || allPages.any((p) => _saved(p).split(',').contains('Discover:games'))) return false;
    }
    return true;
  }

  // ---- presets ----

  static Map<String, dynamic> snapshot() => {
        for (final p in pages) p: StorePrefs.instance.get<String>(_key(p)),
        'custom': StorePrefs.instance.get<String>('tabs.custom'),
        'labels': StorePrefs.instance.on('tabs.labels'),
        'hide': StorePrefs.instance.on('tabs.hide'),
        'off': StorePrefs.instance.on('tabs.off'),
        'offInner': StorePrefs.instance.on('tabs.offInner'),
      };

  /// The layout VALOWISH comes with. Always there.
  static Map<String, dynamic> get standard => {for (final p in pages) p: '', 'custom': '', 'labels': false, 'hide': true, 'off': false, 'offInner': false};

  /// Only the Store: for a preset you build yourself.
  static Map<String, dynamic> get bare => {...standard, 'main': [for (final t in catalog['main']!) '${t.id == 'store' ? '' : '-'}${t.id}'].join(',')};

  static bool same(Map x, Map y) {
    final a = upgrade(x), b = upgrade(y);
    return standard.keys.every((k) => '${a[k] ?? standard[k]}' == '${b[k] ?? standard[k]}');
  }

  static void equip(Map old) {
    final p = upgrade(old);
    final s = StorePrefs.instance;
    for (final page in pages) {
      s.put(_key(page), '${p[page] ?? ''}');
    }
    s.put('tabs.custom', '${p['custom'] ?? ''}');
    s.put('tabs.labels', p['labels'] == true);
    s.put('tabs.hide', p['hide'] != false);
    s.put('tabs.off', p['off'] == true);
    s.put('tabs.offInner', p['offInner'] == true);
    version.value++;
  }
}
