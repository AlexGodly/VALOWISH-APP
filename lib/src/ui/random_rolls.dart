// 11.2: Strat Roulette's Agent, Map and Loadout tabs. Pick the pool, roll, and the
// picture spins through the pool before it lands on the pick.

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/discover_data.dart';
import '../engine/engine.dart' show fmt;
import 'discover_screen.dart' show agentColor;
import 'lineups_screen.dart' show openLineups;
import 'net_image.dart';
import 'playbook_screen.dart' show openPlan;
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';

final _rng = Random();

Future<Set<String>> _loadSet(String key) async {
  final p = await SharedPreferences.getInstance();
  return {...(p.getStringList(key) ?? const [])};
}

Future<void> _saveSet(String key, Set<String> v) async => (await SharedPreferences.getInstance()).setStringList(key, v.toList());

/// Spins through [images] for a moment, slowing down, and lands on [index].
class _Spinner extends StatefulWidget {
  const _Spinner({super.key, required this.images, required this.index, required this.spin, required this.height, this.fit = BoxFit.cover, this.color});
  final List<String> images;
  final int index;
  /// Changes on every roll (starts the spin).
  final int spin;
  final double height;
  final BoxFit fit;
  final Color? color;
  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  int _steps = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant _Spinner old) {
    super.didUpdateWidget(old);
    if (old.spin != widget.spin) _start();
  }

  void _start() {
    final n = widget.images.length;
    if (n == 0) return;
    // Enough steps to look like a spin, ending exactly on the pick.
    _steps = n * (n < 6 ? 4 : 2) + widget.index;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.images.length;
    if (n == 0) return SizedBox(height: widget.height);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_c.value);
        final i = (t * _steps).floor() % n;
        final done = _c.isCompleted;
        return SizedBox(
          height: widget.height,
          child: Stack(fit: StackFit.expand, children: [
            AnimatedOpacity(
              duration: const Duration(milliseconds: 120),
              opacity: done ? 1 : 0.85,
              child: webImage(widget.images[done ? widget.index : i], fit: widget.fit),
            ),
            if (!done) Container(color: (widget.color ?? VColors.bg).withValues(alpha: 0.15)),
          ]),
        );
      },
    );
  }
}

/// The big ROLL button.
Widget _rollButton(String label, VoidCallback? onTap) => SizedBox(
      height: 56,
      child: FilledButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.casino, size: 24),
        label: Text(label, style: VText.d(22, weight: FontWeight.w900)),
      ),
    );

// ---------------------------------------------------------------- agent

class RandomAgentTab extends StatefulWidget {
  const RandomAgentTab({super.key});
  @override
  State<RandomAgentTab> createState() => _RandomAgentTabState();
}

class _RandomAgentTabState extends State<RandomAgentTab> {
  static const _key = 'rand.agents.off';
  Set<String> off = {};
  bool ownedOnly = false;
  int players = 1;
  List<AgentInfo> picks = [];
  int spin = 0;

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureAgents();
    _loadSet(_key).then((v) {
      if (mounted) setState(() => off = v);
    });
  }

  List<AgentInfo> _pool(AppScope s) => [
        for (final a in DiscoverData.instance.agents)
          if (!off.contains(a.id) && (!ownedOnly || !s.data.isRiotProfile || s.data.owns(a.itemId))) a,
      ];

  void _toggle(Iterable<String> ids, bool on) {
    setState(() => on ? off.removeAll(ids) : off.addAll(ids));
    _saveSet(_key, off);
  }

  void _roll(AppScope s) {
    final pool = [..._pool(s)]..shuffle(_rng);
    if (pool.isEmpty) return toast(context, 'Pick at least one agent');
    setState(() {
      picks = pool.take(players.clamp(1, pool.length)).toList();
      spin++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final dd = DiscoverData.instance;
    final agents = [...dd.agents]..sort((a, b) => a.name.compareTo(b.name));
    const roles = ['Duelist', 'Initiator', 'Controller', 'Sentinel'];
    final pool = _pool(s);
    final all = dd.agents;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (picks.isNotEmpty) ...[
        if (picks.length == 1) _agentHero(picks.first, all) else _agentSquad(picks, all),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: picks.length == 1 ? 'Random agent: ${picks.first.name}' : [for (final (i, a) in picks.indexed) 'Player ${i + 1}: ${a.name}'].join('\n')));
            toast(context, 'Copied');
          },
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('COPY'),
        ),
        const SizedBox(height: 14),
      ],
      Row(children: [
        Text('PLAYERS', style: VText.m(10)),
        const SizedBox(width: 10),
        Expanded(
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [for (var i = 1; i <= 5; i++) ButtonSegment(value: i, label: Text('$i'))],
            selected: {players},
            onSelectionChanged: (v) => setState(() => players = v.first),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      _rollButton(picks.isEmpty ? 'ROLL AN AGENT' : 'ROLL AGAIN', dd.agents.isEmpty ? null : () => _roll(s)),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: Text('AGENT POOL · ${pool.length} of ${all.length}', style: VText.d(18, weight: FontWeight.w900))),
        TextButton(onPressed: () => _toggle(all.map((a) => a.id), true), child: const Text('ALL')),
        TextButton(onPressed: () => _toggle(all.map((a) => a.id), false), child: const Text('NONE')),
      ]),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final r in roles)
          Builder(builder: (context) {
            final ids = all.where((a) => a.role == r).map((a) => a.id).toList();
            final allOn = ids.isNotEmpty && ids.every((id) => !off.contains(id));
            final icon = all.where((a) => a.role == r).firstOrNull?.roleIcon ?? '';
            return FilterChip(
              avatar: icon.isEmpty ? null : SizedBox(width: 16, height: 16, child: webImage(icon)),
              label: Text('${r}s'),
              selected: allOn,
              showCheckmark: false,
              onSelected: (v) => _toggle(ids, v),
            );
          }),
        if (s.data.isRiotProfile)
          FilterChip(
            avatar: const Icon(Icons.lock_open, size: 16),
            label: const Text('Only agents I own'),
            selected: ownedOnly,
            showCheckmark: false,
            onSelected: (v) => setState(() => ownedOnly = v),
          ),
      ]),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, box) {
        final cols = max(4, (box.maxWidth / 86).floor());
        final w = (box.maxWidth - 6 * (cols - 1)) / cols;
        return Wrap(spacing: 6, runSpacing: 6, children: [
          for (final a in agents)
            Builder(builder: (context) {
              final inPool = !off.contains(a.id);
              final locked = ownedOnly && s.data.isRiotProfile && !s.data.owns(a.itemId);
              return SizedBox(
                width: w,
                child: Material(
                  color: inPool && !locked ? agentColor(a).withValues(alpha: 0.22) : VColors.panel2,
                  shape: cutShape(cut: 6, side: BorderSide(color: inPool && !locked ? agentColor(a) : VColors.line, width: inPool ? 1.4 : 1)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _toggle([a.id], !inPool),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Column(children: [
                        AspectRatio(
                          aspectRatio: 1,
                          child: Opacity(opacity: inPool && !locked ? 1 : 0.3, child: webImage(a.icon, fit: BoxFit.cover)),
                        ),
                        const SizedBox(height: 3),
                        Text(a.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8.5, color: inPool && !locked ? Colors.white : VColors.muted, spacing: 0.6)),
                      ]),
                    ),
                  ),
                ),
              );
            }),
        ]);
      }),
      const SizedBox(height: 8),
      const Muted('Tap agents to take them out of the pool or put them back. Your pool is kept on this device.', size: 11),
    ]);
  }

  Widget _agentHero(AgentInfo a, List<AgentInfo> all) {
    final c = agentColor(a);
    return ClipPath(
      clipper: ShapeBorderClipper(shape: cutShape(cut: 14)),
      child: Container(
        height: 300,
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.75), const Color(0xFF0D141B)])),
        child: Stack(children: [
          if (a.background.isNotEmpty) Positioned.fill(child: Opacity(opacity: 0.25, child: webImage(a.background, fit: BoxFit.cover))),
          Positioned(
            right: -10,
            top: 0,
            bottom: 0,
            width: 300,
            child: _Spinner(key: ValueKey('a$spin'), images: [for (final x in all) x.portrait.isEmpty ? x.icon : x.portrait], index: all.indexOf(a), spin: spin, height: 300, fit: BoxFit.contain, color: c),
          ),
          Positioned(
            left: 18,
            bottom: 18,
            right: 200,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('YOUR AGENT', style: VText.m(10, color: Colors.white70)),
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(a.name.toUpperCase(), style: VText.d(52, weight: FontWeight.w900))),
              Row(children: [
                if (a.roleIcon.isNotEmpty) SizedBox(width: 18, height: 18, child: webImage(a.roleIcon)),
                const SizedBox(width: 6),
                Text(a.role.toUpperCase(), style: VText.m(11, color: Colors.white)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _agentSquad(List<AgentInfo> picks, List<AgentInfo> all) => LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth - 6 * (picks.length - 1)) / picks.length;
        return Row(children: [
          for (final (i, a) in picks.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            SizedBox(
              width: w,
              child: ClipPath(
                clipper: ShapeBorderClipper(shape: cutShape(cut: 10)),
                child: Container(
                  height: 240,
                  decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [agentColor(a).withValues(alpha: 0.7), const Color(0xFF0D141B)])),
                  child: Stack(children: [
                    Positioned.fill(
                      child: _Spinner(key: ValueKey('s$spin-$i'), images: [for (final x in all) x.portrait.isEmpty ? x.icon : x.portrait], index: all.indexOf(a), spin: spin, height: 240, fit: BoxFit.cover, color: agentColor(a)),
                    ),
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 6,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('PLAYER ${i + 1}', style: VText.m(8, color: Colors.white70)),
                        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(a.name.toUpperCase(), style: VText.d(20, weight: FontWeight.w900))),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ],
        ]);
      });
}

// ---------------------------------------------------------------- map

/// The map's kind, from its game path: standard (with sites), Team Deathmatch, Skirmish, other.
String mapKind(MapInfo m) {
  final u = m.url.toLowerCase();
  if (u.contains('/hurm/')) return 'Team Deathmatch';
  if (u.contains('skirmish')) return 'Skirmish';
  if (u.contains('range') || u.contains('npe') || u.contains('tutorial')) return 'Practice';
  if (m.sites.isNotEmpty) return 'Standard';
  return 'Other';
}

class RandomMapTab extends StatefulWidget {
  const RandomMapTab({super.key});
  @override
  State<RandomMapTab> createState() => _RandomMapTabState();
}

class _RandomMapTabState extends State<RandomMapTab> {
  static const _key = 'rand.maps.off';
  Set<String> off = {};
  MapInfo? pick;
  int spin = 0;

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureMaps();
    _loadSet(_key).then((v) {
      if (mounted) {
        setState(() {
          off = v;
          // Practice maps start out of the pool.
          if (!v.contains('_init')) {
            off.addAll([for (final m in DiscoverData.instance.maps) if (mapKind(m) == 'Practice') m.id]);
            off.add('_init');
          }
        });
      }
    });
  }

  void _toggle(Iterable<String> ids, bool on) {
    setState(() => on ? off.removeAll(ids) : off.addAll(ids));
    _saveSet(_key, off);
  }

  @override
  Widget build(BuildContext context) {
    final maps = [...DiscoverData.instance.maps.where((m) => m.listImage.isNotEmpty || m.splash.isNotEmpty)];
    const kinds = ['Standard', 'Team Deathmatch', 'Skirmish', 'Other', 'Practice'];
    final pool = maps.where((m) => !off.contains(m.id)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (pick != null) ...[
        ClipPath(
          clipper: ShapeBorderClipper(shape: cutShape(cut: 14)),
          child: SizedBox(
            height: 240,
            child: Stack(fit: StackFit.expand, children: [
              Builder(builder: (context) {
                final reel = pool.contains(pick) ? pool : [...pool, pick!];
                return _Spinner(key: ValueKey('m$spin'), images: [for (final m in reel) m.splash.isNotEmpty ? m.splash : m.listImage], index: reel.indexOf(pick!), spin: spin, height: 240);
              }),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xEE0B1015), Color(0x000B1015)]))),
              Positioned(
                left: 18,
                bottom: 16,
                right: 18,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('YOUR MAP · ${mapKind(pick!).toUpperCase()}', style: VText.m(10, color: Colors.white70)),
                  Text(pick!.name.toUpperCase(), style: VText.d(48, weight: FontWeight.w900)),
                  if (pick!.sites.isNotEmpty) Text(pick!.sites, style: VText.b(12, color: VColors.text, weight: FontWeight.w700)),
                ]),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () => openLineups(context, map: pick!.id), icon: const Icon(Icons.my_location, size: 18), label: const Text('LINEUPS'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(onPressed: () => openPlan(context, map: pick!.id), icon: const Icon(Icons.draw_outlined, size: 18), label: const Text('PLAN A STRAT'))),
        ]),
        const SizedBox(height: 14),
      ],
      _rollButton(pick == null ? 'ROLL A MAP' : 'ROLL AGAIN', pool.isEmpty
          ? null
          : () => setState(() {
                pick = pool[_rng.nextInt(pool.length)];
                spin++;
              })),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: Text('MAP POOL · ${pool.length} of ${maps.length}', style: VText.d(18, weight: FontWeight.w900))),
        TextButton(onPressed: () => _toggle(maps.map((m) => m.id), true), child: const Text('ALL')),
        TextButton(onPressed: () => _toggle(maps.map((m) => m.id), false), child: const Text('NONE')),
      ]),
      for (final k in kinds)
        if (maps.any((m) => mapKind(m) == k)) ...[
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text(k.toUpperCase(), style: VText.m(10))),
            Builder(builder: (context) {
              final ids = maps.where((m) => mapKind(m) == k).map((m) => m.id).toList();
              final allOn = ids.every((id) => !off.contains(id));
              return TextButton(onPressed: () => _toggle(ids, !allOn), child: Text(allOn ? 'REMOVE ALL' : 'ADD ALL'));
            }),
          ]),
          LayoutBuilder(builder: (context, box) {
            final cols = max(2, (box.maxWidth / 180).floor());
            final w = (box.maxWidth - 6 * (cols - 1)) / cols;
            return Wrap(spacing: 6, runSpacing: 6, children: [
              for (final m in maps.where((m) => mapKind(m) == k))
                Builder(builder: (context) {
                  final inPool = !off.contains(m.id);
                  return SizedBox(
                    width: w,
                    height: 64,
                    child: Material(
                      shape: cutShape(cut: 6, side: BorderSide(color: inPool ? VColors.red : VColors.line, width: inPool ? 1.6 : 1)),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _toggle([m.id], !inPool),
                        child: Stack(fit: StackFit.expand, children: [
                          Opacity(opacity: inPool ? 1 : 0.25, child: webImage(m.listImage.isNotEmpty ? m.listImage : m.splash, fit: BoxFit.cover)),
                          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xCC0B1015), Color(0x000B1015)]))),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Align(alignment: Alignment.centerLeft, child: Text(m.name.toUpperCase(), style: VText.d(18, weight: FontWeight.w900, color: inPool ? Colors.white : VColors.muted))),
                          ),
                          if (inPool) const Positioned(right: 6, top: 6, child: Icon(Icons.check_circle, size: 16, color: VColors.red)),
                        ]),
                      ),
                    ),
                  );
                }),
            ]);
          }),
        ],
      const SizedBox(height: 8),
      const Muted('Maps from every mode. Tap a map to take it out of the pool or put it back. Your pool is kept on this device.', size: 11),
    ]);
  }
}

// ---------------------------------------------------------------- loadout

class RandomLoadoutTab extends StatefulWidget {
  const RandomLoadoutTab({super.key});
  @override
  State<RandomLoadoutTab> createState() => _RandomLoadoutTabState();
}

class _RandomLoadoutTabState extends State<RandomLoadoutTab> {
  String kind = 'buy';
  int budget = 3900;
  bool sidearm = true, shield = true;
  Set<String> types = {'Sidearm', 'SMG', 'Shotgun', 'Rifle', 'Sniper', 'Heavy'};
  ({WeaponStats? main, WeaponStats? side, int shield})? buy;
  Map<String, String> skins = {};
  bool ownedOnly = true;
  int spin = 0;

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureWeapons();
  }

  void _rollBuy() {
    final ws = DiscoverData.instance.weapons.where((w) => w.category != 'Melee').toList();
    var left = budget;
    final mains = ws.where((w) => w.category != 'Sidearm' && types.contains(w.category) && w.cost <= left).toList();
    final main = mains.isEmpty ? null : mains[_rng.nextInt(mains.length)];
    left -= main?.cost ?? 0;
    var sh = 0;
    if (shield) {
      final opts = [for (final c in const [1000, 400, 0]) if (c <= left) c];
      sh = opts.isEmpty ? 0 : opts[_rng.nextInt(opts.length)];
      left -= sh;
    }
    WeaponStats? side;
    if (sidearm && (main == null || _rng.nextBool() || types.length == 1)) {
      final sides = ws.where((w) => w.category == 'Sidearm' && types.contains('Sidearm') && w.cost <= left).toList();
      if (sides.isNotEmpty) side = sides[_rng.nextInt(sides.length)];
    }
    setState(() {
      buy = (main: main, side: side, shield: sh);
      spin++;
    });
  }

  void _rollSkins(AppScope s) {
    final d = s.data;
    final out = <String, String>{};
    for (final w in s.catalog.weapons) {
      var list = s.catalog.skinsOf(w).where((x) => !ownedOnly || !d.isRiotProfile || d.owns(x.id)).toList();
      if (list.isNotEmpty) out[w] = list[_rng.nextInt(list.length)].id;
    }
    setState(() {
      skins = out;
      spin++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.catalog.ensure('skins');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CutTabs(tabs: const [('buy', 'Buy for the round'), ('skins', 'Skins for every gun')], value: kind, onChanged: (v) => setState(() => kind = v)),
      const SizedBox(height: 12),
      if (kind == 'buy') ..._buyView() else ..._skinsView(s),
    ]);
  }

  List<Widget> _buyView() {
    final b = buy;
    Widget gunCard(String label, WeaponStats? w, {double h = 110}) => ClipPath(
          clipper: ShapeBorderClipper(shape: cutShape(cut: 10)),
          child: Container(
            height: h,
            color: VColors.panel2,
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(
                child: w == null
                    ? Center(child: Muted(label == 'GUN' ? 'Save your credits' : 'No sidearm', size: 13))
                    : _Spinner(
                        key: ValueKey('$label$spin'),
                        images: [for (final x in DiscoverData.instance.weapons.where((x) => x.category == w.category)) x.icon],
                        index: DiscoverData.instance.weapons.where((x) => x.category == w.category).toList().indexOf(w),
                        spin: spin,
                        height: h - 24,
                        fit: BoxFit.contain,
                        color: VColors.panel2,
                      ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 120,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: VText.m(9)),
                  Text((w?.name ?? '—').toUpperCase(), style: VText.d(22, weight: FontWeight.w900)),
                  if (w != null) Text('${fmt(w.cost)} credits', style: VText.b(12, color: VColors.gold, weight: FontWeight.w700)),
                ]),
              ),
            ]),
          ),
        );
    final total = (b?.main?.cost ?? 0) + (b?.side?.cost ?? 0) + (b?.shield ?? 0);
    return [
      if (b != null) ...[
        gunCard('GUN', b.main),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: gunCard('SIDEARM', b.side, h: 90)),
          const SizedBox(width: 6),
          Expanded(
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: cutShape(cut: 10)),
              child: Container(
                height: 90,
                color: VColors.panel2,
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Icon(b.shield == 0 ? Icons.shield_outlined : Icons.shield, size: 40, color: b.shield == 1000 ? VColors.gold : b.shield == 400 ? VColors.text : VColors.muted),
                  const SizedBox(width: 10),
                  Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('SHIELD', style: VText.m(9)),
                    Text(b.shield == 1000 ? 'HEAVY' : b.shield == 400 ? 'LIGHT' : 'NONE', style: VText.d(22, weight: FontWeight.w900)),
                    if (b.shield > 0) Text('${fmt(b.shield)} credits', style: VText.b(12, color: VColors.gold, weight: FontWeight.w700)),
                  ]),
                ]),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Text('TOTAL ${fmt(total)} OF ${fmt(budget)} CREDITS', style: VText.m(11, color: VColors.gold)),
        const SizedBox(height: 14),
      ],
      Text('CREDITS · ${fmt(budget)}', style: VText.m(10)),
      Slider(value: budget.toDouble(), min: 0, max: 9000, divisions: 90, label: fmt(budget), onChanged: (v) => setState(() => budget = (v / 100).round() * 100)),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (v, l) in const [(800, 'Pistol round'), (2400, 'Eco'), (3900, 'Full buy'), (9000, 'Anything')])
          ChoiceChip(label: Text(l), selected: budget == v, showCheckmark: false, onSelected: (_) => setState(() => budget = v)),
      ]),
      const SizedBox(height: 10),
      Text('GUN TYPES', style: VText.m(10)),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final t in const ['Sidearm', 'SMG', 'Shotgun', 'Rifle', 'Sniper', 'Heavy'])
          FilterChip(
            label: Text(t == 'Heavy' ? 'Machine guns' : '${t}s'),
            selected: types.contains(t),
            onSelected: (v) => setState(() => v ? types.add(t) : types.remove(t)),
          ),
      ]),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: sidearm, onChanged: (v) => setState(() => sidearm = v), title: const Text('Can buy a sidearm', style: TextStyle(fontWeight: FontWeight.w700))),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: shield, onChanged: (v) => setState(() => shield = v), title: const Text('Can buy shields', style: TextStyle(fontWeight: FontWeight.w700))),
      const SizedBox(height: 6),
      _rollButton(b == null ? 'ROLL A BUY' : 'ROLL AGAIN', DiscoverData.instance.weapons.isEmpty ? null : _rollBuy),
    ];
  }

  List<Widget> _skinsView(AppScope s) => [
        if (s.data.isRiotProfile)
          SwitchListTile(contentPadding: EdgeInsets.zero, value: ownedOnly, onChanged: (v) => setState(() => ownedOnly = v), title: const Text('Only skins I own', style: TextStyle(fontWeight: FontWeight.w700))),
        _rollButton(skins.isEmpty ? 'ROLL SKINS' : 'ROLL AGAIN', () => _rollSkins(s)),
        const SizedBox(height: 12),
        if (skins.isNotEmpty) ...[
          LayoutBuilder(builder: (context, box) {
            final cols = max(2, (box.maxWidth / 220).floor());
            final w = (box.maxWidth - 6 * (cols - 1)) / cols;
            return Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in skins.entries)
                Builder(builder: (context) {
                  final it = s.catalog.item(e.value);
                  return SizedBox(
                    width: w,
                    child: Material(
                      color: VColors.panel2,
                      shape: cutShape(cut: 8, side: BorderSide(color: Color(it.editionInfo?.color ?? 0xFF36414D).withValues(alpha: 0.7))),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => openSkin(context, it.id),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            SizedBox(height: 64, child: Center(child: webImage(it.icon, fit: BoxFit.contain))),
                            const SizedBox(height: 4),
                            Text(e.key.toUpperCase(), style: VText.m(8.5)),
                            Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w800)),
                          ]),
                        ),
                      ),
                    ),
                  );
                }),
            ]);
          }),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: [for (final e in skins.entries) '${e.key}: ${s.catalog.item(e.value).name}'].join('\n')));
              toast(context, 'Copied');
            },
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('COPY THE LIST'),
          ),
          const SizedBox(height: 4),
          Muted('${skins.length} guns rolled. Equip them in My Gear.', size: 11),
        ],
      ];
}
