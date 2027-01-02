// Store display choices on this device: the strategy feature, the buying
// badges, and the Store Experience page (card reveal, prices and ownership,
// the share picture and wishlist hints). Revealed cards are remembered per
// account and store day, so they stay open until the store changes.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';


/// 21.0.2: the Overwolf add-on is paused ("currently in beta"): its settings
/// are off and locked, and VALOWISH doesn't listen for it.
bool get kAddonBeta => _addonBeta;
const _addonBeta = true;

class StorePrefs extends ChangeNotifier {
  StorePrefs._();
  static final StorePrefs instance = StorePrefs._();

  /// Strategy (presets, recommendations, buy/skip calls). Off = a plain store.
  bool strategy = false;
  /// The BUY NOW / SKIP / … badges on each offer.
  bool badges = false;

  bool get showBadges => strategy && badges;

  /// Every Store Experience switch and its default.
  static const Map<String, Object> defaults = {
    // 43.1: cards whose picture lies on its side, seen on this device.
    'cards.sideways': '',
    // 42.0: gear on a profile: 'game' (the in-game board) or 'cards'.
    'profile.gear': 'game',
    // The message on top of the app you closed.
    'banner.closed': '',
    // Card reveal: 'tap' (face down until tapped) or 'off' (already open).
    'reveal.daily': 'tap',
    'reveal.night': 'tap',
    'reveal.accessories': 'tap',
    'reveal.bundles': 'off',
    'reveal.same': false,
    'reveal.hideTier': false,
    'reveal.oneByOne': false,
    'reveal.effects': true,
    'reveal.sound': true,
    'reveal.tierSound': true,
    // 27.0: sounds for every tap, tabs, the dock, the account switcher and
    // the start-up music. All on by default (Settings › Sounds).
    'sound.click': true,
    'sound.tab': true,
    'sound.dock': true,
    'sound.switch': true,
    'sound.splash': false,
    // 28.4.1: the start-up music is turned off once for everyone.
    'sound.splashOff2841': false,
    'welcome.done': false,
    // 41.0: what each shop section had when you last looked, and the one-time
    // note about your profile's VALORANT tab.
    'shop.seen': '{}',
    'profile.note41': false,
    // 43.0: the top of a profile: 0 a strip, 1 as usual, 2 the whole picture.
    'profile.head': 1,
    // 41.0: the app's icon (Settings › App icon) and each place it is used.
    'icon.mark': 'insignia',
    'icon.color': 'coral',
    'icon.on.top': true,
    'icon.on.dock': true,
    'icon.on.start': true,
    'icon.on.window': true,
    'icon.on.shortcut': true,
    'icon.on.phone': true,
    'icon.on.discord': true,
    'icon.on.browser': true,
    // 41.0: Live's party in the new look (off: the old one).
    'live.party.new': true,
    // Live (4.0): turn off everything that acts in your game client (queue,
    // ready, privacy, invites, agent pick and lock, leaving). On by default.
    // 9.0: the VALOWISH profile is reached from Settings, not the switcher.
    'risky.off': true,
    // 11.0: the live board and its optional Overwolf add-on are all off until you
    // turn them on (Settings → Live board add-on): the add-on notice, using the
    // add-on, and the Board tab in a match.
    'addon.notice': false,
    'addon.use': false,
    'live.board': false,
    'live.autoDetect': true,
    // 9.0: show the real name, rank, profile and loadout of streamer-mode players.
    'live.reveal': true,
    'live.peakRank': true,
    'live.peakRank401': false,
    'lines.all': false,
    'platform.console': false,
    // Instalocker (5.0): pick and lock your agent the moment agent select starts.
    'insta.on': false,
    'insta.agent': '',
    'insta.maps': '{}',
    'insta.delay': 0,
    'insta.lock': true,
    'live.openGame': true,
    'live.score': true,
    'live.notify': true,
    // Night Market tab: only while a Night Market is open (default), or always
    // (then it shows the last one, waiting for the next).
    'night.alwaysTab': false,
    // Wallet order in the top bar (vp, rp, kc).
    'wallet.order': 'vp,rp,kc',
    // Prices and ownership.
    'own.marks': true,
    'own.chromas': true,
    'own.bundleExcl': true,
    'own.balance': true,
    'store.total': true,
    // Share picture.
    'img.ratio': '4:5',
    'img.wish': false,
    'img.rank': false,
    'img.price': true,
    'img.edition': true,
    'img.badge': false,
    'img.total': true,
    // Parts of the all-in-one picture.
    'img.sections': 'daily,night,accessories',
    // Wishlist and store history hints.
    'wish.highlight': true,
    'wish.daysWaited': true,
    'wish.lastSeen': true,
    'wish.askBought': false,
    // Community ratings.
    'rate.show': true,
    'rate.cards': true,
    'rate.others': true,
    // Per store: ratings on offers (off by default) and wished marks (on).
    'rate.daily': false,
    'rate.night': false,
    'rate.accessories': false,
    'wish.daily': true,
    'wish.night': true,
    'wish.accessories': true,
    // Ratings on share pictures.
    'img.rating': false,
    // Card look: theme colour ('tier', 'red', 'violet', 'gold', 'teal'),
    // flair ('standard', 'sparkle', 'none') and afterglow ('off', 'revealed', 'always').
    'card.theme': 'tier',
    'card.flair': 'standard',
    'card.afterglow': 'off',
    // First-time tip pointing at the reveal settings.
    'tip.reveal': true,
    // Demo videos: volume in percent (quiet by default) and mute.
    'video.volume': 35,
    'video.muted': false,
    // Interface size, like Minecraft's GUI scale: 'auto', '0.8', '0.9', '1.0', '1.1', '1.25'.
    'ui.scale': 'auto',
    // Launch loading screen: 'default', 'fast' (accelerated) or 'instant' (none).
    'launch.loading': 'default',
    // The performance mode: 'auto', 'potato' or 'nasa'.
    // 34.0: on for everyone; turned on once for players who had it off by default.
    'minigames.on34': false,
    'minigames.reveal': false,
    'prio.daily': false,
    'rank.cache': '',
    'admin.on': true,
    // 18.0.2: player market card size: 's', 'm' or 'l'.
    'market.size': 'm',
    // 32.0: My collection as one long 'scroll', in 'pages', or as a 'book'.
    'collection.view': 'scroll',
    // 33.0: the theme, your tabs (order and hidden ones), and the Riot link.
    'look.theme': 'valowish',
    'tabs.main': '', 'tabs.Store': '', 'tabs.Collection': '', 'tabs.Discover': '', 'tabs.Plan': '', 'tabs.Profile': '', 'tabs.Social': '', 'tabs.Riot': '', 'tabs.VALOWISH': '', 'tabs.Minigames': '', 'tabs.v36': false,
    'tabs.labels': false,
    // 34.0: main tabs you made (JSON), and whether hidden tabs stop completely.
    'tabs.custom': '',
    'tabs.off': false,
    // 40.0: the same for the tabs inside a page, and the slanted dock and sidebar.
    'tabs.offInner': false,
    'dock.special': true,
    // 34.0: full power mode's memory (GB, 0 = choose), Windows' graphics card,
    // the window and VALOWISH's own title bar.
    'perf.ram': 8,
    'perf.gpu': 'auto',
    'window.mode': 'windowed',
    'window.bar': true,
    'tabs.hide': true,
    // 45.0: the Wheel and Reel show what you won right away.
    'wheel.skip': false,
    'riotLink.on': true,
    // 27.3: the Cards to sell picker remembers its filters, and keeps one of
    // each card by default.
    'sell.kind': '',
    'sell.sort': 'rarity',
    'sell.dupes': false,
    'sell.keepOne': true,
    // 34.0: each picker (sell, give, gift, get) remembers its own.
    'sell.show': '', 'give.kind': '', 'give.sort': 'rarity', 'give.show': '', 'give.keepOne': true,
    'gift.kind': '', 'gift.sort': 'rarity', 'gift.show': '', 'gift.keepOne': true,
    'get.kind': '', 'get.sort': 'rarity', 'get.show': '',
    'collector.view': 'scroll',
    'perf.mode': 'auto',
    // 35.0: Minigames notifications: all, each kind, and on the phone or
    // computer itself while VALOWISH isn't in front.
    'notice.on': true, 'notice.system': true,
    'notice.trade': true, 'notice.gift': true, 'notice.sold': true, 'notice.code': true, 'notice.drop': true, 'notice.party': true, 'notice.friend': true,
  };

  final Map<String, Object> _v = {};
  final Map<String, Set<String>> _revealed = {};

  T get<T>(String key) => (_v[key] ?? defaults[key]) as T;
  bool on(String key) => (kAddonBeta && (key == 'addon.use' || key == 'addon.notice' || key == 'live.board')) ? false : get<bool>(key);

  /// How cards open in one store ('daily', 'night', 'accessories', 'bundles').
  bool revealFor(String store) => revealMode(store) != 'off';

  /// `tap`, `scratch` or `off` for one store.
  String revealMode(String store) => get<String>(on('reveal.same') ? 'reveal.daily' : 'reveal.$store');

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    // Since 3.7.0: strategy, badges and ratings on offers start off (only the
    // wished marks are on) — for new players and, once, for everyone else too.
    if (p.getBool('valowish_store_defaults_v370') != true) {
      await p.setBool('valowish_store_strategy', false);
      await p.setBool('valowish_store_badges', false);
      try {
        final j = Map<String, dynamic>.from(jsonDecode(p.getString('valowish_store_experience_v1') ?? '{}') as Map);
        for (final k in const ['daily', 'night', 'accessories']) {
          j['rate.$k'] = false;
          j['wish.$k'] = true;
        }
        await p.setString('valowish_store_experience_v1', jsonEncode(j));
      } catch (_) {}
      await p.setBool('valowish_store_defaults_v370', true);
    }
    strategy = p.getBool('valowish_store_strategy') ?? false;
    badges = p.getBool('valowish_store_badges') ?? false;
    try {
      final j = jsonDecode(p.getString('valowish_store_experience_v1') ?? '{}') as Map;
      for (final e in j.entries) {
        final d = defaults[e.key];
        if (d != null && e.value.runtimeType == d.runtimeType) _v['${e.key}'] = e.value as Object;
      }
      final r = jsonDecode(p.getString('valowish_store_revealed_v1') ?? '{}') as Map;
      for (final e in r.entries) {
        _revealed['${e.key}'] = {for (final x in (e.value as List? ?? const [])) '$x'};
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> set({bool? strategy, bool? badges}) async {
    if (strategy != null) this.strategy = strategy;
    if (badges != null) this.badges = badges;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setBool('valowish_store_strategy', this.strategy);
    await p.setBool('valowish_store_badges', this.badges);
  }

  Future<void> put(String key, Object value) async {
    if (!defaults.containsKey(key)) return;
    _v[key] = value;
    if (key == 'reveal.same' && value == true) {
      for (final k in const ['reveal.night', 'reveal.accessories', 'reveal.bundles']) {
        _v[k] = get<String>('reveal.daily');
      }
    }
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString('valowish_store_experience_v1', jsonEncode(_v));
  }

  Future<void> resetAll() async {
    _v.clear();
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.remove('valowish_store_experience_v1');
  }

  // ---------------------------------------------------------------- revealed cards

  /// [scope] is "<account>:<store>:<day or offer set>".
  bool isRevealed(String scope, String card) => _revealed[scope]?.contains(card) ?? false;
  int revealedCount(String scope) => _revealed[scope]?.length ?? 0;

  void reveal(String scope, Iterable<String> cards) {
    final s = _revealed.putIfAbsent(scope, () => {});
    final before = s.length;
    s.addAll(cards);
    if (s.length == before) return;
    notifyListeners();
    _saveRevealed();
  }

  /// Turns the cards face down again: one store, or every store when [prefix] is empty.
  void hideAgain([String prefix = '']) {
    _revealed.removeWhere((k, _) => k.startsWith(prefix));
    notifyListeners();
    _saveRevealed();
  }

  Future<void> _saveRevealed() async {
    // Keep only the newest 40 scopes; old store days don't matter.
    while (_revealed.length > 40) {
      _revealed.remove(_revealed.keys.first);
    }
    final p = await SharedPreferences.getInstance();
    await p.setString('valowish_store_revealed_v1', jsonEncode({for (final e in _revealed.entries) e.key: e.value.toList()}));
  }
}
