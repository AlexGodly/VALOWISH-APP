import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'big_store.dart';
import 'people.dart' show cleanName, kNameLength;
import '../engine/engine.dart' as eng;
import '../engine/engine.dart' show FirstOrNone;
import 'json_util.dart';

/// The website's blank() — the shape every saved VALOWISH copy has.
Map<String, dynamic> blankData() => <String, dynamic>{
      'wishlist': <dynamic>[], 'owned': <dynamic>[], 'priority': <dynamic>[], 'favorites': <dynamic>[],
      'prices': <String, dynamic>{}, 'tiers': <String, dynamic>{}, 'name': '', 'vp': 0,
      'rarityPrices': <String, dynamic>{'Select': 875, 'Deluxe': 1275, 'Premium': 1775, 'Exclusive': 2175, 'Ultra': 2475},
      'history': <dynamic>[], 'notes': <String, dynamic>{}, 'tags': <String, dynamic>{}, 'acquired': <String, dynamic>{},
      'loadouts': <dynamic>[], 'goals': <dynamic>[], 'buyingPlans': <dynamic>[], 'priorityViews': <String, dynamic>{},
      'bundleContents': <String, dynamic>{}, 'bundleEdits': <String, dynamic>{}, 'customLists': <dynamic>[], 'skinCups': <dynamic>[], 'storeDraws': <dynamic>[], 'minigames': <String, dynamic>{}, 'cardBook': <String, dynamic>{}, 'tierLists': <dynamic>[], 'bundleReserve': <dynamic>[], 'purchases': <dynamic>[],
      'storeDecisionRules': <String, dynamic>{'skipOwned': true, 'flagWishlist': true, 'flagPriority': true, 'flagPlan': true, 'vpThreshold': 0},
      'preferences': <String, dynamic>{'density': 'comfortable', 'reducedMotion': false, 'pageSize': 18, 'view': 'grid'},
      'strategy': eng.defaultStrategy(),
    };

/// Fill in anything missing without touching fields this app doesn't know about,
/// so data written by the website always survives a round trip through the app.
Map<String, dynamic> ensureShape(dynamic raw) {
  final out = _shapeProfile(raw);
  final rp = raw is Map ? raw['riotProfiles'] : null;
  final profiles = <String, dynamic>{};
  if (rp is Map) {
    for (final e in rp.entries) {
      final v = e.value;
      if (v is! Map) continue;
      profiles['${e.key}'] = {...Map<String, dynamic>.from(v), 'data': _shapeProfile(v['data'])};
    }
  }
  out.remove('riotProfiles');
  if (profiles.isNotEmpty) out['riotProfiles'] = tidyJson(profiles);
  return out;
}

/// One profile's data (the VALOWISH profile or a Riot profile).
Map<String, dynamic> _shapeProfile(dynamic raw) {
  final a = raw is Map ? Map<String, dynamic>.from(eng.deepCopy(raw) as Map) : <String, dynamic>{};
  a.remove('riotProfiles');
  final b = blankData();
  final out = <String, dynamic>{...b, ...a};
  for (final k in ['wishlist', 'owned', 'priority', 'favorites']) {
    out[k] = asIds(a[k]);
  }
  for (final k in ['prices', 'tiers', 'notes', 'tags', 'acquired', 'priorityViews', 'bundleContents', 'bundleEdits']) {
    out[k] = a[k] is Map ? asMap(a[k]) : <String, dynamic>{};
  }
  for (final k in ['history', 'loadouts', 'goals', 'buyingPlans', 'tierLists', 'bundleReserve', 'purchases', 'customLists', 'skinCups', 'storeDraws']) {
    out[k] = a[k] is List ? List<dynamic>.from(a[k] as List) : <dynamic>[];
  }
  out['rarityPrices'] = {...(b['rarityPrices'] as Map<String, dynamic>), ...asMap(a['rarityPrices'])};
  out['preferences'] = {...(b['preferences'] as Map<String, dynamic>), ...asMap(a['preferences'])};
  final vp = a['vp'];
  out['vp'] = vp is num && vp.isFinite ? math.max<num>(0, vp) : (num.tryParse('${vp ?? ''}') ?? 0);
  out['name'] = a['name'] is String ? a['name'] : '';
  out['strategy'] = eng.cleanStrategy(a['strategy'], a['storeDecisionRules']);
  // Since 3.7.0 the default purchase rules are "VALOWISH" (once per profile).
  final prefs = asMap(out['preferences']);
  out['strategy'] = eng.applyValowishDefault(out['strategy'] as Map<String, dynamic>, prefs);
  out['preferences'] = prefs;
  out.remove('undoStack');
  out.remove('redoStack');
  return tidyJson(out) as Map<String, dynamic>;
}

/// What goes to the cloud: the same as the website's payloadOf().
Map<String, dynamic> payloadOf(Map<String, dynamic> db) => ensureShape(db);

String todayUtc([DateTime? t]) => (t ?? DateTime.now()).toUtc().toIso8601String().substring(0, 10);

class AppData extends ChangeNotifier {
  static const String storageKey = 'valowish_app_data_v1';
  static const String editClockKey = 'valowish_app_edit_clock_v1';
  SharedPreferences? _prefs;
  static const String profileKey = 'valowish_active_profile_v1';

  /// Everything that syncs: the VALOWISH profile plus `riotProfiles`.
  Map<String, dynamic> root = ensureShape(null);

  /// '' = the VALOWISH profile, otherwise a Riot account's puuid.
  String profileId = '';
  String lastLocalEdit = '';

  Map<String, dynamic> get riotProfiles => asMap(root['riotProfiles']);

  /// The active profile's data. Every list, rule and purchase reads and writes here.
  Map<String, dynamic> get db {
    if (profileId.isEmpty) return root;
    final p = root['riotProfiles'] is Map ? (root['riotProfiles'] as Map)[profileId] : null;
    if (p is Map && p['data'] is Map) return p['data'] as Map<String, dynamic>;
    return root;
  }

  set db(Map<String, dynamic> v) {
    if (profileId.isEmpty || !riotProfiles.containsKey(profileId)) {
      final rp = root['riotProfiles'];
      root = v;
      if (rp != null) root['riotProfiles'] = rp;
    } else {
      ((root['riotProfiles'] as Map)[profileId] as Map)['data'] = v;
    }
  }

  /// Agents and accessories the Riot account owns (set up in main.dart).
  static Set<String> Function()? extraOwned;

  /// Owned in the Locker, or (on a Riot profile) bought on the account:
  /// accessories and agents count too, wherever they show up.
  // The Locker as a set, rebuilt only when the list changes (owns() is called
  // thousands of times by Insights, filters and grids; copying and scanning the
  // whole list each time made them lag).
  Object? _ownSrc;
  int _ownLen = -1;
  Set<String> _ownSet = const {};
  Set<String> get ownedSet {
    final raw = db['owned'];
    final len = raw is List ? raw.length : -1;
    if (!identical(raw, _ownSrc) || len != _ownLen) {
      _ownSrc = raw;
      _ownLen = len;
      _ownSet = asIds(raw).toSet();
    }
    return _ownSet;
  }

  bool owns(String id) => ownedSet.contains(id) || (isRiotProfile && (extraOwned?.call().contains(id) ?? false));

  bool get isRiotProfile => profileId.isNotEmpty && riotProfiles.containsKey(profileId);
  String get profileName => isRiotProfile ? '${asMap(riotProfiles[profileId])['riotId'] ?? 'Riot account'}' : 'VALOWISH';

  /// Makes sure a Riot account has its own profile (Locker, wishlist, rules…).
  void ensureRiotProfile(String puuid, String riotId, String region, {String? device}) {
    final rp = riotProfiles;
    final cur = asMap(rp[puuid]);
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    // Last sign-in (day and device type) so every device and the website can show the account's status.
    if (cur.isNotEmpty && cur['riotId'] == riotId && cur['region'] == region && (device == null || (cur['lastSeen'] == today && cur['device'] == device))) return;
    rp[puuid] = {...cur, 'riotId': riotId, 'region': region, 'createdAt': cur['createdAt'] ?? DateTime.now().toUtc().toIso8601String(),
      if (device != null) 'lastSeen': today,
      if (device != null) 'device': device,
      'data': cur['data'] ?? blankData()};
    root['riotProfiles'] = rp;
    root = ensureShape(root);
    _persist();
    notifyListeners();
    onLocalChange?.call();
  }

  /// 36.0: lists belong to Riot accounts. '' (your own lists) is only for
  /// someone without one.
  String _pick(String id) {
    final rp = riotProfiles;
    if (id.isNotEmpty && rp.containsKey(id)) return id;
    if (rp.isEmpty) return '';
    for (final x in asList(root['riotOrder'])) {
      if (rp.containsKey('$x')) return '$x';
    }
    return rp.keys.first;
  }

  /// Keeps a choice about the old lists: deleted ones that an older device
  /// brings back go again, until there's no Riot account anymore.
  void _settle() {
    profileId = _pick(profileId);
    if (root['listsGone'] == null) return;
    if (riotProfiles.isEmpty) {
      root.remove('listsGone');
    } else if (ownLists.isNotEmpty) {
      keepOld(root);
      _blankOwn();
    }
  }

  static const kOldLists = 'valowish_old_lists_v1';

  /// 42.1: a copy of the old lists on this device before they go again.
  void keepOld(Map root) {
    if (_prefs == null || !kOwnLists.keys.any((k) => root[k] is List && (root[k] as List).isNotEmpty) || BigStore.instance.getString(kOldLists) != null) return;
    unawaited(BigStore.instance.setString(kOldLists, jsonEncode({'at': DateTime.now().toUtc().toIso8601String(), for (final k in kOwnLists.keys) if (root[k] is List && (root[k] as List).isNotEmpty) k: root[k]})));
  }

  static const kOwnLists = {
    'wishlist': 'wishlist item', 'owned': 'Locker item', 'priority': 'priority', 'favorites': 'favorite', 'loadouts': 'loadout', 'gearPresets': 'gear preset',
    'buyingPlans': 'buying plan', 'goals': 'saving goal', 'bundleReserve': 'bundle reserve', 'tierLists': 'tier list', 'customLists': 'list', 'skinCups': 'World Cup', 'storeDraws': 'store draw', 'purchases': 'purchase',
  };

  /// What your lists without a Riot account hold: kind and how many.
  Map<String, int> get ownLists => {for (final k in kOwnLists.keys) if (root[k] is List && (root[k] as List).isNotEmpty) k: (root[k] as List).length};

  /// Lists that no account uses.
  bool get oldListsWaiting => riotProfiles.isNotEmpty && ownLists.isNotEmpty;

  /// 38.0: only asked about when you make lists first and link your first Riot
  /// account later. Everyone who already had both finds them in Settings.
  bool get askOldLists => oldListsWaiting && root['listsFirst'] == true;

  /// Remembers that you started without a Riot account ([listsFirst] true), and
  /// that you were asked (false).
  void noteOwnLists() {
    if (riotProfiles.isEmpty && ownLists.isNotEmpty && root['listsFirst'] == null) {
      root['listsFirst'] = true;
      save();
    }
  }

  void _blankOwn() {
    final b = blankData();
    for (final k in [...kOwnLists.keys, 'prices', 'tiers', 'notes', 'tags', 'acquired', 'priorityViews', 'history', 'strategy', 'gearSnapshot']) {
      if (b.containsKey(k)) {
        root[k] = b[k];
      } else {
        root.remove(k);
      }
    }
  }

  /// Deletes them everywhere: this device, your account and, when they sync
  /// next, your other devices.
  void deleteOwnLists() {
    _blankOwn();
    root['listsGone'] = DateTime.now().toUtc().toIso8601String();
    root.remove('listsFirst');
    save();
  }

  /// Moves them into a Riot account (what it already has stays).
  void moveOwnLists(String puuid) {
    if (!riotProfiles.containsKey(puuid)) return;
    copyBetween('', puuid, {'wishlist', 'priority', 'favorites', 'owned', 'tierLists', 'buyingPlans', 'loadouts', 'customLists', 'skinCups', 'storeDraws', 'goals', 'bundleReserve', 'notes', 'prices', 'gearPresets', 'purchases'});
    deleteOwnLists();
  }

  void switchProfile(String id) {
    profileId = _pick(id);
    _undo.clear();
    _redo.clear();
    _lastSnap = _snap();
    _prefs?.setString(profileKey, profileId);
    notifyListeners();
  }

  /// Removes a Riot profile and its data (from every device, after sync).
  void deleteRiotProfile(String puuid) {
    final rp = riotProfiles..remove(puuid);
    if (rp.isEmpty) {
      root.remove('riotProfiles');
    } else {
      root['riotProfiles'] = rp;
    }
    if (profileId == puuid || rp.isEmpty) switchProfile('');
    save();
  }

  /// Empties a Riot profile's lists but keeps it linked.
  void clearRiotProfileData(String puuid) {
    final rp = riotProfiles;
    final cur = asMap(rp[puuid]);
    if (cur.isEmpty) return;
    rp[puuid] = {...cur, 'data': blankData()};
    root['riotProfiles'] = rp;
    root = ensureShape(root);
    save();
  }

  /// Purchases VALOWISH saw on a Riot account, saved with that Riot profile so
  /// they sync to the website and your other devices. Returns how many were new.
  int importRiotPurchases(String puuid, List<Map<String, dynamic>> detected, String Function(String id) nameOf) {
    final rp = root['riotProfiles'];
    if (rp is! Map || rp[puuid] is! Map) return 0;
    final prof = rp[puuid] as Map;
    if (prof['data'] is! Map) return 0;
    final data = prof['data'] as Map;
    final list = data['purchases'] is List ? data['purchases'] as List : <dynamic>[];
    final ids = {for (final r in list.whereType<Map>()) '${r['id']}'};
    var n = 0;
    for (final x in detected.reversed) {
      final itemId = '${x['itemId'] ?? ''}';
      if (itemId.isEmpty) continue;
      final key = 'riot-${(itemId.startsWith('battlepass:') ? itemId.split(':').take(2).join(':') : itemId).hashCode.toUnsigned(32).toRadixString(36)}-${'${x['date']}'.hashCode.toUnsigned(32).toRadixString(36)}';
      if (ids.contains(key)) continue;
      final dt = DateTime.tryParse('${x['date']}') ?? DateTime.now();
      // Already logged by hand around then: keep yours.
      final base = itemId.startsWith('battlepass:') ? itemId.split(':').take(2).join(':') : itemId;
      final dup = list.whereType<Map>().any((r) {
        final rid = '${r['itemId'] ?? ''}';
        final same = rid == itemId || (rid.startsWith('battlepass:') && rid.split(':').take(2).join(':') == base);
        return same && ((DateTime.tryParse('${r['date']}') ?? DateTime(2000)).difference(dt).inDays.abs() <= 2);
      });
      if (dup) continue;
      final from = '${x['from'] ?? ''}';
      final source = switch (from) {
        'Daily Store' => 'daily',
        'Night Market' => 'night',
        'Accessory Store' => 'accessories',
        'Bundle' => 'bundle',
        'Battle Pass' => 'battlepass',
        _ => '',
      };
      list.insert(0, {
        'id': key, 'itemId': itemId, 'name': '${x['name'] ?? nameOf(itemId)}', 'price': (x['price'] as num?) ?? 0,
        'date': dt.toUtc().toIso8601String(), 'storeDate': '', 'prev': null, 'logged': true,
        if (x['currency'] == 'kc') 'currency': 'kc',
        if (source.isNotEmpty) 'source': source,
      });
      ids.add(key);
      n++;
    }
    if (n > 0) {
      data['purchases'] = list;
      save();
    }
    return n;
  }

  Map<String, dynamic> profileData(String id) {
    if (id.isEmpty) return root;
    return asMap(asMap(riotProfiles[id])['data']);
  }

  /// Copies lists between profiles. [replace] overwrites, otherwise it adds what's missing.
  int copyBetween(String from, String to, Set<String> parts, {bool replace = false}) {
    if (from == to) return 0;
    final src = eng.deepCopy(profileData(from)) as Map<String, dynamic>;
    final dst = eng.deepCopy(profileData(to)) as Map<String, dynamic>;
    var n = 0;
    void ids(String k) {
      final a = asIds(src[k]), b = asIds(dst[k]);
      final merged = replace ? a : [...b, ...a.where((x) => !b.contains(x))];
      n += merged.length - (replace ? 0 : b.length);
      dst[k] = merged;
    }
    void byId(String k) {
      final a = (src[k] as List? ?? const []).whereType<Map>().toList();
      final b = (dst[k] as List? ?? const []).whereType<Map>().toList();
      final have = b.map((x) => '${x['id']}').toSet();
      final add = a.where((x) => replace || !have.contains('${x['id']}')).toList();
      n += add.length;
      dst[k] = replace ? add : [...b, ...add];
    }
    void obj(String k) {
      final a = asMap(src[k]), b = asMap(dst[k]);
      n += a.length;
      dst[k] = replace ? a : {...a, ...b};
    }
    for (final part in parts) {
      switch (part) {
        case 'wishlist':
          ids('wishlist');
        case 'priority':
          ids('priority');
          obj('priorityViews');
          obj('tiers');
        case 'favorites':
          ids('favorites');
        case 'owned':
          ids('owned');
        case 'tierLists':
          byId('tierLists');
        case 'buyingPlans':
          byId('buyingPlans');
        case 'loadouts':
          byId('loadouts');
        case 'customLists':
          byId('customLists');
        case 'skinCups':
          byId('skinCups');
        case 'storeDraws':
          byId('storeDraws');
        case 'gearPresets':
          byId('gearPresets');
        case 'purchases':
          byId('purchases');
        case 'goals':
          byId('goals');
        case 'bundleReserve':
          byId('bundleReserve');
        case 'notes':
          obj('notes');
          obj('tags');
        case 'prices':
          obj('prices');
        case 'strategy':
          final sp = (asMap(src['strategy'])['presets'] as List? ?? const []).whereType<Map>().toList();
          final ds = asMap(dst['strategy']);
          final dp = (ds['presets'] as List? ?? const []).whereType<Map>().toList();
          final have = dp.map((x) => '${x['id']}').toSet();
          final add = sp.where((x) => replace || !have.contains('${x['id']}')).toList();
          n += add.length;
          ds['presets'] = replace ? add : [...dp, ...add];
          if (replace) ds['activeId'] = asMap(src['strategy'])['activeId'];
          dst['strategy'] = ds;
      }
    }
    if (to.isEmpty) {
      final rp = root['riotProfiles'];
      root = dst;
      if (rp != null) root['riotProfiles'] = rp;
    } else {
      final rp = riotProfiles;
      rp[to] = {...asMap(rp[to]), 'data': dst};
      root['riotProfiles'] = rp;
    }
    save();
    return n;
  }

  /// A Riot profile's Locker follows the skins the account owns (other kinds stay as you set them).
  void setOwnedSkins(List<String> skins) {
    final keep = owned.where((i) => i.contains(':')).toList();
    final next = [...skins, ...keep];
    if (listEquals(next.toSet().toList()..sort(), owned.toSet().toList()..sort())) return;
    db['owned'] = next;
    save();
  }

  /// Exactly these skins owned (keeps owned accessories), even if you added others by hand.
  void replaceOwned(List<String> skins) {
    final keep = owned.where((i) => i.contains(':')).toList();
    db['owned'] = [...skins.toSet(), ...keep];
    _history('Locker reset to the Riot account', 'owned', skins.isEmpty ? '' : skins.first);
    save();
  }

  /// Set by the cloud layer: called after every local change.
  VoidCallback? onLocalChange;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    await BigStore.instance.load();
    final raw = BigStore.instance.getString(storageKey);
    if (raw != null) {
      try {
        root = ensureShape(jsonDecode(raw));
      } catch (_) {
        await BigStore.instance.setString('${storageKey}_unreadable_${DateTime.now().millisecondsSinceEpoch}', raw);
        root = ensureShape(null);
      }
    }
    profileId = _prefs!.getString(profileKey) ?? '';
    _settle();
    lastLocalEdit = _prefs!.getString(editClockKey) ?? '';
    _lastSnap = _snap();
    notifyListeners();
  }

  SharedPreferences? get prefs => _prefs;

  Future<void> _persist() async {
    await BigStore.instance.setString(storageKey, jsonEncode(root));
  }

  /// Replace everything (cloud restore / merge). Does not count as a local edit.
  void replace(Map<String, dynamic> next) {
    root = ensureShape(next);
    _settle();
    _lastSnap = _snap();
    _persist();
    notifyListeners();
  }

  // ---- Undo / redo of collection changes (like the website: up to 50 steps,
  // kept on this device for the current profile, not synced) ----
  static const _undoKeys = ['wishlist', 'owned', 'priority', 'favorites', 'prices', 'tiers', 'priorityViews', 'vp', 'buyingPlans', 'bundleReserve', 'tierLists'];
  final List<(String, String)> _undo = [], _redo = [];
  String? _lastSnap;
  String _snap() => jsonEncode({for (final k in _undoKeys) k: db[k]});
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  String get undoLabel => _undo.isEmpty ? '' : _undo.last.$1;
  String get redoLabel => _redo.isEmpty ? '' : _redo.last.$1;

  void _restore(String snap) {
    final m = jsonDecode(snap) as Map<String, dynamic>;
    for (final k in _undoKeys) {
      if (m.containsKey(k)) db[k] = m[k];
    }
  }

  /// Steps back one collection change. Returns what was undone.
  String? undo() {
    if (_undo.isEmpty) return null;
    final (label, before) = _undo.removeLast();
    _redo.add((label, _snap()));
    _restore(before);
    _skipSnap = true;
    save();
    return label;
  }

  String? redo() {
    if (_redo.isEmpty) return null;
    final (label, after) = _redo.removeLast();
    _undo.add((label, _snap()));
    _restore(after);
    _skipSnap = true;
    save();
    return label;
  }

  bool _skipSnap = false;

  void clearHistory() {
    db['history'] = <dynamic>[];
    save();
  }

  void save({bool edit = true}) {
    root = ensureShape(root);
    _lastSnap = _snap();
    _skipSnap = false;
    if (edit) {
      lastLocalEdit = DateTime.now().toUtc().toIso8601String();
      _prefs?.setString(editClockKey, lastLocalEdit);
    }
    // 28.5.1: one write for a burst of changes (a purchase saves several times
    // in a row), so the whole save isn't encoded again and again on the UI thread.
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 250), () {
      _persistTimer = null;
      _persist();
    });
    notifyListeners();
    if (edit) onLocalChange?.call();
  }

  Timer? _persistTimer;

  /// Writes a pending save now (when the app goes to the background).
  void flushSave() {
    if (_persistTimer == null) return;
    _persistTimer!.cancel();
    _persistTimer = null;
    _persist();
  }

  void _history(String label, String type, String itemId) {
    if (_lastSnap != null && !_skipSnap) {
      _undo.add((label, _lastSnap!));
      if (_undo.length > 50) _undo.removeAt(0);
      _redo.clear();
    }
    final entry = {
      'id': DateTime.now().millisecondsSinceEpoch + math.Random().nextDouble(),
      'type': type, 'skinId': itemId, 'label': label, 'time': DateTime.now().toUtc().toIso8601String(),
    };
    db['history'] = [entry, ...(db['history'] as List)].take(500).toList();
  }

  // ---- Reads ----
  List<String> ids(String key) => asIds(db[key]);
  List<String> get wishlist => ids('wishlist');
  List<String> get owned => ids('owned');
  List<String> get priority => ids('priority');
  List<String> get favorites => ids('favorites');
  num get vp => (db['vp'] as num?) ?? 0;
  /// 36.0: one name for you, whichever Riot account is open.
  String get name => '${root['name'] ?? ''}'.trim();
  Map<String, dynamic> get prices => asMap(db['prices']);
  Map<String, dynamic> get rarityPrices => asMap(db['rarityPrices']);
  Map<String, String> get tiers => {for (final e in asMap(db['tiers']).entries) if (e.value is String) e.key: e.value as String};
  Map<String, dynamic> get priorityViews => asMap(db['priorityViews']);
  List<Map<String, dynamic>> get purchases => (db['purchases'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  List<Map<String, dynamic>> get history => (db['history'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  Map<String, dynamic> get strategy => db['strategy'] as Map<String, dynamic>;
  List<Map<String, dynamic>> get presets => (strategy['presets'] as List).cast<Map<String, dynamic>>();
  Map<String, dynamic> get activePreset => presets.firstWhere((p) => p['id'] == strategy['activeId'], orElse: () => presets.first);

  List<Map<String, dynamic>> get storeChecks {
    final list = asMap(db['preferences'])['storeChecks'];
    return list is List ? list.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : <Map<String, dynamic>>[];
  }

  Map<String, dynamic>? get todayCheck {
    final d = todayUtc();
    for (final c in storeChecks) {
      if (c['date'] == d) return c;
    }
    return null;
  }

  /// Today's offers: 4 slots by default, any number up to 8.
  List<String> get storeSlots {
    final t = todayCheck;
    final items = t == null ? const [] : (t['items'] is List ? t['items'] as List : const []);
    final slots = (t?['slots'] is num) ? (t!['slots'] as num).toInt().clamp(1, 8) : 4;
    final n = math.max(math.max(1, slots), items.length);
    return List.generate(n, (i) => i < items.length && items[i] is String ? items[i] as String : '');
  }

  /// Priority order for one weapon (the website's priorityItems('weapon:X')).
  List<String> priorityForWeapon(String weapon, String Function(String id) weaponOf) {
    final active = priority.where((i) => weaponOf(i) == weapon).toList();
    final fixed = asIds(priorityViews['weapon:$weapon']).where(active.contains).toList();
    return [...fixed, ...active.where((i) => !fixed.contains(i))];
  }

  Map<String, dynamic> _cleanViews(List<String> prio) {
    final out = <String, dynamic>{};
    for (final e in priorityViews.entries) {
      out[e.key] = asIds(e.value).where(prio.contains).toList();
    }
    return out;
  }

  // ---- Writes ----
  void toggle(String bucket, String id) {
    final list = ids(bucket);
    final exists = list.contains(id);
    db[bucket] = exists ? list.where((x) => x != id).toList() : [id, ...list];
    if (bucket == 'wishlist' && exists) {
      final p = priority.where((x) => x != id).toList();
      db['priority'] = p;
      db['priorityViews'] = _cleanViews(p);
    }
    _history('${exists ? 'Removed from' : 'Added to'} $bucket', bucket, id);
    // The date you wished for it, kept for good (history keeps only 500 changes).
    if ((bucket == 'wishlist' || bucket == 'priority') && !exists) {
      final w = Map<String, dynamic>.from(db['wishedAt'] as Map? ?? const {});
      w[id] = DateTime.now().toUtc().toIso8601String();
      db['wishedAt'] = w;
    }
    save();
  }

  /// When each skin was added to the wishlist (8.4), and your own edits of wish records.
  Map<String, dynamic> get wishedAt => Map<String, dynamic>.from(db['wishedAt'] as Map? ?? const {});
  Map<String, dynamic> get wishEdits => Map<String, dynamic>.from(db['wishEdits'] as Map? ?? const {});

  /// Changes one wish record: any of wished / seen / bought (ISO dates, '' to clear) and status ('auto', 'waiting', 'seen', 'bought').
  void editWish(String id, Map<String, dynamic> changes) {
    final all = wishEdits;
    final e = Map<String, dynamic>.from(all[id] as Map? ?? const {})..addAll(changes);
    e.removeWhere((k, v) => v == null || (k == 'status' && v == 'auto'));
    if (e.isEmpty) {
      all.remove(id);
    } else {
      all[id] = e;
    }
    db['wishEdits'] = all;
    save();
  }

  void reorderPriority(int from, int to) {
    final p = priority;
    if (from < 0 || from >= p.length) return;
    final id = p.removeAt(from);
    p.insert(to.clamp(0, p.length), id);
    db['priority'] = p;
    _history('Priority reordered', 'priority', id);
    save();
  }

  /// 43.1: the whole order at once, from the Priority plan's edit mode. What
  /// isn't in [ids] (owned or hidden there) stays, after them.
  void orderPriority(List<String> ids, String moved) {
    final all = priority, l = [for (final x in ids) if (all.contains(x)) x];
    db['priority'] = [...l, for (final x in all) if (!l.contains(x)) x];
    _history('Priority reordered', 'priority', moved);
    save();
  }

  /// Moves several Priority items together (keeping their order) so the first
  /// one lands at [to] (0-based, counted in the list without them).
  void movePriorityGroup(List<String> group, int to) {
    final g = priority.where(group.contains).toList();
    if (g.isEmpty) return;
    final rest = priority.where((x) => !g.contains(x)).toList();
    rest.insertAll(to.clamp(0, rest.length), g);
    db['priority'] = rest;
    _history('Priority reordered (${g.length})', 'priority', g.first);
    save();
  }

  void setName(String v) {
    final n = cleanName(v);
    root['name'] = n.length > kNameLength ? n.substring(0, kNameLength).trim() : n;
    save();
  }

  /// Real prices from your Riot store.
  void setPrices(Map<String, num> prices) {
    if (prices.isEmpty) return;
    db['prices'] = {...asMap(db['prices']), ...prices};
    save();
  }

  /// A list of records (goals, tierLists, loadouts, bundleReserve…), as copies.
  List<Map<String, dynamic>> records(String key) => [for (final r in asList(db[key])) if (r is Map) Map<String, dynamic>.from(r)];

  /// Replaces a list of records (same shapes as the website).
  void setRecords(String key, List<Map<String, dynamic>> list, String label) {
    db[key] = list;
    _history(label, key, '');
    save();
  }

  String noteFor(String id) => '${asMap(db['notes'])[id] ?? ''}';
  void setNote(String id, String text) {
    final m = {...asMap(db['notes'])};
    if (text.trim().isEmpty) {
      m.remove(id);
    } else {
      m[id] = text.length > 2000 ? text.substring(0, 2000) : text;
    }
    db['notes'] = m;
    save();
  }

  /// Your own price for one item (null removes it and goes back to the real price).
  void setCustomPrice(String id, num? v) {
    final m = {...asMap(db['prices'])};
    if (v == null) {
      m.remove(id);
    } else {
      m[id] = v;
    }
    db['prices'] = m;
    save();
  }

  /// Adds several items to a list at once (Wishlist all, Mark all owned).
  int addAll(String bucket, Iterable<String> items) {
    final have = ids(bucket).toSet();
    final fresh = items.where((i) => i.isNotEmpty && !have.contains(i)).toSet().toList();
    if (fresh.isEmpty) return 0;
    db[bucket] = [...fresh, ...ids(bucket)];
    _history('Added ${fresh.length} to $bucket', bucket, fresh.first);
    save();
    return fresh.length;
  }

  List<Map<String, dynamic>> get bundleReserve => [for (final r in asList(db['bundleReserve'])) if (r is Map) Map<String, dynamic>.from(r)];
  bool inReserve(String bundleId) => bundleReserve.any((r) => r['bundleId'] == bundleId);

  /// Bundle Reserve (same as the website): bundles you're saving up for.
  void toggleReserve(String bundleId, String name) {
    final list = bundleReserve;
    if (inReserve(bundleId)) {
      db['bundleReserve'] = list.where((r) => r['bundleId'] != bundleId).toList();
    } else {
      db['bundleReserve'] = [
        {'id': eng.uid(), 'bundleId': bundleId, 'name': name.length > 80 ? name.substring(0, 80) : name, 'note': '', 'addedAt': DateTime.now().millisecondsSinceEpoch},
        ...list,
      ];
    }
    _history(inReserve(bundleId) ? 'Added to Bundle Reserve' : 'Removed from Bundle Reserve', 'bundleReserve', bundleId);
    save();
  }

  /// Adds items to the active buying plan (made if there is none), like the website.
  int addToPlan(Iterable<String> items) {
    final plans = [for (final p in asList(db['buyingPlans'])) if (p is Map) Map<String, dynamic>.from(p)];
    final prefs = asMap(db['preferences']);
    var i = plans.indexWhere((p) => p['id'] == prefs['activeBuyingPlan']);
    if (i < 0 && plans.isNotEmpty) i = 0;
    if (i < 0) {
      plans.add({'id': eng.uid(), 'name': 'My Buying Plan', 'items': <String>[], 'balanceOverride': null});
      i = 0;
    }
    final have = asIds(plans[i]['items']);
    final fresh = items.where((x) => x.isNotEmpty && !have.contains(x)).toSet().toList();
    if (fresh.isEmpty) return 0;
    plans[i] = {...plans[i], 'items': [...have, ...fresh]};
    db['buyingPlans'] = plans;
    _history('Added ${fresh.length} to ${plans[i]['name']}', 'buyingPlans', fresh.first);
    save();
    return fresh.length;
  }

  /// Adds skins you own in VALORANT to the Locker (never removes anything).
  int addOwned(Iterable<String> ids) {
    final have = owned.toSet();
    final fresh = ids.where((i) => i.isNotEmpty && !have.contains(i)).toSet().toList();
    if (fresh.isEmpty) return 0;
    db['owned'] = [...fresh, ...owned];
    _history('Imported ${fresh.length} owned skin${fresh.length == 1 ? '' : 's'} from Riot', 'owned', fresh.first);
    save();
    return fresh.length;
  }

  void setVp(num v) {
    db['vp'] = math.max<num>(0, v);
    save();
  }

  void _updateToday(Map<String, dynamic> patch) {
    final day = todayUtc();
    final cur = todayCheck ?? {'date': day, 'items': <String>[]};
    final rest = storeChecks.where((c) => c['date'] != day).toList();
    final next = {...cur, ...patch};
    final items = (next['items'] as List?) ?? const [];
    final keep = items.any((x) => x is String && x.isNotEmpty) || (next['slots'] != null && next['slots'] != 4);
    final prefs = asMap(db['preferences']);
    prefs['storeChecks'] = keep ? [next, ...rest].take(120).toList() : rest;
    db['preferences'] = prefs;
    save();
  }

  void setTodayItems(List<String> items) => _updateToday({'items': items, 'slots': items.length, 'reviewed': null});

  /// Today's Night Market and accessories, kept with the day in your store
  /// purchase history (synced): [{id, price, was?, off?}] and [{id, kc}].
  void setTodayExtras({List<Map<String, dynamic>>? night, List<Map<String, dynamic>>? accessories, List<Map<String, dynamic>>? bundles}) {
    final t = todayCheck;
    if (t == null) return;
    final patch = <String, dynamic>{
      if (night != null && night.isNotEmpty && jsonEncode(t['night']) != jsonEncode(night)) 'night': night,
      if (accessories != null && accessories.isNotEmpty && jsonEncode(t['accessories']) != jsonEncode(accessories)) 'accessories': accessories,
      if (bundles != null && bundles.isNotEmpty && jsonEncode(t['bundles']) != jsonEncode(bundles)) 'bundles': bundles,
    };
    if (patch.isNotEmpty) _updateToday(patch);
  }

  void markReviewed(Map<String, String> recs, String presetName) {
    final t = todayCheck;
    if (t?['reviewed'] != null) {
      _updateToday({'reviewed': null});
      return;
    }
    final keep = <String, dynamic>{};
    final old = asMap(t?['recs']);
    for (final e in old.entries) {
      if (purchases.any((r) => r['itemId'] == e.key && r['storeDate'] == todayUtc())) keep[e.key] = e.value;
    }
    _updateToday({'reviewed': DateTime.now().toUtc().toIso8601String(), 'recs': {...recs, ...keep}, 'preset': presetName});
  }

  /// Marks a past store as reviewed (or not). [recs] are the calls VALOWISH would
  /// make for that store now (the store's own calls are kept when it has them).
  void toggleReviewedOn(String date, Map<String, String> recs, String presetName) {
    if (date == todayUtc()) {
      markReviewed(recs, presetName);
      return;
    }
    final prefs = asMap(db['preferences']);
    final checks = [for (final c in asList(prefs['storeChecks'])) if (c is Map) Map<String, dynamic>.from(c)];
    final i = checks.indexWhere((c) => c['date'] == date);
    if (i < 0) return;
    final c = checks[i];
    if (c['reviewed'] != null) {
      checks[i] = {...c, 'reviewed': null};
    } else {
      final had = asMap(c['recs']);
      checks[i] = {...c, 'reviewed': DateTime.now().toUtc().toIso8601String(), 'recs': had.isNotEmpty ? had : recs, 'preset': c['preset'] ?? presetName};
    }
    prefs['storeChecks'] = checks;
    db['preferences'] = prefs;
    save();
  }

  /// Marks owned, updates lists and VP, and keeps a record you can undo later.
  /// [kc]: bought with Kingdom Credits (accessories): no VP is taken.
  void confirmPurchase(String id, String name, num price, {String storeDate = '', Map<String, String>? recsBefore, num kc = 0, String source = ''}) {

    if (owned.contains(id)) return;
    if (storeDate.isNotEmpty && storeDate == todayUtc() && recsBefore != null && todayCheck != null) {
      final prefs = asMap(db['preferences']);
      final checks = storeChecks;
      for (final c in checks) {
        if (c['date'] == storeDate) {
          c['recs'] = {...recsBefore, ...asMap(c['recs'])};
          c['preset'] ??= activePreset['name'];
        }
      }
      prefs['storeChecks'] = checks;
      db['preferences'] = prefs;
    }
    final now = DateTime.now().toUtc().toIso8601String();
    final rec = {
      'id': eng.uid(), 'itemId': id, 'name': name, 'price': price, 'date': now, 'storeDate': storeDate,
      'prev': {'wish': wishlist.contains(id), 'prio': priority.indexOf(id)}, 'logged': false,
      if (kc > 0) 'currency': 'kc',
      if (source.isNotEmpty) 'source': source,
    };
    if (kc > 0) rec['price'] = kc;
    final p = priority.where((x) => x != id).toList();
    db['owned'] = [id, ...owned];
    db['wishlist'] = wishlist.where((x) => x != id).toList();
    db['priority'] = p;
    db['priorityViews'] = _cleanViews(p);
    // Kingdom Credits purchases don't touch your VP.
    if (kc <= 0) db['vp'] = math.max<num>(0, vp - price);
    db['acquired'] = {...asMap(db['acquired']), id: now};
    db['purchases'] = [rec, ...(db['purchases'] as List)];
    _history('Purchased $name', 'bought', id);
    save();
  }

  void logOwnedPurchase(String id, String name, num price, String storeDate, {num kc = 0, String source = ''}) {
    db['purchases'] = [
      {'id': eng.uid(), 'itemId': id, 'name': name, 'price': kc > 0 ? kc : price, 'date': DateTime.now().toUtc().toIso8601String(),
        'storeDate': storeDate, 'prev': null, 'logged': true, if (kc > 0) 'currency': 'kc', if (source.isNotEmpty) 'source': source},
      ...(db['purchases'] as List),
    ];
    save();
  }

  /// Logs a purchase VALOWISH didn't record (an old one, or one bought elsewhere):
  /// VP stays as it is; optionally puts the item in the Locker.
  void logPastPurchase(String id, String name, num price, DateTime date, {String currency = 'vp', String source = '', bool addToLocker = true}) {
    db['purchases'] = [
      {'id': eng.uid(), 'itemId': id, 'name': name, 'price': price, 'date': date.toUtc().toIso8601String(),
        'storeDate': '', 'prev': null, 'logged': true, 'manual': true, if (currency == 'kc') 'currency': 'kc', if (source.isNotEmpty) 'source': source},
      ...(db['purchases'] as List),
    ];
    if (addToLocker && !owned.contains(id)) {
      db['owned'] = [id, ...owned];
      db['acquired'] = {...asMap(db['acquired']), id: date.toUtc().toIso8601String()};
    }
    _history('Logged purchase: $name', 'bought', id);
    save();
  }

  /// Changes a purchase you logged by hand (name, price, date, currency, store).
  void editLoggedPurchase(String id, {required String name, required num price, required DateTime date, String currency = 'vp', String source = ''}) {
    db['purchases'] = [
      for (final r in (db['purchases'] as List))
        if (r is Map && '${r['id']}' == id)
          {...Map<String, dynamic>.from(r), 'name': name, 'price': price, 'date': date.toUtc().toIso8601String(), 'currency': currency == 'kc' ? 'kc' : null, 'source': source.isEmpty ? null : source}
            ..removeWhere((k, v) => v == null)
        else
          r,
    ];
    save();
  }

  /// Undo: back out of the Locker, VP refunded, restored to the lists it was on.
  void revertPurchase(String purchaseId) {
    final r = purchases.where((x) => x['id'] == purchaseId).firstOrNone;
    if (r == null) return;
    final id = r['itemId'] as String;
    db['purchases'] = purchases.where((x) => x['id'] != purchaseId).toList();
    if (r['logged'] == true || !owned.contains(id)) {
      save();
      return;
    }
    final prev = asMap(r['prev']);
    var p = priority;
    final at = prev['prio'] is num ? (prev['prio'] as num).toInt() : -1;
    if (at >= 0 && !p.contains(id)) {
      p = [...p]..insert(math.min(at, p.length), id);
    }
    final acq = asMap(db['acquired'])..remove(id);
    db['owned'] = owned.where((x) => x != id).toList();
    if (prev['wish'] == true && !wishlist.contains(id)) db['wishlist'] = [...wishlist, id];
    db['priority'] = p;
    db['priorityViews'] = _cleanViews(p);
    if (r['currency'] != 'kc') db['vp'] = vp + ((r['price'] as num?) ?? 0);
    db['acquired'] = acq;
    _history('Purchase undone: ${r['name']}', 'change', id);
    save();
  }

  void deletePurchaseRecord(String purchaseId) {
    db['purchases'] = purchases.where((x) => x['id'] != purchaseId).toList();
    save();
  }

  String uniquePresetName(String base) {
    final names = presets.map((p) => p['name']).toSet();
    if (!names.contains(base)) return base;
    var k = 2;
    while (names.contains('$base ($k)')) {
      k++;
    }
    return '$base ($k)';
  }

  /// Adds a preset (new, duplicated or imported) and makes it active.
  void addPreset(Map<String, dynamic> raw) {
    final p = eng.cleanPreset(raw);
    if (presets.any((x) => x['id'] == p['id'])) p['id'] = eng.uid();
    strategy['presets'] = [...presets, p];
    strategy['activeId'] = p['id'];
    save();
  }

  void deleteActivePreset() {
    if (presets.length < 2) return;
    final id = activePreset['id'];
    final rest = presets.where((p) => p['id'] != id).toList();
    strategy['presets'] = rest;
    strategy['activeId'] = rest.first['id'];
    save();
  }

  /// Sets one value in the active preset by path, e.g. `budget.reserve` or `rules.0.conditions.1.op`.
  void setPresetPath(String path, dynamic value) {
    editPreset((p) {
      final seg = path.split('.');
      dynamic o = p;
      for (var k = 0; k < seg.length - 1; k++) {
        o = o is List ? o[int.parse(seg[k])] : (o as Map)[seg[k]];
        if (o == null) return;
      }
      final last = seg.last;
      if (o is List) {
        o[int.parse(last)] = value;
      } else if (o is Map) {
        o[last] = value;
        if (last == 'field') {
          final t = eng.kFields[value]?.type;
          if (t != null && !eng.kOps[t]!.any((x) => x[0] == o['op'])) o['op'] = eng.kOps[t]![0][0];
          if (t == 'bool') o['value'] = '';
        }
      }
    });
  }

  void setActivePreset(String id) {
    strategy['activeId'] = id;
    save();
  }

  /// Edit the active preset; the result is repaired by cleanPreset like on the website.
  void editPreset(void Function(Map<String, dynamic> p) fn) {
    final list = presets;
    final i = list.indexWhere((p) => p['id'] == activePreset['id']);
    final copy = eng.deepCopy(list[i]) as Map<String, dynamic>;
    fn(copy);
    list[i] = eng.cleanPreset(copy);
    strategy['presets'] = list;
    save();
  }
}


/// The kind of device, for "last signed in on …".
String deviceKind() {
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
      return 'Android';
    case TargetPlatform.iOS:
      return 'iPhone';
    case TargetPlatform.windows:
      return 'Windows';
    case TargetPlatform.macOS:
      return 'Mac';
    case TargetPlatform.linux:
      return 'Linux';
    default:
      return 'Device';
  }
}
