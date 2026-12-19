// Real prices: no guessing anywhere.
//
// Order for one skin: your own price → Riot's price (the store's offer list,
// read with any signed-in Riot account) → op.gg's price (data/prices.json on
// the VALOWISH website, refreshed daily) → "Price unknown".
// Riot's offer list also says which skins can show up in the daily store
// ("in rotation").
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../config.dart';
import 'catalog.dart';

/// Why a skin has no VP price.
enum PriceState { known, notSold, unknown }

/// Standard Radianite costs when Riot's exact ones aren't known yet.
const kRpPerLevel = 10, kRpPerVariant = 15;

class PriceBook extends ChangeNotifier {
  PriceBook._();
  static final PriceBook instance = PriceBook._();

  /// Riot's offer list: item id (skin uuid, or kind:uuid for accessories) → VP.
  Map<String, int> riot = {};
  /// Radianite prices of skin level upgrades and chromas (level / chroma uuid → RP).
  Map<String, int> rp = {};
  /// Skins the daily store can sell (from the same list).
  Set<String> rotation = {};
  DateTime? riotAt;
  /// True once Riot's whole offer list was read (only then is "not in rotation" known).
  bool rotationFull = false;
  /// Why the last attempt to read Riot's price list failed ('' when it worked).
  String lastError = '';

  /// op.gg prices (skin uuid → VP) and editions (skin uuid → tier uuid).
  Map<String, int> shared = {};
  Map<String, String> sharedTiers = {};
  DateTime? sharedAt;

  bool _loaded = false, _fetching = false;

  /// For tests: start from known data.
  @visibleForTesting
  void seed({Map<String, int> riot = const {}, Map<String, int> shared = const {}, Set<String> rotation = const {}}) {
    this.riot = Map.of(riot);
    this.shared = Map.of(shared);
    this.rotation = Set.of(rotation);
    riotAt = riot.isEmpty ? null : DateTime.now();
    rotationFull = rotation.isNotEmpty;
    _loaded = true;
  }

  /// "Radianite to max" counts the variants (chromas) too, or only the levels.
  bool rpVariants = true;
  void setRpVariants(bool v) {
    rpVariants = v;
    _save();
    notifyListeners();
  }

  /// The real price of [id], or null when nobody knows it.
  int? price(String id) => riot[id] ?? shared[id];

  /// Where the price comes from: 'Riot', 'op.gg' or ''.
  String source(String id) => riot.containsKey(id) ? 'Riot' : shared.containsKey(id) ? 'op.gg' : '';

  /// Known only once Riot's offer list has been read on this device.
  bool get rotationKnown => rotationFull && rotation.length > 50;
  bool? inRotation(String skinId) => rotationKnown ? rotation.contains(skinId) : null;

  PriceState state(Item it, {num? custom}) {
    if (custom != null || price(it.id) != null) return PriceState.known;
    // Battle Pass, agent contract, event and free skins have no edition and aren't sold for VP.
    if (it.kind == 'skins' && it.tier.isEmpty && it.edition.isEmpty) return PriceState.notSold;
    return PriceState.unknown;
  }

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/prices_v1.json');

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map;
        riot = {for (final e in ((j['riot'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toInt()};
        rotation = {for (final x in (j['rotation'] as List? ?? const [])) '$x'};
        rp = {for (final e in ((j['rp'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toInt()};
        riotAt = DateTime.tryParse('${j['riotAt'] ?? ''}');
        rotationFull = j['rotationFull'] == true;
        // Before 1.5.1 the rotation could hold only today's offers: read the list again.
        if (!rotationFull) riotAt = null;
        shared = {for (final e in ((j['shared'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toInt()};
        sharedTiers = {for (final e in ((j['sharedTiers'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'};
        sharedAt = DateTime.tryParse('${j['sharedAt'] ?? ''}');
        rpVariants = j['rpVariants'] != false;
      }
    } catch (e) {
      debugPrint('Price cache unreadable: $e');
    }
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      await (await _file()).writeAsString(jsonEncode({
        'riot': riot, 'rp': rp, 'rotation': rotation.toList(), 'riotAt': riotAt?.toIso8601String(), 'rotationFull': rotationFull,
        'shared': shared, 'sharedTiers': sharedTiers, 'sharedAt': sharedAt?.toIso8601String(), 'rpVariants': rpVariants,
      }));
    } catch (_) {}
  }

  /// op.gg prices from the website (at most every 12 hours).
  Future<void> refreshShared({bool force = false}) async {
    await load();
    if (_fetching || (!force && sharedAt != null && DateTime.now().difference(sharedAt!) < const Duration(hours: 12))) return;
    _fetching = true;
    try {
      final r = await http.get(Uri.parse('${kWebsiteUrl}data/prices.json')).timeout(const Duration(seconds: 20));
      if (r.statusCode == 200) {
        final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
        shared = {for (final e in ((j['skins'] as Map?) ?? const {}).entries) '${e.key}'.toLowerCase(): (e.value as num).toInt()};
        sharedTiers = {for (final e in ((j['tiers'] as Map?) ?? const {}).entries) '${e.key}'.toLowerCase(): '${e.value}'.toLowerCase()};
        sharedAt = DateTime.now();
        await _save();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Shared prices unavailable: $e');
    } finally {
      _fetching = false;
    }
  }

  /// Riot's offer list is the same for everyone; once a day is plenty.
  bool get riotStale => riotAt == null || rp.isEmpty || DateTime.now().difference(riotAt!) > const Duration(hours: 24);

  /// Radianite to fully upgrade a skin: every level after the first and every
  /// chroma after the base one (variants only when [variants] is on). Riot's
  /// exact costs when its price list has been read; otherwise the standard
  /// costs (10 RP a level, 15 RP a variant). Null for anything but skins.
  int? rpToMax(Item skin, {Set<String> have = const {}, bool? variants}) {
    if (skin.kind != 'skins') return null;
    final withVariants = variants ?? rpVariants;
    var sum = 0;
    for (final l in skin.levels.skip(1)) {
      if (!have.contains(l.toLowerCase())) sum += rp[l.toLowerCase()] ?? kRpPerLevel;
    }
    // Every variant except the base one (not always listed first), each at
    // Riot's price or the standard 15 RP when Riot's list doesn't have it.
    for (final c in withVariants ? variantsOf(skin) : const <Chroma>[]) {
      if (have.contains(c.id.toLowerCase())) continue;
      final cost = rp[c.id.toLowerCase()] ?? 0;
      sum += cost > 0 ? cost : kRpPerVariant;
    }
    return sum;
  }

  /// A skin's paid variants: every chroma but the base one.
  static List<Chroma> variantsOf(Item skin) {
    if (skin.chromas.length < 2) return const [];
    final n = skin.name.trim().toLowerCase();
    final base = skin.chromas.firstWhere((c) => c.name.trim().toLowerCase() == n, orElse: () => skin.chromas.first);
    return [for (final c in skin.chromas) if (c.id != base.id) c];
  }

  /// The skin's Radianite cost uses standard costs for at least one upgrade.
  bool rpEstimated(Item skin) =>
      skin.levels.skip(1).any((l) => !rp.containsKey(l.toLowerCase())) || variantsOf(skin).any((c) => !rp.containsKey(c.id.toLowerCase()));

  /// Riot's whole offer list: real prices and the daily store's rotation.
  void setRiot(Map<String, int> prices, Set<String> inRotation, {Map<String, int> rp = const {}}) {
    if (prices.isEmpty) return;
    riot = {...riot, ...prices};
    if (rp.isNotEmpty) this.rp = rp;
    rotation = inRotation;
    rotationFull = true;
    riotAt = DateTime.now();
    lastError = '';
    _save();
    notifyListeners();
  }

  /// A few real prices seen elsewhere (today's offers, bundle items). Doesn't touch the rotation.
  void addRiotPrices(Map<String, int> prices) {
    if (prices.entries.every((e) => riot[e.key] == e.value)) return;
    riot = {...riot, ...prices};
    _save();
    notifyListeners();
  }

  void failed(String why) {
    lastError = why;
    notifyListeners();
  }
}
