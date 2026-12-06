// Automatic store check: right after the daily reset VALOWISH reads your Riot
// store by itself, saves it to Shop History ("automatic") and tells you when a
// skin from your wishlist is in it (and in the Night Market).
//
//  * While VALOWISH is open (every platform): a timer at 00:01 UTC.
//  * Android, in the background: a periodic job (Workmanager) every few hours
//    that checks once per store day, even when the app is closed.
import 'dart:async';
import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../data/app_data.dart';
import '../data/catalog.dart';
import '../data/patch_notes.dart';
import '../data/prices.dart';
import '../data/shop_history.dart';
import '../riot/riot_accounts.dart';
import 'notifications.dart';

const _task = 'valowish-store-check';

bool get backgroundChecksSupported => !kIsWeb && Platform.isAndroid;

/// Wishlist hits in a loaded store → one notification each for the daily store and the Night Market.
Future<void> notifyWishlistHits(AppData data, Catalog catalog, RiotAccounts riot) async {
  final s = riot.store;
  final a = riot.active;
  if (s == null || a == null) return;
  final wanted = {...data.wishlist, ...data.priority};
  String names(Iterable<String> ids) => ids.map((i) => catalog.item(i).name).join(', ');
  final daily = [for (final o in s.daily) catalog.skinForLevel(o.itemId)].whereType<String>().where(wanted.contains).toList();
  final night = [for (final o in s.nightMarket) catalog.skinForLevel(o.itemId)].whereType<String>().where(wanted.contains).toList();
  final n = AppNotifications.instance;
  if (daily.isNotEmpty) {
    await n.show('wishlist', daily.length == 1 ? 'Wishlisted skin in your store!' : '${daily.length} wishlisted skins in your store!',
        '${names(daily)} · ${a.riotId}');
  }
  if (night.isNotEmpty) {
    await n.show('night', 'Night Market: ${night.length} from your wishlist', '${names(night)} · ${a.riotId}');
  }
}

/// Reads today's store once per store day (UTC) for the Riot profile in use.
/// Returns true when something was checked.
Future<bool> runStoreCheck(AppData data, Catalog catalog, RiotAccounts riot, {bool force = false}) async {
  // New VALORANT patch notes (notifies once per patch, if that notification is on).
  try {
    await PatchNotes.instance.load();
  } catch (_) {}
  if (riot.accounts.isEmpty) return false;
  final a = riot.byId(data.profileId) ?? riot.active;
  if (a == null || a.needsSignIn) return false;
  if (riot.active?.puuid != a.puuid) await riot.switchTo(a.puuid);
  await ShopHistory.instance.load(a.puuid);
  if (!force && ShopHistory.instance.on(a.puuid, utcDay(DateTime.now())) != null) return false;
  final err = await riot.loadStore(data, catalog, how: 'auto');
  if (err != null) return false;
  await notifyWishlistHits(data, catalog, riot);
  return true;
}

/// In the app: check right after each daily reset while VALOWISH is open.
class StoreCheckTimer {
  StoreCheckTimer(this.data, this.catalog, this.riot);
  final AppData data;
  final Catalog catalog;
  final RiotAccounts riot;
  Timer? _t;

  void start() {
    _t?.cancel();
    final now = DateTime.now().toUtc();
    final next = DateTime.utc(now.year, now.month, now.day + 1, 0, 1);
    _t = Timer(next.difference(now), () async {
      if (riot.autoLoad) {
        try {
          await runStoreCheck(data, catalog, riot, force: true);
        } catch (e) {
          debugPrint('Store check failed: $e');
        }
      }
      start();
    });
  }
}

/// Android: the background job. Runs in its own isolate with nothing loaded.
@pragma('vm:entry-point')
void storeCheckDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      DartPluginRegistrant.ensureInitialized();
      final data = AppData();
      await data.load();
      await PriceBook.instance.load();
      final riot = RiotAccounts();
      await riot.load();
      if (!riot.autoLoad) return true;
      final catalog = Catalog();
      await catalog.ensure('skins');
      await AppNotifications.instance.init();
      await runStoreCheck(data, catalog, riot);
    } catch (e) {
      debugPrint('Background store check failed: $e');
    }
    return true;
  });
}

/// Starts (or stops) the Android background job.
Future<void> setupBackgroundStoreCheck({required bool on}) async {
  if (!backgroundChecksSupported) return;
  try {
    await Workmanager().initialize(storeCheckDispatcher);
    if (on) {
      await Workmanager().registerPeriodicTask(_task, _task,
          frequency: const Duration(hours: 3), constraints: Constraints(networkType: NetworkType.connected));
    } else {
      await Workmanager().cancelByUniqueName(_task);
    }
  } catch (e) {
    debugPrint('Background store check unavailable: $e');
  }
}
