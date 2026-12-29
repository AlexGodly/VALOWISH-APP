import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart' show SharedPreferences;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show BrowserContextMenu;
import 'src/data/live_link.dart';
import 'src/data/tab_layout.dart' show TabLayout, TabScope;
import 'src/riot/riot_client.dart' show RiotClient;
import 'src/riot/riot_link.dart' show RiotLinkHttp;
import 'src/riot/riot_link_setup.dart' show setupRiotLink;
import 'src/platform/icon_apply.dart' show IconApply;
import 'src/ui/app_icon.dart' show AppMark;
import 'src/ui/look.dart' show Look;
import 'src/ui/look_settings.dart' show LookGate;
import 'src/ui/ui_sfx.dart';
import 'src/platform/background_service.dart';
import 'src/platform/discord_rpc.dart';
import 'src/platform/discord_handoff.dart';
import 'src/platform/discord_mobile.dart';
import 'src/riot/riot_profile.dart' show ProfileApi;
import 'src/riot/riot_client.dart' show riotLocalHint;
import 'src/data/json_util.dart';
import 'src/data/perf.dart';
import 'src/data/shop_history.dart';
import 'src/data/live_board.dart';
import 'src/platform/chat_watch.dart';
import 'src/platform/desktop_tray.dart';
import 'src/platform/app_window.dart';
import 'src/ui/window_bar.dart';
import 'package:flutter/scheduler.dart';

import 'src/data/app_data.dart';
import 'src/data/card_book.dart' show CardBook;
import 'src/data/bundle_book.dart';
import 'src/data/queues.dart';
import 'src/data/riot_live.dart';
import 'src/data/catalog.dart';
import 'src/data/tcg_book.dart' show TcgBook;
import 'src/data/cloud.dart';
import 'src/data/game_content.dart';
import 'src/data/pass_book.dart';
import 'src/data/prices.dart';
import 'src/data/store_prefs.dart';
import 'src/data/big_store.dart';
import 'src/ui/ui_scale.dart';
import 'src/platform/alerts.dart';
import 'src/platform/crash_log.dart';
import 'src/platform/media_cache.dart';
import 'src/platform/notifications.dart';
import 'src/platform/store_check.dart';
import 'src/platform/updater.dart';
import 'src/riot/riot_accounts.dart';
import 'src/riot/riot_web_auth.dart';
import 'src/ui/backup_screen.dart' show autoBackup;
import 'src/ui/home_shell.dart';
import 'src/ui/settings_screen.dart' show SettingsSection;
import 'src/ui/splash_lines.dart';
import 'src/ui/theme.dart';
import 'src/ui/widgets.dart';
import 'src/ui/wordmark.dart';
import 'src/ui/minigames_v30.dart' show ValSfx;
import 'src/ui/pack_sfx.dart' show initSounds;

/// Loading progress for the splash screen: 0–1 and what's happening.
final ValueNotifier<(double, String)> _boot = ValueNotifier((0, 'Starting'));

/// How long the loading screen runs this time: a random 4 to 15 seconds.
/// How long the bar runs: 4–15 s by default, 1.2–2 s accelerated, none for instant.
int _bootMs = 4000 + math.Random().nextInt(11001);

/// The bar's pace for this run: random stretches of fast and slow loading
/// (made once per launch), so it feels like it's really loading.
final List<(double, double)> _pace = () {
  final r = math.Random();
  final n = 7 + r.nextInt(5);
  final times = [for (var i = 0; i < n; i++) 0.4 + r.nextDouble()];
  final gains = [for (var i = 0; i < n; i++) r.nextDouble() < 0.25 ? 0.15 + r.nextDouble() * 0.3 : 0.6 + r.nextDouble() * 1.4];
  final tt = times.fold<double>(0, (a, b) => a + b), gg = gains.fold<double>(0, (a, b) => a + b);
  var t = 0.0, g = 0.0;
  final out = <(double, double)>[(0, 0)];
  for (var i = 0; i < n; i++) {
    t += times[i] / tt;
    g += gains[i] / gg;
    out.add((t, g));
  }
  return out;
}();

/// Where the bar should be after [ms] of [_bootMs], following [_pace].
double _paced(int ms) {
  final x = (ms / _bootMs).clamp(0.0, 1.0);
  for (var i = 1; i < _pace.length; i++) {
    final a = _pace[i - 1], b = _pace[i];
    if (x <= b.$1) {
      final f = (x - a.$1) / (b.$1 - a.$1);
      final e = f < 0.5 ? 2 * f * f : 1 - math.pow(-2 * f + 2, 2) / 2;
      return a.$2 + (b.$2 - a.$2) * e;
    }
  }
  return 1;
}

/// Set by the splash once the bar has reached 100%.
bool _barFull = false;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 9.0: the Android background service talks to the app through this port.
  BackgroundService.initPort();
  // The splash shows at once; the app opens only when everything is ready,
  // and the splash stays long enough to be seen (a random 4 to 15 seconds).
  final shown = Stopwatch()..start();
  // Settings → Interface → Loading screen: default, accelerated or instant.
  await StorePrefs.instance.load();
  TabLayout.upgradeSaved();
  // 35.0: big saved data has its own files (see big_store.dart).
  await BigStore.instance.load();
  // 4.0.1: peak rank shows by default in Live for everyone (once).
  if (!StorePrefs.instance.on('live.peakRank401')) {
    await StorePrefs.instance.put('live.peakRank', true);
    await StorePrefs.instance.put('live.peakRank401', true);
  }
  // 28.4.1: start-up music off for everyone (once); they can turn it back on.
  if (!StorePrefs.instance.on('sound.splashOff2841')) {
    await StorePrefs.instance.put('sound.splash', false);
    await StorePrefs.instance.put('sound.splashOff2841', true);
  }
  // 34.0: Minigames on for everyone, once. Turning them off again sticks.
  if (!StorePrefs.instance.on('minigames.on34')) {
    await StorePrefs.instance.put('minigames.enabled', true);
    await StorePrefs.instance.put('minigames.on34', true);
  }
  await initSounds();
  // 33.0: your theme, from the loading screen on.
  Look.use(StorePrefs.instance.get<String>('look.theme'));
  unawaited(SettingsSection.preload());
  unawaited(ValSfx.init());
  // 34.0: VALOWISH's own title bar, before the first picture.
  await AppWindow.instance.init();
  // 41.0: the picked icon on the window, shortcuts, the phone and the browser tab.
  IconApply.start();
  AppWindow.say = showAppToast;
  final launch = StorePrefs.instance.get<String>('launch.loading');
  if (launch == 'fast') _bootMs = 1200 + math.Random().nextInt(801);
  if (launch == 'instant') _bootMs = 0;
  if (launch != 'instant') unawaited(SplashMusic.start());
  if (kIsWeb) BrowserContextMenu.disableContextMenu();
  runApp(launch == 'instant' ? const _Blank() : const SplashApp());
  WidgetsBinding.instance.addPostFrameCallback((_) => Timer(const Duration(milliseconds: 300), AppWindow.instance.restore));
  void step(double v, String what) => _boot.value = (v, what);
  CrashLog.instance.install();
  await CrashLog.instance.init();
  // Decoded artwork stays in memory; keep that bounded on phones with little RAM.
  // 13.1.2: the Windows app can use the Riot Client's session for game settings.
  if (!kIsWeb && Platform.isWindows) riotLocalHint = true;
  // 16.0: sized by the performance mode (Settings › Performance).
  applyPerf();
  StorePrefs.instance.addListener(applyPerf);
  step(0.08, 'Loading your lists');
  final data = AppData();
  await data.load();
  // 9.0 web app: Store History shows each Riot profile's synced store days.
  ShopHistory.webSource = (puuid) => [for (final x in asList(asMap(asMap(data.root['riotLive'])[puuid])['calendar'])) if (x is Map) x];
  if (!kIsWeb) {
    unawaited(autoBackup(data.root));
    // 11.2: also while VALOWISH stays open (daily, weekly, monthly).
    Timer.periodic(const Duration(hours: 1), (_) => unawaited(autoBackup(data.root, launch: false)));
  }
  step(0.14, 'Your lists ready · ${data.wishlist.length} wishlisted, ${data.owned.length} owned');
  step(0.18, 'Loading prices');
  await PriceBook.instance.load();
  await MediaCache.instance.init();
  final catalog = Catalog();
  step(0.24, 'Prices ready');
  step(0.28, 'Connecting to your VALOWISH account');
  var cloudAvailable = true;
  try {
    await CloudSync.init().timeout(const Duration(seconds: 10));
  } catch (e) {
    debugPrint('Cloud unavailable: $e');
    cloudAvailable = false;
  }
  final cloud = CloudSync(data);
  if (cloudAvailable) cloud.attach();
  step(0.36, cloudAvailable ? 'VALOWISH account connected' : 'Offline: your data stays on this device');
  step(0.4, 'Loading Riot accounts');
  // 33.0: the website reads Riot through your own phone or computer.
  final riot = RiotAccounts(client: kIsWeb ? RiotClient(client: RiotLinkHttp()) : null);
  AppData.extraOwned = () => riot.ownedExtras;
  if (riotWebViewSupported) riot.webReauth = webReauth;
  await riot.load();
  // Purchases seen on your Riot accounts are saved with each Riot profile (synced).
  final seenCounts = <String, int>{};
  void importSeen() {
    for (final a in riot.accounts) {
      final l = riot.detectedFor(a.puuid);
      if (seenCounts[a.puuid] == l.length) continue;
      seenCounts[a.puuid] = l.length;
      data.importRiotPurchases(a.puuid, l, (id) => catalog.item(id).name);
      // 18.0.2: purchases in the game pay WishCoins.
      try {
        CardBook(data).payGamePurchases(l);
      } catch (_) {}
    }
  }
  riot.addListener(importSeen);
  importSeen();
  // Every Riot account signed in on this device has its own profile; the active profile picks the account.
  for (final a in riot.accounts) {
    data.ensureRiotProfile(a.puuid, a.riotId, a.region, device: deviceKind());
  }
  if (data.isRiotProfile && riot.accounts.any((a) => a.puuid == data.profileId)) await riot.switchTo(data.profileId);
  step(0.5, riot.accounts.isEmpty ? 'No Riot account yet' : '${riot.accounts.length} Riot account${riot.accounts.length == 1 ? '' : 's'} ready');
  step(0.55, 'Loading the skin catalog');
  try {
    await catalog.ensure('skins').timeout(const Duration(seconds: 25));
  } catch (_) {}
  step(0.75, 'Skin catalog ready · ${catalog.kind('skins').length} skins');
  step(0.8, 'Loading game data');
  final updater = Updater();
  final content = GameContent();
  // 42.0: your devices tell each other when one of them saved.
  if (cloudAvailable) LiveLink(cloud).attach();
  // Your profile link's live Riot part (store, wallet, pass, missions…), kept current in place.
  final liveWriter = RiotLiveWriter(data, catalog, riot, content);
  // 42.0: on the website too, so what it reads through your device is on your profile.
  riot.addListener(liveWriter.update);
  try {
    await AppNotifications.instance.init().timeout(const Duration(seconds: 5));
  } catch (_) {}
  await AccountAlerts.instance.load();
  AccountAlerts.instance.markOpened();
  step(0.95, 'Notifications and alerts ready');
  // The bar finishes its run (4 to 15 seconds, random each launch), then the app opens.
  final wait = _bootMs - shown.elapsedMilliseconds;
  if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
  step(1, 'Ready');
  if (launch != 'instant') {
    for (var i = 0; i < 40 && !_barFull; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    await Future<void>.delayed(Duration(milliseconds: launch == 'fast' ? 250 : 800));
  }
  // 24.0: the list of card games (saved copy first, then the website's).
  TcgBook.instance.loadIndexOnce();
  unawaited(SplashMusic.stop());
  runApp(ValowishApp(data: data, catalog: catalog, cloud: cloud, cloudAvailable: cloudAvailable, riot: riot, updater: updater, content: content));
  updater.startup();
  MediaCache.instance.refreshStats();
  // 9.0: notifications from every Riot account (messages, friends online), and on
  // desktop closing the window keeps VALOWISH in the tray.
  unawaited(DesktopTray.instance.init());
  // The optional Overwolf add-on sends the live board to this PC (Windows).
  // 11.0: only when "Use the add-on" is on (off by default).
  void followAddon() {
    if (StorePrefs.instance.on('addon.use')) {
      unawaited(LiveBoard.instance.startLocal(() => liveCode(data)));
    } else {
      unawaited(LiveBoard.instance.stopLocal());
    }
  }
  StorePrefs.instance.addListener(followAddon);
  followAddon();
  unawaited(SocialNotifyPrefs.loadAlerts());
  // 10.0: Discord status on computers (through the Discord app).
  DiscordRpc.instance.rankOf = (puuid) async {
    final a = riot.active;
    if (a == null) return null;
    final r = await ProfileApi(riot.client).rankProfile(a, puuid: puuid, currentAct: await riot.currentActId(a));
    return (r.tier, r.rr);
  };
  unawaited(DiscordRpc.instance.start(riot, content));
  // 11.0.1: with VALOWISH on your PC and phone, the PC's Discord status wins.
  var handoffCode = '-';
  Future<void> handoff() async {
    final code = cloud.user == null ? '' : liveCode(data);
    if (code == handoffCode) return;
    handoffCode = code;
    await DiscordHandoff.saveCode(code);
    if (DiscordRpc.supported) unawaited(DiscordHandoff.instance.pc(() => DiscordRpc.instance.showing));
  }
  cloud.addListener(() => unawaited(handoff()));
  unawaited(handoff());
  // Phones: Discord's Social SDK. The app publishes the status unless Android's
  // background service does (then the service keeps it going while the app is closed).
  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
    // 11.0.2 (Android): the background service links; start it first if needed.
    DiscordMobile.instance.onLinkRequest = () async {
      await BackgroundService.discordLink();
      await SocialNotify.refresh(startService: BackgroundService.apply);
    };
    DiscordMobile.instance.onLinked = () {
      BackgroundService.discordChanged();
      // 11.0: on Android a linked Discord status keeps the background service on.
      unawaited(SocialNotify.refresh(startService: BackgroundService.apply));
    };
    SocialNotify.onModeChanged = (service) {
      if (service) {
        DiscordMobile.instance.stop();
        BackgroundService.discordChanged();
      } else {
        DiscordMobile.instance.start(riot, content);
      }
    };
  }
  // 10.0: this device's Riot accounts follow the account order synced from other devices.
  void followOrder() {
    final o = [for (final x in asList(data.root['riotOrder'])) '$x'];
    if (o.isNotEmpty) riot.applyOrder(o);
  }

  followOrder();
  data.addListener(followOrder);
  unawaited(SocialNotify.boot(riot, startService: BackgroundService.apply));
  // Automatic store check after each daily reset (and in the background on Android).
  StoreCheckTimer(data, catalog, riot).start();
  setupBackgroundStoreCheck(on: riot.accounts.isNotEmpty && riot.autoLoad);
  PriceBook.instance.refreshShared();
  // Shared bundle contents and prices, so every bundle card has its price.
  unawaited(BundleBook.instance.load());
  unawaited(Queues.instance.ensure());
  // 33.0: your Riot accounts on the website, through this device.
  if (cloudAvailable) {
    setupRiotLink(cloud, riot, accountsArrived: () async {
      for (final a in riot.accounts) {
        data.ensureRiotProfile(a.puuid, a.riotId, a.region, device: deviceKind());
      }
      // The first time, straight to your Riot account.
      final p = await SharedPreferences.getInstance();
      if (riot.accounts.isNotEmpty && data.profileId.isEmpty && p.getBool('riot.link.shown') != true) data.switchProfile(riot.accounts.first.puuid);
      if (riot.accounts.isNotEmpty) await p.setBool('riot.link.shown', true);
      if (data.isRiotProfile && riot.byId(data.profileId) != null && riot.activeId != data.profileId) await riot.switchTo(data.profileId);
    });
  }
  // Every battle pass and event pass, for labels, filters, Discover and Insights.
  unawaited(content.ensurePasses().then((_) => PassBook.instance.set(content.contracts, catalog, agents: content.agentNames)));
  // Your real store, if a Riot account is signed in and its login is still valid.
  await riot.renewActive();
  final a = riot.active;
  if (data.isRiotProfile && a != null && a.puuid == data.profileId && !a.needsSignIn && riot.autoLoad) await riot.loadStore(data, catalog);
}

/// The loading screen, VALORANT style: the mark cuts in, the wordmark is
/// scanned in letter by letter, "ALEX GODLY" opens up, and an angular progress
/// bar fills with a bright head while random lines from a match go by.
/// Instant mode: no loading screen, just the app's background until it opens.
class _Blank extends StatelessWidget {
  const _Blank();
  @override
  Widget build(BuildContext context) => const ColoredBox(color: VColors.bg);
}

class SplashApp extends StatelessWidget {
  const SplashApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), builder: (context, child) => WindowFrame(child: child ?? const SizedBox()), home: const _Splash());
  }
}

class _Splash extends StatefulWidget {
  const _Splash();
  @override
  State<_Splash> createState() => _SplashState();
}

/// The loading stages, in order, with where each one ends on the bar.
const _kStages = [
  ('YOUR LISTS', 0.14),
  ('PRICES', 0.24),
  ('VALOWISH ACCOUNT', 0.36),
  ('RIOT ACCOUNTS', 0.5),
  ('SKIN CATALOG', 0.75),
  ('GAME DATA', 0.95),
  ('READY', 1.0),
];

class _SplashState extends State<_Splash> with TickerProviderStateMixin {
  late final intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700))..forward();
  late final loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat();
  late final Ticker _ticker;
  /// What the bar shows: it chases the real progress, and while a stage is
  /// still working it keeps creeping toward that stage's end (never past it).
  double shown = 0;
  Duration _last = Duration.zero;
  final Stopwatch _clock = Stopwatch()..start();

  /// 38.0: random lines from a match instead of what is being loaded.
  late final SplashFeed feed = SplashFeed(_bootMs);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((now) {
      final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.1);
      _last = now;
      final real = _boot.value.$1;
      final end = _kStages.firstWhere((x) => x.$2 > real + 1e-6, orElse: () => (_kStages.last.$1, 1.0)).$2;
      // The run's pace, never past a stage that's still working, never 100% before everything is ready.
      final cap = real >= 1 ? 1.0 : math.min(0.99, real + (end - real) * 0.9);
      final target = real >= 1 ? 1.0 : math.min(cap, _paced(_clock.elapsedMilliseconds) * 0.99);
      var next = shown + (target - shown) * (1 - math.exp(-6 * dt));
      if (real >= 1 && next > 0.997) next = 1;
      if (next < shown) next = shown;
      if (next >= 1) _barFull = true;
      if ((next - shown).abs() > 1e-5) setState(() => shown = next.clamp(0.0, 1.0));
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    intro.dispose();
    loop.dispose();
    super.dispose();
  }

  double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: VColors.bg,
      body: AnimatedBuilder(
        animation: Listenable.merge([intro, loop, _boot]),
        builder: (context, _) {
          final t = intro.value;
          final mark = Curves.easeOutBack.transform(_seg(t, 0, 0.45));
          final word = Curves.easeOutCubic.transform(_seg(t, 0.3, 0.8));
          final name = Curves.easeOut.transform(_seg(t, 0.65, 1));
          final bar = _seg(t, 0.55, 0.85);
          final done = shown >= 1;
          final at = feed.index(_clock.elapsedMilliseconds), line = done ? feed.done : feed.lines[at];
          final pct = done ? 100 : math.min(99, (shown * 100).floor());
          return Stack(fit: StackFit.expand, children: [
            CustomPaint(painter: _SplashBg(loop.value, t)),
            Center(
              child: SizedBox(
                width: 320,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  // The mark: slices in from both sides, then a glow pulse.
                  Transform.scale(
                    scale: (1.35 - 0.35 * mark) * (done ? 1.04 : 1),
                    child: Opacity(
                      opacity: mark.clamp(0.0, 1.0),
                      child: ClipRect(
                        clipper: _Slice(_seg(t, 0, 0.35)),
                        child: const AppMark(place: 'start', size: 104),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  // The wordmark, scanned in with a red bar.
                  Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
                    ValowishWordmark(height: 34, reveal: word),
                    if (word > 0 && word < 1)
                      Positioned(
                        left: 34 * kWordmarkRatio * word - 2,
                        top: -4,
                        bottom: -4,
                        child: Container(width: 3, decoration: BoxDecoration(color: VColors.red, boxShadow: [BoxShadow(color: VColors.red.withValues(alpha: 0.8), blurRadius: 10)])),
                      ),
                  ]),
                  const SizedBox(height: 10),
                  Opacity(
                    opacity: name,
                    child: Text('ALEX GODLY', style: VText.m(12, color: VColors.muted, spacing: 1 + 3 * name)),
                  ),
                  const SizedBox(height: 34),
                  Opacity(
                    opacity: bar,
                    child: Transform.translate(
                      offset: Offset(0, 12 * (1 - bar)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 250),
                              layoutBuilder: (now, before) => Stack(alignment: Alignment.centerLeft, children: [...before, if (now != null) now]),
                              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(a), child: c)),
                              child: Text(line.toUpperCase(), key: ValueKey(line), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(10, color: done ? VColors.green : VColors.text)),
                            ),
                          ),
                          Text('${pct.toString().padLeft(3, '0')}%', style: VText.d(24, color: done ? VColors.green : VColors.red, weight: FontWeight.w900)),
                        ]),
                        const SizedBox(height: 8),
                        SizedBox(height: 26, child: CustomPaint(painter: _Bar(shown, loop.value, done: done, marks: [for (final st in _kStages.take(_kStages.length - 1)) st.$2]))),
                        const SizedBox(height: 14),
                        // What happened just before, fading out.
                        SizedBox(
                          height: 58,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            for (final (i, x) in [for (var k = done ? at : at - 1; k >= 0 && k > (done ? at : at - 1) - 3; k--) feed.lines[k]].indexed)
                              Padding(
                                key: ValueKey(x),
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Opacity(
                                  opacity: const [0.8, 0.45, 0.2][i],
                                  child: Row(children: [
                                    const Icon(Icons.check, size: 13, color: VColors.green),
                                    const SizedBox(width: 9),
                                    Expanded(child: Text(x, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, weight: FontWeight.w600, color: VColors.muted))),
                                  ]),
                                ),
                              ),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

/// Reveals the mark from the middle out.
class _Slice extends CustomClipper<Rect> {
  _Slice(this.v);
  final double v;
  @override
  Rect getClip(Size s) => Rect.fromCenter(center: s.center(Offset.zero), width: s.width * Curves.easeOut.transform(v), height: s.height);
  @override
  bool shouldReclip(_Slice old) => old.v != v;
}

/// Background: faint grid, a red diagonal slash sweeping across, corner marks.
class _SplashBg extends CustomPainter {
  _SplashBg(this.loop, this.intro);
  final double loop, intro;
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = VColors.line.withValues(alpha: 0.35)..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 48) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += 48) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    // Vignette.
    canvas.drawRect(Offset.zero & size, Paint()..shader = RadialGradient(colors: [Colors.transparent, VColors.bg.withValues(alpha: 0.95)], stops: const [0.3, 1]).createShader(Offset.zero & size));
    // Sweeping slash.
    final x = -size.width * 0.5 + (size.width * 2) * loop;
    final slash = Path()
      ..moveTo(x, 0)
      ..lineTo(x + 70, 0)
      ..lineTo(x + 70 - size.height * 0.35, size.height)
      ..lineTo(x - size.height * 0.35, size.height)
      ..close();
    canvas.drawPath(slash, Paint()..shader = LinearGradient(colors: [VColors.red.withValues(alpha: 0), VColors.red.withValues(alpha: 0.07), VColors.red.withValues(alpha: 0)]).createShader(slash.getBounds()));
    // HUD corners.
    final c = Paint()..color = VColors.red.withValues(alpha: 0.6 * intro)..strokeWidth = 2..style = PaintingStyle.stroke;
    const m = 24.0, l = 26.0;
    for (final (dx, dy) in const [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)]) {
      final ox = dx == 0 ? m : size.width - m, oy = dy == 0 ? m : size.height - m;
      final sx = dx == 0 ? 1.0 : -1.0, sy = dy == 0 ? 1.0 : -1.0;
      canvas.drawPath(Path()..moveTo(ox, oy + sy * l)..lineTo(ox, oy)..lineTo(ox + sx * l, oy), c);
    }
  }

  @override
  bool shouldRepaint(_SplashBg old) => old.loop != loop || old.intro != intro;
}

/// The VALORANT-style progress bar: a bracketed frame, skewed segments that
/// light up one by one, a glow under the filled part, a bright leading edge
/// with sparks, a scan line, and notches where each loading stage ends.
class _Bar extends CustomPainter {
  _Bar(this.v, this.loop, {this.done = false, this.marks = const []});
  final double v, loop;
  final bool done;
  final List<double> marks;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 7.0, h = 12.0, skew = 5.0, segs = 40, gap = 2.0;
    final main = done ? VColors.green : VColors.red;
    final deep = done ? const VColor(0xFF136B43) : const VColor(0xFF8E1F2A);
    final w = size.width;
    // Frame with corner brackets.
    final frame = Paint()..color = VColors.line..style = PaintingStyle.stroke..strokeWidth = 1;
    canvas.drawRect(Rect.fromLTWH(0, top - 3, w, h + 6), frame);
    final br = Paint()..color = main.withValues(alpha: 0.9)..strokeWidth = 2..style = PaintingStyle.stroke;
    const bl = 8.0;
    canvas.drawPath(Path()..moveTo(0, top - 3 + bl)..lineTo(0, top - 3)..lineTo(bl, top - 3), br);
    canvas.drawPath(Path()..moveTo(w - bl, top - 3)..lineTo(w, top - 3)..lineTo(w, top - 3 + bl), br);
    canvas.drawPath(Path()..moveTo(0, top + h + 3 - bl)..lineTo(0, top + h + 3)..lineTo(bl, top + h + 3), br);
    canvas.drawPath(Path()..moveTo(w - bl, top + h + 3)..lineTo(w, top + h + 3)..lineTo(w, top + h + 3 - bl), br);
    // Segments.
    final inner = w - 6;
    final segW = (inner - gap * (segs - 1)) / segs;
    final filled = v * segs;
    final fillW = inner * v;
    // Glow under the filled part.
    if (v > 0) {
      canvas.drawRect(Rect.fromLTWH(3, top, fillW, h), Paint()..color = main.withValues(alpha: 0.35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    }
    for (var i = 0; i < segs; i++) {
      final x = 3 + i * (segW + gap);
      final seg = Path()
        ..moveTo(x + skew, top)
        ..lineTo(x + segW + skew, top)
        ..lineTo(x + segW, top + h)
        ..lineTo(x, top + h)
        ..close();
      final f = (filled - i).clamp(0.0, 1.0);
      if (f <= 0) {
        canvas.drawPath(seg, Paint()..color = VColors.panel2);
        continue;
      }
      // Lit segments: brighter near the head, a light sweep runs through them.
      final nearHead = 1 - ((filled - i) / 6).clamp(0.0, 1.0);
      final sweep = (1 - ((i / segs - loop).abs() * 8).clamp(0.0, 1.0));
      final c = Color.lerp(deep, main, 0.55 + 0.45 * math.max(nearHead, sweep))!;
      canvas.drawPath(seg, Paint()..color = f < 1 ? Color.lerp(VColors.panel2, c, f)! : c);
      canvas.drawLine(Offset(x + skew, top + 1), Offset(x + segW + skew, top + 1), Paint()..color = VColors.white.withValues(alpha: 0.18 + 0.3 * sweep)..strokeWidth = 1);
    }
    // Stage notches.
    final notch = Paint()..color = VColors.muted.withValues(alpha: 0.8)..strokeWidth = 1.5;
    for (final m in marks) {
      final x = 3 + inner * m;
      canvas.drawLine(Offset(x, 0), Offset(x, top - 4), notch);
      canvas.drawLine(Offset(x, top + h + 4), Offset(x, size.height), notch);
    }
    // Leading edge: white-hot line, sparks.
    if (v > 0 && v < 1) {
      final x = 3 + fillW;
      canvas.drawRect(Rect.fromLTWH(x - 2, top - 4, 3, h + 8), Paint()..color = VColors.white..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
      canvas.drawRect(Rect.fromLTWH(x - 1, top - 4, 1.5, h + 8), Paint()..color = VColors.white);
      final spark = Paint()..color = main.withValues(alpha: 0.9);
      for (var k = 0; k < 4; k++) {
        final p = (loop * 3 + k / 4) % 1;
        canvas.drawCircle(Offset(x - 4 - p * 22, top + h / 2 + math.sin((p + k) * 9) * (h / 2 + 3) * p), 1.3 * (1 - p), spark);
      }
    }
    if (done) {
      canvas.drawRect(Rect.fromLTWH(0, top - 3, w, h + 6), Paint()..color = VColors.green.withValues(alpha: 0.25 * (1 - loop))..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    }
  }

  @override
  bool shouldRepaint(_Bar old) => old.v != v || old.loop != loop || old.done != done;
}

class ValowishApp extends StatelessWidget {
  const ValowishApp({super.key, required this.data, required this.catalog, required this.cloud, required this.cloudAvailable,
      required this.riot, required this.updater, required this.content});
  final AppData data;
  final Catalog catalog;
  final CloudSync cloud;
  final bool cloudAvailable;
  final RiotAccounts riot;
  final Updater updater;
  final GameContent content;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      data: data,
      catalog: catalog,
      cloud: cloud,
      cloudAvailable: cloudAvailable,
      riot: riot,
      updater: updater,
      content: content,
      child: LookGate(builder: (context) => ValueListenableBuilder<String>(valueListenable: perfModeNotifier, builder: (context, mode, _) => MaterialApp(
        title: 'VALOWISH',
        navigatorKey: appNavigatorKey,
        navigatorObservers: [CrashRouteObserver()],
        scaffoldMessengerKey: appMessengerKey,
        debugShowCheckedModeBanner: false,
        theme: _themeFor(mode),
        // Swipe lists with the mouse too (bundle contents, carousels…).
        scrollBehavior: const MaterialScrollBehavior().copyWith(dragDevices: PointerDeviceKind.values.toSet()),
        // Settings → Interface → GUI scale, like Minecraft's.
        builder: (context, child) {
          final c = WindowFrame(child: ClickSounds(child: UiScale(child: child ?? const SizedBox())));
          // 16.0 potato mode: no decorative animations.
          return mode == 'potato' ? MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: c) : c;
        },
        home: TabScope(child: const HomeShell()),
      ))),
    );
  }
}

final Map<String, ThemeData> _themes = {};

/// Potato mode: pages switch without sliding or fading.
ThemeData _themeFor(String mode) => _themes['${Look.now}|${mode == 'potato'}'] ??= mode == 'potato'
    ? buildTheme().copyWith(pageTransitionsTheme: PageTransitionsTheme(builders: {for (final p in TargetPlatform.values) p: const _NoTransition()}))
    : buildTheme();

class _NoTransition extends PageTransitionsBuilder {
  const _NoTransition();
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) => child;
}
