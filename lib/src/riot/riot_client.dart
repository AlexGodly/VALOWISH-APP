// Optional Riot account access, the way VALORANT companion apps do it: you sign
// in on Riot's own login page, VALOWISH keeps the short-lived token it returns
// (on this device only, never synced) and reads your account with Riot's
// unofficial game endpoints. Riot can change these at any time.
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../platform/local_riot.dart';

const String kRiotLoginUrl = 'https://auth.riotgames.com/authorize'
    '?redirect_uri=https%3A%2F%2Fplayvalorant.com%2Fopt_in'
    '&client_id=play-valorant-web-prod'
    '&response_type=token%20id_token'
    '&nonce=1'
    '&scope=account%20openid';
const String kRiotRedirectPrefix = 'https://playvalorant.com/opt_in';

const String kVpCurrency = '85ad13f7-3d1b-5128-9eb2-7cd8ee0b5741';
const String kRadianiteCurrency = 'e59aa87c-4cbf-517a-5983-6e81511be9b7';
const String kKingdomCurrency = '85ca954a-41f2-ce94-9b45-8ca3dd39a00d';
const String kSkinLevelType = 'e7c63390-eda7-46e0-bb7a-a6abdacd2433';
const String kSkinChromaType = '3ad1b2b2-acdb-4524-852f-954a76ddae0a';

/// Riot item types → VALOWISH id prefixes (same as the website).
const Map<String, String> kRiotItemKinds = {
  kSkinLevelType: 'skins',
  'dd3bf334-87f3-40bd-b043-682a57a8dc3a': 'buddies',
  'd5f120f8-ff8c-4aac-92ea-f2b5acbe9475': 'sprays',
  '3f296c07-64c3-494c-923b-fe692a4fa1bd': 'playercards',
  'de7caa6b-adf7-4588-bbd1-143831e786c6': 'playertitles',
  '03a572de-4234-31ed-d344-ababa488f981': 'flex',
};

/// One thing Riot sells: what it is and its VP price.
class RiotOffer {
  RiotOffer(this.type, this.item, this.cost, [this.rp = 0]);
  final String type, item;
  final int cost;
  /// Radianite price (skin level upgrades and chromas).
  final int rp;
  String get kind => kRiotItemKinds[type] ?? '';
}

final String kRiotClientPlatform = base64.encode(utf8.encode(jsonEncode({
  'platformType': 'PC',
  'platformOS': 'Windows',
  'platformOSVersion': '10.0.19042.1.256.64bit',
  'platformChipset': 'Unknown',
})));

class RiotException implements Exception {
  RiotException(this.message, {this.expired = false});
  final String message;
  final bool expired;
  @override
  String toString() => message;
}

/// One signed-in Riot account on this device.
class RiotAccount {
  RiotAccount({required this.puuid, required this.gameName, required this.tagLine, required this.region,
      required this.accessToken, required this.idToken, required this.entitlementsToken, required this.expiresAt, this.cookies = '', this.linked = false});

  /// 33.0: an account that's signed in on another of your devices, shown on the
  /// website through it (riot_link.dart). It has no Riot login of its own.
  RiotAccount.linkedTo(this.puuid, this.gameName, this.tagLine, this.region)
      : accessToken = '$kLinked$puuid',
        idToken = '',
        entitlementsToken = '',
        expiresAt = 0,
        cookies = '',
        linked = true;
  static const kLinked = 'linked:';
  final bool linked;
  final String puuid, region, accessToken, idToken, entitlementsToken;
  final String gameName, tagLine;
  final int expiresAt;

  /// Riot's sign-in cookies (ssid and friends) for auth.riotgames.com, as a Cookie header.
  /// With them VALOWISH renews the hour-long login by itself, like Riot's own client.
  final String cookies;

  String get riotId => tagLine.isEmpty ? gameName : '$gameName#$tagLine';

  /// The current access token has run out (or will in the next minute).
  bool get expired => !linked && DateTime.now().millisecondsSinceEpoch > expiresAt - 60000;

  /// VALOWISH can renew this login on its own.
  bool get staysSignedIn => linked || cookies.contains('ssid=');

  /// Only a new sign-in helps: the token ran out and there is nothing to renew it with.
  bool get needsSignIn => expired && !staysSignedIn;

  /// Game servers: NA, LATAM and BR share the NA shard.
  String get shard => const {'latam': 'na', 'br': 'na'}[region] ?? region;
  String get pd => 'https://pd.$shard.a.pvp.net';

  RiotAccount copyWith({String? accessToken, String? idToken, String? entitlementsToken, int? expiresAt, String? cookies,
          String? gameName, String? tagLine}) =>
      RiotAccount(puuid: puuid, gameName: gameName ?? this.gameName, tagLine: tagLine ?? this.tagLine, region: region,
          accessToken: accessToken ?? this.accessToken, idToken: idToken ?? this.idToken,
          entitlementsToken: entitlementsToken ?? this.entitlementsToken, expiresAt: expiresAt ?? this.expiresAt,
          cookies: cookies ?? this.cookies, linked: linked);

  Map<String, dynamic> toJson() => {'puuid': puuid, 'gameName': gameName, 'tagLine': tagLine, 'region': region,
        'accessToken': accessToken, 'idToken': idToken, 'entitlementsToken': entitlementsToken, 'expiresAt': expiresAt,
        'cookies': cookies, if (linked) 'linked': true};
  factory RiotAccount.fromJson(Map j) => j['linked'] == true
      ? RiotAccount.linkedTo('${j['puuid']}', '${j['gameName'] ?? ''}', '${j['tagLine'] ?? ''}', '${j['region'] ?? 'eu'}')
      : RiotAccount(puuid: '${j['puuid']}', gameName: '${j['gameName'] ?? ''}',
      tagLine: '${j['tagLine'] ?? ''}', region: '${j['region'] ?? 'eu'}', accessToken: '${j['accessToken'] ?? ''}',
      idToken: '${j['idToken'] ?? ''}', entitlementsToken: '${j['entitlementsToken'] ?? ''}',
      expiresAt: (j['expiresAt'] as num?)?.toInt() ?? 0, cookies: '${j['cookies'] ?? ''}');
}

/// Cookie jar helpers for Riot's sign-in cookies ("a=1; b=2" strings).
class RiotCookies {
  static Map<String, String> parse(String jar) {
    final out = <String, String>{};
    for (final part in jar.split(';')) {
      final i = part.indexOf('=');
      if (i <= 0) continue;
      final k = part.substring(0, i).trim(), v = part.substring(i + 1).trim();
      if (k.isNotEmpty) out[k] = v;
    }
    return out;
  }

  static String join(Map<String, String> m) => [for (final e in m.entries) '${e.key}=${e.value}'].join('; ');

  /// Applies Set-Cookie headers (one string, as package:http joins them) to a jar.
  /// Expires dates hold commas, so cookies are found by "name=" at the start of each one.
  static String merge(String jar, String? setCookie) {
    if (setCookie == null || setCookie.isEmpty) return jar;
    final m = parse(jar);
    for (final c in RegExp(r'(?:^|,\s*)([A-Za-z0-9_\-]+)=([^;,]*)').allMatches(setCookie)) {
      final k = c.group(1)!, v = c.group(2)!.trim();
      if (v.isEmpty) {
        m.remove(k);
      } else {
        m[k] = v;
      }
    }
    return join(m);
  }
}

class StoreOffer {
  StoreOffer(this.itemId, this.cost, {this.discountedCost, this.discountPercent});
  final String itemId; // skin level uuid
  final int cost;
  final int? discountedCost, discountPercent;
}

/// One item in a featured bundle, with its real price on its own and in the bundle.
class BundleItem {
  BundleItem({required this.type, required this.item, required this.basePrice, required this.price, required this.discount, this.promo = false});
  final String type, item;
  final int basePrice, price, discount;
  /// Only available with the bundle (shown as "Included").
  final bool promo;
  String get kind => kRiotItemKinds[type] ?? '';
  Map<String, dynamic> toJson() => {'type': type, 'item': item, 'basePrice': basePrice, 'price': price, 'discount': discount, 'promo': promo};
  factory BundleItem.fromJson(Map j) => BundleItem(type: '${j['type']}', item: '${j['item']}', basePrice: (j['basePrice'] as num?)?.toInt() ?? 0,
      price: (j['price'] as num?)?.toInt() ?? 0, discount: (j['discount'] as num?)?.toInt() ?? 0, promo: j['promo'] == true);
}

/// A bundle as Riot sells it in the store right now.
class FeaturedBundle {
  FeaturedBundle({required this.id, required this.items, required this.baseTotal, required this.price, required this.discount,
      required this.secondsLeft, this.wholesaleOnly = false});
  final String id; // bundle uuid (valorant-api.com)
  final List<BundleItem> items;
  final int baseTotal, price, discount, secondsLeft;
  final bool wholesaleOnly;
  Map<String, dynamic> toJson() => {'id': id, 'items': [for (final i in items) i.toJson()], 'baseTotal': baseTotal, 'price': price,
        'discount': discount, 'secondsLeft': secondsLeft, 'wholesaleOnly': wholesaleOnly};
  factory FeaturedBundle.fromJson(Map j) => FeaturedBundle(id: '${j['id']}',
      items: [for (final i in (j['items'] as List? ?? const []).whereType<Map>()) BundleItem.fromJson(i)],
      baseTotal: (j['baseTotal'] as num?)?.toInt() ?? 0, price: (j['price'] as num?)?.toInt() ?? 0,
      discount: (j['discount'] as num?)?.toInt() ?? 0, secondsLeft: (j['secondsLeft'] as num?)?.toInt() ?? 0,
      wholesaleOnly: j['wholesaleOnly'] == true);
}

/// An accessory offer (paid in Kingdom Credits).
class AccessoryOffer {
  AccessoryOffer(this.type, this.item, this.cost);
  final String type, item;
  final int cost;
  String get kind => kRiotItemKinds[type] ?? '';
}

class Storefront {
  Storefront(this.daily, this.dailySecondsLeft, this.nightMarket, this.nightMarketSecondsLeft, this.fetchedAt,
      {this.bundles = const [], this.accessories = const [], this.accessorySecondsLeft});
  final List<StoreOffer> daily, nightMarket;
  final int dailySecondsLeft;
  final int? nightMarketSecondsLeft, accessorySecondsLeft;
  final DateTime fetchedAt;
  final List<FeaturedBundle> bundles;
  final List<AccessoryOffer> accessories;

  /// Seconds left now (the counts Riot gives are from when the store loaded).
  int left(int seconds) => seconds - DateTime.now().difference(fetchedAt).inSeconds;

  /// Parses Riot's storefront (v2 or v3 shape).
  static Storefront parse(Map j, {DateTime? at}) {
    int cost(dynamic c, [String currency = kVpCurrency]) => c is Map ? ((c[currency] as num?)?.toInt() ?? 0) : 0;
    String reward(Map offer) {
      final rewards = offer['Rewards'] as List? ?? const [];
      for (final r in rewards) {
        if (r is Map && (r['ItemTypeID'] == kSkinLevelType || rewards.length == 1)) return '${r['ItemID']}';
      }
      return '${offer['OfferID'] ?? ''}';
    }

    final panel = (j['SkinsPanelLayout'] as Map?) ?? const {};
    final daily = <StoreOffer>[];
    final offers = panel['SingleItemStoreOffers'];
    if (offers is List && offers.isNotEmpty) {
      for (final o in offers.whereType<Map>()) {
        daily.add(StoreOffer(reward(o), cost(o['Cost'])));
      }
    } else {
      for (final id in (panel['SingleItemOffers'] as List? ?? const [])) {
        daily.add(StoreOffer('$id', 0));
      }
    }
    final bonus = j['BonusStore'] as Map?;
    final night = <StoreOffer>[];
    for (final b in (bonus?['BonusStoreOffers'] as List? ?? const []).whereType<Map>()) {
      final offer = (b['Offer'] as Map?) ?? const {};
      night.add(StoreOffer(reward(offer), cost(offer['Cost']),
          discountedCost: cost(b['DiscountCosts']), discountPercent: (b['DiscountPercent'] as num?)?.toInt()));
    }
    final featured = (j['FeaturedBundle'] as Map?) ?? const {};
    final rawBundles = [
      ...(featured['Bundles'] as List? ?? const []),
      if ((featured['Bundles'] as List? ?? const []).isEmpty && featured['Bundle'] is Map) featured['Bundle'],
    ].whereType<Map>();
    final bundles = <FeaturedBundle>[];
    for (final b in rawBundles) {
      final items = <BundleItem>[];
      for (final it in (b['Items'] as List? ?? const []).whereType<Map>()) {
        final item = (it['Item'] as Map?) ?? const {};
        items.add(BundleItem(
          type: '${item['ItemTypeID'] ?? ''}'.toLowerCase(),
          item: '${item['ItemID'] ?? ''}'.toLowerCase(),
          basePrice: (it['BasePrice'] as num?)?.toInt() ?? 0,
          price: (it['DiscountedPrice'] as num?)?.toInt() ?? 0,
          discount: (((it['DiscountPercent'] as num?) ?? 0) * (((it['DiscountPercent'] as num?) ?? 0) <= 1 ? 100 : 1)).round(),
          promo: it['IsPromoItem'] == true,
        ));
      }
      final base = cost(b['TotalBaseCost']), price = cost(b['TotalDiscountedCost']);
      bundles.add(FeaturedBundle(
        id: '${b['DataAssetID'] ?? ''}'.toLowerCase(),
        items: items,
        baseTotal: base > 0 ? base : items.fold(0, (a, i) => a + i.basePrice),
        price: price > 0 ? price : items.fold(0, (a, i) => a + i.price),
        discount: (((b['TotalDiscountPercent'] as num?) ?? 0) * (((b['TotalDiscountPercent'] as num?) ?? 0) <= 1 ? 100 : 1)).round(),
        secondsLeft: (b['DurationRemainingInSeconds'] as num?)?.toInt() ?? 0,
        wholesaleOnly: b['WholesaleOnly'] == true,
      ));
    }
    final acc = (j['AccessoryStore'] as Map?) ?? const {};
    final accessories = <AccessoryOffer>[];
    for (final o in (acc['AccessoryStoreOffers'] as List? ?? const []).whereType<Map>()) {
      final offer = (o['Offer'] as Map?) ?? const {};
      final rs = (offer['Rewards'] as List? ?? const []).whereType<Map>().toList();
      if (rs.isEmpty) continue;
      final r = rs.first;
      accessories.add(AccessoryOffer('${r['ItemTypeID']}'.toLowerCase(), '${r['ItemID']}'.toLowerCase(), cost(offer['Cost'], kKingdomCurrency)));
    }
    return Storefront(daily, (panel['SingleItemOffersRemainingDurationInSeconds'] as num?)?.toInt() ?? 0, night,
        (bonus?['BonusStoreRemainingDurationInSeconds'] as num?)?.toInt(), at ?? DateTime.now(),
        bundles: bundles, accessories: accessories,
        accessorySecondsLeft: (acc['AccessoryStoreRemainingDurationInSeconds'] as num?)?.toInt());
  }
}

class Wallet {
  Wallet(this.vp, this.radianite, this.kingdom);
  final int vp, radianite, kingdom;
}

/// Gives up on a Riot request after [limit] so the app never waits forever.
class _TimeoutClient extends http.BaseClient {
  _TimeoutClient(this._inner, this.limit);
  final http.Client _inner;
  final Duration limit;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => _inner.send(request).timeout(limit,
      onTimeout: () => throw RiotException('Riot did not answer in time. Check your connection and try again.'));
}

/// 13.1.2: true on the Windows app, where the Riot Client's session can be used.
bool riotLocalHint = false;

class RiotClient {
  RiotClient({http.Client? client}) : _http = client ?? _TimeoutClient(http.Client(), const Duration(seconds: 25));
  final http.Client _http;
  http.Client get httpClient => _http;
  String? _clientVersion;

  /// Renews a login whose hour is up (set by RiotAccounts). Answers the account with fresh tokens.
  Future<RiotAccount> Function(RiotAccount)? refresher;

  /// [a], or the same account with a fresh token when its hour is up and it can be renewed.
  Future<RiotAccount> fresh(RiotAccount a) async {
    if (!a.expired) return a;
    if (refresher != null && a.staysSignedIn) a = await refresher!(a);
    if (!a.expired) return a;
    if (a.staysSignedIn) throw RiotException('Could not renew your Riot login for ${a.riotId}. Check your connection and try again.');
    throw RiotException('Your Riot login for ${a.riotId} expired. Sign in again.', expired: true);
  }

  /// Reads the tokens from the address Riot sends you back to after signing in.
  /// Accepts the whole address (any playvalorant.com language page), or just the part after #.
  static ({String access, String id, int expiresIn})? tokensFromRedirect(String url) {
    final clean = url.replaceAll(RegExp(r'\s+'), '');
    final at = clean.indexOf('access_token=');
    if (at < 0) return null;
    final hash = clean.lastIndexOf('#', at);
    final query = clean.lastIndexOf('?', at);
    final start = hash >= 0 ? hash + 1 : (query >= 0 ? query + 1 : at);
    final Map<String, String> q;
    try {
      q = Uri.splitQueryString(clean.substring(start));
    } catch (_) {
      return null;
    }
    final access = q['access_token'] ?? '', id = q['id_token'] ?? '';
    if (access.isEmpty) return null;
    return (access: access, id: id, expiresIn: int.tryParse(q['expires_in'] ?? '') ?? 3600);
  }

  Future<dynamic> _json(http.Response r, String what) async {
    if (r.statusCode == 400 || r.statusCode == 401 || r.statusCode == 403) {
      throw RiotException('Riot rejected the login for $what. Sign in again.', expired: true);
    }
    if (r.statusCode < 200 || r.statusCode >= 300) throw RiotException('Riot answered ${r.statusCode} for $what.');
    return r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
  }

  Future<String> _entitlements(String access) async {
    final ent = await _json(await _http.post(Uri.parse('https://entitlements.auth.riotgames.com/api/token/v1'),
        headers: {'Authorization': 'Bearer $access', 'Content-Type': 'application/json'}, body: '{}'), 'your entitlements') as Map;
    return '${ent['entitlements_token'] ?? ''}';
  }

  /// Renews a login with Riot's sign-in cookies, the way Riot's own client does:
  /// Riot answers the login page with a redirect that carries a new token.
  /// Throws RiotException(expired: true) when Riot wants a real sign-in again.
  Future<RiotAccount> reauth(RiotAccount a) async {
    final req = http.Request('GET', Uri.parse(kRiotLoginUrl))
      ..followRedirects = false
      ..headers.addAll({
        'Cookie': a.cookies,
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36',
        'Accept': 'text/html,application/xhtml+xml',
      });
    final r = await _http.send(req);
    await r.stream.drain<void>();
    final location = r.headers['location'] ?? '';
    final jar = RiotCookies.merge(a.cookies, r.headers['set-cookie']);
    if (tokensFromRedirect(location) == null) {
      if (r.statusCode >= 500 || r.statusCode == 429) throw RiotException('Riot answered ${r.statusCode} while renewing your login.');
      throw RiotException('Riot wants you to sign in to ${a.riotId} again.', expired: true);
    }
    return withTokens(a, location, jar);
  }

  /// [a] with the tokens from a Riot redirect address (and its cookies, when known).
  Future<RiotAccount> withTokens(RiotAccount a, String redirectUrl, String cookies) async {
    final t = tokensFromRedirect(redirectUrl)!;
    return a.copyWith(
      accessToken: t.access,
      idToken: t.id.isEmpty ? a.idToken : t.id,
      entitlementsToken: await _entitlements(t.access),
      expiresAt: DateTime.now().millisecondsSinceEpoch + t.expiresIn * 1000,
      cookies: cookies.isEmpty ? a.cookies : cookies,
    );
  }

  /// Completes a sign-in: entitlement token, Riot ID and region.
  /// [cookies] are Riot's sign-in cookies, when the app could read them (so it stays signed in).
  Future<RiotAccount> finishLogin(String redirectUrl, {String cookies = ''}) async {
    final t = tokensFromRedirect(redirectUrl);
    if (t == null) throw RiotException('That address has no Riot login in it. Copy the whole address after signing in.');
    final auth = {'Authorization': 'Bearer ${t.access}', 'Content-Type': 'application/json'};
    final entitlements = await _entitlements(t.access);
    final info = await _json(await _http.get(Uri.parse('https://auth.riotgames.com/userinfo'), headers: auth), 'your account') as Map;
    var region = 'eu';
    try {
      final geo = await _json(await _http.put(Uri.parse('https://riot-geo.pas.si.riotgames.com/pas/v1/product/valorant'),
          headers: auth, body: jsonEncode({'id_token': t.id})), 'your region') as Map;
      region = '${(geo['affinities'] as Map?)?['live'] ?? 'eu'}';
    } catch (_) {}
    final acct = (info['acct'] as Map?) ?? const {};
    return RiotAccount(
      puuid: '${info['sub']}',
      gameName: '${acct['game_name'] ?? 'Riot account'}',
      tagLine: '${acct['tag_line'] ?? ''}',
      region: region,
      accessToken: t.access,
      idToken: t.id,
      entitlementsToken: entitlements,
      expiresAt: DateTime.now().millisecondsSinceEpoch + t.expiresIn * 1000,
      cookies: cookies,
    );
  }

  Future<String> clientVersion() async {
    if (_clientVersion != null) return _clientVersion!;
    try {
      final r = await _http.get(Uri.parse('https://valorant-api.com/v1/version')).timeout(const Duration(seconds: 15));
      _clientVersion = '${((jsonDecode(r.body) as Map)['data'] as Map)['riotClientVersion']}';
    } catch (_) {
      _clientVersion = 'release-10.00-shipping-1-0000000';
    }
    return _clientVersion!;
  }

  Future<Map<String, String>> _headers(RiotAccount a) async {
    a = await fresh(a);
    return {
      'Authorization': 'Bearer ${a.accessToken}',
      'X-Riot-Entitlements-JWT': a.entitlementsToken,
      'X-Riot-ClientPlatform': kRiotClientPlatform,
      'X-Riot-ClientVersion': await clientVersion(),
      'Content-Type': 'application/json',
    };
  }

  static int _cost(dynamic cost) => cost is Map ? ((cost[kVpCurrency] as num?)?.toInt() ?? 0) : 0;

  Future<Storefront> storefront(RiotAccount a) async {
    final h = await _headers(a);
    var r = await _http.post(Uri.parse('${a.pd}/store/v3/storefront/${a.puuid}'), headers: h, body: '{}');
    if (r.statusCode == 404 || r.statusCode == 405) r = await _http.get(Uri.parse('${a.pd}/store/v2/storefront/${a.puuid}'), headers: h);
    return Storefront.parse(await _json(r, 'your store') as Map);
  }

  Future<Wallet> wallet(RiotAccount a) async {
    final j = await _json(await _http.get(Uri.parse('${a.pd}/store/v1/wallet/${a.puuid}'), headers: await _headers(a)), 'your wallet') as Map;
    final b = (j['Balances'] as Map?) ?? const {};
    int v(String k) => (b[k] as num?)?.toInt() ?? 0;
    return Wallet(v(kVpCurrency), v(kRadianiteCurrency), v(kKingdomCurrency));
  }

  /// Everything the store can sell, with Riot's real prices. The skins in it are
  /// the ones the daily store rotates through.
  Future<List<RiotOffer>> offers(RiotAccount a) async {
    final j = await _json(await _http.get(Uri.parse('${a.pd}/store/v1/offers/'), headers: await _headers(a)), 'the price list') as Map;
    return [
      for (final o in (j['Offers'] as List? ?? const []).whereType<Map>())
        for (final r in (o['Rewards'] as List? ?? const []).whereType<Map>().take(1))
          RiotOffer('${r['ItemTypeID']}'.toLowerCase(), '${r['ItemID']}'.toLowerCase(), _cost(o['Cost']),
              o['Cost'] is Map ? (((o['Cost'] as Map)[kRadianiteCurrency] as num?)?.toInt() ?? 0) : 0),
    ];
  }

  /// Everything of one Riot item type the account owns (agents, buddies, sprays…).
  Future<List<String>> ownedOf(RiotAccount a, String itemType) async {
    final j = await _json(await _http.get(Uri.parse('${a.pd}/store/v1/entitlements/${a.puuid}/$itemType'), headers: await _headers(a)),
        'your collection') as Map;
    return [for (final e in (j['Entitlements'] as List? ?? const []).whereType<Map>()) '${e['ItemID']}'.toLowerCase()];
  }

  /// Your own copies of one item type: (instance id, item id). Gun buddies
  /// need the copy: each copy goes on one gun at a time.
  Future<List<(String, String)>> instancesOf(RiotAccount a, String itemType) async {
    final j = await _json(await _http.get(Uri.parse('${a.pd}/store/v1/entitlements/${a.puuid}/$itemType'), headers: await _headers(a)),
        'your collection') as Map;
    return [
      for (final e in (j['Entitlements'] as List? ?? const []).whereType<Map>())
        if ('${e['InstanceID'] ?? ''}'.isNotEmpty) ('${e['InstanceID']}'.toLowerCase(), '${e['ItemID']}'.toLowerCase()),
    ];
  }

  /// Skin levels you own (map them to skins with the catalog).
  Future<List<String>> ownedSkinLevels(RiotAccount a) async {
    final j = await _json(await _http.get(Uri.parse('${a.pd}/store/v1/entitlements/${a.puuid}/$kSkinLevelType'), headers: await _headers(a)),
        'your skins') as Map;
    return [for (final e in (j['Entitlements'] as List? ?? const []).whereType<Map>()) '${e['ItemID']}'];
  }
}

// ---- Rank, matches and Battle Pass ----

class RankInfo {
  RankInfo({required this.tier, required this.rr, required this.peakTier, required this.wins, required this.games, required this.lastChange});
  final int tier, rr, peakTier, wins, games;
  final int? lastChange;
}

class MatchPlayer {
  MatchPlayer({required this.puuid, required this.name, required this.tag, required this.team, required this.party, required this.agent,
      required this.kills, required this.deaths, required this.assists, required this.score, required this.rounds, required this.tier});
  final String puuid, name, tag, team, party, agent;
  final int kills, deaths, assists, score, rounds, tier;
  String get riotId => tag.isEmpty ? name : '$name#$tag';
  double get acs => rounds == 0 ? 0 : score / rounds;
}

class MatchDetail {
  MatchDetail({required this.id, required this.map, required this.queue, required this.start, required this.lengthMs, required this.players,
      required this.teamRounds, required this.teamWon, this.raw = const {}});
  final String id, map, queue;
  /// Riot's full match details (rounds, kills, damage, economy) for match_stats.dart.
  final Map raw;
  final DateTime start;
  final int lengthMs;
  final List<MatchPlayer> players;
  final Map<String, int> teamRounds;
  final Map<String, bool> teamWon;

  MatchPlayer? player(String puuid) {
    for (final p in players) {
      if (p.puuid == puuid) return p;
    }
    return null;
  }

  /// Parties of two or more players, keyed by party id.
  Map<String, List<MatchPlayer>> get parties {
    final out = <String, List<MatchPlayer>>{};
    for (final p in players) {
      if (p.party.isNotEmpty) out.putIfAbsent(p.party, () => []).add(p);
    }
    out.removeWhere((_, v) => v.length < 2);
    return out;
  }

  static MatchDetail fromJson(Map j) {
    final info = (j['matchInfo'] as Map?) ?? const {};
    final teams = (j['teams'] as List? ?? const []).whereType<Map>();
    return MatchDetail(
      id: '${info['matchId'] ?? ''}',
      map: '${info['mapId'] ?? ''}',
      queue: '${info['queueID'] ?? ''}',
      start: DateTime.fromMillisecondsSinceEpoch((info['gameStartMillis'] as num?)?.toInt() ?? 0),
      lengthMs: (info['gameLengthMillis'] as num?)?.toInt() ?? 0,
      players: [
        for (final p in (j['players'] as List? ?? const []).whereType<Map>())
          MatchPlayer(
            puuid: '${p['subject']}',
            name: '${p['gameName'] ?? ''}',
            tag: '${p['tagLine'] ?? ''}',
            team: '${p['teamId'] ?? ''}',
            party: '${p['partyId'] ?? ''}',
            agent: '${p['characterId'] ?? ''}',
            kills: ((p['stats'] as Map?)?['kills'] as num?)?.toInt() ?? 0,
            deaths: ((p['stats'] as Map?)?['deaths'] as num?)?.toInt() ?? 0,
            assists: ((p['stats'] as Map?)?['assists'] as num?)?.toInt() ?? 0,
            score: ((p['stats'] as Map?)?['score'] as num?)?.toInt() ?? 0,
            rounds: ((p['stats'] as Map?)?['roundsPlayed'] as num?)?.toInt() ?? 0,
            tier: (p['competitiveTier'] as num?)?.toInt() ?? 0,
          ),
      ],
      teamRounds: {for (final t in teams) '${t['teamId']}': (t['roundsWon'] as num?)?.toInt() ?? 0},
      teamWon: {for (final t in teams) '${t['teamId']}': t['won'] == true},
      raw: j,
    );
  }
}

/// XP for one account level (every level costs the same since patch 2.0).
const int kXpPerLevel = 5000;

/// One match's XP: where it came from.
class XpGain {
  XpGain({required this.id, required this.at, required this.delta, required this.sources, required this.fromLevel, required this.toLevel});
  final String id;
  final DateTime? at;
  final int delta, fromLevel, toLevel;
  /// Source id (time-played, match-win, first-win-of-the-day…) → XP.
  final Map<String, int> sources;

  Map<String, dynamic> toJson() => {'id': id, 'at': at?.toIso8601String(), 'delta': delta, 'from': fromLevel, 'to': toLevel, 'sources': sources};
  factory XpGain.fromJson(Map j) => XpGain(
      id: '${j['id'] ?? ''}', at: DateTime.tryParse('${j['at'] ?? ''}'), delta: (j['delta'] as num?)?.toInt() ?? 0,
      fromLevel: (j['from'] as num?)?.toInt() ?? 0, toLevel: (j['to'] as num?)?.toInt() ?? 0,
      sources: {for (final e in asMapX(j['sources']).entries) '${e.key}': (e.value as num?)?.toInt() ?? 0});
}

Map asMapX(Object? v) => v is Map ? v : const {};

/// The account's level and XP, read from Riot.
class AccountXp {
  AccountXp({required this.level, required this.xp, required this.history, this.nextFirstWin});
  final int level, xp;
  final List<XpGain> history;
  final DateTime? nextFirstWin;

  int get toNext => (kXpPerLevel - xp).clamp(0, kXpPerLevel);
  double get progress => (xp / kXpPerLevel).clamp(0.0, 1.0);
  /// XP gained per source over the recent matches.
  Map<String, int> get bySource {
    final out = <String, int>{};
    for (final h in history) {
      for (final e in h.sources.entries) {
        out[e.key] = (out[e.key] ?? 0) + e.value;
      }
    }
    return out;
  }

  Map<String, dynamic> toJson() => {'level': level, 'xp': xp, 'nextFirstWin': nextFirstWin?.toIso8601String(), 'history': [for (final h in history) h.toJson()]};
  factory AccountXp.fromSaved(Map j) => AccountXp(
      level: (j['level'] as num?)?.toInt() ?? 0, xp: (j['xp'] as num?)?.toInt() ?? 0,
      nextFirstWin: DateTime.tryParse('${j['nextFirstWin'] ?? ''}'),
      history: [for (final h in (j['history'] as List? ?? const []).whereType<Map>()) XpGain.fromJson(h)]);

  /// Riot's account-xp answer.
  factory AccountXp.fromJson(Map j) {
    final p = asMapX(j['Progress']);
    final hist = <XpGain>[];
    for (final h in (j['History'] as List? ?? const []).whereType<Map>()) {
      final src = <String, int>{};
      for (final x in (h['XPSources'] as List? ?? const []).whereType<Map>()) {
        final id = '${x['ID'] ?? ''}';
        src[id] = (src[id] ?? 0) + ((x['Amount'] as num?)?.toInt() ?? 0);
      }
      hist.add(XpGain(
        id: '${h['ID'] ?? ''}',
        at: DateTime.tryParse('${h['MatchStart'] ?? ''}'),
        delta: (h['XPDelta'] as num?)?.toInt() ?? src.values.fold<int>(0, (a, b) => a + b),
        sources: src,
        fromLevel: (asMapX(h['StartProgress'])['Level'] as num?)?.toInt() ?? 0,
        toLevel: (asMapX(h['EndProgress'])['Level'] as num?)?.toInt() ?? 0,
      ));
    }
    hist.sort((a, b) => (b.at ?? DateTime(0)).compareTo(a.at ?? DateTime(0)));
    return AccountXp(
      level: (p['Level'] as num?)?.toInt() ?? 0,
      xp: (p['XP'] as num?)?.toInt() ?? 0,
      history: hist,
      nextFirstWin: DateTime.tryParse('${j['NextTimeFirstWinAvailable'] ?? ''}'),
    );
  }
}

/// Plain names for Riot's XP sources.
String xpSourceName(String id) => switch (id) {
      'time-played' => 'Time played',
      'match-win' => 'Match win',
      'first-win-of-the-day' => 'First win of the day',
      'match-complete' => 'Match complete',
      'round-win' => 'Rounds won',
      _ => id.isEmpty ? 'Other' : id.replaceAll('-', ' ').replaceFirstMapped(RegExp(r'^.'), (m) => m[0]!.toUpperCase()),
    };

class ContractProgress {
  ContractProgress(this.contractId, this.level, this.xpTowardNext);
  final String contractId;
  final int level, xpTowardNext;
}

class MissionProgress {
  MissionProgress(this.id, this.progress, this.complete, this.expires);
  final String id;
  final int progress;
  final bool complete;
  final DateTime? expires;
}

class ContractsState {
  ContractsState(this.contracts, this.missions, this.weeklyRefill);
  final List<ContractProgress> contracts;
  final List<MissionProgress> missions;
  final DateTime? weeklyRefill;
}

extension RiotGameData on RiotClient {
  String _shared(RiotAccount a) => 'https://shared.${a.shard}.a.pvp.net';

  // ------------------------------------------------------------------ loadout and settings

  /// Riot's loadout address moved between versions; the one that answered last time is tried first.
  static String _loadoutVersion = 'v3';
  static const _loadoutVersions = ['v3', 'v2'];
  String _loadoutUrl(RiotAccount a, String v) => '${a.pd}/personalization/$v/players/${a.puuid}/playerloadout';

  /// What the account has equipped: guns (skin, level, chroma, buddy), sprays, card and title.
  Future<Map> loadout(RiotAccount a) async {
    final h = await _headers(a);
    final order = [_loadoutVersion, ..._loadoutVersions.where((v) => v != _loadoutVersion)];
    http.Response? last;
    for (final v in order) {
      final r = await _http.get(Uri.parse(_loadoutUrl(a, v)), headers: h);
      if (r.statusCode == 404 || r.statusCode == 405) {
        last = r;
        continue;
      }
      _loadoutVersion = v;
      return await _json(r, 'your loadout') as Map;
    }
    throw RiotException('Riot didn\'t give your loadout (${last?.statusCode ?? 404}). Play or open VALORANT once on this account, then reload.');
  }

  /// Equips a loadout on the account (the same shape [loadout] returns).
  Future<Map> setLoadout(RiotAccount a, Map body) async {
    final h = await _headers(a);
    final order = [_loadoutVersion, ..._loadoutVersions.where((v) => v != _loadoutVersion)];
    http.Response? r;
    for (final v in order) {
      r = await _http.put(Uri.parse(_loadoutUrl(a, v)), headers: h, body: jsonEncode(body));
      if (r.statusCode != 404 && r.statusCode != 405) {
        _loadoutVersion = v;
        break;
      }
    }
    return await _json(r!, 'saving your loadout') as Map;
  }

  // ---------------------------------------------------------------- generic requests (4.0 features)

  /// GET a Riot JSON endpoint with this account's login.
  Future<dynamic> getJson(RiotAccount a, String url, String what) async => _json(await _http.get(Uri.parse(url), headers: await _headers(a)), what);

  /// Any player by Riot ID (9.0): the same lookup the Riot Client uses to add a
  /// friend by name. Answers {puuid, name, tag} or null when no player has it.
  Future<Map<String, String>?> lookupRiotId(RiotAccount a, String name, String tag) async {
    final u = Uri.https('api.account.riotgames.com', '/aliases/v1/aliases', {'gameName': name.trim(), 'tagLine': tag.trim().replaceAll('#', '')});
    final r = await _http.get(u, headers: await _headers(a));
    if (r.statusCode == 404) return null;
    final j = await _json(r, 'player lookup');
    if (j is! List || j.isEmpty) return null;
    final rows = j.whereType<Map>().toList();
    if (rows.isEmpty) return null;
    final m = rows.firstWhere((x) => (x['alias'] is Map) && (x['alias'] as Map)['active'] == true, orElse: () => rows.first);
    final al = m['alias'] is Map ? m['alias'] as Map : const {};
    final id = '${m['puuid'] ?? ''}';
    if (id.isEmpty) return null;
    return {'puuid': id, 'name': '${al['game_name'] ?? name}', 'tag': '${al['tag_line'] ?? tag}'};
  }

  /// GET that answers null for 404 (not in a party, no match…).
  Future<dynamic> getOrNull(RiotAccount a, String url, String what) async {
    final r = await _http.get(Uri.parse(url), headers: await _headers(a));
    if (r.statusCode == 404) return null;
    return _json(r, what);
  }

  Future<dynamic> postJson(RiotAccount a, String url, String what, [Object? body]) async =>
      _json(await _http.post(Uri.parse(url), headers: await _headers(a), body: body == null ? null : jsonEncode(body)), what);

  Future<dynamic> putJson(RiotAccount a, String url, String what, Object body) async =>
      _json(await _http.put(Uri.parse(url), headers: await _headers(a), body: jsonEncode(body)), what);

  Future<dynamic> deleteJson(RiotAccount a, String url, String what) async => _json(await _http.delete(Uri.parse(url), headers: await _headers(a)), what);

  /// This account's Riot headers (for hosts outside pd/glz, like the mailbox).
  Future<Map<String, String>> headersFor(RiotAccount a) => _headers(a);

  String glz(RiotAccount a) => 'https://glz-${a.region}-1.${a.shard}.a.pvp.net';
  String sharedHost(RiotAccount a) => 'https://shared.${a.shard}.a.pvp.net';

  // ---------------------------------------------------------------- favorites

  String _favUrl(RiotAccount a) => '${a.pd}/favorites/v1/players/${a.puuid}/favorites';

  /// The items you starred in VALORANT's Collection (skins, variants, cards,
  /// sprays, buddies), as Riot keeps them for the account. Lowercase item ids.
  Future<Set<String>> favorites(RiotAccount a) async {
    final j = await _get(a, _favUrl(a), 'your favorites');
    final out = <String>{};
    final fc = j['FavoritedContent'];
    if (fc is Map) {
      for (final e in fc.entries) {
        final v = e.value;
        final id = v is Map ? '${v['ItemID'] ?? v['FavoriteID'] ?? e.key}' : '${e.key}';
        if (id.isNotEmpty) out.add(_dashed(id).toLowerCase());
      }
    }
    return out;
  }

  /// Riot writes favorite ids without dashes in some places.
  static String _dashed(String id) {
    final h = id.replaceAll('-', '');
    if (h.length != 32) return id;
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// Riot's favorites as (item id, favorite id) pairs, both lowercase and dashed.
  Future<List<({String item, String fav})>> favoriteEntries(RiotAccount a) async {
    final j = await _get(a, _favUrl(a), 'your favorites');
    final out = <({String item, String fav})>[];
    final fc = j['FavoritedContent'];
    if (fc is Map) {
      for (final e in fc.entries) {
        final v = e.value;
        final item = v is Map ? '${v['ItemID'] ?? e.key}' : '${e.key}';
        final fav = v is Map ? '${v['FavoriteID'] ?? e.key}' : '${e.key}';
        out.add((item: _dashed(item).toLowerCase(), fav: fav));
      }
    }
    return out;
  }

  /// Stars or un-stars an item on the account, like the star in the game.
  /// 13.0: VALORANT stars a skin by one of its variants or levels, not by the
  /// skin's own id, so [ids] holds every id that means this item, best first:
  /// starring tries them in order; un-starring removes every star among them.
  Future<void> setFavorite(RiotAccount a, String itemId, bool on, {List<String> ids = const []}) async {
    final h = await _headers(a);
    final all = <String>{for (final x in [...ids, itemId]) if (x.isNotEmpty) x.toLowerCase()};
    if (on) {
      int? code;
      for (final id in all) {
        final r = await _http.post(Uri.parse(_favUrl(a)), headers: h, body: jsonEncode({'ItemID': id}));
        if (r.statusCode < 400) return;
        code = r.statusCode;
      }
      throw RiotException('Riot didn\'t save the star (${code ?? '?'}).');
    }
    final have = await favoriteEntries(a);
    var removed = false;
    for (final e in have.where((e) => all.contains(e.item))) {
      for (final x in {e.fav, e.fav.replaceAll('-', ''), e.item.replaceAll('-', '')}) {
        final r = await _http.delete(Uri.parse('${_favUrl(a)}/$x'), headers: h);
        if (r.statusCode < 400) {
          removed = true;
          break;
        }
      }
    }
    if (!removed && have.any((e) => all.contains(e.item))) throw RiotException('Riot didn\'t remove the star.');
  }

  // 13.1.2: Riot's settings service. The regional host for the account comes
  // first, then the other regions, then the old global hosts. A host that
  // can't be reached, or refuses the sign-in, is skipped for the next one.
  static String _prefsCluster(RiotAccount a) => switch (a.shard) { 'eu' => 'euc1', 'ap' => 'apse1', 'kr' => 'apne1', _ => 'usw2' };
  List<String> _prefsHosts(RiotAccount a) {
    final mine = _prefsCluster(a);
    return [
      for (final c in [mine, ...['euc1', 'usw2', 'apse1', 'apne1'].where((x) => x != mine)]) 'https://player-preferences-$c.pp.sgp.pvp.net/playerPref/v3',
      'https://playerpreferences.riotgames.com/playerPref/v3',
      'https://pprefsv2.riotgames.com/playerPref/v3',
    ];
  }

  /// The tokens for the settings service: the Riot Client's own session on this
  /// PC when it's the same account (Riot accepts that one everywhere), then the
  /// VALOWISH sign-in.
  static Map<String, String> _prefsHeaders = const {};
  Future<List<String>> _prefsTokens(RiotAccount a) async {
    final out = <String>[];
    final local = await localRiotSession();
    if (local != null && local.puuid.toLowerCase() == a.puuid.toLowerCase()) out.add('Bearer ${local.access}');
    final h = await _headers(a);
    _prefsHeaders = {for (final e in h.entries) if (e.key != 'Authorization') e.key: e.value};
    final mine = h['Authorization'];
    if (mine != null && !out.contains(mine)) out.add(mine);
    return out;
  }

  Future<http.Response> _prefs(RiotAccount a, Future<http.Response> Function(String host, String auth) call) async {
    http.Response? refused;
    var reached = false;
    for (final auth in await _prefsTokens(a)) {
      for (final h in _prefsHosts(a)) {
        try {
          final r = await call(h, auth).timeout(const Duration(seconds: 12));
          reached = true;
          if (r.statusCode == 401 || r.statusCode == 403) {
            refused = r;
            continue;
          }
          return r;
        } catch (_) {}
      }
    }
    if (refused != null) {
      throw RiotException(riotLocalHint ? 'Riot\'s settings service refused this sign-in. Open the Riot Client on your PC signed in to this account, then try again in the Windows app.'
          : 'Riot\'s settings service refused this sign-in. Sign in again, or open the VALOWISH Windows app with the Riot Client running.', expired: !riotLocalHint);
    }
    throw RiotException(reached ? 'Riot\'s settings service didn\'t answer. Try again in a moment.' : 'Couldn\'t reach Riot\'s settings service. Check your connection and try again.');
  }

  /// The in-game settings (crosshair, keybinds, sensitivity…) as Riot stores them: an opaque string.
  Future<String> settingsBlob(RiotAccount a) async {
    final r = await _prefs(a, (host, auth) => _http.get(Uri.parse('$host/getPreference/Ares.PlayerSettings'), headers: {..._prefsHeaders, 'Authorization': auth}));
    if (r.statusCode == 404) throw RiotException('Riot has no settings saved for this account yet. Open VALORANT once and try again.');
    final j = await _json(r, 'your in-game settings') as Map;
    final data = '${j['data'] ?? ''}';
    if (data.isEmpty) throw RiotException('Riot sent no settings for this account yet. Open VALORANT once and try again.');
    return data;
  }

  /// Puts a saved settings string back on the account.
  Future<void> restoreSettings(RiotAccount a, String blob) async {
    final r = await _prefs(a, (host, auth) => _http.put(Uri.parse('$host/savePreference'),
        headers: {..._prefsHeaders, 'Authorization': auth, 'Content-Type': 'application/json'},
        body: jsonEncode({'type': 'Ares.PlayerSettings', 'data': blob})));
    await _json(r, 'saving your in-game settings');
  }

  Future<Map> _get(RiotAccount a, String url, String what) async =>
      await _json(await _http.get(Uri.parse(url), headers: await _headers(a)), what) as Map;

  /// The current act (for the Battle Pass and this act's rank).
  Future<({String actId, String actName, DateTime? actEnd, DateTime? actStart})> currentAct(RiotAccount a) async {
    final j = await _get(a, '${_shared(a)}/content-service/v3/content', 'the current act');
    for (final s in (j['Seasons'] as List? ?? const []).whereType<Map>()) {
      if (s['IsActive'] == true && '${s['Type']}'.toLowerCase() == 'act') {
        return (actId: '${s['ID']}', actName: '${s['Name'] ?? ''}', actEnd: DateTime.tryParse('${s['EndTime'] ?? ''}'),
            actStart: DateTime.tryParse('${s['StartTime'] ?? ''}'));
      }
    }
    return (actId: '', actName: '', actEnd: null, actStart: null);
  }

  /// 11.0.2: every act with its episode, newest first: (id, "E9 · A3", start, end).
  Future<List<({String id, String name, DateTime start, DateTime end, bool active})>> acts(RiotAccount a) async {
    final j = await _get(a, '${_shared(a)}/content-service/v3/content', 'the acts');
    final seasons = (j['Seasons'] as List? ?? const []).whereType<Map>().toList();
    final episodes = [
      for (final x in seasons)
        if ('${x['Type']}'.toLowerCase() == 'episode') (name: '${x['Name'] ?? ''}', start: DateTime.tryParse('${x['StartTime']}'), end: DateTime.tryParse('${x['EndTime']}')),
    ];
    String roman(String s) {
      final m = RegExp(r'(\d+|[IVX]+)\s*$').firstMatch(s.trim());
      return m?.group(1) ?? s;
    }
    final out = <({String id, String name, DateTime start, DateTime end, bool active})>[];
    for (final x in seasons) {
      if ('${x['Type']}'.toLowerCase() != 'act') continue;
      final st = DateTime.tryParse('${x['StartTime']}'), en = DateTime.tryParse('${x['EndTime']}');
      if (st == null || en == null || st.isAfter(DateTime.now())) continue;
      final ep = episodes.where((e) => e.start != null && e.end != null && !st.isBefore(e.start!) && st.isBefore(e.end!)).firstOrNull;
      final epName = ep == null ? '' : 'E${roman(ep.name)}';
      out.add((id: '${x['ID']}', name: [if (epName.isNotEmpty) epName, 'A${roman('${x['Name'] ?? ''}')}'].join(' · '), start: st, end: en, active: x['IsActive'] == true));
    }
    out.sort((p, q) => q.start.compareTo(p.start));
    return out;
  }

  Future<RankInfo> rank(RiotAccount a, String actId) async {
    final j = await _get(a, '${a.pd}/mmr/v1/players/${a.puuid}', 'your rank');
    final comp = ((j['QueueSkills'] as Map?)?['competitive'] as Map?) ?? const {};
    final seasons = (comp['SeasonalInfoBySeasonID'] as Map?) ?? const {};
    final latest = (j['LatestCompetitiveUpdate'] as Map?) ?? const {};
    var peak = 0;
    for (final s in seasons.values.whereType<Map>()) {
      for (final k in ((s['WinsByTier'] as Map?) ?? const {}).keys) {
        final t = int.tryParse('$k') ?? 0;
        if (t > peak) peak = t;
      }
      final ct = (s['CompetitiveTier'] as num?)?.toInt() ?? 0;
      if (ct > peak) peak = ct;
    }
    final cur = (seasons[actId] as Map?) ?? const {};
    final tier = (cur['CompetitiveTier'] as num?)?.toInt() ?? (latest['TierAfterUpdate'] as num?)?.toInt() ?? 0;
    return RankInfo(
      tier: tier,
      rr: (cur['RankedRating'] as num?)?.toInt() ?? (latest['RankedRatingAfterUpdate'] as num?)?.toInt() ?? 0,
      peakTier: peak,
      wins: (cur['NumberOfWins'] as num?)?.toInt() ?? 0,
      games: (cur['NumberOfGames'] as num?)?.toInt() ?? 0,
      lastChange: (latest['RankedRatingEarned'] as num?)?.toInt(),
    );
  }

  Future<List<String>> matchIds(RiotAccount a, {int count = 12, int start = 0, String queue = ''}) async {
    final q = queue.isEmpty ? '' : '&queue=$queue';
    final j = await _get(a, '${a.pd}/match-history/v1/history/${a.puuid}?startIndex=$start&endIndex=${start + count}$q', 'your match history');
    return [for (final h in (j['History'] as List? ?? const []).whereType<Map>()) '${h['MatchID']}'];
  }

  /// 14.1: recent matches with their start time (ms since epoch), newest first.
  Future<List<({String id, int start})>> matchHistory(RiotAccount a, {int count = 15}) async {
    final j = await _get(a, '${a.pd}/match-history/v1/history/${a.puuid}?startIndex=0&endIndex=$count', 'your match history');
    return [
      for (final h in (j['History'] as List? ?? const []).whereType<Map>())
        if (h['MatchID'] != null) (id: '${h['MatchID']}', start: (h['GameStartTime'] as num?)?.toInt() ?? 0),
    ];
  }

  /// RR won or lost per competitive match (match id → RR).
  Future<Map<String, int>> rrChanges(RiotAccount a, {int count = 20}) async {
    final j = await _get(a, '${a.pd}/mmr/v1/players/${a.puuid}/competitiveupdates?startIndex=0&endIndex=$count&queue=competitive', 'your rank history');
    return {
      for (final m in (j['Matches'] as List? ?? const []).whereType<Map>())
        if (m['MatchID'] != null) '${m['MatchID']}': (m['RankedRatingEarned'] as num?)?.toInt() ?? 0,
    };
  }

  Future<Map> matchJson(RiotAccount a, String id) async => fillNames(a, await _get(a, '${a.pd}/match-details/v1/matches/$id', 'a match'));

  /// Riot leaves the name out of match details for players who hide it
  /// (streamer mode). Look their Riot ID up in the name service instead.
  Future<Map> fillNames(RiotAccount a, Map j) async {
    final players = (j['players'] as List? ?? const []).whereType<Map>().toList();
    final missing = [for (final p in players) if ('${p['gameName'] ?? ''}'.isEmpty) '${p['subject']}'];
    if (missing.isEmpty) return j;
    try {
      final r = await _http.put(Uri.parse('${a.pd}/name-service/v2/players'), headers: await _headers(a), body: jsonEncode(missing));
      if (r.statusCode != 200) return j;
      final names = {
        for (final n in (jsonDecode(utf8.decode(r.bodyBytes)) as List).whereType<Map>()) '${n['Subject']}': n,
      };
      for (final p in players) {
        final n = names['${p['subject']}'];
        if (n != null && '${p['gameName'] ?? ''}'.isEmpty && '${n['GameName'] ?? ''}'.isNotEmpty) {
          p['gameName'] = n['GameName'];
          p['tagLine'] = n['TagLine'];
        }
      }
    } catch (_) {}
    return j;
  }

  /// Account level and XP: the current level, XP into it, and the XP each recent match gave.
  Future<AccountXp> accountXp(RiotAccount a) async => AccountXp.fromJson(await _get(a, '${a.pd}/account-xp/v1/players/${a.puuid}', 'your account level'));

  /// Daily checkpoints: four milestones of four round wins each (0–4 progress per milestone).
  Future<List<int>> dailyTicket(RiotAccount a) async {
    final j = await _get(a, '${a.pd}/daily-ticket/v1/${a.puuid}', 'your daily checkpoints');
    final m = ((j['DailyRewards'] as Map?)?['Milestones'] as List? ?? const []).whereType<Map>();
    return [for (final x in m) (x['Progress'] as num?)?.toInt() ?? 0];
  }

  Future<ContractsState> contracts(RiotAccount a) async {
    final j = await _get(a, '${a.pd}/contracts/v1/contracts/${a.puuid}', 'your Battle Pass');
    final meta = (j['MissionMetadata'] as Map?) ?? const {};
    return ContractsState(
      [
        for (final c in (j['Contracts'] as List? ?? const []).whereType<Map>())
          ContractProgress('${c['ContractDefinitionID']}', (c['ProgressionLevelReached'] as num?)?.toInt() ?? 0,
              (c['ProgressionTowardsNextLevel'] as num?)?.toInt() ?? 0),
      ],
      [
        for (final m in (j['Missions'] as List? ?? const []).whereType<Map>())
          MissionProgress('${m['ID']}', ((m['Objectives'] as Map?)?.values.whereType<num>().fold<num>(0, (a, b) => a + b) ?? 0).toInt(),
              m['Complete'] == true, DateTime.tryParse('${m['ExpirationTime'] ?? ''}')),
      ],
      DateTime.tryParse('${meta['WeeklyRefillTime'] ?? ''}'),
    );
  }
}
