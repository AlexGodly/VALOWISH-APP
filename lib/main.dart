import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'src/data/app_data.dart';
import 'src/data/catalog.dart';
import 'src/data/cloud.dart';
import 'src/data/game_content.dart';
import 'src/data/prices.dart';
import 'src/data/store_prefs.dart';
import 'src/platform/alerts.dart';
import 'src/platform/crash_log.dart';
import 'src/platform/media_cache.dart';
import 'src/platform/notifications.dart';
import 'src/platform/store_check.dart';
import 'src/platform/updater.dart';
import 'src/riot/riot_accounts.dart';
import 'src/riot/riot_web_auth.dart';
import 'src/ui/home_shell.dart';
import 'src/ui/theme.dart';
import 'src/ui/widgets.dart';
import 'src/ui/wordmark.dart';

/// Loading progress for the splash screen: 0–1 and what's happening.
final ValueNotifier<(double, String)> _boot = ValueNotifier((0, 'Starting'));

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The splash shows at once; the app opens only when everything is ready,
  // and the splash stays long enough to be seen (about 3 seconds).
  final shown = Stopwatch()..start();
  runApp(const SplashApp());
  void step(double v, String what) => _boot.value = (v, what);
  CrashLog.instance.install();
  await CrashLog.instance.init();
  // Decoded artwork stays in memory; keep that bounded on phones with little RAM.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 60 << 20;
  step(0.08, 'Loading your lists');
  final data = AppData();
  await data.load();
  step(0.14, 'Your lists ready · ${data.wishlist.length} wishlisted, ${data.owned.length} owned');
  step(0.18, 'Loading prices');
  await PriceBook.instance.load();
  await StorePrefs.instance.load();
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
  final riot = RiotAccounts();
  AppData.extraOwned = () => riot.ownedExtras;
  if (riotWebViewSupported) riot.webReauth = webReauth;
  await riot.load();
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
  try {
    await AppNotifications.instance.init().timeout(const Duration(seconds: 5));
  } catch (_) {}
  await AccountAlerts.instance.load();
  AccountAlerts.instance.markOpened();
  step(0.95, 'Notifications and alerts ready');
  // The bar finishes its run, then the app opens.
  final wait = 2600 - shown.elapsedMilliseconds;
  if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
  step(1, 'Ready');
  await Future<void>.delayed(const Duration(milliseconds: 750));
  runApp(ValowishApp(data: data, catalog: catalog, cloud: cloud, cloudAvailable: cloudAvailable, riot: riot, updater: updater, content: content));
  updater.startup();
  MediaCache.instance.refreshStats();
  // Automatic store check after each daily reset (and in the background on Android).
  StoreCheckTimer(data, catalog, riot).start();
  setupBackgroundStoreCheck(on: riot.accounts.isNotEmpty && riot.autoLoad);
  PriceBook.instance.refreshShared();
  // Your real store, if a Riot account is signed in and its login is still valid.
  await riot.renewActive();
  final a = riot.active;
  if (data.isRiotProfile && a != null && a.puuid == data.profileId && !a.needsSignIn && riot.autoLoad) await riot.loadStore(data, catalog);
}

/// The loading screen, VALORANT style: the mark cuts in, the wordmark is
/// scanned in letter by letter, "ALEX GODLY" opens up, and an angular progress
/// bar fills with a bright head while what's loading shows underneath.
class SplashApp extends StatelessWidget {
  const SplashApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: const _Splash());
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

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((now) {
      final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.1);
      _last = now;
      final real = _boot.value.$1;
      final end = _kStages.firstWhere((x) => x.$2 > real + 1e-6, orElse: () => (_kStages.last.$1, 1.0)).$2;
      // Fast toward what's really done, slow inside the stage still running.
      final cap = real >= 1 ? 1.0 : real + (end - real) * 0.85;
      final speed = shown < real ? 5.0 : 0.6;
      final next = shown + (cap - shown) * (1 - math.exp(-speed * dt));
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
          final v = _boot.value;
          final done = shown >= 0.999;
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
                        child: Image.asset('assets/branding/valowish-mark-256.png', height: 104, filterQuality: FilterQuality.medium),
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
                              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(a), child: c)),
                              child: Text(v.$2.toUpperCase(), key: ValueKey(v.$2), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(10, color: done ? VColors.green : VColors.text)),
                            ),
                          ),
                          Text('${(shown * 100).floor().toString().padLeft(3, '0')}%', style: VText.d(22, color: done ? VColors.green : VColors.red, weight: FontWeight.w900)),
                        ]),
                        const SizedBox(height: 6),
                        SizedBox(height: 12, child: CustomPaint(painter: _Bar(shown, loop.value, done: done))),
                        const SizedBox(height: 14),
                        // Every stage: done, working on it, or waiting.
                        for (final (i, st) in _kStages.indexed)
                          Builder(builder: (context) {
                            final start = i == 0 ? 0.0 : _kStages[i - 1].$2;
                            final finished = v.$1 >= st.$2 - 1e-6;
                            final running = !finished && v.$1 >= start - 1e-6;
                            final color = finished ? VColors.green : running ? VColors.text : VColors.dim;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Row(children: [
                                SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: finished
                                      ? const Icon(Icons.check, size: 13, color: VColors.green)
                                      : running
                                          ? const CircularProgressIndicator(strokeWidth: 1.6, color: VColors.red)
                                          : const Icon(Icons.circle_outlined, size: 9, color: VColors.dim),
                                ),
                                const SizedBox(width: 8),
                                Expanded(child: Text(st.$1, style: VText.m(9, color: color, spacing: 2))),
                                if (running) Text('${((shown - start) / (st.$2 - start) * 100).clamp(0, 99).floor()}%', style: VText.m(9, color: VColors.muted)),
                              ]),
                            );
                          }),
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

/// Angular progress bar: cut ends, tick marks, a glowing head and a shimmer.
class _Bar extends CustomPainter {
  _Bar(this.v, this.loop, {this.done = false});
  final double v, loop;
  final bool done;
  @override
  void paint(Canvas canvas, Size size) {
    const cut = 6.0;
    Path shape(double w) => Path()
      ..moveTo(cut, 0)
      ..lineTo(w, 0)
      ..lineTo(w - cut, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(shape(size.width), Paint()..color = VColors.panel2);
    canvas.drawPath(shape(size.width), Paint()..color = VColors.line..style = PaintingStyle.stroke..strokeWidth = 1);
    final w = (size.width * v).clamp(0.0, size.width);
    if (w > cut) {
      final fill = shape(w);
      canvas.drawPath(fill, Paint()..shader = LinearGradient(colors: done ? const [Color(0xFF1F8F5B), VColors.green] : const [Color(0xFFB8303D), VColors.red]).createShader(Offset.zero & size));
      canvas.save();
      canvas.clipPath(fill);
      final sx = -60 + (w + 120) * loop;
      canvas.drawRect(Rect.fromLTWH(sx, 0, 60, size.height), Paint()..shader = LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.35), Colors.white.withValues(alpha: 0)]).createShader(Rect.fromLTWH(sx, 0, 60, size.height)));
      canvas.restore();
      canvas.drawRect(Rect.fromLTWH(w - cut - 2, -3, 3, size.height + 6), Paint()..color = Colors.white..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
    }
    final tick = Paint()..color = VColors.bg.withValues(alpha: 0.6)..strokeWidth = 1;
    for (var i = 1; i < 20; i++) {
      final x = size.width * i / 20;
      canvas.drawLine(Offset(x, 2), Offset(x - 3, size.height - 2), tick);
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
      child: MaterialApp(
        title: 'VALOWISH',
        navigatorKey: appNavigatorKey,
        navigatorObservers: [CrashRouteObserver()],
        scaffoldMessengerKey: appMessengerKey,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const HomeShell(),
      ),
    );
  }
}
