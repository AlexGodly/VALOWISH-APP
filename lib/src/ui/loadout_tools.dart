// Loadouts with the Riot account: what's equipped right now, putting a saved
// loadout on the account, and the loadout randomizer.

import 'dart:math';

import 'package:flutter/material.dart';

import '../data/catalog.dart';
import '../engine/engine.dart' show uid;
import '../riot/riot_client.dart';
import 'cosmetics.dart' show itemColor;
import '../data/json_util.dart';
import 'my_gear_screen.dart' show applyPreset, kSpraySlots;
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';

/// True when this profile is a signed-in Riot account (loadouts can be read and applied).
bool riotLoadoutReady(AppScope s) {
  final a = s.riot.active;
  return s.data.isRiotProfile && a != null && a.puuid == s.data.profileId && !a.needsSignIn;
}

/// Weapon name → skin id from the account's equipped loadout.
Map<String, String> equippedSkins(Catalog catalog, Map loadout) {
  final byWeaponId = {for (final w in catalog.weaponList) w.id.toLowerCase(): w.name};
  final out = <String, String>{};
  for (final g in (loadout['Guns'] as List? ?? const []).whereType<Map>()) {
    final w = byWeaponId['${g['ID']}'.toLowerCase()];
    final skin = '${g['SkinID'] ?? ''}'.toLowerCase();
    if (w == null || skin.isEmpty) continue;
    final it = catalog.item(skin);
    if (!it.isDefault && it.name.isNotEmpty) out[w] = it.id;
  }
  return out;
}

/// Weapon → "<weapon>:chroma" / "<weapon>:level" keys for what the account
/// has equipped right now (only when it isn't the base colour or top level).
Map<String, Object> equippedExtras(Catalog catalog, Map loadout) {
  final byWeaponId = {for (final w in catalog.weaponList) w.id.toLowerCase(): w.name};
  final out = <String, Object>{};
  for (final g in (loadout['Guns'] as List? ?? const []).whereType<Map>()) {
    final w = byWeaponId['${g['ID']}'.toLowerCase()];
    if (w == null) continue;
    final it = catalog.item('${g['SkinID'] ?? ''}'.toLowerCase());
    if (it.isDefault || it.name.isEmpty) continue;
    final chroma = '${g['ChromaID'] ?? ''}'.toLowerCase();
    if (it.chromas.length > 1 && chroma.isNotEmpty && chroma != it.chromas.first.id.toLowerCase()) {
      final c = it.chromas.where((x) => x.id.toLowerCase() == chroma).firstOrNull;
      if (c != null) out['$w:chroma'] = c.id;
    }
    final li = it.levels.indexWhere((l) => l.toLowerCase() == '${g['SkinLevelID'] ?? ''}'.toLowerCase());
    if (li >= 0 && li < it.levels.length - 1) out['$w:level'] = li + 1;
  }
  return out;
}

/// Puts the owned skins of [items] (weapon name → skin id) on the account. Returns a summary.
/// Puts gun buddies on a Riot loadout with your own copies: [want] maps a
/// weapon id to a buddy ('buddies:uuid', or '' to take the buddy off). Each
/// copy goes on one gun; copies already on other guns stay there. Returns how
/// many went on and the buddies you don't have a free copy of.
(int, List<String>) applyBuddies(AppScope s, Map lo, Map<String, String> want) {
  final guns = (lo['Guns'] as List? ?? const []).whereType<Map>().toList();
  final targets = {for (final k in want.keys) k.toLowerCase()};
  final used = <String>{
    for (final g in guns)
      if (!targets.contains('${g['ID']}'.toLowerCase()) && '${g['CharmInstanceID'] ?? ''}'.isNotEmpty) '${g['CharmInstanceID']}'.toLowerCase(),
  };
  final instances = s.riot.buddyInstances;
  var n = 0;
  final missing = <String>[];
  for (final g in guns) {
    final wid = '${g['ID']}'.toLowerCase();
    final b = want.entries.where((e) => e.key.toLowerCase() == wid).firstOrNull?.value;
    if (b == null) continue;
    if (b.isEmpty) {
      g.remove('CharmInstanceID');
      g.remove('CharmID');
      g.remove('CharmLevelID');
      n++;
      continue;
    }
    final it = s.catalog.item(b.startsWith('buddies:') ? b : 'buddies:$b');
    final levels = {for (final l in it.levels) l.toLowerCase()};
    final mine = '${g['CharmInstanceID'] ?? ''}'.toLowerCase();
    final pool = [for (final x in instances) if (levels.contains(x.$2) && !used.contains(x.$1)) x];
    final pick = pool.where((x) => x.$1 == mine).firstOrNull ?? pool.firstOrNull;
    if (pick == null) {
      missing.add(it.name);
      continue;
    }
    used.add(pick.$1);
    g['CharmInstanceID'] = pick.$1;
    g['CharmID'] = it.id.split(':').last;
    g['CharmLevelID'] = pick.$2;
    n++;
  }
  return (n, missing);
}

/// A loadout as a My Gear preset (weapon ids, level and variant ids).
Map<String, dynamic> loadoutToPreset(AppScope s, Map loadout) {
  final items = asMap(loadout['items']);
  final guns = <String, dynamic>{};
  for (final w in s.catalog.weaponList) {
    final id = items[w.name];
    if (id == null) continue;
    final it = s.catalog.item('$id');
    if (it.levels.isEmpty) continue;
    final lv = (items['${w.name}:level'] as num?)?.toInt() ?? it.levels.length;
    guns[w.id.toLowerCase()] = {
      if (items['buddy:${w.name}'] != null) 'buddy': _bare(items['buddy:${w.name}']),
      'skin': it.id.toLowerCase(),
      'level': it.levels[(lv.clamp(1, it.levels.length)) - 1].toLowerCase(),
      'chroma': '${items['${w.name}:chroma'] ?? (it.chromas.isEmpty ? '' : it.chromas.first.id)}'.toLowerCase(),
    };
  }
  return {
    'id': uid(),
    'name': '${loadout['name'] ?? 'Loadout'}',
    'at': DateTime.now().toUtc().toIso8601String(),
    ...loadoutIdentity(items),
    'guns': guns,
  };
}

String _bare(Object? id) => '${id ?? ''}'.split(':').last.toLowerCase();

/// A loadout's card, title and sprays in My Gear's shape. Loadouts keep them
/// like the website's Loadout Studio: cosmetic:playercard, cosmetic:title,
/// cosmetic:spray:1–4 and cosmetic:flex (the flex takes the first free wheel slot).
Map<String, dynamic> loadoutIdentity(Map items) {
  final sprays = <Map<String, dynamic>>[];
  for (var i = 1; i <= 4; i++) {
    final v = items['cosmetic:spray:$i'];
    if (v != null && '$v'.isNotEmpty) sprays.add({'slot': kSpraySlots[i - 1], 'asset': _bare(v), 'kind': 'sprays'});
  }
  final flex = items['cosmetic:flex'];
  if (flex != null && '$flex'.isNotEmpty) {
    final used = {for (final e in sprays) e['slot']};
    final free = kSpraySlots.where((x) => !used.contains(x)).firstOrNull;
    if (free != null) sprays.add({'slot': free, 'asset': _bare(flex), 'kind': 'flex'});
  }
  return {'card': _bare(items['cosmetic:playercard']), 'title': _bare(items['cosmetic:title']), 'sprays': sprays};
}

/// A My Gear preset as a loadout.
Map<String, dynamic> presetToLoadout(AppScope s, Map preset) {
  final items = <String, dynamic>{};
  final byId = {for (final w in s.catalog.weaponList) w.id.toLowerCase(): w.name};
  for (final e in asMap(preset['guns']).entries) {
    final w = byId[e.key];
    final g = asMap(e.value);
    final it = s.catalog.item('${g['skin'] ?? ''}');
    if (w == null || it.levels.isEmpty || it.isDefault) continue;
    items[w] = it.id;
    final ch = '${g['chroma'] ?? ''}';
    if (it.chromas.isNotEmpty && ch.isNotEmpty && ch != it.chromas.first.id.toLowerCase()) {
      final m = it.chromas.where((c) => c.id.toLowerCase() == ch).firstOrNull;
      if (m != null) items['$w:chroma'] = m.id;
    }
    final li = it.levels.indexWhere((l) => l.toLowerCase() == '${g['level'] ?? ''}');
    if (li >= 0 && li < it.levels.length - 1) items['$w:level'] = li + 1;
    if ('${g['buddy'] ?? ''}'.isNotEmpty) items['buddy:$w'] = 'buddies:${g['buddy']}';
  }
  if ('${preset['card'] ?? ''}'.isNotEmpty) items['cosmetic:playercard'] = 'playercards:${preset['card']}';
  if ('${preset['title'] ?? ''}'.isNotEmpty) items['cosmetic:title'] = 'playertitles:${preset['title']}';
  var n = 0;
  for (final e in asList(preset['sprays']).whereType<Map>()) {
    if ('${e['asset'] ?? ''}'.isEmpty) continue;
    if (e['kind'] == 'flex') {
      items['cosmetic:flex'] ??= 'flexes:${e['asset']}';
    } else if (n < 4) {
      n++;
      items['cosmetic:spray:$n'] = 'sprays:${e['asset']}';
    }
  }
  return {'id': uid(), 'name': '${preset['name'] ?? 'Preset'}', 'items': items};
}

/// [extra]: the loadout's card, title and sprays (put on only if you own them).
Future<String> applyToAccount(AppScope s, Map<String, dynamic> items, {Map? extra}) async {
  final a = s.riot.active!;
  final client = s.riot.client;
  await s.riot.loadOwnedExtras(s.catalog);
  final have = s.riot.ownedUpgrades;
  final current = Map<String, dynamic>.from(await client.loadout(a));
  final byWeaponId = {for (final w in s.catalog.weaponList) w.id.toLowerCase(): w.name};
  var applied = 0;
  final skipped = <String>[];
  final guns = <Map<String, dynamic>>[];
  for (final g in (current['Guns'] as List? ?? const []).whereType<Map>()) {
    final gun = Map<String, dynamic>.from(g);
    final w = byWeaponId['${gun['ID']}'.toLowerCase()];
    final want = w == null ? null : items[w];
    if (want != null) {
      final it = s.catalog.item('$want');
      if (!s.data.owns(it.id) || it.levels.isEmpty) {
        skipped.add(it.name);
      } else {
        // The level this loadout picked (or the highest), lowered to the highest you've unlocked.
        final want = (items['$w:level'] as num?)?.toInt() ?? it.levels.length;
        final upTo = it.levels.take(want.clamp(1, it.levels.length)).toList();
        final level = upTo.lastWhere((l) => have.contains(l.toLowerCase()), orElse: () => it.levels.first);
        gun['SkinID'] = it.id;
        gun['SkinLevelID'] = level;
        // The variant this loadout picked, if you own it; else the base colour.
        final variant = '${items['$w:chroma'] ?? ''}';
        final chroma = it.chromas.where((c) => c.id == variant && (have.contains(c.id.toLowerCase()) || c.id == it.chromas.first.id)).firstOrNull;
        gun['ChromaID'] = chroma?.id ?? (it.chromas.isNotEmpty ? it.chromas.first.id : gun['ChromaID']);
        applied++;
      }
    }
    guns.add(gun);
  }
  current['Guns'] = guns;
  // Gun buddies, with your own copies.
  final wantBuddies = <String, String>{
    for (final w in s.catalog.weaponList)
      if ('${items['buddy:${w.name}'] ?? ''}'.isNotEmpty && (s.riot.ownedExtras.contains('${items['buddy:${w.name}']}'))) w.id: '${items['buddy:${w.name}']}',
  };
  final notOwnedBuddies = [
    for (final w in s.catalog.weaponList)
      if ('${items['buddy:${w.name}'] ?? ''}'.isNotEmpty && !s.riot.ownedExtras.contains('${items['buddy:${w.name}']}')) s.catalog.item('${items['buddy:${w.name}']}').name,
  ];
  final (buddiesOn, noCopy) = applyBuddies(s, current, wantBuddies);
  applied += buddiesOn;
  skipped.addAll(notOwnedBuddies);
  if (extra != null) {
    applied += applyPreset(s, current, {...loadoutIdentity(asMap(extra['items'])), 'guns': const {}});
  }
  if (applied == 0) return skipped.isEmpty ? 'Nothing to change.' : 'Nothing applied: you don\'t own ${skipped.join(', ')}.';
  await client.setLoadout(a, current);
  return 'Equipped $applied item${applied == 1 ? '' : 's'} on ${a.riotId}${skipped.isEmpty ? '' : ' · skipped ${skipped.length} you don\'t own'}'
      '${noCopy.isEmpty ? '' : ' · no free copy of ${noCopy.toSet().join(', ')} (each copy goes on one gun)'}. Restart VALORANT\'s menu if it\'s open.';
}

/// "On your account": the loadout equipped right now, with Save as loadout.
class AccountLoadoutCard extends StatefulWidget {
  const AccountLoadoutCard({super.key, required this.onSave});
  final void Function(Map<String, Object> items) onSave;
  @override
  State<AccountLoadoutCard> createState() => _AccountLoadoutCardState();
}

class _AccountLoadoutCardState extends State<AccountLoadoutCard> {
  Map<String, String>? equipped;
  Map<String, Object> extras = const {};
  String? card, title, error;
  bool busy = false;

  Future<void> _load() async {
    if (!mounted) return;
    final s = AppScope.of(context);
    final a = s.riot.active;
    if (a == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final j = await s.riot.client.loadout(a);
      final id = (j['Identity'] as Map?) ?? const {};
      for (final k in const ['skins', 'playercards', 'playertitles']) {
        await s.catalog.ensure(k);
      }
      if (!mounted) return;
      setState(() {
        equipped = equippedSkins(s.catalog, j);
        extras = equippedExtras(s.catalog, j);
        card = s.catalog.idForRiot('playercards', '${id['PlayerCardID'] ?? ''}'.toLowerCase());
        title = s.catalog.idForRiot('playertitles', '${id['PlayerTitleID'] ?? ''}'.toLowerCase());
      });
    } catch (e) {
      if (mounted) setState(() => error = e is RiotException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final e = equipped;
    return Panel(
      accent: VColors.green,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.verified_user_outlined, color: VColors.green, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text('ON YOUR ACCOUNT NOW', style: VText.d(18, weight: FontWeight.w900))),
          IconButton(tooltip: 'Reload', onPressed: busy ? null : _load, icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh)),
        ]),
        if (error != null) Text(error!, style: VText.b(12, color: VColors.amber)),
        if (e != null) ...[
          Text('${e.length} weapon${e.length == 1 ? '' : 's'} with a skin'
              '${card != null ? ' · card: ${s.catalog.item(card!).name}' : ''}${title != null ? ' · title: ${s.catalog.item(title!).name}' : ''}',
              style: VText.m(10)),
          const SizedBox(height: 8),
          LayoutBuilder(builder: (context, box) {
            final cols = (box.maxWidth / 112).floor().clamp(3, 8);
            final w0 = (box.maxWidth - (cols - 1) * 6) / cols;
            return Wrap(spacing: 6, runSpacing: 6, children: [
              for (final w in s.catalog.weaponList)
                InkWell(
                  onTap: e[w.name] == null ? null : () => openSkin(context, e[w.name]!),
                  child: Container(
                    width: w0,
                    height: 72,
                    padding: const EdgeInsets.all(4),
                    decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 6, side: BorderSide(color: e[w.name] == null ? VColors.line : VColors.green.withValues(alpha: 0.35)))),
                    child: Column(children: [
                      Expanded(child: e[w.name] == null
                          ? Center(child: Text('STANDARD', style: VText.m(8)))
                          : Builder(builder: (context) {
                              final it = s.catalog.item(e[w.name]!);
                              final ch = it.chromas.where((c) => c.id == '${extras['${w.name}:chroma'] ?? ''}').firstOrNull;
                              return ch != null && ch.render.isNotEmpty
                                  ? webImage(ch.render, height: 36, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Art(it, height: 36))
                                  : Art(it, height: 36);
                            })),
                      Text(e[w.name] == null ? w.name.toUpperCase() : s.catalog.item(e[w.name]!).name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8)),
                    ]),
                  ),
                ),
            ]);
          }),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: e.isEmpty ? null : () => widget.onSave({...e, ...extras}), icon: const Icon(Icons.save_alt, size: 18), label: const Text('SAVE AS A LOADOUT')),
        ],
      ]),
    );
  }
}

/// The loadout randomizer: a random skin for every weapon, with locks, filters
/// and a same-collection mode. Save it, or put it on the account.
class LoadoutRandomizer extends StatefulWidget {
  const LoadoutRandomizer({super.key});
  @override
  State<LoadoutRandomizer> createState() => _LoadoutRandomizerState();
}

class _LoadoutRandomizerState extends State<LoadoutRandomizer> {
  final _rng = Random();
  final Map<String, String> picks = {};
  final Set<String> locked = {};
  final Set<String> editions = {};
  bool ownedOnly = true;
  bool sameCollection = false;
  bool randomVariants = true;
  bool randomBuddies = true;
  String collection = '';

  /// "Reaver Vandal" → "Reaver": the name with the weapon at the end taken off.
  static String collectionOf(Item it) {
    final n = it.name.trim();
    if (it.weapon.isNotEmpty && n.toLowerCase().endsWith(it.weapon.toLowerCase())) return n.substring(0, n.length - it.weapon.length).trim();
    return '';
  }

  List<Item> _pool(AppScope s, String weapon) => s.catalog
      .skinsOf(weapon)
      .where((x) => !x.isDefault)
      .where((x) => !ownedOnly || !s.data.isRiotProfile && s.data.owned.isEmpty || s.data.owns(x.id))
      .where((x) => editions.isEmpty || editions.contains(x.editionInfo?.name ?? ''))
      .toList();

  void _rollAll() {
    final s = AppScope.of(context);
    collection = '';
    if (sameCollection) {
      // Pick a collection with skins for at least three weapons in the pool.
      final counts = <String, Set<String>>{};
      for (final w in s.catalog.weaponList) {
        for (final it in _pool(s, w.name)) {
          final c = collectionOf(it);
          if (c.isNotEmpty) counts.putIfAbsent(c, () => {}).add(w.name);
        }
      }
      final good = counts.entries.where((e) => e.value.length >= 3).map((e) => e.key).toList();
      if (good.isNotEmpty) collection = good[_rng.nextInt(good.length)];
    }
    setState(() {
      for (final w in s.catalog.weaponList) {
        if (!locked.contains(w.name)) _roll(s, w.name);
      }
    });
  }

  /// Buddies you can still put on [weapon]: owned ones with a copy left (each
  /// copy goes on one gun), or any buddy when OWNED ONLY is off.
  List<Item> _buddyPool(AppScope s, String weapon) {
    final all = s.catalog.kind('buddies').where((x) => x.levels.isNotEmpty).toList();
    if (!ownedOnly || !s.data.isRiotProfile) return all;
    final copies = <String, int>{};
    for (final x in s.riot.buddyInstances) {
      final id = s.catalog.idForRiot('buddies', x.$2);
      if (id != null) copies[id] = (copies[id] ?? 0) + 1;
    }
    final used = <String, int>{};
    for (final e in picks.entries) {
      if (e.key.startsWith('buddy:') && e.key != 'buddy:$weapon') used[e.value] = (used[e.value] ?? 0) + 1;
    }
    return [for (final x in all) if ((copies[x.id] ?? 0) > (used[x.id] ?? 0)) x];
  }

  void _roll(AppScope s, String weapon) {
    var pool = _pool(s, weapon);
    if (collection.isNotEmpty) {
      final themed = pool.where((x) => collectionOf(x) == collection).toList();
      if (themed.isNotEmpty) pool = themed;
    }
    picks.remove('$weapon:chroma');
    picks.remove('buddy:$weapon');
    if (pool.isEmpty) {
      picks.remove(weapon);
    } else {
      final it = pool[_rng.nextInt(pool.length)];
      picks[weapon] = it.id;
      if (randomVariants && it.chromas.length > 1) {
        // Any variant, base included (melee too). With OWNED ONLY on a Riot
        // account: the base or variants you unlocked.
        final have = s.riot.ownedUpgrades;
        final strict = ownedOnly && s.data.isRiotProfile;
        final ok = it.chromas.where((c) => c.id == it.chromas.first.id || !strict || have.contains(c.id.toLowerCase())).toList();
        final c = ok[_rng.nextInt(ok.length)];
        if (c.id != it.chromas.first.id) picks['$weapon:chroma'] = c.id;
      }
    }
    // Melee weapons don't take buddies.
    final w = s.catalog.weaponList.where((x) => x.name == weapon).firstOrNull;
    if (randomBuddies && w != null && w.category != 'melee') {
      final b = _buddyPool(s, weapon);
      if (b.isNotEmpty) picks['buddy:$weapon'] = b[_rng.nextInt(b.length)].id;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = AppScope.of(context);
      Future.wait([s.catalog.ensure('skins'), s.catalog.ensure('buddies')]).then((_) {
        if (mounted) _rollAll();
      });
      if (s.data.isRiotProfile) s.riot.loadOwnedExtras(s.catalog);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final editionNames = (kEditions.values.toList()..sort((a, b) => a.rank.compareTo(b.rank))).map((e) => e.name).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('LOADOUT RANDOMIZER')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          FilterChip(label: const Text('OWNED ONLY'), selected: ownedOnly, onSelected: (v) => setState(() => ownedOnly = v)),
          FilterChip(label: const Text('SAME COLLECTION'), selected: sameCollection, onSelected: (v) => setState(() => sameCollection = v)),
          FilterChip(label: const Text('RANDOM VARIANTS'), selected: randomVariants, onSelected: (v) => setState(() => randomVariants = v)),
          FilterChip(label: const Text('RANDOM BUDDIES'), selected: randomBuddies, onSelected: (v) => setState(() => randomBuddies = v)),
          for (final e in editionNames)
            FilterChip(label: Text(e.toUpperCase()), selected: editions.contains(e),
                onSelected: (v) => setState(() => v ? editions.add(e) : editions.remove(e))),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          height: 54,
          child: FilledButton.icon(
            onPressed: s.catalog.has('skins') ? _rollAll : null,
            icon: const Icon(Icons.casino, size: 24),
            label: Text('ROLL${locked.isEmpty ? '' : ' (${locked.length} LOCKED)'}', style: VText.d(20, weight: FontWeight.w900)),
          ),
        ),
        if (collection.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('COLLECTION: ${collection.toUpperCase()}', style: VText.m(11, color: VColors.gold))),
        const SizedBox(height: 10),
        for (final w in s.catalog.weaponList)
          Builder(builder: (context) {
            final id = picks[w.name];
            final it = id == null ? null : s.catalog.item(id);
            final isLocked = locked.contains(w.name);
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: VColors.panel,
                shape: cutShape(cut: 8, side: BorderSide(color: isLocked ? VColors.gold : it == null ? VColors.line : itemColor(it).withValues(alpha: 0.5))),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                  child: Row(children: [
                    SizedBox(width: 78, child: Text(w.name.toUpperCase(), style: VText.d(14, color: VColors.muted, weight: FontWeight.w800))),
                    SizedBox(width: 96, height: 36, child: it == null ? const Center(child: Muted('—')) : InkWell(onTap: () => openSkin(context, it.id), child: Builder(builder: (context) {
                      final ch = it.chromas.where((c) => c.id == picks['${w.name}:chroma']).firstOrNull;
                      return ch != null && ch.render.isNotEmpty ? webImage(ch.render, height: 36, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Art(it, height: 36)) : Art(it, height: 36);
                    }))),
                    const SizedBox(width: 8),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(it?.name ?? (ownedOnly ? 'None owned' : 'No match'), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700)),
                      Builder(builder: (_) {
                        final ch = it?.chromas.where((c) => c.id == picks['${w.name}:chroma']).firstOrNull;
                        final b = picks['buddy:${w.name}'] == null ? null : s.catalog.item(picks['buddy:${w.name}']!);
                        final bits = [
                          if (ch != null) ch.name.split('\n').last.replaceAll(RegExp(r'^.*\(|\)$'), '').toUpperCase(),
                          if (b != null) 'BUDDY: ${b.name.toUpperCase()}',
                        ];
                        return bits.isEmpty ? const SizedBox.shrink() : Text(bits.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8, color: VColors.gold));
                      }),
                    ])),
                    if (picks['buddy:${w.name}'] != null)
                      Padding(padding: const EdgeInsets.only(right: 2), child: SizedBox(width: 26, height: 26, child: Art(s.catalog.item(picks['buddy:${w.name}']!), height: 26))),
                    IconButton(tooltip: isLocked ? 'Unlock' : 'Lock', visualDensity: VisualDensity.compact,
                        icon: Icon(isLocked ? Icons.lock : Icons.lock_open, size: 18, color: isLocked ? VColors.gold : VColors.muted),
                        onPressed: () => setState(() => isLocked ? locked.remove(w.name) : locked.add(w.name))),
                    IconButton(tooltip: 'Reroll this weapon', visualDensity: VisualDensity.compact, icon: const Icon(Icons.refresh, size: 18),
                        onPressed: isLocked ? null : () => setState(() => _roll(s, w.name))),
                  ]),
                ),
              ),
            );
          }),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton.icon(
            onPressed: picks.isEmpty ? null : () async {
              final name = await askText(context, title: 'SAVE AS LOADOUT', initial: collection.isNotEmpty ? collection : 'Random loadout');
              if (name == null || name.trim().isEmpty) return;
              d.setRecords('loadouts', [...d.records('loadouts'), {'id': uid(), 'name': name.trim(), 'items': {...picks}}], 'Loadout created');
              if (context.mounted) toast(context, 'Saved to Loadouts');
            },
            icon: const Icon(Icons.save_alt, size: 18),
            label: const Text('SAVE'),
          )),
          if (riotLoadoutReady(s)) ...[
            const SizedBox(width: 10),
            Expanded(child: FilledButton.icon(
              onPressed: picks.isEmpty ? null : () async {
                final ok = await confirm(context, title: 'EQUIP ON ${s.riot.active!.riotId.toUpperCase()}?', ok: 'EQUIP',
                    message: 'Puts these skins, variants and buddies on your Riot account. What you don\'t own is skipped.');
                if (!ok) return;
                try {
                  final msg = await applyToAccount(s, picks);
                  if (context.mounted) toast(context, msg);
                } catch (e) {
                  if (context.mounted) toast(context, e is RiotException ? e.message : 'Could not equip: $e');
                }
              },
              icon: const Icon(Icons.upload, size: 18),
              label: const Text('EQUIP'),
            )),
          ],
        ]),
      ]),
    );
  }
}
