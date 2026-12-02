import 'package:flutter/material.dart';

import 'src/data/app_data.dart';
import 'src/data/catalog.dart';
import 'src/data/cloud.dart';
import 'src/data/game_content.dart';
import 'src/platform/notifications.dart';
import 'src/platform/updater.dart';
import 'src/riot/riot_accounts.dart';
import 'src/ui/home_shell.dart';
import 'src/ui/theme.dart';
import 'src/ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final data = AppData();
  await data.load();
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
  await riot.load();
  final updater = Updater();
  final content = GameContent();
  runApp(ValowishApp(data: data, catalog: catalog, cloud: cloud, cloudAvailable: cloudAvailable, riot: riot, updater: updater, content: content));
  await AppNotifications.instance.init();
  updater.startup();
  await catalog.ensure('skins');
  // Your real store, if a Riot account is signed in and its login is still valid.
  final a = riot.active;
  if (a != null && !a.expired && riot.autoLoad) await riot.loadStore(data, catalog);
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
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const HomeShell(),
      ),
    );
  }
}
