// My Gear: everything your Riot account has equipped (player card and title,
// sprays, every weapon with its skin, variant, level and buddy), changed in a
// tap; equipment presets (saved, previewed, applied, random mix); gear info
// (what you own and what it's worth); and Rate your items.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';

import '../data/account_cards.dart';
import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/discover_data.dart';
import '../data/json_util.dart';
import '../data/pass_book.dart';
import '../data/prices.dart';
import '../engine/engine.dart' show fmt, uid;
import '../riot/riot_client.dart';
import 'cosmetics.dart';
import 'profile_tools.dart' show RankBadge;
import 'net_image.dart';
import 'skin_page.dart';
import 'item_sorting.dart';
import 'gear_random.dart';
import 'loadout_tools.dart' show presetToLoadout, loadoutToPreset, applyToAccount, riotLoadoutReady, applyBuddies;
import 'profiles.dart' show riotLive;
import 'rate_queue.dart';
import 'theme.dart';
import 'widgets.dart';

void openMyGear(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MyGearScreen(), settings: const RouteSettings(name: 'My Gear')));

/// Spray wheel slots in the game's order (top, right, bottom, left).
const kSpraySlots = [
  '0814b2fe-4512-60a4-5288-1fbdcec6ca48',
  '04af080a-4071-487b-61c0-5b9c0cfaac74',
  '5863985e-43ac-b05d-cb2d-139e72970014',
  '7cdc908e-4f69-9140-a604-899bd879eed1',
];

/// One equipped expression (spray or flex) in the loadout.
class _Expr {
  _Expr(this.slot, this.asset, this.kind);
  final String slot, asset, kind;
}

List<_Expr> _expressions(Map lo) {
  final out = <_Expr>[];
  for (final x in (lo['Sprays'] as List? ?? const []).whereType<Map>()) {
    out.add(_Expr('${x['EquipSlotID'] ?? ''}'.toLowerCase(), '${x['SprayID'] ?? ''}'.toLowerCase(), 'sprays'));
  }
  for (final key in const ['Expressions', 'ActiveExpressions']) {
    final list = (lo[key] as List? ?? const []).whereType<Map>().toList();
    for (var i = 0; i < list.length; i++) {
      final x = list[i];
      final type = '${x['TypeID'] ?? ''}'.toLowerCase();
      // Riot's v3 loadout (ActiveExpressions) has no slot ids: the order is the wheel (top, right, bottom, left).
      final slot = '${x['EquipSlotID'] ?? x['SlotID'] ?? (i < kSpraySlots.length ? kSpraySlots[i] : '$i')}'.toLowerCase();
      out.add(_Expr(slot, '${x['AssetID'] ?? x['ExpressionID'] ?? ''}'.toLowerCase(), type.contains('03a572de') ? 'flex' : 'sprays'));
    }
  }
  out.sort((a, b) {
    final ia = kSpraySlots.indexOf(a.slot), ib = kSpraySlots.indexOf(b.slot);
    return (ia < 0 ? 9 : ia).compareTo(ib < 0 ? 9 : ib);
  });
  return out;
}

/// Puts [asset] in the expression slot [slot]: a spray or a flex, in any slot.
void _setExpression(Map lo, String slot, String asset, {String kind = ''}) {
  final flex = kind == 'flex';
  final type = flex ? _kFlexType : _kSprayType;
  final at = kSpraySlots.indexOf(slot);
  // Riot's v3 loadout: ActiveExpressions, one per wheel slot in order, no slot ids.
  if (lo['ActiveExpressions'] is List) {
    final list = (lo['ActiveExpressions'] as List);
    final keyed = list.whereType<Map>().any((x) => x['EquipSlotID'] != null);
    if (!keyed && at >= 0) {
      while (list.length <= at) {
        list.add(<String, dynamic>{'TypeID': _kSprayType, 'AssetID': ''});
      }
      list[at] = {...Map<String, dynamic>.from(list[at] as Map), 'TypeID': type, 'AssetID': asset};
      return;
    }
  }
  for (final key in const ['Expressions', 'ActiveExpressions']) {
    for (final x in (lo[key] as List? ?? const []).whereType<Map>()) {
      if ('${x['EquipSlotID'] ?? x['SlotID']}'.toLowerCase() == slot) {
        x['AssetID'] = asset;
        if (kind.isNotEmpty) x['TypeID'] = type;
        return;
      }
    }
  }
  // Older loadouts: sprays only.
  for (final x in (lo['Sprays'] as List? ?? const []).whereType<Map>()) {
    if ('${x['EquipSlotID']}'.toLowerCase() == slot) {
      x['SprayID'] = asset;
      x['SprayLevelID'] = null;
      return;
    }
  }
}

class MyGearScreen extends StatefulWidget {
  const MyGearScreen({super.key, this.loadoutId, this.presetId});
  /// Loadout mode: the same screen edits a saved loadout (Collection →
  /// Loadouts) instead of your account, with any item, owned or not.
  final String? loadoutId;
  /// Preset mode: edits one of your My Gear presets without equipping it.
  final String? presetId;
  @override
  State<MyGearScreen> createState() => _MyGearScreenState();
}

/// Your game stars are brought in once per launch, when My Gear first opens.
bool _favSynced = false;

class _MyGearScreenState extends State<MyGearScreen> with SingleTickerProviderStateMixin {
  bool get _lo => widget.loadoutId != null || widget.presetId != null;
  bool get _preset => widget.presetId != null;
  late final tabs = TabController(length: _preset ? 1 : _lo ? 2 : 4, vsync: this)..addListener(() => setState(() {}));
  Map? loadout;
  String? error;
  bool busy = false;
  String sprayView = 'wheel', weaponView = 'cards', weaponSort = 'game';

  Timer? _live;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    // Live: while My Gear is open it follows your account, so what you change in
    // VALORANT (or on another device) shows up here within seconds.
    if (!_lo) _live = Timer.periodic(const Duration(seconds: 15), (_) => _refreshLive());
  }

  Future<void> _refreshLive() async {
    if (!mounted || busy || loadout == null) return;
    final s = AppScope.of(context);
    if (!_ready(s)) return;
    try {
      final fresh = await s.riot.client.loadout(s.riot.active!);
      if (!mounted || busy) return;
      if (jsonEncode(fresh) != jsonEncode(loadout)) {
        setState(() => loadout = fresh);
        _snapshot(s, fresh);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _live?.cancel();
    tabs.dispose();
    super.dispose();
  }

  bool _ready(AppScope s) {
    if (_lo) return true;
    final a = s.riot.active;
    return s.data.isRiotProfile && a != null && a.puuid == s.data.profileId && !a.needsSignIn;
  }

  /// The saved loadout or preset being edited, as loadout items.
  Map<String, dynamic>? _record(AppScope s) {
    if (_preset) {
      final p = gearPresets(s).where((x) => x['id'] == widget.presetId).firstOrNull;
      return p == null ? null : {...presetToLoadout(s, p), 'id': p['id'], 'name': p['name']};
    }
    return s.data.records('loadouts').where((l) => l['id'] == widget.loadoutId).firstOrNull;
  }

  Future<void> _load() async {
    final s = AppScope.of(context);
    if (_lo) {
      await Future.wait([for (final k in const ['skins', 'buddies', 'sprays', 'playercards', 'playertitles', 'flex']) s.catalog.ensure(k)]);
      if (riotLive(s) && !(s.riot.active?.needsSignIn ?? true)) await s.riot.loadOwnedExtras(s.catalog);
      final r = _record(s);
      if (!mounted) return;
      setState(() => loadout = r == null ? null : loadoutToVirtual(s, r));
      if (r == null) setState(() => error = _preset ? 'This preset was deleted.' : 'This loadout was deleted.');
      return;
    }
    if (!_ready(s)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await Future.wait([for (final k in const ['skins', 'buddies', 'sprays', 'playercards', 'playertitles', 'flex']) s.catalog.ensure(k)]);
      await s.riot.loadOwnedExtras(s.catalog);
      final lo = await s.riot.client.loadout(s.riot.active!);
      if (!mounted) return;
      setState(() => loadout = lo);
      _snapshot(s, lo);
      // The stars you set in the game come here too.
      if (!_favSynced) {
        _favSynced = true;
        unawaited(syncGearFavorites(s));
      }
    } on RiotException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = 'Couldn\'t read your gear: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// What you have equipped, kept with this profile (synced) so the website can show it.
  void _snapshot(AppScope s, Map lo) {
    if (_lo) return;
    final id = (lo['Identity'] as Map?) ?? const {};
    final byWeapon = {for (final w in s.catalog.weaponList) w.id.toLowerCase(): w.name};
    s.data.db['gearSnapshot'] = {
      'at': DateTime.now().toUtc().toIso8601String(),
      'card': '${id['PlayerCardID'] ?? ''}',
      'title': '${id['PlayerTitleID'] ?? ''}',
      'level': id['AccountLevel'],
      'sprays': [for (final e in _expressions(lo)) s.catalog.idForRiot(e.kind, e.asset)],
      'guns': [
        for (final g in (lo['Guns'] as List? ?? const []).whereType<Map>())
          {
            'weapon': byWeapon['${g['ID']}'.toLowerCase()] ?? '',
            'skin': '${g['SkinID'] ?? ''}'.toLowerCase(),
            'chroma': '${g['ChromaID'] ?? ''}'.toLowerCase(),
            'buddy': g['CharmID'] == null ? '' : 'buddies:${'${g['CharmID']}'.toLowerCase()}',
          },
      ],
    };
    s.data.save();
  }

  /// Account: reads the loadout fresh, changes it and saves it to the account.
  /// Loadout or preset: changes the saved one, nothing on your account.
  Future<void> _apply(String what, void Function(Map lo) change) async {
    final s = AppScope.of(context);
    if (_lo) {
      final r = _record(s);
      if (r == null || loadout == null) return;
      final lo = jsonCopy(loadout!);
      change(lo);
      fixExpressionTypes(s, lo);
      final items = virtualToItems(s, lo, asMap(r['items']));
      if (_preset) {
        setGearPresets(s, [
          for (final x in gearPresets(s)) x['id'] == widget.presetId ? {...loadoutToPreset(s, {'name': x['name'], 'items': items}), 'id': x['id']} : x,
        ]);
      } else {
        s.data.setRecords('loadouts', [
          for (final x in s.data.records('loadouts')) x['id'] == r['id'] ? {...x, 'items': items} : x,
        ], '$what set in ${r['name']}');
      }
      setState(() => loadout = loadoutToVirtual(s, _record(s)!));
      return;
    }
    setState(() => busy = true);
    try {
      final lo = Map<String, dynamic>.from(await s.riot.client.loadout(s.riot.active!));
      change(lo);
      await s.riot.client.setLoadout(s.riot.active!, lo);
      final fresh = await s.riot.client.loadout(s.riot.active!);
      if (!mounted) return;
      setState(() => loadout = fresh);
      _snapshot(s, fresh);
      toast(context, '$what equipped on ${s.riot.active!.riotId}. Reopen VALORANT\'s collection if it\'s open.');
    } on RiotException catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      if (mounted) toast(context, 'Couldn\'t equip: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final ready = _ready(s);
      final rec = _lo ? _record(s) : null;
      return Scaffold(
        appBar: AppBar(
          title: Text(_lo ? '${rec?['name'] ?? (_preset ? 'PRESET' : 'LOADOUT')}'.toUpperCase() : 'MY GEAR'),
          actions: [
            if (busy) const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
            if (!busy && ready && !_lo) IconButton(tooltip: 'Reload from your account', icon: const Icon(Icons.refresh), onPressed: _load),
          ],
          bottom: _preset
              ? null
              : TabBar(controller: tabs, isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
                  Tab(icon: const Icon(Icons.checkroom, size: 18), text: _lo ? 'LOADOUT' : 'EQUIPPED'),
                  const Tab(icon: Icon(Icons.bookmarks_outlined, size: 18), text: 'PRESETS'),
                  if (!_lo) const Tab(icon: Icon(Icons.analytics_outlined, size: 18), text: 'GEAR INFO'),
                  if (!_lo) const Tab(icon: Icon(Icons.star_outline, size: 18), text: 'RATE YOUR ITEMS'),
                ]),
        ),
        body: !ready
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Muted('My Gear works with a signed-in Riot account. Switch to your Riot profile (and sign in if asked).')))
            : error != null && loadout == null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(error!, textAlign: TextAlign.center, style: VText.b(13, color: VColors.amber)),
                    const SizedBox(height: 10),
                    OutlinedButton(onPressed: _load, child: const Text('TRY AGAIN')),
                  ])))
                : loadout == null
                    ? const Center(child: CircularProgressIndicator())
                    // On computers the editor keeps a phone-like width instead of stretching.
                    : Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 860),
                          child: switch (tabs.index) {
                            0 => _equipped(context, s, loadout!),
                            1 => _Presets(loadout: loadout!, apply: _apply, any: _lo),
                            2 => _GearInfo(loadout: loadout!),
                            _ => const RateQueue(kinds: {'skins'}),
                          },
                        ),
                      ),
      );
    });
  }

  // ---------------------------------------------------------------- actions as icons

  Widget _icon(IconData icon, String tip, VoidCallback? on, {bool primary = false, Color? color}) => Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Tooltip(
          message: tip,
          child: primary
              ? IconButton.filled(onPressed: on, icon: Icon(icon, size: 20))
              : IconButton.outlined(onPressed: on, icon: Icon(icon, size: 20, color: color)),
        ),
      );

  List<Widget> _actions(BuildContext context, AppScope s, Map lo) {
    if (!_lo) {
      return [
        _icon(Icons.shuffle_on_outlined, 'Random favorite skin on every gun (or off)', () => _randomAll2(s)),
        _icon(Icons.data_object, 'Copy loadout data (to share with support)', () {
          Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(lo)));
          toast(context, 'Loadout data copied');
        }),
        _icon(Icons.casino_outlined, 'Random mix', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => GearRandomizer(mix: true, start: virtualToItems(s, lo, const {}))))),
        _icon(Icons.bookmark_add_outlined, 'Save as preset', () => _savePreset(context, s, lo)),
        _icon(Icons.dashboard_customize_outlined, 'Save as loadout', () {
          s.data.setRecords('loadouts', [...s.data.records('loadouts'), {'id': uid(), 'name': 'My account loadout', 'items': virtualToItems(s, lo, const {})}], 'Loadout created');
          toast(context, 'Saved to Loadouts');
        }),
      ];
    }
    final rec = _record(s);
    if (rec == null) return const [];
    final items = asMap(rec['items']);
    Future<void> equip() async {
      final ok = await confirm(context, title: 'EQUIP ${'${rec['name']}'.toUpperCase()}?', ok: 'EQUIP',
          message: 'Puts it on ${s.riot.active!.riotId}: skins, variants, buddies, card, title and sprays you own. What you don\'t own is skipped.');
      if (!ok) return;
      try {
        final msg = await applyToAccount(s, items, extra: {'items': items});
        if (context.mounted) toast(context, msg);
      } catch (e) {
        if (context.mounted) toast(context, e is RiotException ? e.message : 'Could not equip: $e');
      }
    }

    Future<void> rename() async {
      final n = await askText(context, title: 'RENAME', initial: '${rec['name']}');
      if (n == null || n.trim().isEmpty) return;
      if (_preset) {
        setGearPresets(s, [for (final x in gearPresets(s)) x['id'] == widget.presetId ? {...x, 'name': n.trim()} : x]);
      } else {
        s.data.setRecords('loadouts', [for (final x in s.data.records('loadouts')) x['id'] == rec['id'] ? {...x, 'name': n.trim()} : x], 'Loadout renamed');
      }
      if (mounted) setState(() {});
    }

    void duplicate() {
      if (_preset) {
        final p = gearPresets(s).firstWhere((x) => x['id'] == widget.presetId);
        setGearPresets(s, [...gearPresets(s), {...jsonCopy(p), 'id': uid(), 'name': '${p['name']} copy'}]);
      } else {
        s.data.setRecords('loadouts', [...s.data.records('loadouts'), {...jsonCopy(rec), 'id': uid(), 'name': '${rec['name']} copy'}], 'Loadout duplicated');
      }
      toast(context, 'Duplicated as "${rec['name']} copy"');
    }

    Future<void> delete() async {
      if (!await confirm(context, title: 'DELETE ${'${rec['name']}'.toUpperCase()}?', ok: 'DELETE', message: _preset ? 'Only the preset is removed.' : 'Only the loadout is removed.')) return;
      if (_preset) {
        setGearPresets(s, [for (final x in gearPresets(s)) if (x['id'] != widget.presetId) x]);
      } else {
        s.data.setRecords('loadouts', [for (final x in s.data.records('loadouts')) if (x['id'] != rec['id']) x], 'Loadout deleted');
      }
      if (context.mounted) Navigator.pop(context);
    }

    return [
      if (riotLoadoutReady(s)) _icon(Icons.upload, 'Equip on my account', equip, primary: true),
      _icon(Icons.casino_outlined, 'Randomize everything', () => _randomAll(s)),
      if (_preset)
        _icon(Icons.dashboard_customize_outlined, 'Send to Loadouts', () {
          s.data.setRecords('loadouts', [...s.data.records('loadouts'), {'id': uid(), 'name': '${rec['name']}', 'items': items}], 'Loadout made from a preset');
          toast(context, '"${rec['name']}" added to Loadouts');
        })
      else
        _icon(Icons.bookmark_add_outlined, 'Send to My Gear presets', () {
          setGearPresets(s, [...gearPresets(s), loadoutToPreset(s, rec)]);
          toast(context, '"${rec['name']}" added to My Gear presets');
        }),
      _icon(Icons.drive_file_rename_outline, 'Rename', rename),
      _icon(Icons.copy_outlined, 'Duplicate', duplicate),
      _icon(Icons.delete_outline, 'Delete', delete, color: VColors.red),
    ];
  }

  // ---------------------------------------------------------------- random, per item

  /// Owned items only on your account; any item in a loadout or preset.
  bool get _ownedOnly => !_lo;

  Future<void> _rerollCard(AppScope s, String key) async {
    final it = pickOne(randomPool(s, key == 'card' ? 'playercards' : 'playertitles', owned: _ownedOnly));
    if (it == null) return toast(context, 'Nothing to roll');
    await _apply(key == 'card' ? 'Player card' : 'Title', (lo) => (lo['Identity'] as Map)[key == 'card' ? 'PlayerCardID' : 'PlayerTitleID'] = it.uuid);
  }

  Future<void> _rerollSpray(AppScope s, _Expr e) async {
    final it = pickOne([...randomPool(s, 'sprays', owned: _ownedOnly), ...randomPool(s, 'flex', owned: _ownedOnly)]);
    if (it == null) return toast(context, 'Nothing to roll');
    await _apply(it.kind == 'flex' ? 'Flex' : 'Spray', (lo) => _setExpression(lo, e.slot, it.uuid, kind: it.kind == 'flex' ? 'flex' : 'sprays'));
  }

  Future<void> _rerollSkin(AppScope s, Weapon w) async {
    final it = pickOne(randomPool(s, 'skins', owned: _ownedOnly, weapon: w.name));
    if (it == null) return toast(context, 'No ${w.name} skin to roll');
    final up = s.riot.ownedUpgrades;
    final lv = _ownedOnly ? [for (final (i, l) in it.levels.indexed) if (i == 0 || up.contains(l.toLowerCase())) l].last : it.levels.last;
    final ch = randomChroma(s, it, owned: _ownedOnly) ?? '';
    await _apply(it.name, (lo) {
      for (final g in (lo['Guns'] as List).whereType<Map>()) {
        if ('${g['ID']}'.toLowerCase() == w.id.toLowerCase()) {
          g['SkinID'] = it.id;
          g['SkinLevelID'] = lv;
          g['ChromaID'] = ch;
        }
      }
    });
  }

  Future<void> _rerollBuddy(AppScope s, Weapon w, Map gun) async {
    var pool = randomPool(s, 'buddies', owned: _ownedOnly);
    if (_ownedOnly) {
      // A copy that isn't on another gun.
      final copies = buddyCopies(s);
      final used = <String, int>{};
      for (final g in (loadout?['Guns'] as List? ?? const []).whereType<Map>()) {
        if (g == gun || g['CharmID'] == null) continue;
        final id = 'buddies:${'${g['CharmID']}'.toLowerCase()}';
        used[id] = (used[id] ?? 0) + 1;
      }
      pool = [for (final b in pool) if ((copies[b.id] ?? 0) > (used[b.id] ?? 0)) b];
    }
    final b = pickOne(pool);
    if (b == null) return toast(context, 'No free buddy to roll');
    await _apply(b.name, (lo) {
      if (_lo) {
        for (final g in (lo['Guns'] as List).whereType<Map>()) {
          if ('${g['ID']}'.toLowerCase() == w.id.toLowerCase()) g['CharmID'] = b.uuid;
        }
      } else {
        final (_, missing) = applyBuddies(s, lo, {w.id: b.id});
        if (missing.isNotEmpty) throw RiotException('No free copy of ${missing.first}.');
      }
    });
  }

  /// Loadout or preset: roll every item at once (any item).
  Future<void> _randomAll(AppScope s) async {
    if (!await confirm(context, title: 'RANDOMIZE EVERYTHING?', ok: 'ROLL', message: 'Card, title, the four spray slots and every weapon\'s skin, variant and buddy get rolled. Banned items are left out.')) return;
    await _apply('Random roll', (lo) {
      final id = lo['Identity'] as Map;
      id['PlayerCardID'] = pickOne(randomPool(s, 'playercards', owned: false))?.uuid ?? id['PlayerCardID'];
      id['PlayerTitleID'] = pickOne(randomPool(s, 'playertitles', owned: false))?.uuid ?? id['PlayerTitleID'];
      for (final x in (lo['Expressions'] as List? ?? const []).whereType<Map>()) {
        x['AssetID'] = pickOne([...randomPool(s, 'sprays', owned: false), ...randomPool(s, 'flex', owned: false)])?.uuid ?? x['AssetID'];
      }
      final byId = {for (final w in s.catalog.weaponList) w.id.toLowerCase(): w};
      for (final g in (lo['Guns'] as List).whereType<Map>()) {
        final w = byId['${g['ID']}'.toLowerCase()];
        if (w == null) continue;
        final it = pickOne(randomPool(s, 'skins', owned: false, weapon: w.name));
        if (it != null) {
          g['SkinID'] = it.id;
          g['SkinLevelID'] = it.levels.last;
          g['ChromaID'] = randomChroma(s, it, owned: false) ?? '';
        }
        if (w.category != 'melee') g['CharmID'] = pickOne(randomPool(s, 'buddies', owned: false))?.uuid ?? g['CharmID'];
      }
    });
  }

  // ---------------------------------------------------------------- random favorite

  /// 13.1: VALORANT's Random favorite is a hidden "Random Favorite Skin" for
  /// each gun: equipping it turns Random favorite on. VALOWISH reads and writes
  /// your loadout and never swaps skins itself. Turning it off brings back the
  /// skin you had before (or the standard skin).
  WeaponStats? _stats(String weaponId) => DiscoverData.instance.weapons.where((w) => w.id == weaponId.toLowerCase()).firstOrNull;

  /// Guns (ids) with VALORANT's Random favorite on, as the game has them.
  Set<String> _shuffleOn(AppScope s) {
    final lo = loadout;
    if (lo == null || _lo) return const {};
    return {
      for (final g in asList(lo['Guns']).whereType<Map>())
        if (() {
          final r = _stats('${g['ID']}')?.randomSkin.first ?? '';
          return r.isNotEmpty && '${g['SkinID']}'.toLowerCase() == r;
        }())
          '${g['ID']}'.toLowerCase(),
    };
  }

  Future<bool> _setGameRandom(Set<String> weaponIds, bool on) async {
    if (_lo || loadout == null) return false;
    if (DiscoverData.instance.weapons.isEmpty) await DiscoverData.instance.ensureWeapons();
    final ids = {for (final id in weaponIds) if ((_stats(id)?.randomSkin.first ?? '').isNotEmpty) id};
    if (ids.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    final who = AppScope.of(context).riot.active?.puuid ?? '';
    await _apply(on ? 'Random favorite' : 'Random favorite off', (lo) {
      for (final g in asList(lo['Guns']).whereType<Map>()) {
        final id = '${g['ID']}'.toLowerCase();
        if (!ids.contains(id)) continue;
        final st = _stats(id)!;
        final key = 'gear.beforeRandom.$who.$id';
        if (on) {
          if ('${g['SkinID']}'.toLowerCase() == st.randomSkin.first) continue;
          prefs.setString(key, jsonEncode([g['SkinID'], g['SkinLevelID'], g['ChromaID']]));
          g['SkinID'] = st.randomSkin[0];
          g['SkinLevelID'] = st.randomSkin[1];
          g['ChromaID'] = st.randomSkin[2];
        } else {
          final saved = prefs.getString(key);
          final back = saved == null ? null : (jsonDecode(saved) as List).map((x) => '$x').toList();
          final use = back != null && back.length == 3 && back[0].isNotEmpty ? back : st.defaultSkin;
          if (use[0].isEmpty) continue;
          g['SkinID'] = use[0];
          g['SkinLevelID'] = use[1];
          g['ChromaID'] = use[2];
          prefs.remove(key);
        }
      }
    });
    return true;
  }

  Future<void> _noGameRandom() async {
    toast(context, _lo
        ? 'Random favorite is VALORANT\'s own setting: switch to your Riot account\'s loadout to change it'
        : 'Couldn\'t load the guns\' Random favorite skins. Check your connection and try again.');
  }

  Future<void> _randomAll2(AppScope s) async {
    final can = {
      for (final w in s.catalog.weaponList)
        if (s.data.favorites.any((f) => s.catalog.item(f).weapon == w.name && s.data.owns(f))) w.id.toLowerCase(),
    };
    if (can.isEmpty) {
      toast(context, 'Star (★) some skins first: tap a gun, then the star on the skins you like');
      return;
    }
    final allOn = can.every(_shuffleOn(s).contains);
    if (!await _setGameRandom(can, !allOn)) return _noGameRandom();
    if (mounted) toast(context, allOn ? 'Random favorite off on every gun' : 'Random favorite on for ${can.length} gun${can.length == 1 ? '' : 's'}: VALORANT picks from your favorites each match');
  }

  /// The Random favorite tile and ⇄: switches VALORANT's own Random favorite for the gun.
  Future<void> _randomFavorite(AppScope s, Weapon w) async {
    final id = w.id.toLowerCase();
    final on = _shuffleOn(s).contains(id);
    if (!on && !s.data.favorites.any((f) => s.catalog.item(f).weapon == w.name && s.data.owns(f))) {
      toast(context, 'Star (★) at least one ${w.name} skin first');
      return;
    }
    if (!await _setGameRandom({id}, !on)) return _noGameRandom();
    if (mounted) toast(context, on ? 'Random favorite off for ${w.name}' : 'Random favorite on for ${w.name}: VALORANT picks from your favorites each match');
  }

  /// Tap the buddy on a weapon card: pick another (your own copies on your account).
  Future<void> _pickBuddy(BuildContext context, AppScope s, Weapon w, Map gun) async {
    s.catalog.ensure('buddies');
    final cur = gun['CharmID'] == null ? '' : s.catalog.idForRiot('buddies', '${gun['CharmID']}') ?? '';
    final pick = await showModalBottomSheet<Item>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => _PickSheet(
          title: '${w.name.toUpperCase()} · GUN BUDDY',
          items: [for (final x in s.catalog.kind('buddies')) if (_lo || s.riot.ownedExtras.contains(x.id)) x],
          current: cur),
    );
    if (pick == null || pick.id == cur) return;
    await _apply(pick.name, (lo) {
      if (_lo) {
        for (final g in (lo['Guns'] as List).whereType<Map>()) {
          if ('${g['ID']}'.toLowerCase() == w.id.toLowerCase()) g['CharmID'] = pick.uuid;
        }
      } else {
        final (_, missing) = applyBuddies(s, lo, {w.id: pick.id});
        if (missing.isNotEmpty) throw RiotException('No free copy of ${missing.first}: every copy you own is on another gun.');
      }
    });
  }

  Widget _dice(VoidCallback on, {String tip = 'Randomize it', double size = 16}) => Tooltip(
        message: tip,
        child: InkWell(
          onTap: busy ? null : on,
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: ShapeDecoration(color: VColors.bg.withValues(alpha: 0.7), shape: cutShape(cut: 4, side: const BorderSide(color: VColors.lineHi))),
            child: Icon(Icons.casino_outlined, size: size, color: VColors.text),
          ),
        ),
      );

  // ---------------------------------------------------------------- equipped

  Widget _equipped(BuildContext context, AppScope s, Map lo) {
    final id = (lo['Identity'] as Map?) ?? const {};
    final card = s.catalog.item('playercards:${'${id['PlayerCardID'] ?? ''}'.toLowerCase()}');
    final title = s.catalog.item('playertitles:${'${id['PlayerTitleID'] ?? ''}'.toLowerCase()}');
    final exprs = _expressions(lo);
    final byWeapon = {for (final w in s.catalog.weaponList) w.id.toLowerCase(): w};
    final guns = [
      for (final g in (lo['Guns'] as List? ?? const []).whereType<Map>())
        if (byWeapon['${g['ID']}'.toLowerCase()] case final w?) (w, g),
    ];
    switch (weaponSort) {
      case 'name':
        guns.sort((a, b) => a.$1.name.compareTo(b.$1.name));
      case 'edition':
        int rank(Map g) => s.catalog.item('${g['SkinID']}'.toLowerCase()).editionInfo?.rank ?? -1;
        guns.sort((a, b) => rank(b.$2).compareTo(rank(a.$2)));
      default:
        guns.sort((a, b) => a.$1.order.compareTo(b.$1.order));
    }
    Widget seg(String value, List<(String, IconData, String)> opts, ValueChanged<String> on) => SegmentedButton<String>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [for (final o in opts) ButtonSegment(value: o.$1, icon: Icon(o.$2, size: 18), tooltip: o.$3)],
          selected: {value},
          onSelectionChanged: (v) => on(v.first),
        );
    final t = _lo ? loadoutTotals(s, asMap(_record(s)?['items'])) : null;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, alignment: WrapAlignment.spaceBetween, children: [
        if (t != null)
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Badge2(_preset ? 'PRESET' : 'LOADOUT', VColors.gold),
            Text('${fmt(t.$1)} VP', style: VText.d(18, weight: FontWeight.w900, color: VColors.gold)),
            Text('${fmt(t.$2)} VP STILL TO BUY', style: VText.m(9)),
          ])
        else
          Row(mainAxisSize: MainAxisSize.min, children: [
            const Badge2('EQUIPPED ON YOUR ACCOUNT', VColors.green),
            const SizedBox(width: 6),
            Tooltip(message: 'Live: follows your account every 15 seconds', child: Text('● LIVE', style: VText.m(9, color: VColors.green))),
          ]),
        Row(mainAxisSize: MainAxisSize.min, children: _actions(context, s, lo)),
      ]),
      const SizedBox(height: 10),
      _head('PLAYER SETTINGS'),
      const SizedBox(height: 6),
      // Both tiles the same size, the full names inside them.
      SizedBox(
        height: 186,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _tile(
              context,
              label: 'PLAYER CARD',
              art: card.hero.isNotEmpty ? webImage(card.hero, fit: BoxFit.cover) : Art(card, height: 120),
              name: card.known ? card.name : 'Player card',
              onTap: () => _pick(context, s, 'PLAYER CARD', 'playercards', current: card.id,
                  onPick: (it) => _apply('Player card', (lo) => (lo['Identity'] as Map)['PlayerCardID'] = it.id.split(':').last)),
              onDice: () => _rerollCard(s, 'card'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _tile(
              context,
              label: 'TITLE',
              art: Center(child: Padding(padding: const EdgeInsets.all(8), child: FitText(title.known ? title.name.toUpperCase() : 'NO TITLE', align: TextAlign.center, maxLines: 3, style: VText.d(22, weight: FontWeight.w900)))),
              name: title.known ? title.name : 'No title',
              onTap: () => _pick(context, s, 'TITLE', 'playertitles', current: title.id,
                  onPick: (it) => _apply('Title', (lo) => (lo['Identity'] as Map)['PlayerTitleID'] = it.id.split(':').last)),
              onDice: () => _rerollCard(s, 'title'),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: _head('SPRAYS')),
        seg(sprayView, const [('grid', Icons.grid_view, 'Grid with slots'), ('wheel', Icons.radio_button_checked, 'Wheel, like in game'), ('strip', Icons.view_week_outlined, 'Compact strip')],
            (v) => setState(() => sprayView = v)),
      ]),
      const SizedBox(height: 8),
      if (exprs.isEmpty) const Muted('Riot didn\'t send your sprays for this account.') else _sprays(context, s, exprs.take(4).toList()),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: _head('WEAPON LOADOUT')),
        PopupMenuButton<String>(
          tooltip: 'Sort',
          icon: const Icon(Icons.sort, color: VColors.muted),
          onSelected: (v) => setState(() => weaponSort = v),
          itemBuilder: (_) => [
            CheckedPopupMenuItem(value: 'game', checked: weaponSort == 'game', child: const Text('Game order')),
            CheckedPopupMenuItem(value: 'name', checked: weaponSort == 'name', child: const Text('Weapon name')),
            CheckedPopupMenuItem(value: 'edition', checked: weaponSort == 'edition', child: const Text('Edition (best first)')),
          ],
        ),
        seg(weaponView, const [('cards', Icons.view_agenda_outlined, 'Big cards'), ('grid', Icons.grid_view, 'Grid'), ('groups', Icons.category_outlined, 'By category')],
            (v) => setState(() => weaponView = v)),
      ]),
      const SizedBox(height: 8),
      _weapons(context, s, guns),
    ]);
  }

  Widget _head(String t) => Text(t, style: VText.d(18, weight: FontWeight.w900));

  Widget _tile(BuildContext context, {required String label, required Widget art, required String name, required VoidCallback onTap, required VoidCallback onDice}) => InkWell(
        onTap: onTap,
        child: Container(
          decoration: ShapeDecoration(shape: cutShape(cut: 10, side: const BorderSide(color: VColors.lineHi)), color: VColors.panel2),
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: Stack(fit: StackFit.expand, children: [art, Positioned(right: 6, top: 6, child: _dice(onDice))])),
            SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, style: VText.m(8)),
                    Expanded(child: FitText(name, maxLines: 2, style: VText.b(13, weight: FontWeight.w700))),
                  ])),
                  const Icon(Icons.edit_outlined, size: 16, color: VColors.muted),
                ]),
              ),
            ),
          ]),
        ),
      );

  Widget _sprays(BuildContext context, AppScope s, List<_Expr> exprs) {
    // Every slot the same size, the full name inside it.
    Widget one(int i, _Expr e, {double size = 96}) {
      final it = s.catalog.item(s.catalog.idForRiot(e.kind, e.asset) ?? '');
      return SizedBox(
        width: size,
        height: sprayView == 'strip' ? size : size + 34,
        child: InkWell(
          onTap: () => _pick(context, s, 'SLOT ${i + 1}', e.kind, current: it.id, alsoKind: e.kind == 'sprays' ? 'flex' : 'sprays',
              onPick: (x) => _apply(x.kind == 'flex' ? 'Flex' : 'Spray', (lo) => _setExpression(lo, e.slot, x.id.split(':').last, kind: x.kind == 'flex' ? 'flex' : 'sprays'))),
          child: Column(children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(color: VColors.panel2, border: Border.all(color: VColors.lineHi)),
              child: Stack(children: [
                Positioned.fill(child: Padding(padding: const EdgeInsets.all(8), child: Art(it, height: size - 16))),
                Positioned(left: 4, top: 2, child: Text('${i + 1}', style: VText.d(14, weight: FontWeight.w900, color: VColors.red))),
                Positioned(right: 3, top: 3, child: _dice(() => _rerollSpray(s, e), size: 13)),
                Positioned(left: 4, bottom: 2, child: Text(e.kind == 'flex' ? 'FLEX' : 'SPRAY', style: VText.m(7))),
              ]),
            ),
            if (sprayView != 'strip')
              SizedBox(width: size, height: 34, child: FitText(it.known ? it.name : 'Empty', maxLines: 2, align: TextAlign.center, style: VText.m(10, color: VColors.text))),
          ]),
        ),
      );
    }

    switch (sprayView) {
      case 'wheel':
        // Top, right, bottom, left, like the in-game wheel.
        return Center(
          child: SizedBox(
            width: 330,
            height: 350,
            child: Stack(children: [
              Center(child: Container(width: 120, height: 120, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VColors.line, width: 2)))),
              for (final (i, e) in exprs.take(4).indexed)
                Align(alignment: const [Alignment.topCenter, Alignment.centerRight, Alignment.bottomCenter, Alignment.centerLeft][i], child: one(i, e, size: 84)),
            ]),
          ),
        );
      case 'strip':
        return SizedBox(
          height: 72,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final (i, e) in exprs.indexed) Padding(padding: const EdgeInsets.only(right: 6), child: one(i, e, size: 72)),
          ]),
        );
      default:
        return LayoutBuilder(builder: (context, box) {
          final size = ((box.maxWidth - 30) / 4).clamp(70.0, 140.0);
          return Wrap(spacing: 10, runSpacing: 10, children: [for (final (i, e) in exprs.indexed) one(i, e, size: size)]);
        });
    }
  }

  Widget _weapons(BuildContext context, AppScope s, List<(Weapon, Map)> guns) {
    Widget card((Weapon, Map) g, {bool big = true}) {
      final it = s.catalog.item('${g.$2['SkinID'] ?? ''}'.toLowerCase());
      final chroma = it.chromas.where((c) => c.id.toLowerCase() == '${g.$2['ChromaID'] ?? ''}'.toLowerCase()).firstOrNull;
      final buddyId = g.$2['CharmID'] == null ? null : s.catalog.idForRiot('buddies', '${g.$2['CharmID']}');
      final buddy = buddyId == null ? null : s.catalog.item(buddyId);
      final level = it.levels.indexWhere((l) => l.toLowerCase() == '${g.$2['SkinLevelID'] ?? ''}'.toLowerCase());
      // 13.1: Random favorite equipped: shown like the game, the gun with the shuffle mark.
      final rnd = !_lo && _shuffleOn(s).contains(g.$1.id.toLowerCase());
      final favCount = rnd ? s.data.favorites.where((f) => s.catalog.item(f).weapon == g.$1.name && s.data.owns(f)).length : 0;
      final c = rnd ? VColors.red : itemColor(it);
      final name = rnd ? 'Random Favorite' : it.isDefault || !it.known ? 'Standard ${g.$1.name}' : it.name;
      final details = rnd ? 'Picks from $favCount favorite${favCount == 1 ? '' : 's'} each match' : [
        if (chroma != null && it.chromas.length > 1) chroma.id == it.chromas.first.id ? 'Base variant' : chroma.name.split('\n').last.replaceAll(RegExp(r'^.*\(|\)$'), '').trim(),
        if (level >= 0 && it.levels.length > 1) 'Level ${level + 1}/${it.levels.length}',
        if (_lo && !it.isDefault && it.known) s.data.owns(it.id) ? 'Owned' : priceLabel(s.data, it),
      ].join(' · ');
      final melee = g.$1.category == 'melee';
      final baseIcon = _stats(g.$1.id)?.icon ?? '';
      return InkWell(
        onTap: () => _customize(context, s, g.$1, g.$2),
        child: Container(
          padding: EdgeInsets.all(big ? 10 : 7),
          decoration: ShapeDecoration(
            shape: cutShape(cut: 12, side: BorderSide(color: c.withValues(alpha: 0.55))),
            gradient: LinearGradient(colors: [Color.alphaBlend(c.withValues(alpha: 0.22), VColors.panel), VColors.panel2]),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(g.$1.name.toUpperCase(), style: VText.m(9))),
              if (!_lo)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Tooltip(
                    message: 'VALORANT\'s Random favorite: a different favorite each match',
                    child: InkWell(
                      onTap: () => _randomFavorite(s, g.$1),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: ShapeDecoration(
                          color: _shuffleOn(s).contains(g.$1.id.toLowerCase()) ? VColors.red.withValues(alpha: 0.85) : VColors.bg.withValues(alpha: 0.7),
                          shape: cutShape(cut: 4, side: BorderSide(color: _shuffleOn(s).contains(g.$1.id.toLowerCase()) ? VColors.red : VColors.lineHi)),
                        ),
                        child: const Icon(Icons.shuffle, size: 14, color: VColors.text),
                      ),
                    ),
                  ),
                ),
              _dice(() => _rerollSkin(s, g.$1), tip: 'VALOWISH picks a random skin for it now', size: 14),
            ]),
            Expanded(
              child: Stack(fit: StackFit.expand, children: [
                if (rnd) ...[
                  Opacity(opacity: 0.28, child: baseIcon.isEmpty ? const SizedBox.shrink() : webImage(baseIcon, fit: BoxFit.contain, color: VColors.white, colorBlendMode: BlendMode.srcIn)),
                  Center(
                    child: Container(
                      padding: EdgeInsets.all(big ? 10 : 6),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: VColors.red.withValues(alpha: 0.9), boxShadow: [BoxShadow(color: VColors.red.withValues(alpha: 0.5), blurRadius: 16)]),
                      child: Icon(Icons.shuffle, size: big ? 28 : 18, color: VColors.white),
                    ),
                  ),
                ] else
                  gunArt(it, chroma, height: big ? 80 : 50),
                if (rnd)
                  Positioned(
                    left: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      color: VColors.red.withValues(alpha: 0.9),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.shuffle, size: 11, color: VColors.white),
                        const SizedBox(width: 3),
                        Text('RANDOM FAVORITE', style: VText.m(7, color: VColors.white, spacing: 0.8)),
                      ]),
                    ),
                  ),
              ]),
            ),
            SizedBox(height: big ? 40 : 30, child: FitText(name, maxLines: 2, style: VText.d(big ? 15 : 12, weight: FontWeight.w800))),
            SizedBox(height: big ? 14 : 12, child: FitText(details, maxLines: 1, style: VText.m(big ? 9 : 8, color: VColors.gold))),
            if (!melee)
              SizedBox(
                height: big ? 28 : 22,
                child: Row(children: [
                  SizedBox(width: big ? 24 : 18, height: big ? 24 : 18, child: buddy != null && buddy.known ? Art(buddy, height: big ? 24 : 18) : const Icon(Icons.attachment, size: 14, color: VColors.muted)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: InkWell(
                      onTap: () => _pickBuddy(context, s, g.$1, g.$2),
                      child: FitText(buddy != null && buddy.known ? buddy.name : 'No buddy · tap to add', maxLines: big ? 2 : 1, style: VText.m(big ? 9 : 8, color: VColors.text)),
                    ),
                  ),
                  _dice(() => _rerollBuddy(s, g.$1, g.$2), tip: 'Randomize the buddy', size: 12),
                ]),
              )
            else
              SizedBox(height: big ? 28 : 22),
          ]),
        ),
      );
    }

    final w = math.min(MediaQuery.sizeOf(context).width, 860.0);
    switch (weaponView) {
      case 'grid':
        return GridView.count(
          crossAxisCount: w >= 900 ? 6 : w >= 600 ? 4 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.78,
          children: [for (final g in guns) card(g, big: false)],
        );
      case 'groups':
        final groups = <String, List<(Weapon, Map)>>{};
        for (final g in guns) {
          groups.putIfAbsent(g.$1.category, () => []).add(g);
        }
        const labels = {'sidearms': 'SIDEARMS', 'smgs': 'SMGS', 'shotguns': 'SHOTGUNS', 'rifles': 'RIFLES', 'snipers': 'SNIPER RIFLES', 'machineguns': 'MACHINE GUNS', 'melee': 'MELEE'};
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final e in groups.entries) ...[
            Padding(padding: const EdgeInsets.only(top: 6, bottom: 6), child: Text('${labels[e.key] ?? e.key.toUpperCase()}  ${e.value.length}', style: VText.m(10, color: VColors.text))),
            GridView.count(
              crossAxisCount: w >= 900 ? 4 : 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.95,
              children: [for (final g in e.value) card(g, big: false)],
            ),
          ],
        ]);
      default:
        return GridView.count(
          crossAxisCount: w >= 900 ? 3 : w >= 600 ? 2 : 1,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: w >= 600 ? 1.45 : 1.6,
          children: [for (final g in guns) card(g)],
        );
    }
  }

  // ---------------------------------------------------------------- pickers

  /// Owned items of [kind] (and [alsoKind]) to equip.
  Future<void> _pick(BuildContext context, AppScope s, String title, String kind,
      {required String current, String? alsoKind, required void Function(Item) onPick}) async {
    final owned = s.riot.ownedExtras;
    final items = [
      for (final k in [kind, if (alsoKind != null) alsoKind])
        for (final it in s.catalog.kind(k))
          if (_lo || owned.contains(it.id)) it,
    ];
    final picked = await showModalBottomSheet<Item>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => _PickSheet(title: title, items: items, current: current),
    );
    if (picked != null && picked.id != current) onPick(picked);
  }


  Future<void> _customize(BuildContext context, AppScope s, Weapon w, Map gun) async {
    // Stars changed in the game since: bring them in before you pick.
    if (!_lo) await syncGearFavorites(s);
    if (!context.mounted) return;
    final res = await showModalBottomSheet<(Item, String, String, String?)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => _CustomizeSheet(
        weapon: w,
        gun: gun,
        any: _lo,
        shuffleOn: !_lo && _shuffleOn(s).contains(w.id.toLowerCase()),
        onShuffle: _lo
            ? null
            : () {
                Navigator.pop(c);
                _randomFavorite(s, w);
              },
      ),
    );
    if (res == null) return;
    await _apply(res.$1.name, (lo) {
      for (final g in (lo['Guns'] as List).whereType<Map>()) {
        if ('${g['ID']}'.toLowerCase() == w.id.toLowerCase()) {
          g['SkinID'] = res.$1.id;
          g['SkinLevelID'] = res.$2;
          g['ChromaID'] = res.$3;
          if (res.$4 != null && _lo) g['CharmID'] = res.$4!.isEmpty ? null : res.$4;
        }
      }
      // On your account a buddy goes on with one of your own copies.
      if (!_lo && res.$4 != null && res.$4 != '${gun['CharmID'] ?? ''}'.toLowerCase()) {
        final (_, missing) = applyBuddies(s, lo, {w.id: res.$4!.isEmpty ? '' : 'buddies:${res.$4}'});
        if (missing.isNotEmpty) throw RiotException('No free copy of ${missing.first}: every copy you own is already on another gun.');
      }
    });
  }

  Future<void> _savePreset(BuildContext context, AppScope s, Map lo) async {
    final list = gearPresets(s);
    final name = await askText(context, title: 'PRESET NAME', initial: 'Preset ${list.length + 1}');
    if (name == null || name.trim().isEmpty) return;
    setGearPresets(s, [...list, presetFrom(lo, name.trim())]);
    if (context.mounted) toast(context, 'Preset "${name.trim()}" saved');
  }
}

// ---------------------------------------------------------------- presets data

List<Map<String, dynamic>> gearPresets(AppScope s) => [for (final p in asList(s.data.db['gearPresets'])) if (p is Map) Map<String, dynamic>.from(p)];

void setGearPresets(AppScope s, List<Map<String, dynamic>> list) {
  s.data.db['gearPresets'] = list;
  s.data.save();
}

Map<String, dynamic> presetFrom(Map lo, String name) {
  final id = (lo['Identity'] as Map?) ?? const {};
  return {
    'id': uid(),
    'name': name,
    'at': DateTime.now().toUtc().toIso8601String(),
    'card': '${id['PlayerCardID'] ?? ''}'.toLowerCase(),
    'title': '${id['PlayerTitleID'] ?? ''}'.toLowerCase(),
    'sprays': [for (final e in _expressions(lo)) {'slot': e.slot, 'asset': e.asset, 'kind': e.kind}],
    'guns': {
      for (final g in (lo['Guns'] as List? ?? const []).whereType<Map>())
        '${g['ID']}'.toLowerCase(): {
          'skin': '${g['SkinID'] ?? ''}'.toLowerCase(),
          'level': '${g['SkinLevelID'] ?? ''}'.toLowerCase(),
          'chroma': '${g['ChromaID'] ?? ''}'.toLowerCase(),
          if ('${g['CharmID'] ?? ''}'.isNotEmpty) 'buddy': '${g['CharmID']}'.toLowerCase(),
        },
    },
  };
}

/// Puts a preset on a loadout, only with what this account owns.
int applyPreset(AppScope s, Map lo, Map preset, {bool any = false}) {
  final owned = s.riot.ownedExtras, up = s.riot.ownedUpgrades;
  var n = 0;
  final idn = lo['Identity'] as Map?;
  if (idn != null) {
    if ('${preset['card'] ?? ''}'.isNotEmpty && (any || owned.contains('playercards:${preset['card']}'))) {
      idn['PlayerCardID'] = preset['card'];
      n++;
    }
    if ('${preset['title'] ?? ''}'.isNotEmpty && (any || owned.contains('playertitles:${preset['title']}'))) {
      idn['PlayerTitleID'] = preset['title'];
      n++;
    }
  }
  for (final e in asList(preset['sprays']).whereType<Map>()) {
    if (any || owned.contains('${e['kind']}:${e['asset']}')) {
      _setExpression(lo, '${e['slot']}', '${e['asset']}', kind: '${e['kind'] ?? ''}' == 'flex' ? 'flex' : 'sprays');
      n++;
    }
  }
  final guns = asMap(preset['guns']);
  // Gun buddies: on a saved loadout any buddy; on your account your own copies.
  final buddies = <String, String>{};
  for (final g in (lo['Guns'] as List? ?? const []).whereType<Map>()) {
    final b = '${asMap(guns['${g['ID']}'.toLowerCase()])['buddy'] ?? ''}';
    if (b.isEmpty) continue;
    if (any) {
      g['CharmID'] = b;
    } else if (owned.contains('buddies:$b')) {
      buddies['${g['ID']}'] = 'buddies:$b';
    }
  }
  if (buddies.isNotEmpty) n += applyBuddies(s, lo, buddies).$1;
  for (final g in (lo['Guns'] as List? ?? const []).whereType<Map>()) {
    final want = asMap(guns['${g['ID']}'.toLowerCase()]);
    final skin = '${want['skin'] ?? ''}';
    if (skin.isEmpty) continue;
    final it = s.catalog.item(skin);
    if (!(any || s.data.owns(skin) || it.isDefault) || it.levels.isEmpty) continue;
    g['SkinID'] = skin;
    final level = '${want['level'] ?? ''}';
    g['SkinLevelID'] = any || up.contains(level) || level == it.levels.first.toLowerCase() ? level : it.levels.first;
    final chroma = '${want['chroma'] ?? ''}';
    g['ChromaID'] = (any && chroma.isNotEmpty) || up.contains(chroma) || (it.chromas.isNotEmpty && chroma == it.chromas.first.id.toLowerCase()) ? chroma : (it.chromas.isEmpty ? g['ChromaID'] : it.chromas.first.id);
    n++;
  }
  return n;
}

class _Presets extends StatefulWidget {
  const _Presets({required this.loadout, required this.apply, this.any = false});
  /// Loadout mode: presets go on with every item, owned or not.
  final bool any;
  final Map loadout;
  final Future<void> Function(String what, void Function(Map lo) change) apply;
  @override
  State<_Presets> createState() => _PresetsState();
}

class _PresetsState extends State<_Presets> {
  String query = '';

  void _edit(BuildContext context, String id) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => MyGearScreen(presetId: id), settings: const RouteSettings(name: 'Preset'))).then((_) {
        if (mounted) setState(() {});
      });

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final all = gearPresets(s);
    final list = all.where((p) => query.isEmpty || '${p['name']}'.toLowerCase().contains(query)).toList();
    final wide = MediaQuery.sizeOf(context).width >= 760;
    Widget act(IconData icon, String tip, VoidCallback on, {Color? color, bool primary = false}) => Tooltip(
          message: tip,
          child: primary
              ? IconButton.filled(visualDensity: VisualDensity.compact, onPressed: on, icon: Icon(icon, size: 18))
              : IconButton(visualDensity: VisualDensity.compact, onPressed: on, icon: Icon(icon, size: 18, color: color ?? VColors.text)),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
      Row(children: [
        Expanded(child: Text('EQUIPMENT PRESETS · ${all.length}', style: VText.d(18, weight: FontWeight.w900))),
      ]),
      const Muted('Your card, title, sprays and every weapon\'s skin, variant, level and buddy. Synced with your VALOWISH account.', size: 11),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: () {
            final p = presetFrom(widget.loadout, 'Preset ${all.length + 1}');
            setGearPresets(s, [...gearPresets(s), p]);
            _edit(context, '${p['id']}');
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('NEW PRESET'),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            final name = await askText(context, title: 'PRESET NAME', initial: 'Preset ${all.length + 1}');
            if (name == null || name.trim().isEmpty) return;
            setGearPresets(s, [...gearPresets(s), presetFrom(widget.loadout, name.trim())]);
            setState(() {});
          },
          icon: const Icon(Icons.save_outlined, size: 18),
          label: Text(widget.any ? 'SAVE THIS LOADOUT' : 'SAVE EQUIPPED'),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => GearRandomizer(mix: true, start: virtualToItems(s, widget.loadout, const {}))))
              .then((_) {
            if (mounted) setState(() {});
          }),
          icon: const Icon(Icons.casino_outlined, size: 18),
          label: const Text('RANDOM MIX'),
        ),
      ]),
      const SizedBox(height: 10),
      TextField(decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Search presets'), onChanged: (v) => setState(() => query = v.trim().toLowerCase())),
      const SizedBox(height: 10),
      if (list.isEmpty) const Panel(child: Muted('No presets yet. NEW PRESET builds one without equipping anything; SAVE EQUIPPED keeps what you have on; RANDOM MIX rolls one.')),
      for (final p in list)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Panel(
            padding: const EdgeInsets.fromLTRB(10, 10, 6, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                _thumb(s, p),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${p['name']}', softWrap: true, style: VText.d(17, weight: FontWeight.w800)),
                  Text([
                    '${asMap(p['guns']).length} weapons',
                    '${asList(p['sprays']).length} sprays',
                    if (s.catalog.item('playertitles:${p['title']}').known) s.catalog.item('playertitles:${p['title']}').name,
                  ].join(' · '), softWrap: true, style: VText.m(9)),
                ])),
                if (wide) ..._acts(context, s, p, act),
              ]),
              if (!wide) Wrap(alignment: WrapAlignment.end, children: _acts(context, s, p, act)),
            ]),
          ),
        ),
    ]);
  }

  // The preset's actions as visible icons.
  List<Widget> _acts(BuildContext context, AppScope s, Map<String, dynamic> p, Widget Function(IconData, String, VoidCallback, {Color? color, bool primary}) act) => [
        act(Icons.visibility_outlined, 'Preview', () => _preview(context, s, p)),
        act(Icons.edit_outlined, 'Edit without equipping', () => _edit(context, '${p['id']}')),
        act(Icons.copy_outlined, 'Duplicate', () {
          setGearPresets(s, [...gearPresets(s), {...jsonCopy(p), 'id': uid(), 'name': '${p['name']} copy', 'at': DateTime.now().toUtc().toIso8601String()}]);
          setState(() {});
        }),
        act(Icons.dashboard_customize_outlined, 'Send to Loadouts', () {
          s.data.setRecords('loadouts', [...s.data.records('loadouts'), presetToLoadout(s, p)], 'Loadout made from a preset');
          toast(context, '"${p['name']}" added to Loadouts');
        }),
        if (!widget.any)
          act(Icons.sync_alt, 'Replace with what\'s equipped', () async {
            if (!await confirm(context, title: 'REPLACE ${'${p['name']}'.toUpperCase()}?', ok: 'REPLACE', message: 'The preset becomes what you have equipped now.')) return;
            setGearPresets(s, [for (final x in gearPresets(s)) x['id'] == p['id'] ? {...presetFrom(widget.loadout, '${p['name']}'), 'id': p['id']} : x]);
            setState(() {});
          }),
        act(Icons.drive_file_rename_outline, 'Rename', () async {
          final n = await askText(context, title: 'RENAME', initial: '${p['name']}');
          if (n == null || n.trim().isEmpty) return;
          setGearPresets(s, [for (final x in gearPresets(s)) x['id'] == p['id'] ? {...x, 'name': n.trim()} : x]);
          setState(() {});
        }),
        act(Icons.delete_outline, 'Delete', () async {
          if (!await confirm(context, title: 'DELETE ${'${p['name']}'.toUpperCase()}?', ok: 'DELETE', message: 'Only the preset is removed.')) return;
          setGearPresets(s, [for (final x in gearPresets(s)) if (x['id'] != p['id']) x]);
          setState(() {});
        }, color: VColors.red),
        act(Icons.upload, widget.any ? 'Put it on this loadout' : 'Equip on my account', () => widget.apply('Preset "${p['name']}"', (lo) => applyPreset(s, lo, p, any: widget.any)), primary: true),
      ];

  Widget _thumb(AppScope s, Map p) {
    final card = s.catalog.item('playercards:${p['card']}');
    return SizedBox(width: 44, height: 70, child: card.icon.isEmpty ? const Icon(Icons.bookmark_outline) : webImage(card.icon, fit: BoxFit.cover));
  }

  /// The eye: everything in the preset with full names.
  Future<void> _preview(BuildContext context, AppScope s, Map<String, dynamic> p) async {
    final byWeaponId = {for (final w in s.catalog.weaponList) w.id.toLowerCase(): w};
    final title = s.catalog.item('playertitles:${p['title']}');
    final card = s.catalog.item('playercards:${p['card']}');
    final apply = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        builder: (c, ctl) => ListView(controller: ctl, padding: const EdgeInsets.fromLTRB(16, 0, 16, 30), children: [
          Row(children: [
            Expanded(child: Text('${p['name']}'.toUpperCase(), softWrap: true, style: VText.d(22, weight: FontWeight.w900))),
            Tooltip(message: 'Edit without equipping', child: IconButton.outlined(onPressed: () => Navigator.pop(c, 'edit'), icon: const Icon(Icons.edit_outlined))),
            const SizedBox(width: 6),
            Tooltip(message: widget.any ? 'Put it on this loadout' : 'Equip on my account', child: IconButton.filled(onPressed: () => Navigator.pop(c, 'apply'), icon: const Icon(Icons.upload))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            _thumb(s, p),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('PLAYER CARD', style: VText.m(8)),
              Text(card.known ? card.name : 'None', softWrap: true, style: VText.b(13, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('TITLE', style: VText.m(8)),
              Text(title.known ? title.name : 'No title', softWrap: true, style: VText.b(13, weight: FontWeight.w700)),
            ])),
          ]),
          const SizedBox(height: 10),
          Text('SPRAY WHEEL', style: VText.m(9)),
          const SizedBox(height: 4),
          for (final e in asList(p['sprays']).whereType<Map>())
            Builder(builder: (_) {
              final it = s.catalog.item('${e['kind']}:${e['asset']}');
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(children: [
                  SizedBox(width: 44, height: 44, child: Art(it, height: 44)),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${e['kind'] == 'flex' ? 'FLEX' : 'SPRAY'} · ${it.known ? it.name : 'Empty'}', softWrap: true, style: VText.b(12))),
                ]),
              );
            }),
          const SizedBox(height: 8),
          Text('WEAPONS', style: VText.m(9)),
          const SizedBox(height: 4),
          for (final e in asMap(p['guns']).entries)
            Builder(builder: (_) {
              final g = asMap(e.value);
              final it = s.catalog.item('${g['skin']}');
              final ch = it.chromas.where((c) => c.id.toLowerCase() == '${g['chroma'] ?? ''}'.toLowerCase()).firstOrNull;
              final li = it.levels.indexWhere((l) => l.toLowerCase() == '${g['level'] ?? ''}'.toLowerCase());
              final b = '${g['buddy'] ?? ''}'.isEmpty ? null : s.catalog.item('buddies:${g['buddy']}');
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(8),
                decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 8, side: BorderSide(color: itemColor(it).withValues(alpha: 0.45)))),
                child: Row(children: [
                  SizedBox(width: 96, height: 40, child: ch != null && ch.render.isNotEmpty ? webImage(ch.render, fit: BoxFit.contain) : Art(it, height: 40)),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(byWeaponId[e.key]?.name.toUpperCase() ?? '', style: VText.m(8)),
                    Text(it.isDefault || !it.known ? 'Standard ${byWeaponId[e.key]?.name ?? ''}' : it.name, softWrap: true, style: VText.b(13, weight: FontWeight.w700)),
                    Text([
                      if (ch != null && it.chromas.length > 1) ch.id == it.chromas.first.id ? 'BASE VARIANT' : ch.name.split('\n').last.replaceAll(RegExp(r'^.*\(|\)$'), '').toUpperCase(),
                      if (li >= 0 && it.levels.length > 1) 'LEVEL ${li + 1}/${it.levels.length}',
                      if (b != null && b.known) 'BUDDY: ${b.name.toUpperCase()}',
                    ].join(' · '), softWrap: true, style: VText.m(8, color: VColors.gold)),
                  ])),
                  if (b != null && b.known) SizedBox(width: 30, height: 30, child: Art(b, height: 30)),
                ]),
              );
            }),
        ]),
      ),
    );
    if (!context.mounted) return;
    if (apply == 'apply') await widget.apply('Preset "${p['name']}"', (lo) => applyPreset(s, lo, p, any: widget.any));
    if (apply == 'edit' && context.mounted) _edit(context, '${p['id']}');
    if (mounted) setState(() {});
  }
}

// ---------------------------------------------------------------- gear info

class _GearInfo extends StatefulWidget {
  const _GearInfo({required this.loadout});
  final Map loadout;
  @override
  State<_GearInfo> createState() => _GearInfoState();
}

class _GearInfoState extends State<_GearInfo> {
  String kind = 'skins', query = '';

  @override
  void initState() {
    super.initState();
    // Battle passes, to count the ones you bought.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = AppScope.of(context);
      s.content.ensurePasses().then((_) {
        PassBook.instance.set(s.content.contracts, s.catalog, agents: s.content.agentNames);
        if (mounted) setState(() {});
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final r = s.riot;
    final a = r.active!;
    final owned = r.ownedExtras;
    final skins = [for (final id in d.owned) if (s.catalog.item(id).kind == 'skins') s.catalog.item(id)];
    int count(String k) => owned.where((x) => x.startsWith('$k:')).length;
    num vp = 0;
    var unpriced = 0;
    for (final it in [...skins, for (final x in owned) if (!x.startsWith('agents:')) s.catalog.item(x)]) {
      final p = priceOf(d, it);
      if (p == null) {
        if (it.kind == 'skins') unpriced++;
      } else {
        vp += p;
      }
    }
    final book = PriceBook.instance;
    final rp = skins.fold<int>(0, (a, it) => a + ((book.rpToMax(it) ?? 0) - (book.rpToMax(it, have: r.ownedUpgrades) ?? 0)));
    // 13.0: Radianite still needed to max what you own, with or without variants.
    final rpLeftLevels = skins.fold<int>(0, (a, it) => a + (book.rpToMax(it, have: r.ownedUpgrades, variants: false) ?? 0));
    final rpLeftAll = skins.fold<int>(0, (a, it) => a + (book.rpToMax(it, have: r.ownedUpgrades, variants: true) ?? 0));
    final rpLeft = book.rpVariants ? rpLeftAll : rpLeftLevels;
    final upgradable = skins.where((it) => (book.rpToMax(it, have: r.ownedUpgrades, variants: book.rpVariants) ?? 0) > 0).length;
    // 13.0: how many skins you own of each edition (and those with none).
    final countByEdition = <String, int>{};
    for (final it in skins) {
      if (it.isDefault) continue;
      final e = it.edition.isEmpty ? '' : it.edition;
      countByEdition[e] = (countByEdition[e] ?? 0) + 1;
    }
    final countEditions = [for (final e in kEditions.values) if ((countByEdition[e.name] ?? 0) > 0) e]..sort((x, y) => y.rank.compareTo(x.rank));
    final noEdition = countByEdition[''] ?? 0;
    final countTotal = countByEdition.values.fold<int>(0, (a, b) => a + b);
    final levels = r.ownedUpgrades.where((x) => skins.any((it) => it.levels.skip(1).any((l) => l.toLowerCase() == x))).length;
    final chromas = r.ownedUpgrades.where((x) => skins.any((it) => it.chromas.skip(1).any((c) => c.id.toLowerCase() == x))).length;
    // Equipped value by type.
    final lo = widget.loadout;
    num eqSkins = 0, eqBuddies = 0, eqSprays = 0;
    for (final g in (lo['Guns'] as List? ?? const []).whereType<Map>()) {
      eqSkins += priceOf(d, s.catalog.item('${g['SkinID'] ?? ''}'.toLowerCase())) ?? 0;
      if (g['CharmID'] != null) eqBuddies += priceOf(d, s.catalog.item(s.catalog.idForRiot('buddies', '${g['CharmID']}') ?? '')) ?? 0;
    }
    for (final e in _expressions(lo)) {
      eqSprays += priceOf(d, s.catalog.item(s.catalog.idForRiot(e.kind, e.asset) ?? '')) ?? 0;
    }
    final idn = (lo['Identity'] as Map?) ?? const {};
    final eqCard = priceOf(d, s.catalog.item('playercards:${'${idn['PlayerCardID'] ?? ''}'.toLowerCase()}')) ?? 0;
    final eqTitle = priceOf(d, s.catalog.item('playertitles:${'${idn['PlayerTitleID'] ?? ''}'.toLowerCase()}')) ?? 0;
    final w = r.walletFor(a.puuid);
    final rank = r.profileFor == a.puuid ? r.rankInfo : null;
    final tier = rank == null ? null : s.content.rank(rank.tier);
    final card = AccountCards.instance.of(a.puuid);
    final browse = [
      for (final it in (kind == 'skins' ? skins : [for (final x in owned) if (x.startsWith('$kind:')) s.catalog.item(x)]))
        if (query.isEmpty || it.name.toLowerCase().contains(query)) it,
    ]..sort((a, b) => a.name.compareTo(b.name));
    // 11.0.2: value by edition, for the bar.
    final byEdition = <String, num>{};
    for (final it in skins) {
      final p = priceOf(d, it);
      if (p != null && it.edition.isNotEmpty) byEdition[it.edition] = (byEdition[it.edition] ?? 0) + p;
    }
    final editions = [for (final e in kEditions.values) if ((byEdition[e.name] ?? 0) > 0) e]..sort((x, y) => y.rank.compareTo(x.rank));
    final skinVp = editions.fold<num>(0, (t, e) => t + byEdition[e.name]!);
    final eqTotal = eqSkins + eqBuddies + eqCard + eqTitle + eqSprays;
    final passes = PassBook.instance.boughtPasses(d.owns);
    final withPasses = asMap(d.db['preferences'])['gearValuePasses'] == true;
    Widget section(String title, Widget child, {Widget? trailing}) => Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Expanded(child: Text(title, style: VText.d(18, weight: FontWeight.w900))), if (trailing != null) trailing]),
            const SizedBox(height: 10),
            child,
          ]),
        );
    Widget grid(List<Widget> tiles, {double min = 150}) => LayoutBuilder(builder: (context, box) {
          final cols = math.max(2, (box.maxWidth / min).floor());
          final cw = (box.maxWidth - 8 * (cols - 1)) / cols;
          return Wrap(spacing: 8, runSpacing: 8, children: [for (final t in tiles) SizedBox(width: cw, child: t)]);
        });
    Widget owns(IconData icon, String value, String label) => Container(
          padding: const EdgeInsets.all(12),
          decoration: ShapeDecoration(color: VColors.raised, shape: cutShape(cut: 8)),
          child: Row(children: [
            Icon(icon, size: 22, color: VColors.red),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: VText.d(24, weight: FontWeight.w900))),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
              ]),
            ),
          ]),
        );
    Widget money(Currency c, String value, String label) => Expanded(
          child: Row(children: [
            CurrencyIcon(c, size: 22),
            const SizedBox(width: 8),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: VText.d(22, weight: FontWeight.w900))),
                Text(label, style: VText.b(10, color: VColors.muted)),
              ]),
            ),
          ]),
        );
    final cardArt = card.wideArt;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
      // Account header: your card behind, rank, level, region and wallet.
      ClipPath(
        clipper: ShapeBorderClipper(shape: cutShape(cut: 14)),
        child: Stack(children: [
          Positioned.fill(child: cardArt.isEmpty ? const ColoredBox(color: VColors.panel2) : webImage(cardArt, fit: BoxFit.cover)),
          const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColor(0xF20A0F15), VColor(0xB30A0F15), VColor(0x660A0F15)])))),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                if (rank != null && rank.tier > 2) Padding(padding: const EdgeInsets.only(right: 12), child: RankBadge(tier: rank.tier, size: 54, label: false)),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(a.riotId.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(26, weight: FontWeight.w900)),
                    Text([
                      if (tier != null && rank != null) '${tier.name[0]}${tier.name.substring(1).toLowerCase()}${rank.tier > 2 ? ' · ${rank.rr} RR' : ''}',
                      if (card.level != null) 'Level ${card.level}',
                      a.region.toUpperCase(),
                    ].join(' · '), style: VText.b(13, weight: FontWeight.w700)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                money(Currency.vp, w == null ? '—' : fmt(w.vp), 'VALORANT Points'),
                money(Currency.radianite, w == null ? '—' : fmt(w.radianite), 'Radianite'),
                money(Currency.kingdom, w == null ? '—' : fmt(w.kingdom), 'Kingdom Credits'),
              ]),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      // Collection value: one big number, then what it's made of.
      section(
        'COLLECTION VALUE',
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const CurrencyIcon(Currency.vp, size: 30, color: VColors.red),
            const SizedBox(width: 8),
            Text(fmt(vp + (withPasses ? passes.length * 1000 : 0)), style: VText.d(46, weight: FontWeight.w900)),
            const SizedBox(width: 10),
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Muted('at store prices, everything you own', size: 12)),
          ]),
          const SizedBox(height: 4),
          const SizedBox(height: 6),
          // 11.2: battle passes in the value (1,000 VP each), or not.
          Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilterChip(
              avatar: const Icon(Icons.military_tech_outlined, size: 16),
              label: Text('Count battle passes · ${passes.length}'),
              selected: withPasses,
              onSelected: (v) {
                s.data.db['preferences'] = {...asMap(s.data.db['preferences']), 'gearValuePasses': v};
                s.data.save();
                setState(() {});
              },
            ),
            if (withPasses && passes.isNotEmpty) Muted('${passes.length} × 1,000 VP = ${fmt(passes.length * 1000)} VP', size: 12),
          ]),
          if (withPasses && passes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Muted([for (final x in passes) PassBook.label(x)].join(' · '), size: 11),
            ),
          const SizedBox(height: 6),
          Wrap(spacing: 16, runSpacing: 4, children: [
            Text('+ ${fmt(rp)} RP in skin upgrades', style: VText.b(12, weight: FontWeight.w700)),
            if (unpriced > 0) Muted('$unpriced skin${unpriced == 1 ? '' : 's'} with no price (Battle Pass, free or event)', size: 12),
          ]),
          if (skinVp > 0) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 12,
                child: Row(children: [
                  for (final e in editions) Expanded(flex: math.max(1, (byEdition[e.name]! * 1000 / skinVp).round()), child: Container(color: Color(e.color))),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 14, runSpacing: 8, children: [
              for (final e in editions)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(width: 18, height: 18, child: webImage(e.icon)),
                  const SizedBox(width: 6),
                  Text('${e.name} ', style: VText.b(12, weight: FontWeight.w800, color: Color(e.color))),
                  Text('${fmt(byEdition[e.name]!)} VP · ${skins.where((x) => x.edition == e.name).length}', style: VText.b(12, color: VColors.muted)),
                ]),
            ]),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      // 13.0: your skins by edition, by count (the bar above is by value).
      if (countTotal > 0)
        section(
          'SKINS BY EDITION',
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 12,
                child: Row(children: [
                  for (final e in countEditions) Expanded(flex: countByEdition[e.name]!, child: Container(color: Color(e.color))),
                  if (noEdition > 0) Expanded(flex: noEdition, child: Container(color: VColors.lineHi)),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 14, runSpacing: 8, children: [
              for (final e in countEditions)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(width: 18, height: 18, child: webImage(e.icon)),
                  const SizedBox(width: 6),
                  Text('${e.name} ', style: VText.b(12, weight: FontWeight.w800, color: Color(e.color))),
                  Text('${countByEdition[e.name]} · ${(countByEdition[e.name]! * 100 / countTotal).round()}%', style: VText.b(12, color: VColors.muted)),
                ]),
              if (noEdition > 0)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 12, height: 12, color: VColors.lineHi),
                  const SizedBox(width: 6),
                  Text('No edition ', style: VText.b(12, weight: FontWeight.w800)),
                  Text('$noEdition · ${(noEdition * 100 / countTotal).round()}% (battle pass, events, agents)', style: VText.b(12, color: VColors.muted)),
                ]),
            ]),
          ]),
          trailing: Text('$countTotal skins', style: VText.d(18, weight: FontWeight.w900, color: VColors.red)),
        ),
      if (countTotal > 0) const SizedBox(height: 12),
      // 13.0: Radianite still needed to max your skins.
      ListenableBuilder(
        listenable: PriceBook.instance,
        builder: (context, _) => section(
          'RADIANITE TO MAX',
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              const CurrencyIcon(Currency.radianite, size: 28),
              const SizedBox(width: 8),
              Text(fmt(rpLeft), style: VText.d(40, weight: FontWeight.w900)),
              const SizedBox(width: 10),
              Flexible(child: Padding(padding: const EdgeInsets.only(bottom: 7), child: Muted('to max $upgradable skin${upgradable == 1 ? '' : 's'}${book.rpVariants ? ', variants included' : ', levels only'}', size: 12))),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              ChoiceChip(label: Text('With variants · ${fmt(rpLeftAll)}'), selected: book.rpVariants, showCheckmark: false, onSelected: (_) => book.setRpVariants(true)),
              ChoiceChip(label: Text('Levels only · ${fmt(rpLeftLevels)}'), selected: !book.rpVariants, showCheckmark: false, onSelected: (_) => book.setRpVariants(false)),
            ]),
            const SizedBox(height: 8),
            Text('Already spent: ${fmt(rp)} RP on $levels level${levels == 1 ? '' : 's'} and $chromas variant${chromas == 1 ? '' : 's'}', style: VText.b(12, weight: FontWeight.w700)),
            if (r.walletFor(a.puuid) != null) ...[
              const SizedBox(height: 4),
              Builder(builder: (context) {
                final have = r.walletFor(a.puuid)?.radianite ?? 0;
                return Muted(have >= rpLeft ? 'You have ${fmt(have)} RP: enough to max everything.' : 'You have ${fmt(have)} RP: ${fmt(rpLeft - have)} RP short.', size: 12);
              }),
            ],
          ]),
        ),
      ),
      const SizedBox(height: 12),
      section(
        'WHAT YOU OWN',
        grid([
          owns(Icons.gps_fixed, '${skins.length}', 'Weapon skins'),
          owns(Icons.auto_awesome, '$levels', 'Skin levels unlocked'),
          owns(Icons.palette_outlined, '$chromas', 'Variants unlocked'),
          owns(Icons.toys_outlined, '${count('buddies')}', 'Gun buddies'),
          owns(Icons.style_outlined, '${count('playercards')}', 'Player cards'),
          owns(Icons.format_paint_outlined, '${count('sprays')}', 'Sprays'),
          owns(Icons.title, '${count('playertitles')}', 'Player titles'),
          owns(Icons.emoji_emotions_outlined, '${count('flex')}', 'Flex'),
        ]),
      ),
      const SizedBox(height: 12),
      section(
        'EQUIPPED RIGHT NOW',
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (label, v) in [('Weapon skins', eqSkins), ('Gun buddies', eqBuddies), ('Player card', eqCard), ('Player title', eqTitle), ('Sprays', eqSprays)])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                SizedBox(width: 110, child: Text(label, style: VText.b(12, weight: FontWeight.w700))),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: eqTotal == 0 ? 0 : v / eqTotal, minHeight: 8, backgroundColor: VColors.line, color: VColors.red),
                  ),
                ),
                SizedBox(width: 90, child: Text('${fmt(v)} VP', textAlign: TextAlign.right, style: VText.b(12, weight: FontWeight.w800))),
              ]),
            ),
        ]),
        trailing: Text('${fmt(eqTotal)} VP', style: VText.d(20, weight: FontWeight.w900, color: VColors.red)),
      ),
      const SizedBox(height: 12),
      section(
        'OWNED GEAR',
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final k in [('skins', 'Skins', skins.length), ('buddies', 'Buddies', count('buddies')), ('playercards', 'Cards', count('playercards')), ('sprays', 'Sprays', count('sprays')), ('playertitles', 'Titles', count('playertitles')), ('flex', 'Flex', count('flex'))])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text('${k.$2} · ${k.$3}'), selected: kind == k.$1, showCheckmark: false, onSelected: (_) => setState(() => kind = k.$1)),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          TextField(decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Search what you own'), onChanged: (v) => setState(() => query = v.trim().toLowerCase())),
          const SizedBox(height: 10),
          if (browse.isEmpty) const Muted('Nothing here yet.', size: 12),
          // 11.2: bigger cards (2 on phones, more on wider screens).
          LayoutBuilder(builder: (context, box) {
            final cols = math.max(2, (box.maxWidth / 230).floor());
            return GridView.count(
              crossAxisCount: cols,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: kind == 'playercards' ? 0.55 : kind == 'skins' ? 1.25 : 0.95,
              children: [for (final it in browse.take(240)) CosmeticCard(item: it, onTap: () => openSkin(context, it.id))],
            );
          }),
          if (browse.length > 240) const Padding(padding: EdgeInsets.only(top: 8), child: Muted('Showing the first 240. Search to find the rest.', size: 11)),
        ]),
        trailing: Text('${browse.length}', style: VText.d(18, weight: FontWeight.w900, color: VColors.muted)),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- rate your items

// ---------------------------------------------------------------- sheets

class _PickSheet extends StatefulWidget {
  const _PickSheet({required this.title, required this.items, required this.current});
  final String title, current;
  final List<Item> items;
  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  String q = '';
  bool grid = true;
  /// Sprays and flex together in one slot, like the game: all, sprays or flex.
  String only = 'all';
  final ItemFilter filter = ItemFilter();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final kinds = {for (final it in widget.items) it.kind};
    final pool = only == 'all' ? widget.items : widget.items.where((it) => it.kind == only).toList();
    final list = filter.apply(d, pool, query: q, equipped: (x) => x.id == widget.current);
    final cols = MediaQuery.sizeOf(context).width >= 700 ? 5 : 3;
    Widget tile(Item it) {
      final on = it.id == widget.current;
      return InkWell(
        onTap: () => Navigator.pop(context, it),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: VColors.panel2, border: Border.all(color: on ? VColors.green : itemColor(it).withValues(alpha: 0.35), width: on ? 2 : 1)),
          child: Column(children: [
            Expanded(child: it.icon.isEmpty ? Center(child: Text(it.name, textAlign: TextAlign.center, style: VText.d(14, weight: FontWeight.w800))) : Art(it, height: 80)),
            Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.m(9, color: VColors.text)),
            Text(on ? 'EQUIPPED' : priceLabel(d, it), style: VText.m(8, color: on ? VColors.green : VColors.gold)),
          ]),
        ),
      );
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (c, ctl) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('${widget.title} · ${widget.items.length} OWNED', style: VText.d(18, weight: FontWeight.w900))),
              IconButton(tooltip: grid ? 'List' : 'Grid', icon: Icon(grid ? Icons.view_list : Icons.grid_view), onPressed: () => setState(() => grid = !grid)),
            ]),
            const SizedBox(height: 6),
            TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search, size: 18), hintText: kinds.length > 1 ? 'Search sprays and flex' : 'Search'), onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
            const SizedBox(height: 6),
            if (kinds.length > 1) ...[
              Row(children: [
                for (final k in [('all', 'ALL', widget.items.length), for (final x in kinds) (x, x == 'flex' ? 'FLEX' : 'SPRAYS', widget.items.where((i) => i.kind == x).length)])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: CutChip(label: '${k.$2} ${k.$3}', selected: only == k.$1, onTap: () => setState(() => only = k.$1)),
                  ),
              ]),
              const SizedBox(height: 6),
            ],
            ItemFilterBar(filter: filter, items: pool, onChanged: () => setState(() {}), flags: const ['equipped', 'wishlist', 'favorites']),
            const SizedBox(height: 4),
            countLine(list.length, pool.length, 'items'),
          ]),
        ),
        Expanded(
          child: list.isEmpty
              ? Center(child: Muted(widget.items.isEmpty ? 'Nothing owned here yet.' : 'Nothing matches these filters.'))
              : grid
                  ? GridView.count(
                      controller: ctl,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
                      crossAxisCount: cols,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 0.8,
                      children: [for (final it in list) tile(it)],
                    )
                  : ListView(
                      controller: ctl,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
                      children: [
                        for (final it in list)
                          CosmeticRow(
                            item: it,
                            onTap: () => Navigator.pop(context, it),
                            trailing: it.id == widget.current ? Padding(padding: const EdgeInsets.only(right: 8), child: Text('EQUIPPED', style: VText.m(9, color: VColors.green))) : null,
                          ),
                      ],
                    ),
        ),
      ]),
    );
  }
}

/// Customize one weapon: owned skins, variant and level, then Equip.
class _CustomizeSheet extends StatefulWidget {
  const _CustomizeSheet({required this.weapon, required this.gun, this.any = false, this.shuffleOn = false, this.onShuffle});
  final Weapon weapon;
  final Map gun;
  /// Random favorite (account only): on for this weapon, and what tapping the tile does.
  final bool shuffleOn;
  final VoidCallback? onShuffle;
  /// Loadout mode: every skin, level and variant, plus the gun buddy.
  final bool any;
  @override
  State<_CustomizeSheet> createState() => _CustomizeSheetState();
}

class _CustomizeSheetState extends State<_CustomizeSheet> {
  late String skin = '${widget.gun['SkinID'] ?? ''}'.toLowerCase();
  late String level = '${widget.gun['SkinLevelID'] ?? ''}'.toLowerCase();
  late String chroma = '${widget.gun['ChromaID'] ?? ''}'.toLowerCase();
  late String buddy = widget.gun['CharmID'] == null ? '' : '${widget.gun['CharmID']}'.toLowerCase();
  String q = '';
  bool grid = true;
  final ItemFilter filter = ItemFilter();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final up = s.riot.ownedUpgrades;
    final equipped = '${widget.gun['SkinID'] ?? ''}'.toLowerCase();
    final skins = [
      for (final it in s.catalog.kind('skins'))
        if (it.weapon == widget.weapon.name && (widget.any || s.data.owns(it.id) || it.isDefault) && it.levels.isNotEmpty) it,
    ]..sort((a, b) => a.isDefault ? -1 : b.isDefault ? 1 : a.name.compareTo(b.name));
    bool upgraded(Item x) => x.levels.skip(1).any((l) => up.contains(l.toLowerCase())) || x.chromas.skip(1).any((c) => up.contains(c.id.toLowerCase()));
    final shown = filter.apply(s.data, skins, query: q, upgraded: upgraded, equipped: (x) => x.id.toLowerCase() == equipped);
    final it = s.catalog.item(skin);
    final ownedLevels = [for (final (i, l) in it.levels.indexed) if (widget.any || i == 0 || up.contains(l.toLowerCase())) (i, l)];
    final ownedChromas = [for (final (i, c) in it.chromas.indexed) if (widget.any || i == 0 || up.contains(c.id.toLowerCase())) c];
    final buddyWas = widget.gun['CharmID'] == null ? '' : '${widget.gun['CharmID']}'.toLowerCase();
    final changed = skin != equipped || level != '${widget.gun['SkinLevelID'] ?? ''}'.toLowerCase() || chroma != '${widget.gun['ChromaID'] ?? ''}'.toLowerCase() || buddy != buddyWas;
    final b = buddy.isEmpty ? null : s.catalog.item(s.catalog.idForRiot('buddies', buddy) ?? 'buddies:$buddy');
    void selectSkin(Item x) => setState(() {
          skin = x.id.toLowerCase();
          final lv = [for (final (i, l) in x.levels.indexed) if (widget.any || i == 0 || up.contains(l.toLowerCase())) l];
          level = lv.last.toLowerCase();
          chroma = x.chromas.isEmpty ? '' : x.chromas.first.id.toLowerCase();
        });
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      builder: (c, ctl) => ListView(controller: ctl, padding: const EdgeInsets.fromLTRB(16, 0, 16, 30), children: [
        // 11.0.2: Random favorite on: shown like VALORANT's Collection (the gun's
        // silhouette with the shuffle mark).
        if (widget.shuffleOn) ...[
          _RandomFavoriteHero(weapon: widget.weapon, favorites: skins.where((x) => s.data.favorites.contains(x.id) && s.data.owns(x.id)).length),
          const SizedBox(height: 12),
        ],
        Row(children: [
          Expanded(child: Text('CUSTOMIZE ${widget.weapon.name.toUpperCase()}', style: VText.d(22, weight: FontWeight.w900))),
          // The skin's full page: demo videos, variants, levels, prices…
          // Favorite, like in VALORANT: shuffle (⇄) picks between your favorites.
          if (!it.isDefault && it.known)
            Builder(builder: (context) {
              final fav = s.data.favorites.contains(it.id);
              return Tooltip(
                message: fav ? 'Remove from favorites' : 'Favorite (★, like in VALORANT): Random favorite picks between them',
                child: IconButton.outlined(
                  onPressed: () async {
                    await toggleGearFavorite(context, s, it.id);
                    if (mounted) setState(() {});
                  },
                  icon: Icon(fav ? Icons.star : Icons.star_border, color: fav ? VColors.red : null),
                ),
              );
            }),
          const SizedBox(width: 6),
          if (!it.isDefault && it.known)
            Tooltip(message: 'Open the skin page (demos, variants, levels)', child: IconButton.outlined(onPressed: () => openSkin(context, it.id), icon: const Icon(Icons.open_in_new))),
        ]),
        const SizedBox(height: 8),
        Container(
          height: 150,
          decoration: ShapeDecoration(shape: cutShape(cut: 12, side: BorderSide(color: itemColor(it).withValues(alpha: 0.6))), color: VColors.panel2),
          child: Center(
            child: Builder(builder: (_) {
              final ch = it.chromas.where((x) => x.id.toLowerCase() == chroma).firstOrNull;
              return ch != null && ch.render.isNotEmpty ? webImage(ch.render, height: 120) : Art(it, height: 120);
            }),
          ),
        ),
        const SizedBox(height: 6),
        Text(it.isDefault ? 'Standard ${widget.weapon.name}' : it.name, textAlign: TextAlign.center, style: VText.d(18, weight: FontWeight.w800)),
        // Demos, like on the skin page: the selected variant and each level.
        Builder(builder: (_) {
          final ch = it.chromas.where((x) => x.id.toLowerCase() == chroma).firstOrNull;
          final demos = <(String, String)>[
            if (ch != null && ch.video.isNotEmpty) (ch.name.split('\n').last.trim().isEmpty ? 'VARIANT' : 'VARIANT', ch.video),
            for (final (i, l) in it.levelInfo.indexed)
              if (l.video.isNotEmpty) ('LEVEL ${i + 1}${l.kind.isEmpty ? '' : ' · ${l.kind.replaceAll('EEquippableSkinLevelItem::', '').toUpperCase()}'}', l.video),
          ];
          if (demos.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
              for (final d in demos)
                ActionChip(
                  avatar: const Icon(Icons.play_arrow, size: 16, color: VColors.red),
                  label: Text(d.$1),
                  onPressed: () => playVideo(context, d.$2, title: it.name),
                ),
            ]),
          );
        }),
        if (b != null && b.known)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(width: 40, height: 40, child: Art(b, height: 40)),
              const SizedBox(width: 8),
              Flexible(child: Text('BUDDY: ${b.name.toUpperCase()}', textAlign: TextAlign.center, style: VText.m(10, color: VColors.gold))),
            ]),
          ),
        if (ownedChromas.length > 1) ...[
          const SizedBox(height: 10),
          Text('VARIANTS', style: VText.m(10)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final ch in ownedChromas)
              ChoiceChip(
                avatar: ch.swatch.isEmpty ? null : ClipOval(child: webImage(ch.swatch, width: 18, height: 18, fit: BoxFit.cover)),
                label: Text(ch.name.split('\n').last.replaceAll(RegExp(r'^.*\(|\)$'), '')),
                selected: chroma == ch.id.toLowerCase(),
                onSelected: (_) => setState(() => chroma = ch.id.toLowerCase()),
              ),
          ]),
        ],
        if (ownedLevels.length > 1) ...[
          const SizedBox(height: 10),
          Text('LEVELS', style: VText.m(10)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final l in ownedLevels)
              ChoiceChip(label: Text('LEVEL ${l.$1 + 1}'), selected: level == l.$2.toLowerCase(), onSelected: (_) => setState(() => level = l.$2.toLowerCase())),
          ]),
        ],
        ...[
          const SizedBox(height: 10),
          Text(widget.any ? 'GUN BUDDY' : 'GUN BUDDY · ${s.riot.buddyInstances.length} COPIES YOU OWN', style: VText.m(10)),
          const SizedBox(height: 4),
          Material(
            color: VColors.panel2,
            shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
            child: InkWell(
              onTap: () async {
                s.catalog.ensure('buddies');
                final pick = await showModalBottomSheet<Item>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (c) => _PickSheet(
                      title: 'GUN BUDDY',
                      items: [for (final x in s.catalog.kind('buddies')) if (widget.any || s.riot.ownedExtras.contains(x.id)) x],
                      current: b?.id ?? ''),
                );
                if (pick != null) setState(() => buddy = pick.id.split(':').last.toLowerCase());
              },
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  SizedBox(width: 44, height: 44, child: b != null && b.known ? Art(b, height: 44) : const Icon(Icons.attachment, color: VColors.muted)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(b != null && b.known ? b.name : 'No buddy · tap to pick one', style: VText.b(13, weight: FontWeight.w700))),
                  if (buddy.isNotEmpty) IconButton(tooltip: 'Remove buddy', icon: const Icon(Icons.close, size: 16), onPressed: () => setState(() => buddy = '')),
                ]),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
          onPressed: changed ? () => Navigator.pop(context, (it, level, chroma, buddy != buddyWas ? buddy : null)) : null,
          icon: Icon(changed ? Icons.check : Icons.check_circle, size: 18),
          label: Text(changed ? (widget.any ? 'SET' : 'EQUIP') : (widget.any ? 'IN THIS LOADOUT' : 'ALREADY EQUIPPED')),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Text('${widget.any ? 'EVERY' : 'YOUR'} ${widget.weapon.name.toUpperCase()} SKINS · ${skins.length}', style: VText.d(16, weight: FontWeight.w900))),
          IconButton(tooltip: grid ? 'List' : 'Grid', icon: Icon(grid ? Icons.view_list : Icons.grid_view), onPressed: () => setState(() => grid = !grid)),
        ]),
        TextField(decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Search your skins'), onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
        const SizedBox(height: 6),
        ItemFilterBar(filter: filter, items: skins, onChanged: () => setState(() {}), flags: const ['equipped', 'variants', 'upgraded', 'wishlist', 'favorites']),
        const SizedBox(height: 4),
        countLine(shown.length, skins.length, 'skins'),
        const SizedBox(height: 8),
        if (shown.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: Muted('No skin matches these filters.'))),
        if (grid)
          GridView.count(
            crossAxisCount: MediaQuery.sizeOf(context).width >= 700 ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.3,
            children: [
              // Random favorite, the first tile like in VALORANT's Collection.
              if (widget.onShuffle != null)
                InkWell(
                  onTap: widget.onShuffle,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(color: VColors.panel2, border: Border.all(color: widget.shuffleOn ? VColors.red : VColors.line, width: 2)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.shuffle, size: 34, color: widget.shuffleOn ? VColors.red : VColors.text),
                      const SizedBox(height: 6),
                      Text('RANDOM FAVORITE', style: VText.m(9, color: VColors.text)),
                      Text('${skins.where((x) => s.data.favorites.contains(x.id)).length} ★ · ${widget.shuffleOn ? 'ON' : 'TAP TO TURN ON'}',
                          style: VText.m(8, color: widget.shuffleOn ? VColors.red : VColors.muted)),
                    ]),
                  ),
                ),
              for (final x in shown)
                InkWell(
                  onTap: () => selectSkin(x),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: VColors.panel2,
                      border: Border.all(color: x.id.toLowerCase() == skin ? VColors.red : x.id.toLowerCase() == equipped ? VColors.green : VColors.line, width: 2),
                    ),
                    child: Column(children: [
                      Expanded(
                        child: Stack(children: [
                          Positioned.fill(child: Art(x, height: 60)),
                          if (!x.isDefault)
                            Positioned(
                              top: -6,
                              right: -6,
                              child: IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: s.data.favorites.contains(x.id) ? 'Remove from favorites' : 'Favorite',
                                onPressed: () async {
                                  await toggleGearFavorite(context, s, x.id);
                                  if (mounted) setState(() {});
                                },
                                icon: Icon(s.data.favorites.contains(x.id) ? Icons.star : Icons.star_border, size: 18,
                                    color: s.data.favorites.contains(x.id) ? VColors.red : VColors.muted),
                              ),
                            ),
                        ]),
                      ),
                      Text(x.isDefault ? 'Standard' : x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(9, color: VColors.text)),
                      Text(x.id.toLowerCase() == equipped ? 'EQUIPPED' : [if (x.chromas.length > 1) '${x.chromas.length} VARIANTS', if (upgraded(x)) 'UPGRADED'].join(' · '),
                          style: VText.m(8, color: x.id.toLowerCase() == equipped ? VColors.green : VColors.muted)),
                    ]),
                  ),
                ),
            ],
          )
        else ...[
          if (widget.onShuffle != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: VColors.panel2,
                shape: cutShape(cut: 8, side: BorderSide(color: widget.shuffleOn ? VColors.red : VColors.line, width: widget.shuffleOn ? 2 : 1)),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  onTap: widget.onShuffle,
                  leading: Icon(Icons.shuffle, size: 28, color: widget.shuffleOn ? VColors.red : VColors.text),
                  title: Text('RANDOM FAVORITE SKIN', style: VText.d(16, weight: FontWeight.w900)),
                  subtitle: Text('${skins.where((x) => s.data.favorites.contains(x.id)).length} ★ · VALORANT picks one each match${widget.shuffleOn ? ' · ON' : ''}',
                      style: VText.b(11, color: widget.shuffleOn ? VColors.red : VColors.muted)),
                  trailing: widget.shuffleOn ? const Icon(Icons.check_circle, color: VColors.red) : const Icon(Icons.chevron_right),
                ),
              ),
            ),
          for (final x in shown)
            CosmeticRow(
              item: x,
              onTap: () => selectSkin(x),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (!x.isDefault)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Favorite',
                    onPressed: () async {
                                  await toggleGearFavorite(context, s, x.id);
                                  if (mounted) setState(() {});
                                },
                    icon: Icon(s.data.favorites.contains(x.id) ? Icons.star : Icons.star_border, size: 18,
                        color: s.data.favorites.contains(x.id) ? VColors.red : VColors.muted),
                  ),
                if (x.id.toLowerCase() == skin)
                  const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.radio_button_checked, color: VColors.red))
                else if (x.id.toLowerCase() == equipped)
                  Padding(padding: const EdgeInsets.only(right: 8), child: Text('EQUIPPED', style: VText.m(9, color: VColors.green))),
              ]),
            ),
        ],
      ]),
    );
  }
}

/// Random favorite skin, like VALORANT's Collection: the gun's dark silhouette with
/// the shuffle mark over it.
class _RandomFavoriteHero extends StatelessWidget {
  const _RandomFavoriteHero({required this.weapon, required this.favorites});
  final Weapon weapon;
  final int favorites;
  @override
  Widget build(BuildContext context) => ClipPath(
        clipper: ShapeBorderClipper(shape: cutShape(cut: 12)),
        child: Container(
          height: 170,
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFF16314A), VColor(0xFF0C1824)])),
          child: Stack(children: [
            if (weapon.icon.isNotEmpty)
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 30, 24, 16),
                  child: ColorFiltered(colorFilter: const ColorFilter.mode(VColor(0xFF0B1118), BlendMode.srcIn), child: webImage(weapon.icon, fit: BoxFit.contain)),
                ),
              ),
            const Center(child: Padding(padding: EdgeInsets.only(top: 18), child: Icon(Icons.shuffle, size: 64, color: VColor(0xCCD9D4CC)))),
            Positioned(left: 14, top: 10, child: Text('RANDOM FAVORITE SKIN', style: VText.d(22, weight: FontWeight.w900))),
            Positioned(
              right: 14,
              bottom: 10,
              child: Text(favorites == 0 ? 'Star (★) the skins to pick from' : 'Picks from your $favorites favorite${favorites == 1 ? '' : 's'}',
                  style: VText.b(11, color: VColors.text, weight: FontWeight.w700)),
            ),
          ]),
        ),
      );
}


/// Stars a skin (VALORANT's favorites): in VALOWISH and, with a Riot account,
/// on the account itself so the game shows the same stars.
Future<void> toggleGearFavorite(BuildContext context, AppScope s, String itemId) async {
  final on = !s.data.favorites.contains(itemId);
  s.data.toggle('favorites', itemId);
  final a = riotLive(s) ? s.riot.active : null;
  if (a == null) return;
  try {
    await s.riot.client.setFavorite(a, itemId, on, ids: favoriteIdsFor(s, itemId));
  } catch (e) {
    if (context.mounted) toast(context, 'Starred in VALOWISH. Riot didn\'t take it: ${e is RiotException ? e.message : e}');
  }
}

/// Every id VALORANT may use for a skin's star, best first: the base variant,
/// the other variants, the levels, then the skin itself.
List<String> favoriteIdsFor(AppScope s, String itemId) {
  final it = s.catalog.item(itemId);
  return [for (final c in it.chromas) c.id, ...it.levels, itemId];
}

/// Riot's stars for the account's weapon skins, copied into VALOWISH (both ways once).
Future<void> syncGearFavorites(AppScope s) async {
  final a = riotLive(s) ? s.riot.active : null;
  if (a == null) return;
  try {
    // 11.0.2: the same stars in VALOWISH and in the game, both ways, removals too.
    // What Riot had last time tells who changed what since.
    final raw = await s.riot.client.favorites(a);
    final riot = <String>{
      for (final id in raw)
        if ((s.catalog.item(id).kind == 'skins' ? id : s.catalog.skinForChroma(id)) case final String skin) skin.toLowerCase(),
    };
    final prefs = asMap(s.data.db['preferences']);
    final memo = asMap(prefs['riotFavorites']);
    final first = memo[a.puuid] == null;
    final last = {for (final x in asList(memo[a.puuid])) '$x'.toLowerCase()};
    bool isSkin(String id) => s.catalog.item(id).kind == 'skins';
    final local = {for (final f in s.data.favorites) if (isSkin(f) && s.data.owns(f)) f.toLowerCase()};
    final byLower = {for (final f in s.data.favorites) f.toLowerCase(): f};
    final next = [...s.data.favorites];
    var changed = false;
    // Starred in the game (or never synced): add here.
    for (final id in riot.difference(local)) {
      if (first || !last.contains(id)) {
        next.insert(0, s.catalog.item(id).known ? s.catalog.item(id).id : id);
        changed = true;
      } else {
        // Was in both, now only in the game: you removed it in VALOWISH.
        unawaited(s.riot.client.setFavorite(a, id, false, ids: favoriteIdsFor(s, id)).catchError((_) {}));
      }
    }
    for (final id in local.difference(riot)) {
      if (!first && last.contains(id)) {
        // Removed in the game: remove here.
        next.remove(byLower[id]);
        changed = true;
      } else {
        // Starred in VALOWISH: star it in the game.
        unawaited(s.riot.client.setFavorite(a, byLower[id] ?? id, true, ids: favoriteIdsFor(s, byLower[id] ?? id)).catchError((_) {}));
      }
    }
    if (changed) s.data.db['favorites'] = next;
    final now = {for (final f in next) if (isSkin(f) && s.data.owns(f)) f.toLowerCase()};
    s.data.db['preferences'] = {...prefs, 'riotFavorites': {...memo, a.puuid: now.toList()}};
    s.data.save();
  } catch (_) {}
}

/// A gun's picture: the equipped variant's render, else the base variant's,
/// else the skin's own art (never an empty card).
Widget gunArt(Item it, Chroma? chroma, {double height = 80}) {
  final render = chroma != null && chroma.render.isNotEmpty
      ? chroma.render
      : it.chromas.where((c) => c.render.isNotEmpty).map((c) => c.render).firstOrNull ?? '';
  if (render.isEmpty) return Art(it, height: height);
  return webImage(render, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Art(it, height: height));
}

// ---------------------------------------------------------------- loadouts in My Gear's shape

const _kSprayType = 'd5f120f8-ff8c-4aac-92ea-f2b5acbe9475';
const _kFlexType = '03a572de-4234-31ed-d344-ababa488f981';

Map<String, dynamic> jsonCopy(Map m) => Map<String, dynamic>.from(jsonDecode(jsonEncode(m)) as Map);

String _bareId(Object? v) => '${v ?? ''}'.split(':').last.toLowerCase();

/// A saved loadout as a Riot loadout, so My Gear's screen can show and edit it.
Map<String, dynamic> loadoutToVirtual(AppScope s, Map rec) {
  final items = asMap(rec['items']);
  final guns = <Map<String, dynamic>>[];
  for (final w in s.catalog.weaponList) {
    final picked = items[w.name] == null ? null : s.catalog.item('${items[w.name]}');
    final it = picked != null && picked.levels.isNotEmpty
        ? picked
        : s.catalog.kind('skins').where((x) => x.weapon == w.name && x.isDefault).firstOrNull;
    final lv = it == null || it.levels.isEmpty ? '' : it.levels[((items['${w.name}:level'] as num?)?.toInt() ?? it.levels.length).clamp(1, it.levels.length) - 1];
    final buddy = items['buddy:${w.name}'];
    guns.add({
      'ID': w.id,
      'SkinID': it?.id ?? '',
      'SkinLevelID': lv,
      'ChromaID': '${items['${w.name}:chroma'] ?? (it == null || it.chromas.isEmpty ? '' : it.chromas.first.id)}',
      'CharmID': buddy == null || '$buddy'.isEmpty ? null : _bareId(buddy),
    });
  }
  // The four wheel slots, each a spray or a flex. An older loadout's separate
  // flex goes into the first empty slot.
  final vals = [for (var i = 1; i <= 4; i++) '${items['cosmetic:spray:$i'] ?? ''}'];
  final legacy = '${items['cosmetic:flex'] ?? ''}';
  if (legacy.isNotEmpty && !vals.contains(legacy)) {
    final free = vals.indexWhere((v) => v.isEmpty);
    if (free >= 0) vals[free] = legacy;
  }
  final exprs = <Map<String, dynamic>>[
    for (var i = 0; i < 4; i++) {'EquipSlotID': kSpraySlots[i], 'AssetID': _bareId(vals[i]), 'TypeID': vals[i].startsWith('flex') ? _kFlexType : _kSprayType},
  ];
  return {
    'Identity': {'PlayerCardID': _bareId(items['cosmetic:playercard']), 'PlayerTitleID': _bareId(items['cosmetic:title'])},
    'Guns': guns,
    'Expressions': exprs,
  };
}

/// After a change: a slot holding a flex is a flex, otherwise a spray.
void fixExpressionTypes(AppScope s, Map lo) {
  for (final x in (lo['Expressions'] as List? ?? const []).whereType<Map>()) {
    final a = '${x['AssetID'] ?? ''}';
    if (a.isEmpty) continue;
    x['TypeID'] = s.catalog.item('flex:$a').known ? _kFlexType : _kSprayType;
  }
}

/// Back from the Riot shape to the loadout's items (website Loadout Studio keys).
Map<String, dynamic> virtualToItems(AppScope s, Map lo, Map old) {
  final items = <String, dynamic>{
    for (final e in old.entries)
      if (!e.key.startsWith('cosmetic:') && !e.key.startsWith('buddy:') && !s.catalog.weaponList.any((w) => e.key == w.name || e.key.startsWith('${w.name}:'))) e.key: e.value,
  };
  final byId = {for (final w in s.catalog.weaponList) w.id.toLowerCase(): w.name};
  for (final g in (lo['Guns'] as List? ?? const []).whereType<Map>()) {
    final w = byId['${g['ID']}'.toLowerCase()];
    if (w == null) continue;
    final it = s.catalog.item('${g['SkinID'] ?? ''}');
    if (!it.isDefault && it.levels.isNotEmpty) {
      items[w] = it.id;
      final li = it.levels.indexWhere((l) => l.toLowerCase() == '${g['SkinLevelID'] ?? ''}'.toLowerCase());
      if (li >= 0 && li < it.levels.length - 1) items['$w:level'] = li + 1;
      final ch = '${g['ChromaID'] ?? ''}'.toLowerCase();
      final m = it.chromas.where((c) => c.id.toLowerCase() == ch).firstOrNull;
      if (m != null && it.chromas.first.id != m.id) items['$w:chroma'] = m.id;
    }
    if (g['CharmID'] != null && '${g['CharmID']}'.isNotEmpty) items['buddy:$w'] = 'buddies:${_bareId(g['CharmID'])}';
  }
  final id = asMap(lo['Identity']);
  if ('${id['PlayerCardID'] ?? ''}'.isNotEmpty) items['cosmetic:playercard'] = 'playercards:${_bareId(id['PlayerCardID'])}';
  if ('${id['PlayerTitleID'] ?? ''}'.isNotEmpty) items['cosmetic:title'] = 'playertitles:${_bareId(id['PlayerTitleID'])}';
  // Sprays and flex by wheel slot (a Riot loadout may keep sprays under 'Sprays').
  for (final x in [...(lo['Sprays'] as List? ?? const []), ...(lo['Expressions'] as List? ?? const [])].whereType<Map>()) {
    final a = '${x['AssetID'] ?? x['SprayID'] ?? ''}';
    if (a.isEmpty) continue;
    final i = kSpraySlots.indexOf('${x['EquipSlotID'] ?? ''}'.toLowerCase());
    if (i < 0) continue;
    final flex = '${x['TypeID'] ?? ''}' == _kFlexType || ('${x['TypeID'] ?? ''}'.isEmpty && s.catalog.item('flex:$a').known);
    items['cosmetic:spray:${i + 1}'] = '${flex ? 'flexes' : 'sprays'}:${a.toLowerCase()}';
  }
  return items;
}

/// A loadout's total price and what's still to buy (skins with known prices).
(num, num) loadoutTotals(AppScope s, Map items) {
  num total = 0, left = 0;
  for (final e in items.entries) {
    if (e.key.contains(':')) continue;
    final it = s.catalog.item('${e.value}');
    final p = priceOf(s.data, it) ?? 0;
    total += p;
    if (!s.data.owns(it.id)) left += p;
  }
  return (total, left);
}
