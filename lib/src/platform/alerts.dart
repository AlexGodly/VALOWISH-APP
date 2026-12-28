// Store alerts per Riot account: what VALOWISH tells you about after each
// store check (Daily Store, Premium-or-higher skins, wishlist skins, Night
// Market, new bundles) and a reminder when you haven't opened the app.
//
// Choices are saved on this device per Riot account. 39.0: checks run for every
// signed-in account, one after the other (see store_check.dart).
import 'dart:convert';
import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/app_data.dart';
import '../data/catalog.dart';
import '../data/json_util.dart' show asIds;
import '../data/shop_history.dart';
import '../riot/riot_accounts.dart';
import '../riot/riot_client.dart' show RiotAccount, Storefront;
import 'notifications.dart';

class AlertKind {
  const AlertKind(this.key, this.title, this.detail, this.on);
  final String key, title, detail;
  final bool on;
}

const kAlertKinds = [
  AlertKind('daily', 'Daily Store', 'Once a day when your store rotates: the four offers.', false),
  AlertKind('premium', 'Premium or higher', 'A Premium, Exclusive or Ultra skin is in your store.', true),
  AlertKind('wishlist', 'Wishlist skin', 'A skin from your wishlist or priority list is in your store or Night Market.', true),
  AlertKind('reminder', 'Reminder after 6 hours', 'Your store has been waiting 6 hours and you haven\'t opened VALOWISH today.', false),
  AlertKind('night', 'Night Market open', 'When a Night Market starts for this account.', true),
  AlertKind('bundle', 'New bundle', 'When a new featured bundle shows up in the store.', true),
];

class AccountAlerts extends ChangeNotifier {
  AccountAlerts._();
  static final AccountAlerts instance = AccountAlerts._();

  SharedPreferences? _p;
  Future<SharedPreferences> _prefs() async => _p ??= await SharedPreferences.getInstance();

  Future<void> load() async {
    await _prefs();
    notifyListeners();
  }

  /// Store alerts on for this account at all.
  bool enabled(String puuid) => _p?.getBool('alerts.$puuid.on') ?? true;
  bool on(String puuid, String key, {bool main = true}) => enabled(puuid) && raw(puuid, key, main: main);

  /// What an account is told about before you choose. The accounts you aren't
  /// using only speak up for what matters: wishlist skins and Night Markets.
  static bool standard(String key, {bool main = true}) => main ? kAlertKinds.any((k) => k.key == key && k.on) : key == 'wishlist' || key == 'night';
  bool raw(String puuid, String key, {bool main = true}) => _p?.getBool('alerts.$puuid.$key') ?? standard(key, main: main);

  Future<void> set(String puuid, String key, bool v) async {
    final p = await _prefs();
    await p.setBool('alerts.$puuid.$key', v);
    if (v) await AppNotifications.instance.requestPermission();
    notifyListeners();
  }

  /// When an account's store was checked last, and what came out of it.
  DateTime? lastCheck(String puuid) => DateTime.tryParse(_p?.getString('alerts.last.$puuid') ?? '');
  String lastResult(String puuid) => _p?.getString('alerts.result.$puuid') ?? '';
  bool checkedToday(String puuid) => _p?.getString('alerts.day.$puuid') == utcDay(DateTime.now());

  /// When the next check runs: Android checks in the background every few
  /// hours; elsewhere right after the next reset while VALOWISH is open.
  DateTime nextCheck(String puuid, {required bool background}) {
    final now = DateTime.now().toUtc();
    final reset = DateTime.utc(now.year, now.month, now.day + 1, 0, 1);
    if (!background) return reset;
    final last = lastCheck(puuid)?.toUtc();
    final next = (last ?? now).add(const Duration(hours: 3));
    return next.isBefore(now) ? now.add(const Duration(minutes: 15)) : next;
  }

  /// You opened VALOWISH today (no reminder needed).
  Future<void> markOpened() async {
    final p = await _prefs();
    await p.setString('alerts.opened', utcDay(DateTime.now()));
  }

  Future<void> _noteCheck(String puuid, String result) async {
    final p = await _prefs();
    await p.setString('alerts.last.$puuid', DateTime.now().toUtc().toIso8601String());
    await p.setString('alerts.day.$puuid', utcDay(DateTime.now()));
    await p.setString('alerts.result.$puuid', result);
    notifyListeners();
  }

  /// The 6-hour reminder: runs from the background check.
  Future<void> remind(RiotAccounts riot) async {
    final a = riot.active;
    if (a == null || !on(a.puuid, 'reminder')) return;
    final p = await _prefs();
    final now = DateTime.now().toUtc();
    final today = utcDay(now);
    if (now.hour < 6 || p.getString('alerts.opened') == today || p.getString('alerts.reminded.${a.puuid}') == today) return;
    await p.setString('alerts.reminded.${a.puuid}', today);
    await AppNotifications.instance.show('reminder', 'Your store is waiting', 'Your VALORANT store rotated 6 hours ago. Open VALOWISH to see it, on ${a.riotId}.', force: true);
  }

  /// Every skin on a wishlist or priority list of any of your accounts: a skin
  /// you want is worth knowing about whichever account it shows up on.
  static Set<String> wanted(AppData d) => {
        ...d.wishlist,
        ...d.priority,
        for (final id in d.riotProfiles.keys) ...[...asIds(d.profileData(id)['wishlist']), ...asIds(d.profileData(id)['priority'])],
      };

  /// After the open account's store loads.
  Future<void> afterStore(AppData data, Catalog catalog, RiotAccounts riot) async {
    final s = riot.store, a = riot.active;
    if (s != null && a != null) await tell(data, catalog, a, s, main: true);
  }

  /// Everything this account wants to hear about its store. [main]: the account
  /// you're using.
  Future<void> tell(AppData data, Catalog catalog, RiotAccount a, Storefront s, {required bool main}) async {
    final p = await _prefs();
    final n = AppNotifications.instance;
    final today = utcDay(DateTime.now());
    // Its own place among the notifications, so accounts never replace each other.
    final slot = main ? 0 : 1 + a.puuid.hashCode.abs() % 900;
    final sent = <String>[];
    String names(Iterable<String> ids) => ids.map((i) => catalog.item(i).name).join(', ');
    final daily = [for (final o in s.daily) catalog.skinForLevel(o.itemId)].whereType<String>().toList();
    final night = [for (final o in s.nightMarket) catalog.skinForLevel(o.itemId)].whereType<String>().toList();
    final want = wanted(data);
    bool tells(String key) => on(a.puuid, key, main: main);
    bool once(String key) {
      final k = 'alerts.sent.${a.puuid}.$key';
      if (p.getString(k) == today) return false;
      p.setString(k, today);
      return true;
    }

    if (!enabled(a.puuid)) {
      await _noteCheck(a.puuid, 'Store checked. Alerts are off for ${a.riotId}.');
      return;
    }
    if (tells('daily') && daily.isNotEmpty && once('daily')) {
      await n.show('daily', '${a.riotId}: store today', names(daily), force: true, slot: slot);
      sent.add('Daily Store');
    }
    final premium = daily.where((id) => (catalog.item(id).editionInfo?.rank ?? 0) >= 2).toList();
    if (tells('premium') && premium.isNotEmpty && once('premium')) {
      await n.show('premium', premium.length == 1 ? '${catalog.item(premium.first).editionInfo?.name ?? 'Premium'} skin in the store of ${a.riotId}' : '${premium.length} Premium-or-higher skins in the store of ${a.riotId}', names(premium), force: true, slot: slot);
      sent.add('Premium');
    }
    final hits = daily.where(want.contains).toList();
    if (tells('wishlist') && hits.isNotEmpty && once('wishlist')) {
      final w = wishAlert(hits.map((i) => catalog.item(i).name).toList(), a.riotId);
      await n.show('wishlist', w.$1, w.$2, force: true, slot: slot);
      sent.add('Wishlist');
    }
    if (night.isNotEmpty) {
      final nmKey = 'alerts.night.${a.puuid}', sig = night.join().hashCode.toString();
      final nHits = night.where(want.contains).toList();
      if (p.getString(nmKey) != sig && (tells('night') || tells('wishlist') && nHits.isNotEmpty)) {
        await p.setString(nmKey, sig);
        if (nHits.isNotEmpty) {
          final w = wishAlert(nHits.map((i) => catalog.item(i).name).toList(), a.riotId, night: true);
          await n.show('night', w.$1, w.$2, force: true, slot: slot);
        } else {
          await n.show('night', 'Night Market open on ${a.riotId}', 'Six discounted offers are waiting.', force: true, slot: slot);
        }
        sent.add('Night Market');
      }
    }
    // Bundles are the same for everyone: told once, for the account you use.
    if (main && s.bundles.isNotEmpty) {
      final key = 'alerts.bundles.${a.puuid}';
      final seen = <String>{for (final x in (jsonDecode(p.getString(key) ?? '[]') as List)) '$x'};
      final fresh = [for (final b in s.bundles) if (!seen.contains(b.id)) b];
      await p.setString(key, jsonEncode({...seen, ...s.bundles.map((b) => b.id)}.toList().reversed.take(40).toList()));
      // The first time, just remember what's there.
      if (tells('bundle') && fresh.isNotEmpty && seen.isNotEmpty) {
        await n.show('bundle', fresh.length == 1 ? 'New bundle in the store' : '${fresh.length} new bundles in the store',
            fresh.map((b) => catalog.item('bundles:${b.id}').known ? catalog.item('bundles:${b.id}').name : 'A new bundle').join(', '), force: true);
        sent.add('Bundle');
      }
    }
    await _noteCheck(a.puuid, sent.isEmpty ? 'Store checked. Nothing to tell you.' : 'Store checked. Sent: ${sent.join(', ')}.');
  }

  /// The words of a wishlist alert, with the account that has the skin.
  static (String, String) wishAlert(List<String> names, String account, {bool night = false}) {
    final where = night ? 'Night Market' : 'store';
    return (names.length == 1 ? '${names.first} is in your $where' : '${names.length} wishlist skins in your $where', '${names.length == 1 ? 'On' : '${names.join(', ')}, on'} $account');
  }

  /// Opens this device's notification settings for VALOWISH.
  static Future<bool> openSystemSettings() async {
    try {
      if (Platform.isAndroid) {
        await const AndroidIntent(action: 'android.settings.APP_NOTIFICATION_SETTINGS', arguments: {'android.provider.extra.APP_PACKAGE': 'com.alexgodly.valowish'}).launch();
        return true;
      }
      final uri = Platform.isWindows
          ? Uri.parse('ms-settings:notifications')
          : Platform.isIOS
              ? Uri.parse('app-settings:')
              : Platform.isMacOS
                  ? Uri.parse('x-apple.systempreferences:com.apple.preference.notifications')
                  : null;
      if (uri == null) return false;
      return await launchUrl(uri);
    } catch (_) {
      return false;
    }
  }
}
