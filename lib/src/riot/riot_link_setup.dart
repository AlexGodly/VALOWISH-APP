// VALOWISH 33.0: starts the Riot link where it's needed: on the website (asks
// your devices) and on phones and computers (answer it).
import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../data/cloud.dart';
import '../data/store_prefs.dart';
import 'riot_accounts.dart';
import 'riot_link.dart';

/// Looks again whether the link should run (you came back to VALOWISH).
void Function()? riotLinkCheck;

void setupRiotLink(CloudSync cloud, RiotAccounts riot, {required void Function() accountsArrived}) {
  final link = RiotLink.instance;
  var busy = false;
  var looked = DateTime(2000);
  var forUser = '-';

  Future<void> check() async {
    if (busy) return;
    busy = true;
    try {
      final user = Supabase.instance.client.auth.currentUser?.id ?? '';
      if (kIsWeb) {
        if (user.isEmpty) {
          await link.stop();
          if (riot.accounts.any((a) => a.linked)) {
            await riot.dropLinked();
            await RiotLinkHttp.forget();
          }
        } else {
          await link.look();
        }
        return;
      }
      final p = await SharedPreferences.getInstance();
      if (user.isEmpty || riot.accounts.isEmpty || !StorePrefs.instance.on('riotLink.on')) {
        await p.remove(RiotLink.kSecret);
        await link.stop();
        forUser = '-';
        return;
      }
      if (forUser != user) {
        // Another VALOWISH account: another key.
        if (forUser != '-') await p.remove(RiotLink.kSecret);
        forUser = user;
        looked = DateTime(2000);
      }
      var secret = p.getString(RiotLink.kSecret) ?? '';
      // Asked about once a minute at most, until the website has been used.
      if (DateTime.now().difference(looked).inMinutes >= (secret.isEmpty ? 1 : 60)) {
        looked = DateTime.now();
        secret = await RiotLink.secretOf(make: false);
        if (secret.isNotEmpty) await p.setString(RiotLink.kSecret, secret);
      }
      if (secret.isNotEmpty) await link.host(riot, secret);
    } catch (e) {
      // Offline: the next check tries again.
      debugPrint('Riot link: $e');
    } finally {
      busy = false;
    }
  }

  if (kIsWeb) {
    link.onAccounts = (l) async {
      await riot.setLinked(l);
      accountsArrived();
    };
  }
  riotLinkCheck = () => unawaited(check());
  var user = '-', on = StorePrefs.instance.on('riotLink.on');
  cloud.addListener(() {
    final now = cloud.user?.id ?? '';
    if (now == user) return;
    user = now;
    unawaited(check());
  });
  StorePrefs.instance.addListener(() {
    if (StorePrefs.instance.on('riotLink.on') == on) return;
    on = !on;
    unawaited(check());
  });
  var had = riot.accounts.length;
  riot.addListener(() {
    if (kIsWeb) return;
    link.accountsChanged();
    if ((riot.accounts.isEmpty) != (had == 0)) unawaited(check());
    had = riot.accounts.length;
  });
  unawaited(check());
}

/// Android's background service answers the website while VALOWISH is closed.
Future<void> hostRiotLinkHere(RiotAccounts riot) async {
  try {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final s = p.getString(RiotLink.kSecret) ?? '';
    s.isEmpty ? await RiotLink.instance.stop() : await RiotLink.instance.host(riot, s);
  } catch (_) {}
}
