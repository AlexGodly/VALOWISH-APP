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
import 'card_shop.dart' show pagePad;
import 'profile_parts.dart' show ProfileTile;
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
import 'premium_tabs.dart';

part 'my_gear_stage.dart';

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

/// What a loadout from Riot holds, the way a profile keeps it.
Map<String, dynamic> gearSnapshotOf(AppScope s, Map lo) {
  final id = (lo['Identity'] as Map?) ?? const {};
  final byWeapon = {for (final w in s.catalog.weaponList) w.id.toLowerCase(): w.name};
  return {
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
  String weaponView = 'board', weaponSort = 'game';

  void _setView(String v) => setState(() => v.startsWith('sort:') ? weaponSort = v.substring(5) : weaponView = v);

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
    s.data.db['gearSnapshot'] = gearSnapshotOf(s, lo);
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
      // 41.0: opened before the account was ready: read it as soon as it is.
      if (ready && loadout == null && !busy && error == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && loadout == null && !busy && error == null) _load();
        });
      }
      return Scaffold(
        appBar: AppBar(
          title: Text(_lo ? '${rec?['name'] ?? (_preset ? 'PRESET' : 'LOADOUT')}'.toUpperCase() : 'MY GEAR'),
          actions: [
            if (busy) const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
            if (!busy && ready && !_lo) IconButton(tooltip: 'Reload from your account', icon: const Icon(Icons.refresh), onPressed: _load),
          ],
          bottom: _preset
              ? null
              : PremiumTabBar(controller: tabs, tabs: [
                  (_lo ? 'Loadout' : 'Equipped', Icons.view_quilt_outlined),
                  const ('Presets', Icons.bookmarks_outlined),
                  if (!_lo) const ('Gear info', Icons.query_stats),
                  if (!_lo) const ('Rate your items', Icons.star_outline),
                ]),
        ),
        body: !ready
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Muted('My Gear works with a signed-in Riot account. Switch to your Riot profile (and sign in if asked).')))
            : error != null && loadout == null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(error!, textAlign: TextAlign.center, style: VText.b(13, color: VColors.amber)),
                    const SizedBox(height: 10),
                    OutlinedButton(onPressed: _load, child: const Text('Try again')),
                  ])))
                : loadout == null
                    ? const Center(child: CircularProgressIndicator())
                    : _Backdrop(
                        child: switch (tabs.index) {
                          0 => _board(context, s, loadout!),
                          1 => _Presets(loadout: loadout!, apply: _apply, any: _lo),
                          2 => _GearInfo(loadout: loadout!),
                          _ => const RateQueue(kinds: {'skins'}),
                        },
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
      ].join(', ');
      final melee = g.$1.category == 'melee';
      final baseIcon = _stats(g.$1.id)?.icon ?? '';
      return InkWell(
        onTap: () => _openWeapon(context, s, g.$1),
        child: Container(
          padding: EdgeInsets.all(big ? 10 : 7),
          decoration: ShapeDecoration(
            shape: cutShape(cut: 12, side: BorderSide(color: c.withValues(alpha: 0.55))),
            gradient: LinearGradient(colors: [Color.alphaBlend(c.withValues(alpha: 0.22), VColors.panel), VColors.panel2]),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(g.$1.name, style: VText.b(12, weight: FontWeight.w700, color: VColors.muted))),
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
                        Text('Random favorite', style: VText.b(11, weight: FontWeight.w700, color: VColors.white)),
                      ]),
                    ),
                  ),
              ]),
            ),
            SizedBox(height: big ? 40 : 30, child: FitText(name, maxLines: 2, style: VText.d(big ? 15 : 12, weight: FontWeight.w800))),
            SizedBox(height: 17, child: FitText(details, maxLines: 1, style: VText.b(12, color: VColors.gold))),
            if (!melee)
              SizedBox(
                height: big ? 28 : 22,
                child: Row(children: [
                  SizedBox(width: big ? 24 : 18, height: big ? 24 : 18, child: buddy != null && buddy.known ? Art(buddy, height: big ? 24 : 18) : const Icon(Icons.attachment, size: 14, color: VColors.muted)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: InkWell(
                      onTap: () => _openWeapon(context, s, g.$1, buddies: true),
                      child: FitText(buddy != null && buddy.known ? buddy.name : 'Add a buddy', maxLines: big ? 2 : 1, style: VText.b(12, color: VColors.text)),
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

    return LayoutBuilder(builder: (context, box) {
    final w = box.maxWidth;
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
    Widget act(IconData icon, String tip, VoidCallback on, {Color? color, bool primary = false}) => Tooltip(
          message: tip,
          child: primary
              ? IconButton.filled(visualDensity: VisualDensity.compact, onPressed: on, icon: Icon(icon, size: 18))
              : IconButton(visualDensity: VisualDensity.compact, onPressed: on, icon: Icon(icon, size: 18, color: color ?? VColors.text)),
        );
    final byName = {for (final w in s.catalog.weaponList) w.name.toLowerCase(): w.id.toLowerCase()};
    Widget preset(Map<String, dynamic> p) {
      final card = s.catalog.item('playercards:${p['card']}'), title = s.catalog.item('playertitles:${p['title']}');
      final guns = asMap(p['guns']);
      Widget gun(String name) {
        final g = asMap(guns[byName[name] ?? '']);
        final it = s.catalog.item('${g['skin'] ?? ''}');
        final ch = it.chromas.where((c) => c.id.toLowerCase() == '${g['chroma'] ?? ''}'.toLowerCase()).firstOrNull;
        return Expanded(
          child: Container(
            height: 58,
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: VColors.white.withValues(alpha: 0.05), border: Border(bottom: BorderSide(color: it.known && !it.isDefault ? itemColor(it) : VColors.lineHi, width: 2))),
            child: g.isEmpty ? const SizedBox() : gunArt(it, ch, height: 46),
          ),
        );
      }

      return Material(
        color: VColors.panel,
        shape: cutShape(cut: 12, side: const BorderSide(color: VColors.lineHi)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            onTap: () => _preview(context, s, p),
            child: SizedBox(
              height: 96,
              child: Stack(fit: StackFit.expand, children: [
                if (card.hero.isNotEmpty) webImage(card.hero, fit: BoxFit.cover) else const ColoredBox(color: VColors.panel2),
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xE6000000), Color(0x33000000)]))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(24, weight: FontWeight.w900, color: Colors.white)),
                    Text(title.known ? title.name : 'No title', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700, color: const Color(0xFFE6C599))),
                  ]),
                ),
              ]),
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(12, 12, 6, 4), child: Row(children: [for (final n in const ['vandal', 'phantom', 'operator', 'melee']) gun(n)])),
          Padding(padding: const EdgeInsets.fromLTRB(6, 0, 8, 8), child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: _acts(context, s, p, act))),
        ]),
      );
    }

    return ListView(padding: pagePad(context, top: 16, bottom: 80), children: [
      PremiumHero(
        icon: Icons.bookmarks_outlined,
        title: 'PRESETS',
        subtitle: 'Your card, title, expressions and every gun with its skin, variant, level and buddy, saved together. They follow your VALOWISH account.',
        color: VColors.red,
        stats: [('SAVED', '${all.length}')],
      ),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: () {
            final p = presetFrom(widget.loadout, 'Preset ${all.length + 1}');
            setGearPresets(s, [...gearPresets(s), p]);
            _edit(context, '${p['id']}');
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('New preset'),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            final name = await askText(context, title: 'PRESET NAME', initial: 'Preset ${all.length + 1}');
            if (name == null || name.trim().isEmpty) return;
            setGearPresets(s, [...gearPresets(s), presetFrom(widget.loadout, name.trim())]);
            setState(() {});
          },
          icon: const Icon(Icons.save_outlined, size: 18),
          label: Text(widget.any ? 'Save this loadout' : 'Save what\'s equipped'),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => GearRandomizer(mix: true, start: virtualToItems(s, widget.loadout, const {}))))
              .then((_) {
            if (mounted) setState(() {});
          }),
          icon: const Icon(Icons.casino_outlined, size: 18),
          label: const Text('Random mix'),
        ),
      ]),
      const SizedBox(height: 12),
      TextField(decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Search presets'), onChanged: (v) => setState(() => query = v.trim().toLowerCase())),
      const SizedBox(height: 14),
      if (list.isEmpty)
        Panel(child: Muted(all.isEmpty ? 'No presets yet. New preset builds one without equipping anything, Save what\'s equipped keeps what you have on, and Random mix rolls one.' : 'No preset has that name.', size: 13)),
      LayoutBuilder(builder: (context, box) {
        final cols = (box.maxWidth / 380).floor().clamp(1, 4);
        final w = (box.maxWidth - 14 * (cols - 1)) / cols - 0.01;
        return Wrap(spacing: 14, runSpacing: 14, children: [for (final p in list) SizedBox(width: w, child: preset(p))]);
      }),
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
              Text('Player card', style: VText.b(12, color: VColors.muted)),
              Text(card.known ? card.name : 'None', softWrap: true, style: VText.b(13, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('Title', style: VText.b(12, color: VColors.muted)),
              Text(title.known ? title.name : 'No title', softWrap: true, style: VText.b(13, weight: FontWeight.w700)),
            ])),
          ]),
          const SizedBox(height: 10),
          Text('Expressions', style: VText.d(18, weight: FontWeight.w900)),
          const SizedBox(height: 4),
          for (final e in asList(p['sprays']).whereType<Map>())
            Builder(builder: (_) {
              final it = s.catalog.item('${e['kind']}:${e['asset']}');
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(children: [
                  SizedBox(width: 44, height: 44, child: Art(it, height: 44)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(it.known ? it.name : 'Empty slot', softWrap: true, style: VText.b(12))),
                ]),
              );
            }),
          const SizedBox(height: 8),
          Text('Weapons', style: VText.d(18, weight: FontWeight.w900)),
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
                    Text(byWeaponId[e.key]?.name ?? '', style: VText.b(12, color: VColors.muted)),
                    Text(it.isDefault || !it.known ? 'Standard ${byWeaponId[e.key]?.name ?? ''}' : it.name, softWrap: true, style: VText.b(13, weight: FontWeight.w700)),
                    Text([
                      if (ch != null && it.chromas.length > 1) ch.id == it.chromas.first.id ? 'Base variant' : ch.name.split('\n').last.replaceAll(RegExp(r'^.*\(|\)$'), ''),
                      if (li >= 0 && it.levels.length > 1) 'Level ${li + 1}/${it.levels.length}',
                      if (b != null && b.known) b.name,
                    ].join(', '), softWrap: true, style: VText.b(12, color: VColors.gold)),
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
            Row(children: [Expanded(child: Text(title, style: VText.d(21, weight: FontWeight.w900))), if (trailing != null) trailing]),
            const SizedBox(height: 10),
            child,
          ]),
        );
    Widget grid(List<Widget> tiles, {double min = 150}) => LayoutBuilder(builder: (context, box) {
          final cols = math.max(2, (box.maxWidth / min).floor());
          final cw = (box.maxWidth - 8 * (cols - 1)) / cols;
          return Wrap(spacing: 8, runSpacing: 8, children: [for (final t in tiles) SizedBox(width: cw, child: t)]);
        });
    Widget owns(IconData icon, String value, String label) => ProfileTile(label, ProfileTile.number(value, size: 26), icon: icon, color: VColors.red);
    Widget money(Currency c, String value, String label) => Expanded(
          child: Row(children: [
            CurrencyIcon(c, size: 22),
            const SizedBox(width: 8),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: VText.d(22, weight: FontWeight.w900))),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)),
              ]),
            ),
          ]),
        );
    final cardArt = card.wideArt;
    final header = 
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
                      if (tier != null && rank != null) '${tier.name[0]}${tier.name.substring(1).toLowerCase()}${rank.tier > 2 ? ', ${rank.rr} RR' : ''}',
                      if (card.level != null) 'Level ${card.level}',
                      a.region.toUpperCase(),
                    ].join('   '), style: VText.b(13, weight: FontWeight.w700)),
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
      );
    // Collection value: one big number, then what it's made of.
    final value = section(
        'Collection value',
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
            PremiumChip(
              avatar: const Icon(Icons.military_tech_outlined, size: 16),
              label: Text('Count battle passes (${passes.length})'),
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
              child: Muted([for (final x in passes) PassBook.label(x)].join(', '), size: 12),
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
                  Text('${fmt(byEdition[e.name]!)} VP, ${skins.where((x) => x.edition == e.name).length}', style: VText.b(12, color: VColors.muted)),
                ]),
            ]),
          ],
        ]),
      );
    // 13.0: your skins by edition, by count (the bar above is by value).
    final edition = section(
          'Skins by edition',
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
                  Text('${countByEdition[e.name]}, ${(countByEdition[e.name]! * 100 / countTotal).round()}%', style: VText.b(12, color: VColors.muted)),
                ]),
              if (noEdition > 0)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 12, height: 12, color: VColors.lineHi),
                  const SizedBox(width: 6),
                  Text('No edition ', style: VText.b(12, weight: FontWeight.w800)),
                  Text('$noEdition, ${(noEdition * 100 / countTotal).round()}% (battle pass, events, agents)', style: VText.b(12, color: VColors.muted)),
                ]),
            ]),
          ]),
          trailing: Text('$countTotal skins', style: VText.d(18, weight: FontWeight.w900, color: VColors.red)),
        );
    // 13.0: Radianite still needed to max your skins.
    final radianite = ListenableBuilder(
        listenable: PriceBook.instance,
        builder: (context, _) => section(
          'Radianite to max',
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
              PremiumChip(label: Text('With variants: ${fmt(rpLeftAll)}'), selected: book.rpVariants, showCheckmark: false, onSelected: (_) => book.setRpVariants(true)),
              PremiumChip(label: Text('Levels only: ${fmt(rpLeftLevels)}'), selected: !book.rpVariants, showCheckmark: false, onSelected: (_) => book.setRpVariants(false)),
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
      );
    final have = section(
        'What you own',
        grid([
          owns(Icons.gps_fixed, '${skins.length}', 'Weapon skins'),
          owns(Icons.auto_awesome, '$levels', 'Skin levels'),
          owns(Icons.palette_outlined, '$chromas', 'Variants'),
          owns(Icons.toys_outlined, '${count('buddies')}', 'Gun buddies'),
          owns(Icons.style_outlined, '${count('playercards')}', 'Player cards'),
          owns(Icons.format_paint_outlined, '${count('sprays')}', 'Sprays'),
          owns(Icons.title, '${count('playertitles')}', 'Player titles'),
          owns(Icons.emoji_emotions_outlined, '${count('flex')}', 'Flex'),
        ]),
      );
    final equipped = section(
        'Equipped right now',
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
      );
    final gear = section(
        'Your items',
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          PremiumTabs(
            [
              PTab('skins', 'Skins', Icons.gps_fixed, count: skins.length),
              PTab('buddies', 'Buddies', Icons.key_outlined, count: count('buddies')),
              PTab('playercards', 'Cards', Icons.portrait, count: count('playercards')),
              PTab('sprays', 'Sprays', Icons.brush_outlined, count: count('sprays')),
              PTab('playertitles', 'Titles', Icons.title, count: count('playertitles')),
              PTab('flex', 'Flex', Icons.back_hand_outlined, count: count('flex')),
            ],
            value: kind,
            sub: true,
            counts: true,
            onChanged: (id) => setState(() => kind = id),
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
      );
    return LayoutBuilder(builder: (context, box) {
      Widget column(List<Widget> l) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final (i, x) in l.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 14), child: x)]);
      final wide = box.maxWidth >= 960;
      return ListView(padding: pagePad(context, top: 16, bottom: 80), children: [
        header,
        const SizedBox(height: 14),
        have,
        const SizedBox(height: 14),
        // Two columns on a computer, one on a phone.
        if (wide)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: column([value, equipped])),
            const SizedBox(width: 14),
            Expanded(child: column([if (countTotal > 0) edition, radianite])),
          ])
        else
          column([value, if (countTotal > 0) edition, radianite, equipped]),
        const SizedBox(height: 14),
        gear,
      ]);
    });
  }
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
  // 42.0: the sharp copy, decoded for the size it's shown at (in steps, so
  // resizing the window doesn't decode it again and again).
  return LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth.isFinite ? box.maxWidth : height * 3.4;
      final px = ((w * MediaQuery.devicePixelRatioOf(context) * 1.15 / 256).ceil() * 256).clamp(256, 1536);
      return webImage(render, height: box.hasBoundedHeight ? null : height, fit: BoxFit.contain, cacheWidth: px, filterQuality: FilterQuality.high, errorBuilder: (_, __, ___) => Art(it, height: height));
    },
  );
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
