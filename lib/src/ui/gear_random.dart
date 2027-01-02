// Randomizing gear: the Loadout randomizer (Collection → Loadouts) and My
// Gear's Random mix share this screen. Every item rolls on its own (player
// card, title, the four spray-wheel slots with sprays or flex, every weapon's
// skin, variant and gun buddy), with lock, reroll and ban per item, edition
// filters and bans that are kept in your VALOWISH account.
import 'dart:math';

import 'package:flutter/material.dart';

import '../data/catalog.dart';
import '../data/json_util.dart';
import '../engine/engine.dart' show uid;
import '../riot/riot_client.dart' show RiotException;
import 'cosmetics.dart';
import 'loadout_tools.dart';
import 'my_gear_screen.dart';
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

final _rng = Random();

/// Text that always shows in full inside its box: it shrinks (down to [min])
/// instead of being cut or running outside the card.
class FitText extends StatelessWidget {
  const FitText(this.text, {super.key, required this.style, this.maxLines = 2, this.min = 8, this.align = TextAlign.start});
  final String text;
  final TextStyle style;
  final int maxLines;
  final double min;
  final TextAlign align;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context);
        var size = style.fontSize ?? 14;
        while (size > min) {
          final tp = TextPainter(
            text: TextSpan(text: text, style: style.copyWith(fontSize: size)),
            maxLines: maxLines,
            textDirection: TextDirection.ltr,
            textScaler: scale,
          )..layout(maxWidth: box.maxWidth.isFinite ? box.maxWidth : 10000);
          final fitsHeight = !box.maxHeight.isFinite || tp.height <= box.maxHeight;
          if (!tp.didExceedMaxLines && fitsHeight) break;
          size -= 0.5;
        }
        return Text(text, maxLines: maxLines, softWrap: true, overflow: TextOverflow.clip, textAlign: align, style: style.copyWith(fontSize: size));
      });
}

// ---------------------------------------------------------------- bans and pools

/// Items you never want rolled (synced with your VALOWISH account).
Set<String> randomBans(AppScope s) => {for (final x in asList(asMap(s.data.db['preferences'])['randomBans'])) '$x'};

void setRandomBan(AppScope s, String id, bool banned) {
  final b = randomBans(s);
  banned ? b.add(id) : b.remove(id);
  s.data.db['preferences'] = {...asMap(s.data.db['preferences']), 'randomBans': b.toList()};
  s.data.save();
}

/// Do you own this item? Accessories come from the Riot account; skins from your Locker.
bool ownsForRandom(AppScope s, Item it) {
  if (it.kind == 'skins') return s.data.owns(it.id) || (!s.data.isRiotProfile && s.data.owned.isEmpty);
  if (s.data.isRiotProfile) return s.riot.ownedExtras.contains(it.id);
  return true;
}

/// What one item can roll to.
List<Item> randomPool(AppScope s, String kind, {bool owned = true, String weapon = '', Set<String> editions = const {}}) {
  final bans = randomBans(s);
  return [
    for (final it in s.catalog.kind(kind))
      if (!it.isDefault &&
          !bans.contains(it.id) &&
          (weapon.isEmpty || it.weapon == weapon) &&
          (kind != 'skins' || it.levels.isNotEmpty) &&
          (editions.isEmpty || kind != 'skins' || editions.contains(it.editionInfo?.name ?? '')) &&
          (!owned || ownsForRandom(s, it)))
        it,
  ];
}

T? pickOne<T>(List<T> l) => l.isEmpty ? null : l[_rng.nextInt(l.length)];

/// A random variant you can use (the base one included). Owned only: base or unlocked.
String? randomChroma(AppScope s, Item it, {bool owned = true}) {
  if (it.chromas.isEmpty) return null;
  final strict = owned && s.data.isRiotProfile;
  final ok = [for (final c in it.chromas) if (c.id == it.chromas.first.id || !strict || s.riot.ownedUpgrades.contains(c.id.toLowerCase())) c];
  return pickOne(ok)?.id;
}

/// How many copies of each buddy you own (each goes on one gun).
Map<String, int> buddyCopies(AppScope s) {
  final out = <String, int>{};
  for (final x in s.riot.buddyInstances) {
    final id = s.catalog.idForRiot('buddies', x.$2);
    if (id != null) out[id] = (out[id] ?? 0) + 1;
  }
  return out;
}

// ---------------------------------------------------------------- the screen

/// Loadout randomizer ([mix] false) or My Gear's Random mix ([mix] true: what
/// you own, starts from what's equipped). Results are loadout items.
class GearRandomizer extends StatefulWidget {
  const GearRandomizer({super.key, this.mix = false, this.start});
  final bool mix;
  /// Items to start from (Random mix: your equipped gear).
  final Map<String, dynamic>? start;
  @override
  State<GearRandomizer> createState() => _GearRandomizerState();
}

class _GearRandomizerState extends State<GearRandomizer> {
  late final Map<String, dynamic> items = {...?widget.start};
  final Set<String> locked = {};
  final Set<String> editions = {};
  late bool ownedOnly = true;
  bool sameCollection = false;
  final Set<String> parts = {'skins', 'variants', 'buddies', 'card', 'title', 'sprays', 'flex'};
  String collection = '';

  static String collectionOf(Item it) {
    final n = it.name.trim();
    if (it.weapon.isNotEmpty && n.toLowerCase().endsWith(it.weapon.toLowerCase())) return n.substring(0, n.length - it.weapon.length).trim();
    return '';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final s = AppScope.of(context);
      await Future.wait([for (final k in const ['skins', 'buddies', 'sprays', 'flex', 'playercards', 'playertitles']) s.catalog.ensure(k)]);
      if (s.data.isRiotProfile && s.riot.active != null && !s.riot.active!.needsSignIn) await s.riot.loadOwnedExtras(s.catalog);
      if (mounted && widget.start == null) _rollAll();
      if (mounted) setState(() {});
    });
  }

  void _rollAll() {
    final s = AppScope.of(context);
    collection = '';
    if (sameCollection) {
      final counts = <String, Set<String>>{};
      for (final w in s.catalog.weaponList) {
        for (final it in randomPool(s, 'skins', owned: ownedOnly, weapon: w.name, editions: editions)) {
          final c = collectionOf(it);
          if (c.isNotEmpty) counts.putIfAbsent(c, () => {}).add(w.name);
        }
      }
      collection = pickOne([for (final e in counts.entries) if (e.value.length >= 3) e.key]) ?? '';
    }
    setState(() {
      if (parts.contains('card') && !locked.contains('cosmetic:playercard')) _rollExtra(s, 'cosmetic:playercard');
      if (parts.contains('title') && !locked.contains('cosmetic:title')) _rollExtra(s, 'cosmetic:title');
      for (var i = 1; i <= 4; i++) {
        if (parts.contains('sprays') && !locked.contains('cosmetic:spray:$i')) _rollExtra(s, 'cosmetic:spray:$i');
      }
      items.remove('cosmetic:flex');
      for (final w in s.catalog.weaponList) {
        if (locked.contains(w.name)) continue;
        if (parts.contains('skins')) _rollSkin(s, w.name);
        if (parts.contains('buddies')) _rollBuddy(s, w);
      }
    });
  }

  void _rollExtra(AppScope s, String key) {
    final List<Item> pool;
    if (key == 'cosmetic:playercard') {
      pool = randomPool(s, 'playercards', owned: ownedOnly);
    } else if (key == 'cosmetic:title') {
      pool = randomPool(s, 'playertitles', owned: ownedOnly);
    } else {
      pool = [...randomPool(s, 'sprays', owned: ownedOnly), if (parts.contains('flex')) ...randomPool(s, 'flex', owned: ownedOnly)];
    }
    final it = pickOne(pool);
    if (it == null) {
      items.remove(key);
    } else {
      items[key] = it.kind == 'flex' ? 'flexes:${it.uuid}' : it.id;
    }
  }

  void _rollSkin(AppScope s, String weapon) {
    var pool = randomPool(s, 'skins', owned: ownedOnly, weapon: weapon, editions: editions);
    if (collection.isNotEmpty) {
      final themed = pool.where((x) => collectionOf(x) == collection).toList();
      if (themed.isNotEmpty) pool = themed;
    }
    items.remove('$weapon:chroma');
    items.remove('$weapon:level');
    final it = pickOne(pool);
    if (it == null) {
      items.remove(weapon);
      return;
    }
    items[weapon] = it.id;
    if (parts.contains('variants')) {
      final c = randomChroma(s, it, owned: ownedOnly);
      if (c != null && c != it.chromas.first.id) items['$weapon:chroma'] = c;
    }
    // The highest level you can use.
    if (ownedOnly && s.data.isRiotProfile && it.levels.length > 1) {
      final lv = [for (final (i, l) in it.levels.indexed) if (i == 0 || s.riot.ownedUpgrades.contains(l.toLowerCase())) i + 1];
      if (lv.last < it.levels.length) items['$weapon:level'] = lv.last;
    }
  }

  void _rollBuddy(AppScope s, Weapon w) {
    items.remove('buddy:${w.name}');
    if (w.category == 'melee') return; // Melee doesn't take buddies.
    var pool = randomPool(s, 'buddies', owned: ownedOnly);
    if (ownedOnly && s.data.isRiotProfile) {
      final copies = buddyCopies(s);
      final used = <String, int>{};
      for (final e in items.entries) {
        if (e.key.startsWith('buddy:')) used['${e.value}'] = (used['${e.value}'] ?? 0) + 1;
      }
      pool = [for (final b in pool) if ((copies[b.id] ?? 0) > (used[b.id] ?? 0)) b];
    }
    final b = pickOne(pool);
    if (b != null) items['buddy:${w.name}'] = b.id;
  }

  Item _itemAt(AppScope s, String key) {
    final v = '${items[key] ?? ''}';
    if (v.isEmpty) return s.catalog.item('sprays:');
    return s.catalog.item(v.startsWith('flexes:') ? 'flex:${v.substring(7)}' : v);
  }

  Future<void> _ban(AppScope s, Item it, VoidCallback reroll) async {
    setRandomBan(s, it.id, true);
    toast(context, '${it.name} won\'t be rolled again (see Banned to undo)');
    setState(reroll);
  }

  // One row: art, full name, details; lock, reroll and ban.
  Widget _row(AppScope s, {required String label, required Item it, required String lockKey, required VoidCallback reroll, String sub = '', double artW = 96, double artH = 44, Widget? below}) {
    final isLocked = locked.contains(lockKey);
    final known = it.known;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        decoration: ShapeDecoration(
          shape: cutShape(cut: 9, side: BorderSide(color: isLocked ? VColors.gold : known ? itemColor(it).withValues(alpha: 0.5) : VColors.line)),
          gradient: LinearGradient(colors: [Color.alphaBlend((known ? itemColor(it) : VColors.line).withValues(alpha: 0.14), VColors.panel), VColors.panel2]),
        ),
        padding: const EdgeInsets.fromLTRB(10, 6, 2, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            SizedBox(
              width: artW,
              height: artH,
              child: !known
                  ? const Center(child: Muted('—'))
                  : InkWell(onTap: () => openSkin(context, it.id), child: Art(it, height: artH)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: VText.m(8, color: VColors.muted)),
                // The full name, wrapped, never cut.
                Text(known ? it.name : (ownedOnly ? 'Nothing owned to roll' : 'No match'), softWrap: true, style: VText.b(13, weight: FontWeight.w700)),
                if (sub.isNotEmpty) Text(sub, softWrap: true, style: VText.m(8, color: VColors.gold)),
              ]),
            ),
            IconButton(
              tooltip: isLocked ? 'Unlock' : 'Lock (rolling keeps it)',
              visualDensity: VisualDensity.compact,
              icon: Icon(isLocked ? Icons.lock : Icons.lock_open, size: 18, color: isLocked ? VColors.gold : VColors.muted),
              onPressed: () => setState(() => isLocked ? locked.remove(lockKey) : locked.add(lockKey)),
            ),
            IconButton(tooltip: 'Reroll', visualDensity: VisualDensity.compact, icon: const Icon(Icons.casino_outlined, size: 18), onPressed: isLocked ? null : () => setState(reroll)),
            IconButton(
              tooltip: 'Ban: never roll it again',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.block, size: 18, color: VColors.red),
              onPressed: !known || isLocked ? null : () => _ban(s, it, reroll),
            ),
          ]),
          if (below != null) below,
        ]),
      ),
    );
  }

  Future<void> _saveLoadout(AppScope s, {bool open = false}) async {
    final name = await askText(context, title: 'Save as loadout', initial: collection.isNotEmpty ? collection : widget.mix ? 'Random mix' : 'Random loadout');
    if (name == null || name.trim().isEmpty) return;
    final l = {'id': uid(), 'name': name.trim(), 'items': {...items}};
    s.data.setRecords('loadouts', [...s.data.records('loadouts'), l], 'Loadout created');
    if (!mounted) return;
    toast(context, 'Saved to Loadouts');
    if (open) Navigator.of(context).push(MaterialPageRoute(builder: (_) => MyGearScreen(loadoutId: '${l['id']}')));
  }

  /// Random mix: save to My Gear presets and Loadouts (both by default), or one of them.
  Future<void> _saveMix(AppScope s) async {
    final ctl = TextEditingController(text: 'Random mix ${gearPresets(s).length + 1}');
    var where = '${asMap(s.data.db['preferences'])['mixSaveTo'] ?? 'both'}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Save random mix'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: ctl, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 12),
            Text('Save to', style: VText.m(10)),
            for (final o in const [('both', 'My Gear presets and Loadouts'), ('presets', 'My Gear presets only'), ('loadouts', 'Loadouts only')])
              RadioListTile<String>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: o.$1,
                groupValue: where,
                onChanged: (v) => set(() => where = v ?? 'both'),
                title: Text(o.$2),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    final name = ctl.text.trim();
    ctl.dispose();
    if (ok != true || name.isEmpty) return;
    // Remember the choice for next time.
    s.data.db['preferences'] = {...asMap(s.data.db['preferences']), 'mixSaveTo': where};
    if (where != 'loadouts') setGearPresets(s, [...gearPresets(s), loadoutToPreset(s, {'name': name, 'items': items})]);
    if (where != 'presets') s.data.setRecords('loadouts', [...s.data.records('loadouts'), {'id': uid(), 'name': name, 'items': {...items}}], 'Loadout created');
    s.data.save();
    if (mounted) toast(context, switch (where) { 'presets' => 'Saved to My Gear presets', 'loadouts' => 'Saved to Loadouts', _ => 'Saved to My Gear presets and Loadouts' });
  }

  Future<void> _savePreset(AppScope s) async {
    final name = await askText(context, title: 'Save as preset', initial: widget.mix ? 'Random mix ${gearPresets(s).length + 1}' : 'Random preset');
    if (name == null || name.trim().isEmpty) return;
    setGearPresets(s, [...gearPresets(s), loadoutToPreset(s, {'name': name.trim(), 'items': items})]);
    if (mounted) toast(context, 'Saved to My Gear presets');
  }

  Future<void> _equip(AppScope s) async {
    final ok = await confirm(context, title: 'Equip on ${s.riot.active!.riotId.toUpperCase()}?', ok: 'Equip',
        message: 'Puts this on your Riot account: skins, variants, buddies, card, title and sprays you own. What you don\'t own is skipped.');
    if (!ok) return;
    try {
      final msg = await applyToAccount(s, items, extra: {'items': items});
      if (mounted) toast(context, msg);
    } catch (e) {
      if (mounted) toast(context, e is RiotException ? e.message : 'Could not equip: $e');
    }
  }

  void _bansSheet(AppScope s) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final bans = randomBans(s).toList();
        return FractionallySizedBox(
          heightFactor: 0.7,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            Text('Banned from random · ${bans.length}', style: VText.d(20, weight: FontWeight.w900)),
            const Muted('These never come up in the randomizer or Random mix. Tap ✕ to allow one again.', size: 11),
            const SizedBox(height: 8),
            if (bans.isEmpty) const EmptyPlate('Nothing banned.'),
            for (final id in bans)
              Builder(builder: (_) {
                final it = s.catalog.item(id);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox(width: 72, child: Art(it, height: 36)),
                  title: Text(it.name, softWrap: true),
                  subtitle: Text((kKindNames[it.kind] ?? it.kind).toUpperCase(), style: VText.m(9)),
                  trailing: IconButton(tooltip: 'Allow again', icon: const Icon(Icons.close), onPressed: () {
                    setRandomBan(s, id, false);
                    set(() {});
                    setState(() {});
                  }),
                );
              }),
          ]),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ready = s.catalog.has('skins');
    final editionNames = (kEditions.values.toList()..sort((a, b) => a.rank.compareTo(b.rank))).map((e) => e.name).toList();
    final bans = randomBans(s);
    String chromaName(Item it, String w) {
      final ch = it.chromas.where((c) => c.id == items['$w:chroma']).firstOrNull ?? (it.chromas.isEmpty ? null : it.chromas.first);
      if (ch == null || it.chromas.length < 2) return '';
      final n = ch.name.split('\n').last.replaceAll(RegExp(r'^.*\(|\)$'), '').trim();
      return ch.id == it.chromas.first.id ? 'BASE VARIANT' : 'Variant: ${n.toUpperCase()}';
    }

    Widget action(IconData icon, String tip, VoidCallback? on, {bool primary = false}) => Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Tooltip(
            message: tip,
            child: primary
                ? IconButton.filled(onPressed: on, icon: Icon(icon))
                : IconButton.outlined(onPressed: on, icon: Icon(icon)),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(widget.mix ? 'Random mix' : 'Loadout randomizer')),
      body: Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 860), child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 60), children: [
        // Actions as visible icons.
        Row(children: [
          Expanded(child: Text(widget.mix ? 'From what you own, one item at a time.' : 'Roll a whole loadout, or one item at a time.', style: VText.m(10))),
          if (riotLoadoutReady(s)) action(Icons.upload, 'Equip on my account', items.isEmpty ? null : () => _equip(s), primary: true),
          if (widget.mix) action(Icons.save_alt, 'Save (My Gear presets and Loadouts)', items.isEmpty ? null : () => _saveMix(s)),
          if (!widget.mix) action(Icons.save_alt, 'Save as loadout', items.isEmpty ? null : () => _saveLoadout(s)),
          action(Icons.edit_outlined, 'Save and open in the loadout editor', items.isEmpty ? null : () => _saveLoadout(s, open: true)),
          if (!widget.mix) action(Icons.bookmark_add_outlined, 'Save as My Gear preset', items.isEmpty ? null : () => _savePreset(s)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          PremiumChip(label: const Text('Owned only'), selected: ownedOnly, onSelected: (v) => setState(() => ownedOnly = v)),
          PremiumChip(label: const Text('Same collection'), selected: sameCollection, onSelected: (v) => setState(() => sameCollection = v)),
          ActionChip(avatar: const Icon(Icons.block, size: 16, color: VColors.red), label: Text('Banned · ${bans.length}'), onPressed: () => _bansSheet(s)),
        ]),
        const SizedBox(height: 6),
        Text('What to roll', style: VText.m(9)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final p in const [('card', 'CARD'), ('title', 'TITLE'), ('sprays', 'SPRAYS'), ('flex', 'FLEX IN SLOTS'), ('skins', 'SKINS'), ('variants', 'VARIANTS'), ('buddies', 'BUDDIES')])
            PremiumChip(label: Text(p.$2), selected: parts.contains(p.$1), onSelected: (v) => setState(() => v ? parts.add(p.$1) : parts.remove(p.$1))),
        ]),
        const SizedBox(height: 6),
        Text('Editions (skins)', style: VText.m(9)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final e in editionNames)
            PremiumChip(label: Text(e.toUpperCase()), selected: editions.contains(e), onSelected: (v) => setState(() => v ? editions.add(e) : editions.remove(e))),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          height: 54,
          child: FilledButton.icon(
            onPressed: ready ? _rollAll : null,
            icon: const Icon(Icons.casino, size: 24),
            label: Text('Roll everything${locked.isEmpty ? '' : ' (${locked.length} locked)'}', style: VText.d(20, weight: FontWeight.w900)),
          ),
        ),
        if (collection.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Collection: ${collection.toUpperCase()}', style: VText.m(11, color: VColors.gold))),
        const SizedBox(height: 12),
        Text('// Player settings', style: VText.m(11, color: VColors.red)),
        const SizedBox(height: 6),
        _row(s, label: 'Player card', it: _itemAt(s, 'cosmetic:playercard'), lockKey: 'cosmetic:playercard', artW: 40, artH: 80, reroll: () => _rollExtra(s, 'cosmetic:playercard')),
        _row(s, label: 'Title', it: _itemAt(s, 'cosmetic:title'), lockKey: 'cosmetic:title', artW: 40, artH: 30, reroll: () => _rollExtra(s, 'cosmetic:title')),
        const SizedBox(height: 6),
        Text('// Spray wheel', style: VText.m(11, color: VColors.red)),
        const SizedBox(height: 6),
        for (var i = 1; i <= 4; i++)
          Builder(builder: (_) {
            final it = _itemAt(s, 'cosmetic:spray:$i');
            return _row(s,
                label: 'Slot $i · ${it.kind == 'flex' ? 'flex' : 'spray'}', it: it, lockKey: 'cosmetic:spray:$i', artW: 48, artH: 48,
                reroll: () => _rollExtra(s, 'cosmetic:spray:$i'));
          }),
        const SizedBox(height: 6),
        Text('// Weapons', style: VText.m(11, color: VColors.red)),
        const SizedBox(height: 6),
        for (final w in s.catalog.weaponList)
          Builder(builder: (_) {
            final it = items[w.name] == null ? s.catalog.item('sprays:') : s.catalog.item('${items[w.name]}');
            final b = items['buddy:${w.name}'] == null ? null : s.catalog.item('${items['buddy:${w.name}']}');
            final lv = (items['${w.name}:level'] as num?)?.toInt() ?? it.levels.length;
            return _row(s,
                label: w.name.toUpperCase(),
                it: it,
                lockKey: w.name,
                sub: [
                  if (it.known) chromaName(it, w.name),
                  if (it.known && it.levels.length > 1) 'Level $lv/${it.levels.length}',
                ].where((x) => x.isNotEmpty).join(' · '),
                reroll: () => _rollSkin(s, w.name),
                below: w.category == 'melee'
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 4, left: 106),
                        child: Row(children: [
                          SizedBox(width: 30, height: 30, child: b != null && b.known ? Art(b, height: 30) : const Icon(Icons.attachment, size: 16, color: VColors.muted)),
                          const SizedBox(width: 6),
                          Expanded(child: Text(b != null && b.known ? 'Buddy: ${b.name}' : 'No buddy', softWrap: true, style: VText.m(9, color: VColors.text))),
                          IconButton(tooltip: 'Reroll the buddy', visualDensity: VisualDensity.compact, icon: const Icon(Icons.casino_outlined, size: 16),
                              onPressed: locked.contains(w.name) ? null : () => setState(() => _rollBuddy(s, w))),
                          IconButton(
                            tooltip: 'Ban this buddy',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.block, size: 16, color: VColors.red),
                            onPressed: b == null || locked.contains(w.name) ? null : () => _ban(s, b, () => _rollBuddy(s, w)),
                          ),
                        ]),
                      ));
          }),
      ]))),
    );
  }
}
