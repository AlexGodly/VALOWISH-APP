import 'dart:math' as math;
import 'playbook_screen.dart' show openPlaybookStartLink;
import 'minigames_extra.dart' show openTasteFromStartLink;
import 'skin_cup.dart' show openCupFromStartLink;
import 'share_links.dart' show openShareFromStartLink;
import 'online_ui.dart' show enterParty;
import 'minigames_tabs.dart';
import 'special_drops.dart' show applyCardRules;
import 'admin_screen.dart' show AppBanner, AdminState, AppSettings;
import 'card_shop.dart' show CardCollection, autoClaimMatches;
import 'dart:async' show Timer;
import '../data/online.dart';
import '../data/rewards.dart';
import '../data/card_rules.dart';
import '../data/ratings.dart';
import '../data/json_util.dart' show asMap;
import '../data/minigames.dart' show MiniStats;
import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import '../data/perf.dart';
import '../data/accounts_sync.dart';
import '../data/big_store.dart';
import '../data/multiplayer.dart' show Mp;
import '../data/notices.dart';
import '../data/people.dart';
import '../data/share_profile.dart' show acceptProfile, oneLook, shareAll;
import '../data/vw_friends.dart';
import 'multiplayer_screen.dart' show PartyPill;
import 'notices_screen.dart' show openNotices, showNoticeBanner;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:shared_preferences/shared_preferences.dart';
import '../platform/store_check.dart' show checkOtherStores;
import '../platform/background_service.dart';
import '../platform/chat_watch.dart';
import '../platform/discord_rpc.dart';

import '../data/store_prefs.dart';
import '../platform/notifications.dart';
import '../platform/streak_alerts.dart';
import '../data/card_economy.dart';
import '../riot/instalocker.dart';
import '../riot/live_match.dart' show LiveWatch;
import '../platform/crash_log.dart';
import '../platform/updater.dart';

import 'battlepass_screen.dart';
import 'refresh.dart';
import 'collection_screen.dart';
import 'discover_screen.dart';
import 'icons.dart';
import 'live_screen.dart';
import 'plan_screen.dart';
import 'page_tabs.dart' show CountMark;
import 'profile_page.dart' show openProfileFromStartLink;
import 'profile_screen.dart' show AccountScreen;
import 'profiles.dart';
import 'settings_screen.dart';
import 'riot_screen.dart';
import 'share_profile_screen.dart' show askOldLists, oldListsLater;
import 'valowish_screen.dart';
import 'friends_screen.dart' show ChatScreen;
import '../riot/riot_chat.dart';
import 'shell_tabs.dart';
import 'special_dock.dart';
import 'minigames_screen.dart' show kMiniGames, QuestionGame;
import 'store_tabs.dart';
import 'theme.dart';
import 'top_plates.dart' show kPlateGap, plateSlant;
import 'app_icon.dart' show AppMark;
import 'look.dart' show Look;
import 'tab_editor.dart' show openTabEditor;
import 'tab_host.dart' show CustomTabPage;
import 'tool_pages.dart';
import '../data/tab_layout.dart';
import '../riot/riot_link_setup.dart' show riotLinkCheck;
import 'ui_sfx.dart';
import 'pack_sfx.dart';
import 'reveal_card.dart' show RevealSfx;
import 'update_dialog.dart' show showUpdateWindow;
import 'unique_colors.dart' show reshuffleColors;
import 'welcome_screen.dart';
import 'widgets.dart';

/// Every main tab, with your VALOWISH profile, the Riot account switcher and
/// Settings at the top.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  LiveWatch? _watch;
  bool _fg = true;

  /// Match found while you are on another tab: jump to Live and/or notify.
  void _syncWatch() {
    if (!mounted) return;
    final s = AppScope.of(context);
    final p = StorePrefs.instance;
    final insta = Instalocker.active;
    // The Instalocker watches on every tab; open-game and notification only off the Live tab.
    // The website only asks your phone about a match while Live is open.
    final want = !kIsWeb && _fg && !TabLayout.off('live') && riotLive(s) && p.on('live.autoDetect') && (insta || (index != 1 && (p.on('live.openGame') || p.on('live.notify'))));
    if (!want) {
      _watch?.stop();
      return;
    }
    _watch ??= LiveWatch(s.riot, onMatch: (id) async {
      if (!mounted) return;
      final sc = AppScope.of(context);
      if (Instalocker.active) {
        try {
          final agent = await Instalocker.run(sc.riot.client, sc.riot.active!, id);
          if (agent != null && mounted) toast(context, 'Instalocker: ${sc.content.named('agents', agent)?.name ?? 'agent'} ${StorePrefs.instance.on('insta.lock') ? 'locked' : 'picked'}');
        } catch (e) {
          if (mounted) toast(context, 'Instalocker: $e');
        }
      }
      if (!mounted) return;
      if (StorePrefs.instance.on('live.notify') && index != 1) AppNotifications.instance.show('match', 'Match found', 'Agent select has started. Open Live to see the lobby.', force: true);
      if (StorePrefs.instance.on('live.openGame') && index != 1) _go(1);
    });
    _watch!.start(fast: insta);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _fg = state == AppLifecycleState.resumed;
    // 28.5.1: a save waiting to be written is written before the app sleeps.
    if (!_fg && mounted) {
      AppScope.of(context).data.flushSave();
      BigStore.instance.flush();
    }
    // 35.0: what arrived while you were away.
    _syncNotices(front: _fg);
    // 31.0: no media players held while VALOWISH is in the background.
    if (state == AppLifecycleState.paused) {
      PackSfx.instance.releaseAll();
      RevealSfx.instance.releaseAll();
      UiSfx.instance.releaseAll();
    }
    // 32.0: and the clicks are ready again when you come back.
    if (_fg) UiSfx.instance.warmUp();
    if (_fg) riotLinkCheck?.call();
    // 9.0: the open chat never notifies while you're looking at it.
    ChatWatch.instance.appVisible = _fg;
    BackgroundService.screen(visible: _fg, account: ChatWatch.instance.openAccount, friend: ChatWatch.instance.openFriend);
    _syncWatch();
  }

  int index = 0;
  bool dockHidden = false;

  void _shellGo() {
    final i = shellGo.value;
    if (i == null || i < 0 || i >= _main.length) return;
    shellGo.value = null;
    _go(i);
  }
  bool accountNoteHidden = false;

  /// 35.0: the live line for gifts, trades, sales, drops and invites follows
  /// your account and your settings.
  void _syncNotices({bool? front}) {
    if (!mounted) return;
    final s = AppScope.of(context);
    Notices.instance.sync(s.data, uid: s.cloud.user?.id ?? '', username: s.cloud.username.toLowerCase(), front: front);
    Notices.instance.onEnter ??= enterParty;
    Online.instance
      ..activeRiot ??= (() => s.riot.active?.puuid ?? '')
      ..sync(s.data, s.content, uid: s.cloud.user?.id ?? '', front: front);
    _syncMe();
    if (s.cloud.user == null && Mp.instance.inRoom) Mp.instance.leave();
  }

  Listenable? _cloud, _me;
  bool _pausedTold = false;
  Timer? _ask;

  /// 36.0: your one name, picture and background.
  void _syncMe() {
    if (!mounted) return;
    final s = AppScope.of(context), d = s.data;
    final synced = s.cloud.user != null && s.cloud.status == 'synced';
    // 42.1: a paused sync says so, once each time it happens.
    final paused = s.cloud.status == 'conflict';
    if (paused && !_pausedTold) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(seconds: 20),
          content: const Text('Syncing is paused on this device, so it can show old things. Choose which copy to keep.'),
          action: SnackBarAction(label: 'Choose', onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()))),
        ));
      });
    }
    _pausedTold = paused;
    if (synced) {
      if (d.root['look36'] != true) oneLook(d);
      // The name you had on your account before, once.
      if (d.root['name36'] != true) {
        d.root['name36'] = true;
        if (d.name.isEmpty && nameProblem(s.cloud.displayName) == null) d.setName(s.cloud.displayName);
        d.save();
      }
      // 38.0: profiles show everything from the start. What was hidden or turned
      // off before stays that way.
      if (!shareAll(d)) acceptProfile(d);
    }
    d.noteOwnLists();
    People.instance.me(s.cloud.username, d.name);
    if ((_ask?.isActive ?? false) || !((synced || s.cloud.user == null) && d.askOldLists && !oldListsLater)) return;
    _ask = Timer(const Duration(seconds: 3), () async {
      if (!mounted) return;
      // Not on top of another page, a sheet or the welcome.
      if (ModalRoute.of(context)?.isCurrent ?? true) {
        await askOldLists(context);
      } else {
        _ask = Timer(const Duration(seconds: 6), _syncMe);
      }
    });
  }

  /// 9.0: a tapped message or friend notification opens that account's chat.
  Future<void> _tapped() async {
    final t = AppNotifications.tapped.value;
    if (t == null || !mounted) return;
    AppNotifications.tapped.value = null;
    final parts = t.split(':');
    if (parts[0] == 'mini' && parts.length > 1) {
      if (minigamesOn() || parts[1] == 'friend') openNotices(context, parts[1]);
      return;
    }
    if (parts.length < 3 || (parts[0] != 'chat' && parts[0] != 'friend')) return;
    final s = AppScope.of(context);
    final acc = parts[1], friend = parts[2];
    if (acc.isNotEmpty && s.riot.active?.puuid != acc && s.riot.accounts.any((a) => a.puuid == acc)) await activateProfile(s, acc);
    if (!mounted) return;
    riotTabGo.value = parts[0] == 'chat' ? 'inbox' : 'friends';
    _go(6);
    if (parts[0] != 'chat') return;
    // Open the conversation once the chat for that account knows the friend.
    final c = RiotChat.instance;
    if (!c.connected && !c.connecting && s.riot.active != null) c.connect(s.riot.client, s.riot.active!);
    for (var i = 0; i < 30 && mounted; i++) {
      final f = c.friends[friend];
      if (c.connected && c.forPuuid == acc && f != null) {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChatScreen(friend: f)));
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  /// "Only on this device" can be hidden for a week; it comes back until there's an account.
  /// Hide the "no account" note for a while, or for good (-1). Settings can bring it back.
  Future<void> _hideAccountNote() async {
    final days = await showModalBottomSheet<int>(
      context: context,
      builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const ListTile(title: Text('Hide this note', style: TextStyle(fontWeight: FontWeight.w800))),
        ListTile(leading: const Icon(Icons.today), title: const Text('Remind me in 1 day'), onTap: () => Navigator.pop(c, 1)),
        ListTile(leading: const Icon(Icons.date_range), title: const Text('Remind me in 1 week'), onTap: () => Navigator.pop(c, 7)),
        ListTile(leading: const Icon(Icons.calendar_month), title: const Text('Remind me in 1 month'), onTap: () => Navigator.pop(c, 30)),
        ListTile(leading: const Icon(Icons.block), title: const Text('Don\'t show again'), subtitle: const Text('You can turn it back on in Settings'),
            onTap: () => Navigator.pop(c, -1)),
      ])),
    );
    if (days == null) return;
    setState(() => accountNoteHidden = true);
    final p = await SharedPreferences.getInstance();
    await p.setInt('valowish_account_note_until', days < 0 ? 8640000000000000 : DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch);
  }

  /// The pages that can be in the dock, by number (a page keeps its number
  /// wherever you put it).
  static const _tabs = [
    (VGlyph.store, 'Store'),
    (VGlyph.live, 'Live'),
    (VGlyph.battlepass, 'Battle Pass'),
    (VGlyph.collection, 'Collection'),
    (VGlyph.discover, 'Discover'),
    (VGlyph.plan, 'Plan'),
    (VGlyph.riot, 'Riot'),
    (null, 'VALOWISH'),
  ];
  static final List<_MainTab> _fixed = [
    for (final (i, t) in _tabs.indexed) _MainTab(i, t.$2, _mainIcons[i], glyph: t.$1),
    // 19.1: Minigames has its own tab at the end while Minigames are on.
    const _MainTab(8, 'Minigames', Icons.videogame_asset_outlined, glyph: VGlyph.minigames),
    // 33.0: these can be in the dock too.
    for (final (i, t) in kToolPages.indexed) _MainTab(9 + i, t.$2, t.$3, tool: t.$1),
  ];
  /// 34.0: and the main tabs you made.
  static List<_MainTab> get _main => [..._fixed, for (final (i, c) in TabLayout.real(() => TabLayout.customs).indexed) _MainTab(_fixed.length + i, c.name, c.iconData, custom: c.page)];
  static const _mainIcons = [Icons.storefront, Icons.sensors, Icons.military_tech_outlined, Icons.inventory_2_outlined, Icons.explore_outlined, Icons.event_note_outlined, Icons.sports_esports_outlined, Icons.person_outline];

  /// Your dock (or sidebar), in your order.
  List<_MainTab> _dock(BuildContext context) =>
      TabLayout.arrange(context, 'main', [for (final t in _main) if (t.page != 8 || minigamesOn()) t], (t) => TabInfo(t.id, t.name, t.icon, extra: t.tool != null));

  /// 40.0: the same tabs for the slanted dock and sidebar.
  List<DockEntry> _places(BuildContext context, List<_MainTab> tabs) => [
        for (final t in tabs)
          DockEntry(
            label: t.name,
            center: t.page == kValowishPage,
            active: t.page == index,
            icon: (size, color) => SizedBox(width: size + 10, height: size + 8, child: _Counted(t.page, active: t.page == index, child: Center(child: _dockIcon(t, size, color, t.page == index)))),
            onTap: () {
              UiSfx.instance.play('dock');
              _go(t.page);
            },
            onHold: () => openTabEditor(context),
          ),
      ];

  /// The first page to open.
  int _first() {
    final id = TabLayout.start('main', 'store');
    final t = _main.where((t) => t.id == id).firstOrNull;
    return t == null || (t.page == 8 && !minigamesOn()) ? 0 : t.page;
  }

  /// 34.0: a page is built when you open it, and the ones in your dock one by
  /// one after the start, so opening VALOWISH never does everything at once.
  final Set<int> _opened = {};
  Timer? _warm;
  int _customs = TabLayout.real(() => TabLayout.customs).length;

  bool _off(int page) => page < _main.length && (TabLayout.off(_main[page].id) || (page == 0 && _noStore));

  /// Nothing that shows a store is shown, so it doesn't load by itself.
  bool get _noStore => const ['daily', 'bundles', 'accessories', 'night'].every((t) => TabLayout.stopped('Store', t));

  void _warmNext() {
    if (!mounted) return;
    final shown = TabLayout.shownNow;
    int? next;
    for (final t in _main) {
      if (_opened.contains(t.page) || t.page == index || (t.page == 8 && !minigamesOn())) continue;
      // The Store loads your store and wallet, so it is there even when hidden.
      if (t.page == 0 ? _off(0) : !shown.contains(t.id)) continue;
      // Lighter devices only build what they open; full power builds everything.
      if (potatoMode && t.page != 0) continue;
      if (t.page > 8 && !fullPower) continue;
      next = t.page;
      break;
    }
    if (next == null) return;
    setState(() => _opened.add(next!));
    _warm = Timer(Duration(milliseconds: fullPower ? 120 : 450), _warmNext);
  }

  /// Keeps the open pages right after your tabs change.
  void _tidy() {
    final n = TabLayout.real(() => TabLayout.customs).length;
    if (n != _customs) {
      _customs = n;
      _opened.removeWhere((x) => x >= _fixed.length);
    }
    if (index >= _main.length) index = _first();
    _opened.removeWhere((x) => x != index && _off(x));
  }

  void _layoutChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncNotices();
      setState(() {
        _tidy();
        // The open tab was hidden: go to the first one.
        final shown = TabLayout.shownNow;
        if (!shown.contains(_main[index].id)) index = _first();
      });
      _syncWatch();
      ChatWatch.instance.settingsChanged();
      _warm?.cancel();
      _warm = Timer(const Duration(milliseconds: 600), _warmNext);
    });
  }

  Widget _page(int i) {
    if (i != index && !_opened.contains(i)) return const SizedBox.shrink();
    return switch (i) {
      0 => const StoreTabs(),
      1 => LiveScreen(visible: index == 1),
      2 => const BattlePassScreen(),
      3 => const CollectionScreen(),
      4 => const DiscoverScreen(),
      5 => const PlanScreen(),
      6 => RiotScreen(visible: index == 6),
      7 => const ValowishScreen(),
      8 => minigamesOn() ? const MinigamesTabs() : const SizedBox.shrink(),
      _ => i < _fixed.length ? ToolPage(_fixed[i].tool!) : CustomTabPage(_main[i].custom!, key: ValueKey(_main[i].custom)),
    };
  }

  List<Widget> get _pages => [for (var i = 0; i < _main.length; i++) _page(i)];

  /// Admins changed something about cards: banned ones are paid back.
  void _cardRules() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) applyCardRules(context, AppScope.of(context));
      });

  void _prefsChanged() {
    if (!mounted) return;
    _syncNotices();
    setState(() {
      if (index == 8 && !minigamesOn()) index = _first();
      _tidy();
    });
  }

  void _go(int i) {
    if (index != i) Rewards.instance.page();
    CrashLog.instance.setScreen(_main[i].name);
    // 10.0: "Playing VALOWISH · In Store" on Discord.
    DiscordRpc.instance.screen = _main[i].name;
    // 24.0.1: Minigames deals new colours each time you open it.
    if (index != i && _main[i].name == 'Minigames') reshuffleColors();
    if (i == 8 && !minigamesOn()) return;
    setState(() {
      index = i;
      _opened.add(i);
      // 34.0: a tab that is off leaves nothing behind.
      _opened.removeWhere((x) => x != i && _off(x));
      dockHidden = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncWatch());
  }

  /// 14.1: a few Minigames coins for using the app (counted while it's open in front).
  Timer? _usage;
  Timer? _accounts;
  void _syncAccounts() {
    if (!mounted) return;
    if (_fg) {
      final s = AppScope.of(context);
      // The accounts on your profile first, then the stores of the others.
      AccountsSync.run(s).whenComplete(() {
        if (s.riot.autoLoad && !TabLayout.stopped('Store', 'daily')) checkOtherStores(s.data, s.catalog, s.riot);
      });
    }
    // 42.0: right after the next store reset, not up to half an hour later.
    var wait = const Duration(minutes: 30);
    for (final x in asMap(AppScope.of(context).data.root['riotLive']).values) {
      final left = DateTime.tryParse('${asMap(asMap(x)['store'])['dailyEnds'] ?? ''}')?.difference(DateTime.now());
      if (left != null && !left.isNegative && left + const Duration(seconds: 50) < wait) wait = left + const Duration(seconds: 50);
    }
    _accounts = Timer(wait, _syncAccounts);
  }

  @override
  void dispose() {
    _usage?.cancel();
    _accounts?.cancel();
    _warm?.cancel();
    _cloud?.removeListener(_syncNotices);
    _me?.removeListener(_syncMe);
    _ask?.cancel();
    TabLayout.version.removeListener(_layoutChanged);
    WidgetsBinding.instance.removeObserver(this);
    StorePrefs.instance.removeListener(_syncWatch);
    _watch?.stop();
    shellGo.removeListener(_shellGo);
    AppNotifications.tapped.removeListener(_tapped);
    CardRules.instance.removeListener(_cardRules);
    StorePrefs.instance.removeListener(_prefsChanged);
    StorePrefs.instance.removeListener(Rewards.instance.setting);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    TabLayout.version.addListener(_layoutChanged);
    _warm = Timer(Duration(milliseconds: fullPower ? 200 : 1200), _warmNext);
    StorePrefs.instance.addListener(_syncWatch);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncWatch());
    // 31.0: a website link with ?play=<game> (spike, range, daily…) opens that minigame.
    if (kIsWeb) {
      final g = Uri.base.queryParameters['play'];
      final def = g == null ? null : kMiniGames.where((d) => d.id == g).firstOrNull;
      if (def != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          def.open != null ? def.open!(context) : Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuestionGame(def: def)));
        });
      }
    }
    index = _first();
    // 33.0: ?open=<tab> opens any tab, for a browser tab of its own.
    final open = kIsWeb ? Uri.base.queryParameters['open'] : null;
    final to = open == null ? null : _main.where((t) => t.id == open).firstOrNull;
    if (to != null) {
      index = to.page;
    }
    // A new theme draws the app again: back to where you picked it.
    if (Look.backToSettings) {
      Look.backToSettings = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen(jump: 'look')));
      });
    }
    // 32.0: and ?cards=<game> (all, val, tcg:pokemon…) opens those cards.
    final cards = kIsWeb ? Uri.base.queryParameters['cards'] : null;
    if (cards != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => CardCollection(fixedKind: cards == 'all' ? null : cards)));
      });
    }
    _opened.add(index);
    shellGo.addListener(_shellGo);
    // 37.0: every account on your profile stays current, a while after the start.
    _accounts = Timer(const Duration(seconds: 40), _syncAccounts);
    _usage = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted || !_fg || !minigamesOn() || TabLayout.off('minigames')) return;
      // 17.0: played matches are claimed by themselves.
      autoClaimMatches(context, AppScope.of(context));
      try {
        MiniStats(AppScope.of(context).data).usageMinute();
      } catch (_) {}
    });
    // 35.0: Minigames notifications and your party, on every page.
    Notices.instance.onNew = showNoticeBanner;
    PartyPill.attach();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _cloud = AppScope.of(context).cloud..addListener(_syncNotices);
      _me = AppScope.of(context).data..addListener(_syncMe);
      final cloud = AppScope.of(context).cloud, signedIn = AppScope.of(context).cloudAvailable;
      Rewards.instance
        ..sources['ratings'] = (() => Ratings.instance.mine.length)
        ..sources['friends'] = (() => VwFriends.instance.friends.length)
        ..attach(AppScope.of(context).data, ready: () => !signedIn || cloud.user == null || cloud.status == 'synced');
      _syncNotices(front: true);
    });
    AppNotifications.tapped.addListener(_tapped);
    StorePrefs.instance.addListener(_prefsChanged);
    StorePrefs.instance.addListener(Rewards.instance.setting);
    CardRules.instance.addListener(_cardRules);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) StreakAlerts.instance.attach(AppScope.of(context).data);
      if (minigamesOn() && !TabLayout.off('minigames')) {
        CardEconomy.instance.load();
      }
      // One small answer: events, links and the message on top of the app.
      if (mounted && AppScope.of(context).cloudAvailable) AppSettings.instance.load();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _tapped());
    // 13.0: a World Cup link (…/app/?cup=…) opens it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !kIsWeb) return;
      openCupFromStartLink(context);
      openPlaybookStartLink(context);
      openTasteFromStartLink(context);
      openProfileFromStartLink(context);
      openShareFromStartLink(context);
    });
    SharedPreferences.getInstance().then((p) {
      final until = p.getInt('valowish_account_note_until') ?? 0;
      if (mounted && until > DateTime.now().millisecondsSinceEpoch) setState(() => accountNoteHidden = true);
    });
    // New players: create an account, log in or continue without one (once).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // A profile link opens the profile, without the welcome in front of it.
      final q = Uri.base.queryParameters;
      if (kIsWeb && (q['gamer'] ?? q['collector'] ?? q['share']) != null) return;
      if (mounted && shouldWelcome(AppScope.of(context))) showWelcome(context);
    });
    CrashLog.instance.setScreen(_main[index].name);
    DiscordRpc.instance.screen = _main[index].name;
    ChatWatch.instance.appVisible = true;
    final crash = CrashLog.instance.lastSessionCrash;
    if (crash != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        showAppToast('VALOWISH closed unexpectedly last time. A crash report is saved in Settings → Crash reports.');
        CrashLog.instance.lastSessionCrash = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 840;
    final phoneWallet = MediaQuery.of(context).size.width < 700;
    final headerBar = SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          // Whether this account is an admin, for Settings.
          Live(builder: (context, s) {
            AdminState.instance.check(s);
            return const SizedBox.shrink();
          }),
          // 36.0: you, then the Riot account that is open.
          if (!phoneWallet) ValowishChip(name: wide),
          // The switcher takes the room that's left and shrinks long names. Its
          // slanted side slides under the one of your plate, and the currencies
          // stand against it (phones: hang under both).
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              final h = MediaQuery.sizeOf(context).width < 420 ? 44.0 : 56.0, lean = kPlateGap - plateSlant(h);
              if (!phoneWallet) {
                final tight = box.maxWidth < 560;
                return Transform.translate(
                  offset: Offset(lean, 0),
                  child: Row(children: [
                    const Flexible(child: ProfileChip(joined: true)),
                    Transform.translate(offset: Offset(lean, 0), child: Live(builder: (context, s) => WalletBar(size: tight ? 16 : 19, height: h))),
                  ]),
                );
              }
              return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const ValowishChip(name: false),
                  Expanded(child: Transform.translate(offset: Offset(lean, 0), child: const ProfileChip(fill: true))),
                ]),
                // The currencies fold away while you scroll down, like the dock.
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: dockHidden ? const SizedBox(width: double.infinity) : Padding(padding: EdgeInsets.only(top: 3, right: -lean), child: Live(builder: (context, s) => const WalletBar(size: 16, wide: true, height: 30))),
                ),
              ]);
            }),
          ),
          const SizedBox(width: 8),
          // 43.0: what is new, your Riot chats and Settings, drawn alike.
          const TopActions(),
        ]),
      ),
    );
    final header = Column(mainAxisSize: MainAxisSize.min, children: [
      headerBar,
      const AppBanner(),
      // Without a VALOWISH account, everything lives only on this device: say so plainly.
      Live(builder: (context, s) => s.cloudAvailable && s.cloud.user == null && !accountNoteHidden
          ? Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Material(
                color: const VColor(0x22E6A817),
                shape: cutShape(cut: 8, side: const BorderSide(color: VColors.amber)),
                child: InkWell(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen())),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    child: Row(children: [
                      const Icon(Icons.cloud_off_outlined, color: VColors.amber, size: 20),
                      const SizedBox(width: 10),
                      Expanded(child: Text('Your lists are only on this device. Create a free VALOWISH account to keep them on every device.',
                          style: VText.b(12, color: VColors.text))),
                      IconButton(tooltip: 'Hide this note', icon: const Icon(Icons.close, size: 18), onPressed: _hideAccountNote),
                    ]),
                  ),
                ),
              ),
            )
          : const SizedBox.shrink()),
    ]);
    final pages = Column(children: [
      Live(builder: (context, s) {
        final u = s.updater;
        if (u.popupWanted) {
          u.popupShown = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) showUpdatePopup(context);
          });
        }
        if (!u.bannerVisible) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Panel(
            accent: VColors.red,
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Update available', style: VText.m(10, color: VColors.red)),
                Text(u.latestName.toUpperCase(), style: VText.d(17, weight: FontWeight.w800)),
              ])),
              TextButton(onPressed: () => showUpdatePopup(context), child: const Text('Update')),
              TextButton(onPressed: u.dismiss, child: Text('Later', style: VText.d(14, color: VColors.muted, weight: FontWeight.w700))),
            ]),
          ),
        );
      }),
      Expanded(
        child: NotificationListener<UserScrollNotification>(
          // The dock hides while you scroll down and comes back when you scroll up.
          onNotification: (n) {
            if (n.metrics.axis != Axis.vertical || !StorePrefs.instance.on('tabs.hide')) return false;
            final hide = n.direction == ScrollDirection.reverse ? true : n.direction == ScrollDirection.forward ? false : dockHidden;
            if (hide != dockHidden) setState(() => dockHidden = hide);
            return false;
          },
          // Pages you aren't looking at stay alive but stop animating.
          child: IndexedStack(index: index, children: [
            for (final (i, p) in _pages.indexed)
              TickerMode(
                enabled: i == index,
                // Pull down on any page to reload what it shows (Live and the Battle Pass have their own).
                child: i == 1 || i == 2
                    ? p
                    : RefreshIndicator(
                        color: VColors.red,
                        backgroundColor: VColors.panel,
                        notificationPredicate: (n) => n.metrics.axis == Axis.vertical && n.depth <= 3,
                        onRefresh: () => refreshEverything(context, page: i),
                        child: p,
                      ),
              ),
          ]),
        ),
      ),
    ]);
    if (wide) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: VBackground(
          child: Row(children: [
            if (specialDock) SfxTag('none', child: SpecialRail(tabs: _places(context, _dock(context)))) else _Rail(index: index, onTap: _go, tabs: _dock(context)),
            Expanded(child: Column(children: [
              header,
              Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1720), child: pages))),
            ])),
          ]),
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBody: true,
      body: VBackground(child: Column(children: [header, Expanded(child: pages)])),
      bottomNavigationBar: AnimatedSlide(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        offset: dockHidden ? const Offset(0, 1.4) : Offset.zero,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // The page's own tabs (and sub-tabs) as icon rows above the dock.
          ShellTabRows(page: _main[index].custom ?? _main[index].name),
          LayoutBuilder(builder: (context, box) {
            final tabs = _dock(context), all = _places(context, tabs);
            if (!specialDock || !SpecialDock.fits(box.maxWidth - 20, tabs.length)) return _Dock(index: index, onTap: _go, tabs: tabs);
            return SafeArea(
              top: false,
              child: Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 10), child: SfxTag('none', child: SpecialDock(tabs: all))),
            );
          }),
        ]),
      ),
    );
  }
}

/// One place the dock can go to.
class _MainTab {
  const _MainTab(this.page, this.name, this.icon, {this.glyph, this.tool, this.custom});
  final int page;
  final String name;
  final IconData icon;
  final VGlyph? glyph;
  final String? tool, custom;
  String get id => custom ?? tool ?? name.toLowerCase().replaceAll(' ', '');
}

/// Floating, icon-only dock. The active tab sits on a cut-corner red block.
class _Dock extends StatelessWidget {
  const _Dock({required this.index, required this.onTap, required this.tabs});
  final int index;
  final ValueChanged<int> onTap;
  final List<_MainTab> tabs;
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: cutShape(cut: 14, side: const BorderSide(color: VColors.lineHi)),
            color: const VColor(0xF20D1218),
            shadows: const [BoxShadow(color: VShadow(0xAA000000), blurRadius: 24, offset: Offset(0, 8))],
          ),
          child: SizedBox(
            height: 64,
            // 11.0: ten tabs: on narrow phones the dock scrolls sideways and keeps
            // the open tab in view.
            child: LayoutBuilder(builder: (context, box) {
              // 19.1: every tab fits on one line; icons shrink a little on narrow phones.
              if (box.maxWidth / tabs.length >= 34) {
                final per = box.maxWidth / tabs.length;
                return Row(children: [
                  for (var i = 0; i < tabs.length; i++)
                    Expanded(child: _DockItem(tab: tabs[i], active: tabs[i].page == index, onTap: () => onTap(tabs[i].page), room: per)),
                ]);
              }
              final key = GlobalKey();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final c = key.currentContext;
                if (c != null) Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 250));
              });
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(children: [
                  for (var i = 0; i < tabs.length; i++)
                    SizedBox(
                      key: tabs[i].page == index ? key : null,
                      width: 58,
                      child: _DockItem(tab: tabs[i], active: tabs[i].page == index, onTap: () => onTap(tabs[i].page)),
                    ),
                ]),
              );
            }),
          ),
        ),
      ),
    );
  }
}

/// 42.0: a main tab's own icon by its id ('store', 'Main:live'), as the dock
/// draws it; [icon] for the ones without a drawing of their own.
Widget mainTabIcon(String id, IconData icon, {double size = 20, required Color color, bool active = false}) {
  final own = id.startsWith('Main:') ? id.substring(5) : id;
  final t = _HomeShellState._fixed.where((t) => t.id == own).firstOrNull;
  return t == null ? Icon(icon, size: size, color: color) : _dockIcon(t, size, color, active);
}

/// 42.0: the dock (or with [rail] the sidebar) as [ids] would make it, for the
/// tab editor. [open]: the one that is lit. A tap tells which one.
class DockPreview extends StatelessWidget {
  const DockPreview({super.key, required this.ids, required this.open, required this.onTap, this.rail = false});
  final List<String> ids;
  final String open;
  final ValueChanged<String> onTap;
  final bool rail;

  @override
  Widget build(BuildContext context) {
    final fixed = {for (final t in _HomeShellState._fixed) t.id: t};
    final tabs = <_MainTab>[
      for (final (i, id) in ids.indexed)
        if (fixed[id] case final t?) t
        else if (TabLayout.info('main', id) case final t?) _MainTab(100 + i, t.label, t.icon, custom: id),
    ];
    if (tabs.isEmpty) return const SizedBox();
    final lit = tabs.where((t) => t.id == open).firstOrNull ?? tabs.first;
    void go(int page) => onTap(tabs.firstWhere((t) => t.page == page).id);
    List<DockEntry> places() => [
          for (final t in tabs)
            DockEntry(label: t.name, center: t.page == kValowishPage, active: t == lit, icon: (size, color) => SizedBox(width: size + 10, height: size + 8, child: Center(child: _dockIcon(t, size, color, t == lit))), onTap: () => go(t.page)),
        ];
    if (rail) return specialDock ? SpecialRail(tabs: places()) : _Rail(index: lit.page, onTap: go, tabs: tabs);
    return LayoutBuilder(builder: (context, box) => specialDock && SpecialDock.fits(box.maxWidth, tabs.length) ? SpecialDock(tabs: places()) : _Dock(index: lit.page, onTap: go, tabs: tabs));
  }
}

Widget _dockIcon(_MainTab tab, double size, Color color, bool active) => tab.page == kValowishPage
    ? AppMark(place: 'dock', size: size, color: color)
    : tab.glyph != null
        ? VIcon(tab.glyph!, size: size, active: active, color: color)
        : Icon(tab.icon, size: size, color: color);

class _DockItem extends StatelessWidget {
  const _DockItem({required this.tab, required this.active, required this.onTap, this.room = 60});
  final double room;
  final _MainTab tab;
  String get label => tab.name;
  final bool active;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    // 32.0: the dock plays its own sound when it's tapped. Working it out from
    // where the finger was missed taps on phones.
    void tap() {
      UiSfx.instance.play('dock');
      onTap();
    }

    final names = TabLayout.flag('tabs.labels');
    return SfxTag('none', child: Semantics(
      button: true,
      selected: active,
      label: label,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: tap,
          // 33.0: hold a tab to arrange them all.
          onLongPress: () => openTabEditor(context),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: math.min(active ? 54 : 44, room - 4),
              height: names ? 34 : 42,
              decoration: ShapeDecoration(
                shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(topRight: Radius.circular(10), bottomLeft: Radius.circular(10))),
                color: active ? VColors.red : Colors.transparent,
                shadows: active ? [BoxShadow(color: VColors.red.withValues(alpha: 0.45), blurRadius: 16)] : const [],
              ),
              child: _Counted(tab.page, active: active, child: Center(
                child: _dockIcon(tab, math.min(24, room * 0.52), active ? Colors.white : VColors.muted, active),
              )),
            ),
            if (names)
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 3, 2, 0),
                child: Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.fade, softWrap: false, style: VText.d(math.min(10, room / 5), weight: FontWeight.w700, spacing: 0.3, color: active ? VColors.text : VColors.muted)),
              ),
          ]),
        ),
      ),
    ));
  }
}

/// What's new on the Riot tab (chats, requests) and the VALOWISH tab
/// (notifications), on their icons.
class _Counted extends StatelessWidget {
  const _Counted(this.page, {required this.active, required this.child});
  final int page;
  final bool active;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (page != 6 && page != kValowishPage) return child;
    return ListenableBuilder(
      listenable: page == 6 ? RiotChat.instance : Listenable.merge([Notices.instance, VwFriends.instance]),
      builder: (context, _) {
        final n = page == 6 ? riotWaiting() : Notices.instance.unread();
        return Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [child, if (n > 0) Positioned(right: -3, top: -4, child: CountMark(n, onRed: active))]);
      },
    );
  }
}

/// 43.0: the right end of the top bar: notifications, Riot chats, Settings.
class TopActions extends StatelessWidget {
  const TopActions({super.key});
  @override
  Widget build(BuildContext context) {
    final small = MediaQuery.sizeOf(context).width < 420, h = small ? 38.0 : 46.0;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      ListenableBuilder(
        listenable: Listenable.merge([Notices.instance, VwFriends.instance]),
        builder: (context, _) {
          final n = Notices.instance.unread();
          return _TopAction('Notifications', n > 0 ? Icons.notifications_active : Icons.notifications_none, size: h, count: n, onTap: () => openNotices(context));
        },
      ),
      SizedBox(width: small ? 5 : 7),
      ListenableBuilder(
        listenable: RiotChat.instance,
        builder: (context, _) => _TopAction('Riot messages', Icons.forum_outlined, size: h, count: RiotChat.instance.unreadTotal, onTap: () {
          Navigator.of(context).popUntil((r) => r.isFirst);
          riotTabGo.value = 'inbox';
          shellGo.value = 6;
        }),
      ),
      SizedBox(width: small ? 5 : 7),
      _TopAction('Settings', null, size: h, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()))),
    ]);
  }
}

class _TopAction extends StatelessWidget {
  const _TopAction(this.label, this.icon, {required this.size, required this.onTap, this.count = 0});
  final String label;

  /// null: the gear VALOWISH draws itself.
  final IconData? icon;
  final double size;
  final int count;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: Stack(clipBehavior: Clip.none, children: [
          Material(
            color: count > 0 ? VColors.red.withValues(alpha: 0.18) : VColors.panel2,
            shape: cutShape(cut: size * 0.2, side: BorderSide(color: count > 0 ? VColors.red : VColors.lineHi, width: 1.2)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                width: size,
                height: size,
                child: Center(child: icon == null ? VIcon(VGlyph.settings, size: size * 0.48, color: VColors.text) : Icon(icon, size: size * 0.5, color: count > 0 ? VColors.red : VColors.text)),
              ),
            ),
          ),
          if (count > 0) Positioned(right: -4, top: -4, child: IgnorePointer(child: CountMark(count))),
        ]),
      );
}

/// Desktop: the same icons down the left edge.
class _Rail extends StatelessWidget {
  const _Rail({required this.index, required this.onTap, required this.tabs});
  final int index;
  final ValueChanged<int> onTap;
  final List<_MainTab> tabs;
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 84,
      decoration: const BoxDecoration(color: VColor(0xF20B1015), border: Border(right: BorderSide(color: VColors.line))),
      child: SafeArea(
        right: false,
        child: Column(children: [
          const SizedBox(height: 18),
          Expanded(
            child: SingleChildScrollView(
              child: Column(children: [
                for (var i = 0; i < tabs.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: SizedBox(height: 54, child: _DockItem(tab: tabs[i], active: tabs[i].page == index, onTap: () => onTap(tabs[i].page))),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The update popup: what's new, and one tap to update. Android downloads the
/// APK inside VALOWISH and opens the installer; computers download the
/// installer; iPhone opens the release page.
Future<void> showUpdatePopup(BuildContext context) async {
  final u = AppScope.of(context).updater;
  final android = !kIsWeb && Platform.isAndroid;
  if (u.popupOpen) return;
  u.popupOpen = true;
  try {
    await _updateDialog(context, u, android);
  } finally {
    u.popupOpen = false;
    u.popupShown = true;
  }
}

Future<void> _updateDialog(BuildContext context, Updater u, bool android) => showUpdateWindow(context, u, android);
