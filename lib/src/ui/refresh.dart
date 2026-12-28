// Pull to refresh: reloads what the pages show from Riot and the VALOWISH
// cloud (store, wallet, Locker, gear, rank, level, matches, ratings, sync).
import 'package:flutter/material.dart';

import '../data/account_cards.dart';
import '../data/ratings.dart';
import '../data/shop_history.dart';
import 'profile_page.dart' show profileReload;
import 'profiles.dart';
import 'widgets.dart';

Future<void> refreshEverything(BuildContext context, {int page = 0}) async {
  final s = AppScope.of(context);
  Future<void> safe(Future<Object?> f) async {
    try {
      await f;
    } catch (_) {}
  }

  final jobs = <Future<void>>[
    safe(s.cloud.syncNow()),
    safe(Ratings.instance.load(force: true)),
  ];
  final a = riotLive(s) ? s.riot.active : null;
  if (a != null && !a.needsSignIn) {
    jobs.addAll([
      safe(s.riot.loadStore(s.data, s.catalog)),
      safe(s.riot.loadOwnedExtras(s.catalog)),
      safe(s.riot.loadProfile(s.content, force: true)),
      safe(AccountCards.instance.refresh(s.riot.client, a)),
      safe(ShopHistory.instance.load(a.puuid)),
    ]);
  }
  await Future.wait(jobs).timeout(const Duration(seconds: 25), onTimeout: () => const []);
  profileReload.value++;
  showAppToast(a == null ? 'Refreshed' : 'Refreshed from Riot and the cloud');
}
