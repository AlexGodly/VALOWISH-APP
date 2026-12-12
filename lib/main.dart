import 'package:flutter/material.dart';

import 'src/data/app_data.dart';
import 'src/data/catalog.dart';
import 'src/data/cloud.dart';
import 'src/data/game_content.dart';
import 'src/data/prices.dart';
import 'src/data/store_prefs.dart';
import 'src/platform/alerts.dart';
import 'src/platform/crash_log.dart';
import 'src/platform/notifications.dart';
import 'src/platform/store_check.dart';
import 'src/platform/updater.dart';
import 'src/riot/riot_accounts.dart';
import 'src/riot/riot_web_auth.dart';
import 'src/ui/home_shell.dart';
import 'src/ui/theme.dart';
import 'src/ui/widgets.dart';

/// Loading progress for the splash screen: 0–1 and what's happening.
final ValueNotifier<(double, String)> _boot = ValueNotifier((0, 'Starting'));

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The splash shows at once; the app opens only when everything is ready.
  runApp(const SplashApp());
  void step(double v, String what) => _boot.value = (v, what);
  CrashLog.instance.install();
  await CrashLog.instance.init();
  // Decoded artwork stays in memory; keep that bounded on phones with little RAM.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 60 << 20;
  step(0.08, 'Loading your lists');
  final data = AppData();
  await data.load();
  step(0.18, 'Loading prices');
  await PriceBook.instance.load();
  await StorePrefs.instance.load();
  final catalog = Catalog();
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
  step(0.55, 'Loading the skin catalog');
  try {
    await catalog.ensure('skins').timeout(const Duration(seconds: 25));
  } catch (_) {}
  step(0.8, 'Loading game data');
  final updater = Updater();
  final content = GameContent();
  try {
    await AppNotifications.instance.init().timeout(const Duration(seconds: 5));
  } catch (_) {}
  await AccountAlerts.instance.load();
  AccountAlerts.instance.markOpened();
  step(1, 'Ready');
  runApp(ValowishApp(data: data, catalog: catalog, cloud: cloud, cloudAvailable: cloudAvailable, riot: riot, updater: updater, content: content));
  updater.startup();
  // Automatic store check after each daily reset (and in the background on Android).
  StoreCheckTimer(data, catalog, riot).start();
  setupBackgroundStoreCheck(on: riot.accounts.isNotEmpty && riot.autoLoad);
  PriceBook.instance.refreshShared();
  // Your real store, if a Riot account is signed in and its login is still valid.
  await riot.renewActive();
  final a = riot.active;
  if (data.isRiotProfile && a != null && a.puuid == data.profileId && !a.needsSignIn && riot.autoLoad) await riot.loadStore(data, catalog);
}

/// The loading screen: the VALOWISH logo, "Alex Godly" under it, and a
/// progress bar until the whole app is ready.
class SplashApp extends StatelessWidget {
  const SplashApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: Scaffold(
        backgroundColor: VColors.bg,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: ValueListenableBuilder<(double, String)>(
              valueListenable: _boot,
              builder: (context, v, _) => Column(mainAxisSize: MainAxisSize.min, children: [
                Image.asset('assets/branding/valowish-mark-256.png', height: 96, filterQuality: FilterQuality.medium),
                const SizedBox(height: 16),
                Image.asset('assets/branding/valowish-wordmark.png', height: 34, filterQuality: FilterQuality.medium),
                const SizedBox(height: 8),
                Text('ALEX GODLY', style: VText.m(12, color: VColors.muted, spacing: 3)),
                const SizedBox(height: 36),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: v.$1),
                    duration: const Duration(milliseconds: 350),
                    builder: (context, x, _) => LinearProgressIndicator(value: x, minHeight: 5, color: VColors.red, backgroundColor: VColors.line),
                  ),
                ),
                const SizedBox(height: 10),
                Text('${v.$2.toUpperCase()} · ${(v.$1 * 100).round()}%', style: VText.m(10)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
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
