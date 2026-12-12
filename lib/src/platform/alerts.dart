// Store alerts per Riot account: what VALOWISH tells you about after each
// store check (Daily Store, Premium-or-higher skins, wishlist skins, Night
// Market, new bundles) and a reminder when you haven't opened the app.
//
// Choices are saved on this device per Riot account. Checks run for the Riot
// account you're using (see store_check.dart).
import 'dart:convert';
import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/app_data.dart';
import '../data/catalog.dart';
import '../data/shop_history.dart';
import '../riot/riot_accounts.dart';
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
  bool on(String puuid, String key) {
    final def = kAlertKinds.firstWhere((k) => k.key == key, orElse: () => const AlertKind('', '', '', false)).on;
    return enabled(puuid) && (_p?.getBool('alerts.$puuid.$key') ?? def);
  }

  bool raw(String puuid, String key) => _p?.getBool('alerts.$puuid.$key') ?? kAlertKinds.firstWhere((k) => k.key == key).on;

  Future<void> set(String puuid, String key, bool v) async {
    final p = await _prefs();
    await p.setBool('alerts.$puuid.$key', v);
    if (v) await AppNotifications.instance.requestPermission();
    notifyListeners();
  }

  DateTime? get lastCheck => DateTime.tryParse(_p?.getString('alerts.lastCheck') ?? '');
  String get lastResult => _p?.getString('alerts.lastResult') ?? '';

  /// When the next check runs: Android checks in the background every few
  /// hours; elsewhere right after the next reset while VALOWISH is open.
  DateTime nextCheck({required bool background}) {
    final now = DateTime.now().toUtc();
    final reset = DateTime.utc(now.year, now.month, now.day + 1, 0, 1);
    if (!background) return reset;
    final last = lastCheck?.toUtc();
    final next = (last ?? now).add(const Duration(hours: 3));
    return next.isBefore(now) ? now.add(const Duration(minutes: 15)) : next;
  }

  /// You opened VALOWISH today (no reminder needed).
  Future<void> markOpened() async {
    final p = await _prefs();
    await p.setString('alerts.opened', utcDay(DateTime.now()));
  }

  Future<void> _noteCheck(String result) async {
    final p = await _prefs();
    await p.setString('alerts.lastCheck', DateTime.now().toUtc().toIso8601String());
    await p.setString('alerts.lastResult', result);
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
    await AppNotifications.instance.show('reminder', 'Your store is waiting', 'Your VALORANT store rotated 6 hours ago. Open VALOWISH to see it · ${a.riotId}', force: true);
  }

  /// After a store loads: everything this account wants to hear about.
  Future<void> afterStore(AppData data, Catalog catalog, RiotAccounts riot) async {
    final s = riot.store;
    final a = riot.active;
    if (s == null || a == null) return;
    final p = await _prefs();
    final n = AppNotifications.instance;
    final today = utcDay(DateTime.now());
    final sent = <String>[];
    String names(Iterable<String> ids) => ids.map((i) => catalog.item(i).name).join(', ');
    final daily = [for (final o in s.daily) catalog.skinForLevel(o.itemId)].whereType<String>().toList();
    final night = [for (final o in s.nightMarket) catalog.skinForLevel(o.itemId)].whereType<String>().toList();
    final wanted = {...data.wishlist, ...data.priority};
    bool once(String key) {
      final k = 'alerts.sent.${a.puuid}.$key';
      if (p.getString(k) == today) return false;
      p.setString(k, today);
      return true;
    }

    if (!enabled(a.puuid)) {
      await _noteCheck('Store checked · alerts are off for ${a.riotId}');
      return;
    }
    if (on(a.puuid, 'daily') && daily.isNotEmpty && once('daily')) {
      await n.show('daily', 'Your store today', '${names(daily)} · ${a.riotId}', force: true);
      sent.add('Daily Store');
    }
    final premium = daily.where((id) => (catalog.item(id).editionInfo?.rank ?? 0) >= 2).toList();
    if (on(a.puuid, 'premium') && premium.isNotEmpty && once('premium')) {
      await n.show('premium', premium.length == 1 ? '${catalog.item(premium.first).editionInfo?.name ?? 'Premium'} skin in your store' : '${premium.length} Premium-or-higher skins in your store',
          '${names(premium)} · ${a.riotId}', force: true);
      sent.add('Premium');
    }
    final hits = daily.where(wanted.contains).toList();
    if (on(a.puuid, 'wishlist') && hits.isNotEmpty && once('wishlist')) {
      await n.show('wishlist', hits.length == 1 ? 'Wishlisted skin in your store!' : '${hits.length} wishlisted skins in your store!', '${names(hits)} · ${a.riotId}', force: true);
      sent.add('Wishlist');
    }
    if (night.isNotEmpty) {
      final nmKey = 'alerts.night.${a.puuid}';
      final sig = night.join().hashCode.toString();
      if (on(a.puuid, 'night') && p.getString(nmKey) != sig) {
        await p.setString(nmKey, sig);
        final nHits = night.where(wanted.contains).toList();
        await n.show('night', 'Your Night Market is open',
            nHits.isEmpty ? 'Six discounted offers are waiting · ${a.riotId}' : '${nHits.length} from your wishlist: ${names(nHits)} · ${a.riotId}', force: true);
        sent.add('Night Market');
      }
    }
    if (s.bundles.isNotEmpty) {
      final key = 'alerts.bundles.${a.puuid}';
      final seen = <String>{for (final x in (jsonDecode(p.getString(key) ?? '[]') as List)) '$x'};
      final fresh = [for (final b in s.bundles) if (!seen.contains(b.id)) b];
      await p.setString(key, jsonEncode({...seen, ...s.bundles.map((b) => b.id)}.toList().reversed.take(40).toList()));
      // The first time, just remember what's there.
      if (on(a.puuid, 'bundle') && fresh.isNotEmpty && seen.isNotEmpty) {
        await n.show('bundle', fresh.length == 1 ? 'New bundle in the store' : '${fresh.length} new bundles in the store',
            '${fresh.map((b) => catalog.item('bundles:${b.id}').known ? catalog.item('bundles:${b.id}').name : 'A new bundle').join(', ')} · ${a.riotId}', force: true);
        sent.add('Bundle');
      }
    }
    await _noteCheck(sent.isEmpty ? 'Store checked · nothing to tell you' : 'Store checked · sent: ${sent.join(', ')}');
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
