// Strat Roulette: roll a strategy, modifiers on top, and an agent and weapon
// for every player. Copy it for party chat or share it as a picture.

import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/discover_data.dart';
import '../data/strats.dart';
import '../engine/engine.dart' show uid;
import 'discover_screen.dart' show agentColor;
import 'skin_page.dart';
import 'store_image.dart' show sharePicture;
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';

class _Roll {
  _Roll(this.strat, this.modifiers, this.squad);
  final Strat strat;
  final List<Modifier> modifiers;
  final List<(AgentInfo?, WeaponStats?)> squad;
}

class StratRoulettePage extends StatefulWidget {
  const StratRoulettePage({super.key, this.embedded = false});
  /// Shown as a Discover tab (no back button, the dock stays reachable).
  final bool embedded;
  @override
  State<StratRoulettePage> createState() => _StratRoulettePageState();
}

class _StratRoulettePageState extends State<StratRoulettePage> {
  final _rng = Random();
  final _shot = GlobalKey();
  int party = 5;
  String round = 'any';
  int maxDifficulty = 5;
  int modifierCount = 1;
  bool ownedOnly = false;
  List<Strat> custom = [];
  _Roll? roll;
  String? quick;

  String get _customKey => 'valowish_custom_strats_${AppScope.of(context).data.profileId}';

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureAgents();
    DiscoverData.instance.ensureWeapons();
    DiscoverData.instance.ensureMaps();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCustom());
  }

  Future<void> _loadCustom() async {
    final p = await SharedPreferences.getInstance();
    try {
      final list = jsonDecode(p.getString(_customKey) ?? '[]') as List;
      if (mounted) setState(() => custom = [for (final j in list.whereType<Map>()) Strat.fromJson(j)]);
    } catch (_) {}
  }

  Future<void> _saveCustom() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_customKey, jsonEncode([for (final c in custom) c.toJson()]));
  }

  List<AgentInfo> _agentPool({String role = ''}) {
    final d = AppScope.of(context).data;
    return DiscoverData.instance.agents
        .where((a) => role.isEmpty || a.role == role)
        .where((a) => !ownedOnly || !d.isRiotProfile || d.owns(a.itemId))
        .toList();
  }

  WeaponStats? _weaponFor(Strat s) {
    final all = DiscoverData.instance.weapons;
    if (all.isEmpty) return null;
    List<WeaponStats> pool;
    final w = s.weapon;
    if (w != null) {
      final exact = all.where((x) => x.name.toLowerCase() == w.toLowerCase()).toList();
      if (exact.isNotEmpty) return exact.first;
      const cat = {'sidearms': 'Sidearm', 'smgs': 'SMG', 'shotguns': 'Shotgun', 'rifles': 'Rifle', 'snipers': 'Sniper', 'heavy': 'Heavy', 'melee': 'Melee'};
      pool = all.where((x) => x.category == cat[w]).toList();
    } else {
      final budget = switch (s.round == 'any' ? round : s.round) {
        'pistol' => 800,
        'eco' => 1600,
        'half' => 2400,
        _ => 99999,
      };
      pool = all.where((x) => x.category != 'Melee' && x.cost <= budget).toList();
    }
    if (pool.isEmpty) pool = all;
    return pool[_rng.nextInt(pool.length)];
  }

  void _roll() {
    final strats = [...kStrats, ...custom].where((s) => (round == 'any' || s.round == round || s.round == 'any') && s.difficulty <= maxDifficulty).toList();
    if (strats.isEmpty) {
      toast(context, 'No strat matches these filters');
      return;
    }
    final s = strats[_rng.nextInt(strats.length)];
    final mods = [...kModifiers]..shuffle(_rng);
    final agents = _agentPool()..shuffle(_rng);
    // A strat with one weapon gives everyone the same one.
    final shared = s.weapon != null ? _weaponFor(s) : null;
    setState(() {
      quick = null;
      roll = _Roll(s, mods.take(modifierCount).toList(), [
        for (var i = 0; i < party; i++) (agents.isEmpty ? null : agents[i % agents.length], shared ?? _weaponFor(s)),
      ]);
    });
  }

  String _text(_Roll r) => [
        'STRAT ROULETTE · ${r.strat.title.toUpperCase()}',
        r.strat.description,
        if (r.modifiers.isNotEmpty) 'Modifiers: ${r.modifiers.map((m) => '${m.title} (${m.description})').join(' · ')}',
        for (var i = 0; i < r.squad.length; i++) 'Player ${i + 1}: ${r.squad[i].$1?.name ?? 'any agent'} with ${r.squad[i].$2?.name ?? 'any weapon'}',
        '— rolled in VALOWISH',
      ].join('\n');

  Future<void> _addCustom() async {
    final title = await askText(context, title: 'YOUR STRAT', hint: 'Name, like "Shotgun Saturday"');
    if (title == null || title.trim().isEmpty || !mounted) return;
    final desc = await askText(context, title: 'WHAT TO DO', hint: 'One line: what the team does this round');
    if (desc == null || !mounted) return;
    setState(() => custom = [...custom, Strat(title.trim(), desc.trim(), 2, round, const ['Custom'], custom: true)]);
    await _saveCustom();
    if (mounted) toast(context, 'Saved to this profile\'s strats');
  }

  void _quick(String what) {
    final dd = DiscoverData.instance;
    final s = AppScope.of(context);
    switch (what) {
      case 'agent':
        final pool = _agentPool();
        if (pool.isNotEmpty) setState(() => quick = 'agent:${pool[_rng.nextInt(pool.length)].id}');
      case 'map':
        if (dd.maps.isNotEmpty) setState(() => quick = 'map:${dd.maps[_rng.nextInt(dd.maps.length)].id}');
      case 'loadout':
        final d = s.data;
        final items = <String, String>{};
        for (final w in s.catalog.weapons) {
          var skins = s.catalog.skinsOf(w).where((x) => !d.isRiotProfile || d.owns(x.id)).toList();
          if (skins.isEmpty && !d.isRiotProfile) skins = s.catalog.skinsOf(w);
          if (skins.isNotEmpty) items[w] = skins[_rng.nextInt(skins.length)].id;
        }
        setState(() => quick = 'loadout:${jsonEncode(items)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.catalog.ensure('skins');
    return ListenableBuilder(
      listenable: DiscoverData.instance,
      builder: (context, _) => Scaffold(
        appBar: AppBar(primary: !widget.embedded, automaticallyImplyLeading: !widget.embedded, title: const Text('STRAT ROULETTE'), actions: [
          IconButton(tooltip: 'Add your own strat', icon: const Icon(Icons.add), onPressed: _addCustom),
        ]),
        body: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, widget.embedded ? 140 : 40), children: [
          Text('PARTY SIZE', style: VText.m(10)),
          const SizedBox(height: 6),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [for (var i = 1; i <= 5; i++) ButtonSegment(value: i, label: Text('$i'))],
            selected: {party},
            onSelectionChanged: (v) => setState(() => party = v.first),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in kRoundTypes.entries)
              ChoiceChip(visualDensity: VisualDensity.compact, label: Text(e.value.toUpperCase()), selected: round == e.key,
                  onSelected: (_) => setState(() => round = e.key)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final (v, l) in [(2, 'EASY'), (3, 'MEDIUM'), (5, 'ANY DIFFICULTY')])
              ChoiceChip(visualDensity: VisualDensity.compact, label: Text(l), selected: maxDifficulty == v, onSelected: (_) => setState(() => maxDifficulty = v)),
            for (final (v, l) in [(0, 'NO MODIFIERS'), (1, '1 MODIFIER'), (2, '2 MODIFIERS')])
              ChoiceChip(visualDensity: VisualDensity.compact, label: Text(l), selected: modifierCount == v, onSelected: (_) => setState(() => modifierCount = v)),
          ]),
          if (s.data.isRiotProfile)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: ownedOnly,
              onChanged: (v) => setState(() => ownedOnly = v),
              title: const Text('Only agents I own', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          const SizedBox(height: 10),
          SizedBox(
            height: 58,
            child: FilledButton.icon(
              onPressed: DiscoverData.instance.agents.isEmpty ? null : _roll,
              icon: const Icon(Icons.casino, size: 26),
              label: Text(roll == null ? 'ROLL' : 'ROLL AGAIN', style: VText.d(22, weight: FontWeight.w900)),
            ),
          ),
          const SizedBox(height: 14),
          if (roll != null) ...[
            RepaintBoundary(key: _shot, child: _RollCard(roll: roll!)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _text(roll!)));
                  toast(context, 'Copied. Paste it in party chat');
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('COPY'),
              )),
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton.icon(
                onPressed: () => sharePicture(_shot, name: 'VALOWISH-strat-${roll!.strat.title.replaceAll(' ', '-')}', text: _text(roll!)),
                icon: const Icon(Icons.ios_share, size: 18),
                label: const Text('SHARE'),
              )),
            ]),
          ],
          const SizedBox(height: 20),
          Eyebrow('quick rolls'),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: () => _quick('agent'), icon: const Icon(Icons.person_outline, size: 18), label: const Text('RANDOM AGENT')),
            OutlinedButton.icon(onPressed: () => _quick('map'), icon: const Icon(Icons.map_outlined, size: 18), label: const Text('RANDOM MAP')),
            OutlinedButton.icon(onPressed: () => _quick('loadout'), icon: const Icon(Icons.shuffle, size: 18), label: const Text('RANDOM LOADOUT')),
          ]),
          if (quick != null) ...[const SizedBox(height: 10), _QuickResult(quick: quick!)],
          if (custom.isNotEmpty) ...[
            const SizedBox(height: 20),
            Eyebrow('your strats · ${custom.length}'),
            for (final c in custom)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(c.description),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    setState(() => custom = [...custom]..remove(c));
                    await _saveCustom();
                  },
                ),
              ),
          ],
          const SizedBox(height: 10),
          Muted('${kStrats.length + custom.length} strats and ${kModifiers.length} modifiers. Agents and weapons come from the game data, so new ones join on their own.', size: 11),
        ]),
      ),
    );
  }
}

class _RollCard extends StatelessWidget {
  const _RollCard({required this.roll});
  final _Roll roll;
  @override
  Widget build(BuildContext context) {
    final st = roll.strat;
    return Container(
      decoration: ShapeDecoration(
        shape: cutShape(cut: 16, side: const BorderSide(color: VColors.red)),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A1218), VColors.panel2]),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('STRAT ROULETTE', style: VText.m(10, color: VColors.red)),
          const Spacer(),
          Text(kRoundTypes[st.round]?.toUpperCase() ?? '', style: VText.m(10)),
        ]),
        const SizedBox(height: 4),
        Text(st.title.toUpperCase(), style: VText.d(32, weight: FontWeight.w900, height: 0.95)),
        const SizedBox(height: 6),
        Text(st.description, style: VText.b(15)),
        const SizedBox(height: 10),
        Row(children: [
          Text('DIFFICULTY', style: VText.m(9)),
          const SizedBox(width: 8),
          for (var i = 1; i <= 5; i++)
            Container(width: 22, height: 6, margin: const EdgeInsets.only(right: 3), color: i <= st.difficulty ? VColors.red : VColors.raised),
          const Spacer(),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final t in st.tags) _Tag(t)]),
        if (roll.modifiers.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('MODIFIERS', style: VText.m(10, color: VColors.gold)),
          for (final m in roll.modifiers)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.bolt, color: VColors.gold, size: 18),
                const SizedBox(width: 6),
                Expanded(child: RichText(text: TextSpan(children: [
                  TextSpan(text: '${m.title}  ', style: VText.b(14, weight: FontWeight.w700)),
                  TextSpan(text: m.description, style: VText.b(13, color: VColors.muted)),
                ]))),
              ]),
            ),
        ],
        const SizedBox(height: 14),
        Text('SQUAD', style: VText.m(10, color: VColors.red)),
        const SizedBox(height: 4),
        for (var i = 0; i < roll.squad.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              SizedBox(width: 62, child: Text('PLAYER ${i + 1}', style: VText.m(9))),
              Container(
                width: 40,
                height: 40,
                color: roll.squad[i].$1 == null ? VColors.raised : agentColor(roll.squad[i].$1!),
                child: roll.squad[i].$1 == null ? null : webImage(roll.squad[i].$1!.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(roll.squad[i].$1?.name.toUpperCase() ?? 'ANY AGENT', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: VText.d(17, weight: FontWeight.w800))),
              SizedBox(
                width: 100,
                height: 32,
                child: roll.squad[i].$2 == null
                    ? null
                    : webImage(roll.squad[i].$2!.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
              const SizedBox(width: 6),
              SizedBox(width: 70, child: Text(roll.squad[i].$2?.name.toUpperCase() ?? '', textAlign: TextAlign.right, style: VText.m(10, color: VColors.text))),
            ]),
          ),
      ]),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: ShapeDecoration(shape: cutShape(cut: 4, side: const BorderSide(color: VColors.lineHi))),
        child: Text(label.toUpperCase(), style: VText.m(9, color: VColors.text)),
      );
}

class _QuickResult extends StatelessWidget {
  const _QuickResult({required this.quick});
  final String quick;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final dd = DiscoverData.instance;
    final kind = quick.substring(0, quick.indexOf(':'));
    final value = quick.substring(quick.indexOf(':') + 1);
    if (kind == 'agent') {
      final a = dd.agent(value);
      if (a == null) return const SizedBox.shrink();
      return Panel(
        padding: EdgeInsets.zero,
        child: Row(children: [
          Container(width: 90, height: 90, color: agentColor(a), child: webImage(a.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.name.toUpperCase(), style: VText.d(28, weight: FontWeight.w900)),
            Text(a.role.toUpperCase(), style: VText.m(10)),
          ])),
        ]),
      );
    }
    if (kind == 'map') {
      final found = dd.maps.where((x) => x.id == value).toList();
      if (found.isEmpty) return const SizedBox.shrink();
      final m = found.first;
      return ClipPath(
        clipper: ShapeBorderClipper(shape: cutShape(cut: 12)),
        child: AspectRatio(
          aspectRatio: 2.4,
          child: Stack(fit: StackFit.expand, children: [
            webImage(m.splash, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: VColors.raised)),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [Color(0x00080B10), Color(0xCC080B10)]))),
            Positioned(left: 14, bottom: 10, child: Text(m.name.toUpperCase(), style: VText.d(30, weight: FontWeight.w900))),
          ]),
        ),
      );
    }
    final items = Map<String, String>.from(jsonDecode(value) as Map);
    return Panel(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('RANDOM LOADOUT', style: VText.d(18, weight: FontWeight.w900))),
          TextButton(
            onPressed: () async {
              final name = await askText(context, title: 'SAVE AS LOADOUT', hint: 'Random loadout');
              if (name == null || name.trim().isEmpty) return;
              final d = s.data;
              d.setRecords('loadouts', [...d.records('loadouts'), {'id': uid(), 'name': name.trim(), 'items': items}], 'Loadout created');
              if (context.mounted) toast(context, 'Saved to Collection → Loadouts');
            },
            child: const Text('SAVE'),
          ),
        ]),
        if (items.isEmpty) Muted(s.data.isRiotProfile ? 'No skins owned yet.' : 'Skins are still loading.'),
        for (final e in items.entries)
          InkWell(
            onTap: () => openSkin(context, e.value),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 70, child: Text(e.key.toUpperCase(), style: VText.m(9))),
                SizedBox(width: 80, height: 28, child: Art(s.catalog.item(e.value), height: 28)),
                const SizedBox(width: 8),
                Expanded(child: Text(s.catalog.item(e.value).name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w600))),
              ]),
            ),
          ),
      ]),
    );
  }
}

