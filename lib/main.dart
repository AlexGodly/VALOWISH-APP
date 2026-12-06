import 'package:flutter/material.dart';

import 'src/data/app_data.dart';
import 'src/data/catalog.dart';
import 'src/data/cloud.dart';
import 'src/data/game_content.dart';
import 'src/data/prices.dart';
import 'src/data/store_prefs.dart';
import 'src/platform/crash_log.dart';
import 'src/platform/notifications.dart';
import 'src/platform/store_check.dart';
import 'src/platform/updater.dart';
import 'src/riot/riot_accounts.dart';
import 'src/riot/riot_web_auth.dart';
import 'src/ui/home_shell.dart';
import 'src/ui/theme.dart';
import 'src/ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  CrashLog.instance.install();
  await CrashLog.instance.init();
  // Decoded artwork stays in memory; keep that bounded on phones with little RAM.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 60 << 20;
  final data = AppData();
  await data.load();
  await PriceBook.instance.load();
  await StorePrefs.instance.load();
  final catalog = Catalog();
  var cloudAvailable = true;
  try {
    await CloudSync.init();
  } catch (e) {
    debugPrint('Cloud unavailable: $e');
    cloudAvailable = false;
  }
  final cloud = CloudSync(data);
  if (cloudAvailable) cloud.attach();
  final riot = RiotAccounts();
  AppData.extraOwned = () => riot.ownedExtras;
  if (riotWebViewSupported) riot.webReauth = webReauth;
  await riot.load();
  // Every Riot account signed in on this device has its own profile; the active profile picks the account.
  for (final a in riot.accounts) {
    data.ensureRiotProfile(a.puuid, a.riotId, a.region, device: deviceKind());
  }
  if (data.isRiotProfile && riot.accounts.any((a) => a.puuid == data.profileId)) await riot.switchTo(data.profileId);
  final updater = Updater();
  final content = GameContent();
  runApp(ValowishApp(data: data, catalog: catalog, cloud: cloud, cloudAvailable: cloudAvailable, riot: riot, updater: updater, content: content));
  await AppNotifications.instance.init();
  updater.startup();
  // Automatic store check after each daily reset (and in the background on Android).
  StoreCheckTimer(data, catalog, riot).start();
  setupBackgroundStoreCheck(on: riot.accounts.isNotEmpty && riot.autoLoad);
  await catalog.ensure('skins');
  PriceBook.instance.refreshShared();
  // Your real store, if a Riot account is signed in and its login is still valid.
  await riot.renewActive();
  final a = riot.active;
  if (data.isRiotProfile && a != null && a.puuid == data.profileId && !a.needsSignIn && riot.autoLoad) await riot.loadStore(data, catalog);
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
