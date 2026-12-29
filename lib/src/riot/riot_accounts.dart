import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/big_store.dart';
import '../data/app_data.dart';
import '../data/catalog.dart';
import '../data/game_content.dart';
import '../data/bundle_book.dart';
import '../data/pass_book.dart';
import '../data/prices.dart';
import '../data/shop_history.dart';
import 'riot_client.dart';

/// Your Riot accounts on this device (as many as you like). Tokens stay here and
/// are never synced to the VALOWISH cloud.
/// Renews a login in a hidden copy of Riot's login page (where the platform has one).
/// Answers Riot's redirect address and the cookies after it, or null.
typedef RiotWebReauth = Future<({String url, String cookies})?> Function(String cookies);

class RiotAccounts extends ChangeNotifier {
  RiotAccounts({RiotClient? client}) : client = client ?? RiotClient() {
    this.client.refresher = fresh;
  }
  final RiotClient client;

  /// Set by the app on platforms with an embedded browser; the fallback when
  /// renewing over plain HTTP doesn't work.
  RiotWebReauth? webReauth;
  final Map<String, Future<RiotAccount>> _renewing = {};
  static const _key = 'valowish_riot_accounts_v1', _activeKey = 'valowish_riot_active_v1', _optionsKey = 'valowish_riot_options_v1';

  SharedPreferences? _prefs;
  List<RiotAccount> accounts = [];
  String activeId = '';
  bool busy = false;
  String? error;
  Storefront? store;
  Wallet? wallet;
  /// Skin level and chroma uuids the Riot account owns (lowercase).
  Set<String> ownedUpgrades = {};
  /// Last known wallet per Riot account (VP, Radianite, Kingdom Credits), kept between launches.
  final Map<String, Wallet> _wallets = {};
  static const _walletsKey = 'valowish_riot_wallets_v1';
  Wallet? walletFor(String puuid) => _wallets[puuid];
  void _keepWallet(String puuid, Wallet w) {
    _wallets[puuid] = w;
    _prefs?.setString(_walletsKey, jsonEncode({for (final e in _wallets.entries) e.key: [e.value.vp, e.value.radianite, e.value.kingdom]}));
  }
  String storeFor = '';

  /// Load your store automatically when you open the app (if the login is still valid).
  bool autoLoad = true;
  /// Replace the tracked VP balance with the real one.
  bool useRealVp = true;
  /// Riot profiles: let you change what comes from the account (Locker). Off by default.
  bool allowRiotEdits = false;

  RiotAccount? get active {
    for (final a in accounts) {
      if (a.puuid == activeId) return a;
    }
    return accounts.isEmpty ? null : accounts.first;
  }

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    try {
      final raw = jsonDecode(_prefs!.getString(_key) ?? '[]') as List;
      accounts = [for (final j in raw.whereType<Map>()) RiotAccount.fromJson(j)];
    } catch (_) {
      accounts = [];
    }
    activeId = _prefs!.getString(_activeKey) ?? (accounts.isEmpty ? '' : accounts.first.puuid);
    try {
      final o = jsonDecode(_prefs!.getString(_optionsKey) ?? '{}') as Map;
      autoLoad = o['autoLoad'] != false;
      useRealVp = o['useRealVp'] != false;
      allowRiotEdits = o['allowRiotEdits'] == true;
    } catch (_) {}
    try {
      final w = jsonDecode(_prefs!.getString(_walletsKey) ?? '{}') as Map;
      w.forEach((k, v) {
        if (v is List && v.length == 3) _wallets['$k'] = Wallet((v[0] as num).toInt(), (v[1] as num).toInt(), (v[2] as num).toInt());
      });
    } catch (_) {}
    notifyListeners();
  }

  /// Off in the background notification service (9.0): it only reads the accounts,
  /// so it never overwrites what the app saved.
  bool persist = true;

  Future<void> _persist() async {
    if (!persist) return;
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(_key, jsonEncode([for (final a in accounts) a.toJson()]));
    await _prefs!.setString(_activeKey, activeId);
    await _prefs!.setString(_optionsKey, jsonEncode({'autoLoad': autoLoad, 'useRealVp': useRealVp, 'allowRiotEdits': allowRiotEdits}));
  }

  Future<void> setOptions({bool? autoLoad, bool? useRealVp, bool? allowRiotEdits}) async {
    if (autoLoad != null) this.autoLoad = autoLoad;
    if (useRealVp != null) this.useRealVp = useRealVp;
    if (allowRiotEdits != null) this.allowRiotEdits = allowRiotEdits;
    await _persist();
    notifyListeners();
  }

  RiotAccount? byId(String puuid) {
    for (final a in accounts) {
      if (a.puuid == puuid) return a;
    }
    return null;
  }

  /// The account with a token that is still good, renewing it with Riot's
  /// sign-in cookies when its hour is up. Several callers share one renewal.
  Future<RiotAccount> fresh(RiotAccount a) {
    final cur = byId(a.puuid) ?? a;
    if (!cur.expired || !cur.staysSignedIn) return Future.value(cur);
    // (The callback must not return the removed future: whenComplete would wait for itself.)
    return _renewing[cur.puuid] ??= _renew(cur).whenComplete(() {
      _renewing.remove(cur.puuid);
    });
  }

  Future<RiotAccount> _renew(RiotAccount a) async {
    RiotAccount? next;
    var signedOut = false;
    try {
      next = await client.reauth(a);
    } on RiotException catch (e) {
      signedOut = e.expired;
    } catch (_) {}
    final web = webReauth;
    if (next == null && web != null) {
      try {
        final r = await web(a.cookies);
        if (r != null) {
          next = await client.withTokens(a, r.url, r.cookies);
          signedOut = false;
        }
      } catch (_) {}
    }
    if (next == null) {
      // Riot ended this session (signed out elsewhere, password changed, a month unused).
      if (signedOut) _replace(a.copyWith(cookies: ''));
      return byId(a.puuid) ?? a;
    }
    _replace(next);
    return next;
  }

  void _replace(RiotAccount a) {
    accounts = [for (final x in accounts) x.puuid == a.puuid ? a : x];
    _persist();
    notifyListeners();
  }

  /// Renews the active login now if it can (used when the app opens).
  Future<void> renewActive() async {
    final a = active;
    if (a != null && a.expired && a.staysSignedIn) await fresh(a);
  }

  /// Finishes a sign-in from Riot's redirect address; adds or refreshes that account.
  /// [cookies]: Riot's sign-in cookies when the app could read them, so the login lasts.
  Future<String?> addFromRedirect(String url, {String cookies = ''}) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final a = await client.finishLogin(url.trim(), cookies: cookies);
      accounts = [a, ...accounts.where((x) => x.puuid != a.puuid)];
      activeId = a.puuid;
      profileFor = '';
      store = null;
      wallet = null;
      await _persist();
      return null;
    } catch (e) {
      error = '$e';
      return error;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// 33.0, on the website: the accounts your other devices have.
  Future<void> setLinked(List<RiotAccount> list) async {
    final keep = [for (final a in accounts) if (a.linked && !list.any((x) => x.puuid == a.puuid)) a];
    accounts = [...list, ...keep];
    if (byId(activeId) == null) activeId = accounts.isEmpty ? '' : accounts.first.puuid;
    error = null;
    await _persist();
    notifyListeners();
  }

  /// Logged out of VALOWISH on the website: they go.
  Future<void> dropLinked() async {
    if (!accounts.any((a) => a.linked)) return;
    accounts = [for (final a in accounts) if (!a.linked) a];
    activeId = accounts.isEmpty ? '' : accounts.first.puuid;
    store = null;
    wallet = null;
    profileFor = '';
    _wallets.clear();
    await _prefs?.remove(_walletsKey);
    await _persist();
    notifyListeners();
  }

  Future<void> switchTo(String puuid) async {
    activeId = puuid;
    profileFor = '';
    store = null;
    wallet = null;
    error = null;
    await _persist();
    notifyListeners();
  }

  /// 10.0: puts this device's accounts in the synced order (others keep their place after).
  Future<void> applyOrder(List<String> ids) async {
    int pos(String id) {
      final i = ids.indexOf(id);
      return i < 0 ? 1 << 20 : i;
    }

    final list = List.of(accounts);
    final before = [for (final a in list) a.puuid].join(',');
    final was = {for (var i = 0; i < list.length; i++) list[i].puuid: i};
    list.sort((a, b) {
      final c = pos(a.puuid).compareTo(pos(b.puuid));
      return c != 0 ? c : was[a.puuid]!.compareTo(was[b.puuid]!);
    });
    if ([for (final a in list) a.puuid].join(',') == before) return;
    accounts = list;
    await _persist();
    notifyListeners();
  }

  /// Riot accounts in the order you put them (the profile switcher follows it).
  Future<void> reorder(int from, int to) async {
    if (from < 0 || from >= accounts.length) return;
    final list = List.of(accounts);
    final a = list.removeAt(from);
    list.insert(to.clamp(0, list.length), a);
    accounts = list;
    await _persist();
    notifyListeners();
  }

  // ── Purchases seen on the Riot account ─────────────────────────────────────
  // Riot has no purchase-history endpoint for VALORANT, so VALOWISH compares what
  // the account owns with the last check: anything new was bought (or unlocked)
  // since then. Matched against the store you had that day for the price.
  static const _snapKey = 'valowish_riot_owned_snap_v1', _detectedKey = 'valowish_riot_detected_v1';
  Map<String, List<String>>? _snaps;
  Map<String, List<Map<String, dynamic>>>? _detected;

  void _loadDetected() {
    if (_detected != null) return;
    _snaps = {};
    _detected = {};
    try {
      (jsonDecode(BigStore.instance.getString(_snapKey) ?? '{}') as Map).forEach((k, v) => _snaps!['$k'] = [for (final x in (v as List)) '$x']);
      (jsonDecode(BigStore.instance.getString(_detectedKey) ?? '{}') as Map)
          .forEach((k, v) => _detected!['$k'] = [for (final x in (v as List).whereType<Map>()) Map<String, dynamic>.from(x)]);
    } catch (_) {}
  }

  /// Newest first: {itemId, date, price?, currency, from?}.
  List<Map<String, dynamic>> detectedFor(String puuid) {
    _loadDetected();
    return _detected![puuid] ?? const [];
  }

  /// When VALOWISH started watching this account (purchases before that can't be seen).
  bool watching(String puuid) {
    _loadDetected();
    return _snaps!.containsKey(puuid);
  }

  Future<void> _detect(RiotAccount a, Set<String> owned, Catalog catalog) async {
    _prefs ??= await SharedPreferences.getInstance();
    _loadDetected();
    final before = _snaps![a.puuid];
    _snaps![a.puuid] = owned.toList();
    if (before != null) {
      final had = before.toSet();
      // Battle passes owned joined the check in 4.0.1: the first time, they are the starting point, not purchases.
      final contractsKnown = had.any((x) => x.startsWith('contract:'));
      final fresh = owned.where((x) => !had.contains(x) && (contractsKnown || !x.startsWith('contract:'))).toList();
      if (fresh.isNotEmpty) {
        final now = DateTime.now().toUtc();
        final today = utcDay(now), yesterday = utcDay(now.subtract(const Duration(days: 1)));
        final days = [ShopHistory.instance.on(a.puuid, today), ShopHistory.instance.on(a.puuid, yesterday)].whereType<ShopDay>();
        final st = storeFor == a.puuid ? store : null;
        final list = _detected!.putIfAbsent(a.puuid, () => []);
        final pb = PassBook.instance;
        final done = <String>{};
        // A whole bundle from your store: one purchase at the bundle's real price.
        for (final b in st?.bundles ?? const <FeaturedBundle>[]) {
          final ids = [for (final i in b.items) catalog.idForRiot(i.kind, i.item)].whereType<String>().toSet();
          final got = fresh.where(ids.contains).toList();
          if (got.isEmpty || got.length * 2 < ids.length) continue;
          done.addAll(got);
          final bid = 'bundles:${b.id.toLowerCase()}';
          final known = catalog.item(bid);
          list.insert(0, {
            'itemId': bid, 'name': known.known ? known.name : 'Bundle', 'date': now.toIso8601String(), 'price': b.price, 'base': b.baseTotal,
            'currency': 'vp', 'from': 'Bundle', 'items': got,
          });
        }
        for (final id in fresh) {
          if (done.contains(id)) continue;
          // A premium battle pass or event pass you bought.
          if (id.startsWith('contract:')) {
            final uuid = id.substring(9);
            final pass = pb.passes.where((p) => p.uuid.toLowerCase() == uuid).firstOrNull;
            if (pass == null) continue;
            list.insert(0, {
              'itemId': 'battlepass:${pass.uuid}:${now.millisecondsSinceEpoch}', 'name': PassBook.label(pass), 'date': now.toIso8601String(),
              'price': 1000, 'currency': 'vp', 'from': 'Battle Pass',
            });
            continue;
          }
          // Battle pass rewards unlock as you level up: not purchases.
          if (pb.passOf(id) != null) continue;
          String? from;
          int? price;
          var currency = 'vp';
          for (final d in days) {
            if (d.daily.contains(id)) from ??= 'Daily Store';
            if (d.night.contains(id)) from ??= 'Night Market';
            if (d.accessories.contains(id)) from ??= 'Accessory Store';
          }
          if (st != null) {
            for (final o in st.nightMarket) {
              if (catalog.skinForLevel(o.itemId) == id) price = o.discountedCost ?? o.cost;
            }
            for (final o in st.daily) {
              if (catalog.skinForLevel(o.itemId) == id) price ??= o.cost;
            }
            for (final o in st.accessories) {
              if (catalog.idForRiot(o.kind, o.item) == id) {
                price = o.cost;
                currency = 'kc';
              }
            }
          }
          if (id.startsWith('agents:')) {
            from ??= 'Agent';
          } else if (pb.agentOf(id) != null && from == null) {
            from = 'Agent gear';
            currency = 'kc';
          }
          price ??= currency == 'vp' && !id.startsWith('agents:') ? PriceBook.instance.price(id) : null;
          list.insert(0, {'itemId': id, 'date': now.toIso8601String(), 'price': price, 'currency': currency, 'from': from});
        }
        if (list.length > 400) list.removeRange(400, list.length);
        await BigStore.instance.setString(_detectedKey, jsonEncode(_detected));
        notifyListeners();
      }
    }
    await BigStore.instance.setString(_snapKey, jsonEncode(_snaps));
  }

  Future<void> remove(String puuid) async {
    accounts = accounts.where((a) => a.puuid != puuid).toList();
    if (activeId == puuid) activeId = accounts.isEmpty ? '' : accounts.first.puuid;
    store = null;
    wallet = null;
    await _persist();
    notifyListeners();
  }

  /// Reads the active account's store and wallet and fills today's offers in VALOWISH.
  Future<String?> loadStore(AppData data, Catalog catalog, {String how = 'app'}) async {
    final a = active;
    if (a == null) return 'Add a Riot account first.';
    if (a.needsSignIn) {
      error = 'Your Riot login for ${a.riotId} expired. Sign in again.';
      notifyListeners();
      return error;
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      await catalog.ensure('skins');
      final s = await client.storefront(a);
      store = s;
      await refreshPrices(catalog);
      storeFor = a.puuid;
      await _remember(a, s, catalog, how: how);
      error = null;
      try {
        wallet = await client.wallet(a);
        _keepWallet(a.puuid, wallet!);
      } catch (_) {
        wallet = null;
      }
      // Agents and accessories bought in the game since the last check show as owned.
      _extrasFor = '';
      loadOwnedExtras(catalog);
      final ids = <String>[];
      for (final o in s.daily) {
        final skin = catalog.skinForLevel(o.itemId);
        if (skin == null) continue;
        ids.add(skin);
        // Today's offers are Riot's prices too (a skin new since the last price list).
        if (o.cost > 0) PriceBook.instance.addRiotPrices({skin: o.cost});
      }
      if (ids.isNotEmpty) {
        if (!listEquals(ids, data.storeSlots.where((x) => x.isNotEmpty).toList())) data.setTodayItems(ids);
        // The Night Market and accessories go with the day in your synced store purchase history.
        data.setTodayExtras(
          night: [
            for (final o in s.nightMarket)
              if (catalog.skinForLevel(o.itemId) != null)
                {'id': catalog.skinForLevel(o.itemId), 'price': o.discountedCost ?? o.cost, 'was': o.cost, if (o.discountPercent != null) 'off': o.discountPercent},
          ],
          accessories: [
            for (final o in s.accessories)
              if (catalog.idForRiot(o.kind, o.item) != null) {'id': catalog.idForRiot(o.kind, o.item), 'kc': o.cost},
          ],
          // Featured bundles with what's in them and each item's price in the bundle.
          bundles: [
            for (final b in s.bundles)
              {
                'id': 'bundles:${b.id}',
                if (b.price > 0) 'price': b.price,
                'items': [
                  for (final i in b.items)
                    if (catalog.idForRiot(i.kind, i.item) != null) {'id': catalog.idForRiot(i.kind, i.item), 'price': i.price, if (i.basePrice > 0) 'was': i.basePrice},
                ],
              },
          ],
        );
        // And the other way: days missing from Shop History come back from it.
        if (data.profileId == a.puuid) unawaited(ShopHistory.instance.backfill(a.puuid, data.storeChecks));
      }
      if (useRealVp && wallet != null && data.vp != wallet!.vp) data.setVp(wallet!.vp);
      // A Riot profile's Locker is automatic: it follows the skins this account owns
      // (unless you chose to edit it yourself in Settings).
      if (data.profileId == a.puuid && !allowRiotEdits) {
        try {
          final levels = await client.ownedSkinLevels(a);
          data.setOwnedSkins({for (final l in levels) catalog.skinForLevel(l)}.whereType<String>().toList());
        } catch (_) {}
      }
      return ids.isEmpty ? 'Riot returned your store, but the skin catalog doesn\'t know these offers yet. Refresh the catalog in Settings.' : null;
    } on RiotException catch (e) {
      error = e.message;
      return error;
    } catch (e) {
      error = 'Could not load your store: $e';
      return error;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// 37.0: another account's store and wallet, without opening that account.
  Future<Storefront> peek(RiotAccount a, Catalog catalog) async {
    await catalog.ensure('skins');
    final s = await client.storefront(a);
    await _remember(a, s, catalog);
    try {
      _keepWallet(a.puuid, await client.wallet(a));
    } catch (_) {}
    return s;
  }

  /// Shop History and real bundle contents from a loaded store.
  Future<void> _remember(RiotAccount a, Storefront s, Catalog catalog, {String how = 'app'}) async {
    try {
      if (s.bundles.isNotEmpty || s.accessories.isNotEmpty) {
        await Future.wait([catalog.ensure('buddies'), catalog.ensure('bundles')]);
      }
      await BundleBook.instance.remember(s.bundles);
      // Bundle items carry their real prices too.
      final prices = <String, int>{};
      for (final b in s.bundles) {
        for (final i in b.items) {
          final id = catalog.idForRiot(i.kind, i.item);
          if (id != null && i.basePrice > 0 && i.kind != 'skins') prices[id] = i.basePrice;
        }
      }
      PriceBook.instance.addRiotPrices(prices);
      await ShopHistory.instance.record(a.puuid, ShopDay(
        date: utcDay(s.fetchedAt),
        daily: [for (final o in s.daily) catalog.skinForLevel(o.itemId) ?? o.itemId],
        night: [for (final o in s.nightMarket) catalog.skinForLevel(o.itemId) ?? o.itemId],
        bundles: [for (final b in s.bundles) 'bundles:${b.id}'],
        accessories: [for (final o in s.accessories) catalog.idForRiot(o.kind, o.item) ?? o.item],
        how: how,
        at: s.fetchedAt,
      ));
    } catch (e) {
      debugPrint('Could not save shop history: $e');
    }
  }

  /// Riot's price list (once a day, with any signed-in account): real prices and
  /// which skins the daily store can sell.
  Future<void> refreshPrices(Catalog catalog, {bool force = false}) async {
    final a = active;
    final book = PriceBook.instance;
    await book.load();
    if (a == null || a.needsSignIn || (!force && !book.riotStale)) return;
    try {
      await catalog.ensure('skins');
      final list = await client.offers(a);
      final prices = <String, int>{};
      final rotation = <String>{};
      final rp = <String, int>{};
      for (final o in list) {
        // Level upgrades and chromas cost Radianite.
        if (o.rp > 0) rp[o.item] = o.rp;
        if (o.cost <= 0) continue;
        if (o.kind == 'skins') {
          final skin = catalog.skinForLevel(o.item);
          if (skin == null) continue;
          prices[skin] = o.cost;
          rotation.add(skin);
        } else if (o.kind.isNotEmpty) {
          prices['${o.kind}:${o.item}'] = o.cost;
        }
      }
      if (rotation.length < 50) {
        book.failed('Riot\'s price list came back with only ${rotation.length} skins.');
      } else {
        book.setRiot(prices, rotation, rp: rp);
      }
    } catch (e) {
      debugPrint('Riot price list unavailable: $e');
      // Riot removed the full price list (store/v1/offers answers 404 for everyone).
      book.failed('$e'.contains('404') ? 'removed' : '$e');
    }
  }

  // ---- Rank, matches and Battle Pass (kept in memory for this session) ----
  String profileFor = '';
  RankInfo? rankInfo;
  List<MatchDetail> matches = [];
  ContractsState? contractsState;
  ({String actId, String actName, DateTime? actEnd, DateTime? actStart})? act;
  /// Daily checkpoints progress (4 milestones, 0–4 each); null if Riot didn't send it.
  List<int>? dailyTicket;
  bool profileBusy = false, passBusy = false;
  /// RR won or lost per competitive match id.
  Map<String, int> rrByMatch = {};
  /// Riot may have older matches than the ones loaded.
  bool moreMatches = false;
  bool moreBusy = false;

  /// The next 20 matches.
  Future<void> loadMoreMatches() async {
    final a = active;
    if (a == null || moreBusy || profileBusy || a.needsSignIn) return;
    moreBusy = true;
    notifyListeners();
    try {
      final ids = await client.matchIds(a, count: 20, start: matches.length);
      moreMatches = ids.length >= 20;
      for (final id in ids) {
        if (matches.any((m) => m.id == id)) continue;
        var m = _matchCache[id];
        if (m == null) {
          try {
            m = MatchDetail.fromJson(await client.matchJson(a, id));
            _matchCache[id] = m;
          } catch (_) {
            continue;
          }
        }
        matches = [...matches, m];
        notifyListeners();
      }
    } catch (e) {
      profileError = 'Could not load more matches: $e';
    } finally {
      moreBusy = false;
      notifyListeners();
    }
  }
  String? profileError, passError;
  final Map<String, MatchDetail> _matchCache = {};

  Future<void> _ensureAct(RiotAccount a) async {
    if (act != null && profileFor == a.puuid) return;
    act = await client.currentAct(a);
  }

  /// The current act id, loaded once (ranks need it to read the right act).
  Future<String> currentActId(RiotAccount a) async {
    if (act != null) return act!.actId;
    try {
      _actLoad ??= client.currentAct(a);
      act = await _actLoad;
    } catch (_) {
      _actLoad = null;
    }
    return act?.actId ?? '';
  }

  Future? _actLoad;

  void _resetFor(RiotAccount a) {
    if (profileFor == a.puuid) return;
    profileFor = a.puuid;
    rankInfo = null;
    matches = [];
    rrByMatch = {};
    moreMatches = false;
    contractsState = null;
    dailyTicket = null;
    act = null;
    profileError = null;
    passError = null;
  }

  /// Rank and the last matches (with every player's party) for the active account.
  Future<void> loadProfile(GameContent content, {bool force = false}) async {
    final a = active;
    if (a == null || profileBusy) return;
    _resetFor(a);
    if (!force && rankInfo != null && matches.isNotEmpty) return;
    if (a.needsSignIn) {
      profileError = 'Your Riot login for ${a.riotId} expired. Sign in again.';
      notifyListeners();
      return;
    }
    profileBusy = true;
    profileError = null;
    notifyListeners();
    try {
      await content.ensureMatchData();
      await _ensureAct(a);
      rankInfo = await client.rank(a, act?.actId ?? '');
      notifyListeners();
      try {
        rrByMatch = await client.rrChanges(a);
      } catch (_) {}
      final ids = await client.matchIds(a, count: 20);
      moreMatches = ids.length >= 20;
      final list = <MatchDetail>[];
      for (final id in ids) {
        var m = _matchCache[id];
        if (m == null) {
          try {
            m = MatchDetail.fromJson(await client.matchJson(a, id));
            _matchCache[id] = m;
          } catch (_) {
            continue;
          }
        }
        list.add(m);
        matches = List.of(list);
        notifyListeners();
      }
    } on RiotException catch (e) {
      profileError = e.message;
    } catch (e) {
      profileError = 'Could not load your profile: $e';
    } finally {
      profileBusy = false;
      notifyListeners();
    }
  }

  Future<void> loadBattlePass(GameContent content, {bool force = false}) async {
    final a = active;
    if (a == null || passBusy) return;
    _resetFor(a);
    if (!force && contractsState != null) return;
    if (a.needsSignIn) {
      passError = 'Your Riot login for ${a.riotId} expired. Sign in again.';
      notifyListeners();
      return;
    }
    passBusy = true;
    passError = null;
    notifyListeners();
    try {
      await Future.wait([content.ensureBattlePassData(), _ensureAct(a)]);
      contractsState = await client.contracts(a);
      try {
        dailyTicket = await client.dailyTicket(a);
      } catch (_) {
        dailyTicket = null;
      }
    } on RiotException catch (e) {
      passError = e.message;
    } catch (e) {
      passError = 'Could not load your Battle Pass: $e';
    } finally {
      passBusy = false;
      notifyListeners();
    }
  }

  /// Agents and accessories the active account owns (read once per session).
  Set<String> ownedExtras = {};
  /// Your copies of gun buddies: (instance id, buddy level id).
  List<(String, String)> buddyInstances = const [];
  String _extrasFor = '';

  /// Whose accessories [ownedExtras] are.
  String get extrasFor => _extrasFor;

  /// 42.0: the accessories of any signed-in account, asked for slowly (once a
  /// week for accounts that aren't open).
  Future<Set<String>> readExtras(RiotAccount a, Catalog catalog) async {
    await catalog.ensure('buddies');
    final out = <String>{};
    for (final e in const {
      'dd3bf334-87f3-40bd-b043-682a57a8dc3a': 'buddies',
      'd5f120f8-ff8c-4aac-92ea-f2b5acbe9475': 'sprays',
      '3f296c07-64c3-494c-923b-fe692a4fa1bd': 'playercards',
      'de7caa6b-adf7-4588-bbd1-143831e786c6': 'playertitles',
      '03a572de-4234-31ed-d344-ababa488f981': 'flex',
    }.entries) {
      for (final id in await client.ownedOf(a, e.key)) {
        final mapped = catalog.idForRiot(e.value, id);
        if (mapped != null) out.add(mapped);
      }
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    return out;
  }
  bool extrasBusy = false;

  /// Reads the account again now (owned items and new purchases).
  Future<void> checkPurchases(Catalog catalog) {
    _extrasFor = '';
    return loadOwnedExtras(catalog);
  }

  Future<void> loadOwnedExtras(Catalog catalog) async {
    final a = active;
    if (a == null || a.needsSignIn || extrasBusy || _extrasFor == a.puuid) return;
    extrasBusy = true;
    // Screens call this while building, so tell listeners after the frame.
    Future.microtask(notifyListeners);
    try {
      await Future.wait([for (final k in const ['buddies', 'agents']) catalog.ensure(k)]);
      final out = <String>{};
      const types = {
        '01bb38e1-da47-4e6a-9b3d-945fe4655707': 'agents',
        'dd3bf334-87f3-40bd-b043-682a57a8dc3a': 'buddies',
        'd5f120f8-ff8c-4aac-92ea-f2b5acbe9475': 'sprays',
        '3f296c07-64c3-494c-923b-fe692a4fa1bd': 'playercards',
        'de7caa6b-adf7-4588-bbd1-143831e786c6': 'playertitles',
        '03a572de-4234-31ed-d344-ababa488f981': 'flex',
      };
      try {
        buddyInstances = await client.instancesOf(a, 'dd3bf334-87f3-40bd-b043-682a57a8dc3a');
      } catch (_) {
        buddyInstances = const [];
      }
      for (final e in types.entries) {
        try {
          for (final id in await client.ownedOf(a, e.key)) {
            final mapped = catalog.idForRiot(e.value, id);
            if (mapped != null) out.add(mapped);
          }
        } catch (_) {}
      }
      // The five starting agents are everyone's and never show up as entitlements.
      for (final id in const ['9f0d8ba9-4140-b941-57d3-a7ad57c6b417', 'add6443a-41bd-e414-f6ad-e58d267f4e95', 'eb93336a-449b-9c1b-0a54-a891f7921d69',
          '569fdd95-4d10-43ab-ca70-79becc718b46', '320b2a48-4d9b-a075-30f1-1f93a9b638fa']) {
        out.add('agents:$id');
      }
      // Skin levels and chromas you already unlocked, so "Radianite to max" counts only what's left.
      final ups = <String>{};
      for (final type in [kSkinLevelType, kSkinChromaType]) {
        try {
          ups.addAll(await client.ownedOf(a, type));
        } catch (_) {}
      }
      ownedUpgrades = ups;
      ownedExtras = out;
      // Battle and event passes you own (premium), for purchase detection.
      final contracts = <String>{};
      try {
        for (final c in await client.ownedOf(a, 'f85cb6f7-33e5-4dc8-b609-ec7212301948')) {
          contracts.add('contract:$c');
        }
      } catch (_) {}
      try {
        await catalog.ensure('skins');
        final skins = {for (final l in ups) catalog.skinForLevel(l)}.whereType<String>();
        // The website would see everything as new: your device keeps track.
        if (ups.isNotEmpty && !a.linked) await _detect(a, {...out, ...skins, ...contracts}, catalog);
      } catch (e) {
        debugPrint('Purchase check failed: $e');
      }
      _extrasFor = a.puuid;
    } finally {
      extrasBusy = false;
      notifyListeners();
    }
  }

  /// Puts the Riot profile back to exactly what the account has: Locker and VP.
  Future<String> resetToAccount(AppData data, Catalog catalog) async {
    final a = active;
    if (a == null || data.profileId != a.puuid) return 'Switch to this account\'s Riot profile first.';
    busy = true;
    notifyListeners();
    try {
      await catalog.ensure('skins');
      final levels = await client.ownedSkinLevels(a);
      data.replaceOwned({for (final l in levels) catalog.skinForLevel(l)}.whereType<String>().toList());
      try {
        final w = await client.wallet(a);
        wallet = w;
        _keepWallet(a.puuid, w);
        data.setVp(w.vp);
      } catch (_) {}
      return 'Locker and VP now match ${a.riotId}.';
    } on RiotException catch (e) {
      return e.message;
    } catch (e) {
      return 'Could not read your account: $e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Adds every skin you own in VALORANT to your Locker.
  Future<String> importOwned(AppData data, Catalog catalog) async {
    final a = active;
    if (a == null) return 'Add a Riot account first.';
    busy = true;
    notifyListeners();
    try {
      await catalog.ensure('skins');
      final levels = await client.ownedSkinLevels(a);
      final skins = {for (final l in levels) catalog.skinForLevel(l)}.whereType<String>().toList();
      final added = data.addOwned(skins);
      return added == 0 ? 'Your Locker already has all ${skins.length} skins you own.' : 'Added $added owned skin${added == 1 ? '' : 's'} to your Locker.';
    } on RiotException catch (e) {
      return e.message;
    } catch (e) {
      return 'Could not read your skins: $e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
