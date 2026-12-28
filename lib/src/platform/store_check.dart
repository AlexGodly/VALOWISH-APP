// Automatic store check: right after the daily reset VALOWISH reads your Riot
// store by itself, saves it to Shop History ("automatic") and tells you when a
// skin from your wishlist is in it (and in the Night Market).
//
//  * While VALOWISH is open (every platform): a timer at 00:01 UTC.
//  * Android, in the background: a periodic job (Workmanager) every few hours
//    that checks once per store day, even when the app is closed.
//  * 39.0: the open account first, then your other signed-in accounts.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../data/app_data.dart';
import '../data/catalog.dart';
import '../data/patch_notes.dart';
import '../data/prices.dart';
import '../data/shop_history.dart';
import '../riot/mailbox.dart';
import '../riot/riot_accounts.dart';
import '../riot/riot_client.dart';
import 'alerts.dart';
import 'notifications.dart';

const _task = 'valowish-store-check';

bool get backgroundChecksSupported => !kIsWeb && Platform.isAndroid;

/// Reads today's store once per store day (UTC) for the Riot profile in use.
/// Returns true when something was checked.
Future<bool> runStoreCheck(AppData data, Catalog catalog, RiotAccounts riot, {bool force = false}) async {
  // New VALORANT patch notes (notifies once per patch, if that notification is on).
  try {
    await PatchNotes.instance.load();
  } catch (_) {}
  // VALOWISH news & announcements (rare; only while that notification is on).
  try {
    await checkNews();
  } catch (_) {}
  if (riot.accounts.isEmpty) return false;
  await AccountAlerts.instance.load();
  var done = false;
  try {
    done = await _checkOpen(data, catalog, riot, force);
  } catch (e) {
    debugPrint('Store check failed: $e');
  }
  return await checkOtherStores(data, catalog, riot) > 0 || done;
}

/// The account you're using.
Future<bool> _checkOpen(AppData data, Catalog catalog, RiotAccounts riot, bool force) async {
  final a = riot.byId(data.profileId) ?? riot.active;
  if (a == null || a.needsSignIn) return false;
  if (riot.active?.puuid != a.puuid) await riot.switchTo(a.puuid);
  // New Riot Messages in your mailbox.
  try {
    await checkMailbox(riot, a);
  } catch (_) {}
  await AccountAlerts.instance.remind(riot);
  await ShopHistory.instance.load(a.puuid);
  if (!force && ShopHistory.instance.on(a.puuid, utcDay(DateTime.now())) != null) return false;
  final err = await riot.loadStore(data, catalog, how: 'auto');
  if (err != null) return false;
  await AccountAlerts.instance.afterStore(data, catalog, riot);
  return true;
}

bool _others = false;

/// 39.0: the stores of your other signed-in accounts, once per store day each,
/// one at a time with pauses. [only]: that account, now. Answers how many were
/// read. Riot busy or offline: the rest waits for the next check.
Future<int> checkOtherStores(AppData data, Catalog catalog, RiotAccounts riot, {String only = '', Duration pause = const Duration(seconds: 4), Future<Storefront> Function(RiotAccount a)? read}) async {
  if (kIsWeb || _others) return 0;
  _others = true;
  var n = 0;
  try {
    final al = AccountAlerts.instance;
    await al.load();
    final open = (riot.byId(data.profileId) ?? riot.active)?.puuid;
    for (final a in [...riot.accounts]) {
      if (only.isNotEmpty ? a.puuid != only : a.puuid == open || a.needsSignIn || !al.enabled(a.puuid) || al.checkedToday(a.puuid)) continue;
      if (n > 0) await Future<void>.delayed(pause);
      final st = read != null ? await read(a) : await riot.peek(await riot.fresh(a), catalog);
      n++;
      await al.tell(data, catalog, a, st, main: a.puuid == open);
    }
  } catch (e) {
    debugPrint('Other stores: $e');
  } finally {
    _others = false;
  }
  return n;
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

/// Notifies once per new Riot Messages mail (Settings → Notifications → Mailbox).
Future<void> checkMailbox(RiotAccounts riot, RiotAccount a) async {
  final n = AppNotifications.instance;
  if (!n.isOn('mailbox')) return;
  final p = await SharedPreferences.getInstance();
  final key = 'mail.seen.${a.puuid}';
  final seen = p.getStringList(key);
  final mails = await MailboxApi(riot.client).mails(a);
  final fresh = [for (final m in mails) if (m.isNew && !(seen ?? const []).contains(m.id)) m];
  await p.setStringList(key, [for (final m in mails) m.id]);
  if (seen == null || fresh.isEmpty) return; // first check: just remember what's there
  await n.show('mailbox', fresh.length == 1 ? fresh.first.title : '${fresh.length} new Riot Messages', fresh.length == 1 ? fresh.first.body : 'Open Live → Friends → Riot Messages in VALOWISH.');
}

/// VALOWISH news & announcements, published with the website (data/news.json).
Future<void> checkNews() async {
  final n = AppNotifications.instance;
  if (!n.isOn('news')) return;
  final r = await http.get(Uri.parse('https://alexgodly.github.io/VALOWISH/data/news.json')).timeout(const Duration(seconds: 15));
  if (r.statusCode != 200) return;
  final list = (jsonDecode(r.body) as List? ?? const []).whereType<Map>().toList();
  final p = await SharedPreferences.getInstance();
  final seen = p.getStringList('news.seen');
  await p.setStringList('news.seen', [for (final x in list) '${x['id']}']);
  if (seen == null) return;
  for (final x in list.where((x) => !seen.contains('${x['id']}')).take(2)) {
    await n.show('news', '${x['title'] ?? 'VALOWISH'}', '${x['body'] ?? ''}');
  }
}
