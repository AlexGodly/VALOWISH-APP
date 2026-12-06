// Discover: weapons and their skins, agents, maps with callouts, bundles and
// accessories, plus Spotlight, Strat Roulette and VALORANT's patch notes.
// Two looks: Default (VALOWISH: rich rows and carousels) and Simple (ValoVault:
// big tiles and grids). The choice is saved on the device.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/discover_data.dart';
import '../data/patch_notes.dart';
import '../engine/engine.dart' show fmt;
import 'bundle_page.dart';
import 'cosmetics.dart';
import 'patch_notes_screen.dart';
import 'skin_page.dart';
import 'strat_roulette.dart';
import 'theme.dart';
import 'weapons_wishlist.dart' show WeaponWishlistPage;
import 'widgets.dart';

/// Default or Simple look, remembered on the device.
class DiscoverLook {
  static final ValueNotifier<bool> simple = ValueNotifier(false);
  static bool _loaded = false;
  static void load() {
    if (_loaded) return;
    _loaded = true;
    SharedPreferences.getInstance().then((p) => simple.value = p.getBool('valowish_discover_simple') ?? false);
  }

  static void set(bool v) {
    simple.value = v;
    SharedPreferences.getInstance().then((p) => p.setBool('valowish_discover_simple', v));
  }
}

const kRoleOrder = ['Duelist', 'Initiator', 'Controller', 'Sentinel'];
const kWeaponGroups = ['Sidearm', 'SMG', 'Shotgun', 'Rifle', 'Sniper', 'Heavy', 'Melee'];
const kWeaponGroupNames = {
  'Sidearm': 'Sidearms', 'SMG': 'SMGs', 'Shotgun': 'Shotguns', 'Rifle': 'Rifles', 'Sniper': 'Snipers', 'Heavy': 'Heavy', 'Melee': 'Melee',
};

Color agentColor(AgentInfo a, [int i = 0]) => a.colors.isEmpty ? VColors.raised : Color(a.colors[i.clamp(0, a.colors.length - 1)]);

void _push(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

/// The Discover tab.
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});
  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  final _q = TextEditingController();
  String q = '';

  @override
  void initState() {
    super.initState();
    DiscoverLook.load();
    final dd = DiscoverData.instance;
    dd.ensureAgents();
    dd.ensureMaps();
    dd.ensureWeapons();
    PatchNotes.instance.load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    for (final k in const ['skins', 'bundles']) {
      s.catalog.ensure(k);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([DiscoverData.instance, DiscoverLook.simple, PatchNotes.instance]),
      builder: (context, _) {
        final simple = DiscoverLook.simple.value;
        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
          ScreenTitle('Discover', eyebrow: 'the game, all of it', trailing: SegmentedButton<bool>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [ButtonSegment(value: false, label: Text('DEFAULT')), ButtonSegment(value: true, label: Text('SIMPLE'))],
            selected: {simple},
            onSelectionChanged: (v) => DiscoverLook.set(v.first),
          )),
          TextField(
            controller: _q,
            onChanged: (v) => setState(() => q = v),
            decoration: InputDecoration(
              hintText: 'Search agents, maps, skins, bundles',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: q.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() {
                    _q.clear();
                    q = '';
                  })),
            ),
          ),
          const SizedBox(height: 14),
          if (q.trim().length >= 2) _SearchResults(query: q.trim()) else if (simple) const _SimpleHome() else const _DefaultHome(),
        ]);
      },
    );
  }
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({required this.query});
  final String query;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final dd = DiscoverData.instance;
    final ql = query.toLowerCase();
    bool hit(String x) => x.toLowerCase().contains(ql);
    final agents = dd.agents.where((a) => hit(a.name) || hit(a.role)).toList();
    final maps = dd.maps.where((m) => hit(m.name)).toList();
    final weapons = dd.weapons.where((w) => hit(w.name)).toList();
    final skins = s.catalog.kind('skins').where((x) => !x.isDefault && hit(x.name)).take(40).toList();
    final bundles = s.catalog.kind('bundles').where((x) => hit(x.name)).take(20).toList();
    if (agents.isEmpty && maps.isEmpty && weapons.isEmpty && skins.isEmpty && bundles.isEmpty) {
      return const Padding(padding: EdgeInsets.all(24), child: Center(child: Muted('Nothing matches that.')));
    }
    Widget head(String t, int n) => Padding(padding: const EdgeInsets.only(top: 10, bottom: 6), child: Eyebrow('$t · $n'));
    Widget row(Widget lead, String title, String sub, VoidCallback onTap) => InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              SizedBox(width: 72, height: 40, child: lead),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w700)),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(10)),
              ])),
              const Icon(Icons.chevron_right, color: VColors.muted),
            ]),
          ),
        );
    Widget img(String url) => url.isEmpty ? const SizedBox.shrink() : Image.network(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (agents.isNotEmpty) ...[head('agents', agents.length), for (final a in agents) row(img(a.icon), a.name, a.role.toUpperCase(), () => _push(context, AgentPage(agent: a)))],
      if (maps.isNotEmpty) ...[head('maps', maps.length), for (final m in maps) row(img(m.listImage), m.name, '${m.callouts.length} CALLOUTS', () => _push(context, MapPage(map: m)))],
      if (weapons.isNotEmpty) ...[
        head('weapons', weapons.length),
        for (final w in weapons) row(img(w.icon), w.name, (kWeaponGroupNames[w.category] ?? w.category).toUpperCase(), () => _push(context, WeaponPage(weapon: w))),
      ],
      if (skins.isNotEmpty) ...[head('skins', skins.length), for (final x in skins) row(Art(x, height: 40), x.name, '${x.weapon} · ${x.tierName}'.toUpperCase(), () => openSkin(context, x.id))],
      if (bundles.isNotEmpty) ...[head('bundles', bundles.length), for (final b in bundles) row(img(b.icon), b.name, 'BUNDLE', () => _push(context, BundlePage(id: b.id)))],
    ]);
  }
}

// ---------------------------------------------------------------- homes

/// Simple (ValoVault): one wide Weapons & Skins tile, a 2 × 2 grid, then Spotlight.
class _SimpleHome extends StatelessWidget {
  const _SimpleHome();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final dd = DiscoverData.instance;
    final vandal = dd.weapon('Vandal');
    final agent = dd.agentOfTheDay();
    final map = dd.maps.isEmpty ? null : dd.maps.first;
    final bundle = s.catalog.kind('bundles').isEmpty ? null : s.catalog.kind('bundles').first;
    final card = s.catalog.kind('playercards').isEmpty ? null : s.catalog.kind('playercards').first;
    s.catalog.ensure('playercards');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Tile(title: 'Weapons & Skins', sub: '${dd.weapons.length} weapons', image: vandal?.icon ?? '', height: 150, fit: BoxFit.contain,
          onTap: () => _push(context, const WeaponsPage())),
      const SizedBox(height: 10),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.15,
        children: [
          _Tile(title: 'Agents', sub: '${dd.agents.length} agents', image: agent?.portrait ?? '', color: agent == null ? null : agentColor(agent),
              onTap: () => _push(context, const AgentsPage())),
          _Tile(title: 'Maps', sub: '${dd.maps.length} maps', image: map?.splash ?? '', fit: BoxFit.cover, onTap: () => _push(context, const MapsPage())),
          _Tile(title: 'Bundles', sub: '${s.catalog.kind('bundles').length} bundles', image: bundle?.icon ?? '', fit: BoxFit.cover,
              onTap: () => _push(context, const BundlesPage())),
          _Tile(title: 'Accessories', sub: 'cards, buddies, sprays…', image: card?.hero.isNotEmpty == true ? card!.hero : card?.icon ?? '', fit: BoxFit.cover,
              onTap: () => _push(context, const AccessoriesPage())),
        ],
      ),
      const SizedBox(height: 18),
      const SpotlightCard(),
      const SizedBox(height: 14),
      const _ExtrasRow(),
    ]);
  }
}

/// Default (VALOWISH): Spotlight first, then a carousel for each part of the game.
class _DefaultHome extends StatelessWidget {
  const _DefaultHome();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final dd = DiscoverData.instance;
    final bundles = s.catalog.kind('bundles').take(12).toList();
    Widget section(String title, String count, VoidCallback all, Widget child) => Padding(
          padding: const EdgeInsets.only(top: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(title, style: VText.d(22, weight: FontWeight.w900))),
              TextButton(onPressed: all, child: Text('ALL $count')),
            ]),
            const SizedBox(height: 6),
            child,
          ]),
        );
    Widget strip(int n, double h, Widget Function(int) b) => SizedBox(
          height: h,
          child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: n, separatorBuilder: (_, __) => const SizedBox(width: 10), itemBuilder: (c, i) => b(i)),
        );
    final weaponsByGroup = [for (final g in kWeaponGroups) ...dd.weapons.where((w) => w.category == g)];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SpotlightCard(),
      const SizedBox(height: 14),
      const _ExtrasRow(),
      section('WEAPONS & SKINS', '${dd.weapons.length}', () => _push(context, const WeaponsPage()), strip(weaponsByGroup.length, 96, (i) {
        final w = weaponsByGroup[i];
        return SizedBox(width: 150, child: Panel(
          padding: EdgeInsets.zero,
          child: InkWell(
            onTap: () => _push(context, WeaponPage(weapon: w)),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Center(child: Image.network(w.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
                Row(children: [
                  Expanded(child: Text(w.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(15, weight: FontWeight.w800))),
                  if (w.cost > 0) Text(fmt(w.cost), style: VText.m(10, color: VColors.gold)),
                ]),
              ]),
            ),
          ),
        ));
      })),
      section('AGENTS', '${dd.agents.length}', () => _push(context, const AgentsPage()), strip(dd.agents.length, 170, (i) => SizedBox(width: 120, child: AgentCard(agent: dd.agents[i])))),
      section('MAPS', '${dd.maps.length}', () => _push(context, const MapsPage()), strip(dd.maps.length, 110, (i) => SizedBox(width: 200, child: MapCard(map: dd.maps[i])))),
      section('BUNDLES', '${s.catalog.kind('bundles').length}', () => _push(context, const BundlesPage()),
          strip(bundles.length, 120, (i) => SizedBox(width: 210, child: BundleCard(bundle: bundles[i])))),
      section('ACCESSORIES', '', () => _push(context, const AccessoriesPage()), Wrap(spacing: 8, runSpacing: 8, children: [
        for (final k in AccessoriesPage.kinds)
          ActionChip(avatar: Icon(k.$3, size: 16), label: Text(k.$2), onPressed: () => _push(context, AccessoriesPage(start: k.$1))),
      ])),
    ]);
  }
}

class _ExtrasRow extends StatelessWidget {
  const _ExtrasRow();
  @override
  Widget build(BuildContext context) {
    final latest = PatchNotes.instance.notes.isEmpty ? null : PatchNotes.instance.notes.first;
    Widget card(IconData icon, String title, String sub, Color color, VoidCallback onTap) => Expanded(
          child: Panel(
            padding: EdgeInsets.zero,
            accent: color,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Icon(icon, color: color, size: 28),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(16, weight: FontWeight.w800)),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(10)),
                  ])),
                ]),
              ),
            ),
          ),
        );
    return Row(children: [
      card(Icons.casino_outlined, 'STRAT ROULETTE', 'roll a strategy', VColors.red, () => _push(context, const StratRoulettePage())),
      const SizedBox(width: 10),
      card(Icons.article_outlined, 'PATCH NOTES', latest == null ? 'VALORANT updates' : 'latest ${latest.version}', VColors.gold,
          () => _push(context, const PatchNotesPage())),
    ]);
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.title, required this.sub, required this.image, required this.onTap, this.height, this.fit = BoxFit.contain, this.color});
  final String title, sub, image;
  final VoidCallback onTap;
  final double? height;
  final BoxFit fit;
  final Color? color;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: Material(
          color: Colors.transparent,
          shape: cutShape(cut: 12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Ink(
              decoration: ShapeDecoration(
                shape: cutShape(cut: 12, side: const BorderSide(color: VColors.line)),
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [Color.alphaBlend((color ?? VColors.red).withValues(alpha: 0.25), VColors.panel), VColors.panel2]),
              ),
              child: Stack(fit: StackFit.expand, children: [
                if (image.isNotEmpty)
                  Padding(
                    padding: fit == BoxFit.cover ? EdgeInsets.zero : const EdgeInsets.fromLTRB(16, 10, 16, 36),
                    child: Opacity(opacity: fit == BoxFit.cover ? 0.55 : 1, child: Image.network(image, fit: fit, alignment: Alignment.topCenter,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                  ),
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                    colors: [Color(0x00080B10), Color(0xCC080B10)]))),
                Positioned(
                  left: 12, right: 12, bottom: 10,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(title.toUpperCase(), style: VText.d(20, weight: FontWeight.w900)),
                    Text(sub.toUpperCase(), style: VText.m(10, color: VColors.text)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}

// ---------------------------------------------------------------- Spotlight

const _roleTips = {
  'Duelist': 'Take the first fight with your utility, not instead of it. Entry together with a teammate one step behind you.',
  'Initiator': 'Use your info before your team moves, then call out what you saw. Your utility opens the site for everyone.',
  'Controller': 'Smoke the angles that cover the entry, not the site itself. Keep one smoke for the post-plant.',
  'Sentinel': 'Your setup is information. Place it where attackers must walk, then play away from it.',
};

/// Agent of the day: the same agent for everyone, changing at 00:00 UTC.
class SpotlightCard extends StatelessWidget {
  const SpotlightCard({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final a = DiscoverData.instance.agentOfTheDay();
    if (a == null) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
    final skins = s.catalog.kind('skins').where((x) => !x.isDefault && x.tierName.isNotEmpty).toList();
    final now = DateTime.now().toUtc();
    final day = DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 86400000;
    final skin = skins.isEmpty ? null : skins[(day * 40503) % skins.length];
    final owned = s.data.isRiotProfile && s.data.owns(a.itemId);
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _push(context, AgentPage(agent: a)),
        child: Ink(
          decoration: ShapeDecoration(
            shape: cutShape(cut: 16, side: BorderSide(color: agentColor(a).withValues(alpha: 0.6))),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [
              Color.alphaBlend(agentColor(a).withValues(alpha: 0.55), VColors.panel),
              Color.alphaBlend(agentColor(a, 2).withValues(alpha: 0.25), VColors.panel2),
            ]),
          ),
          child: SizedBox(
            height: 250,
            child: Stack(children: [
              if (a.background.isNotEmpty)
                Positioned.fill(child: Opacity(opacity: 0.18, child: Image.network(a.background, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
              Positioned(right: -30, top: 0, bottom: 0, width: 260,
                  child: Image.network(a.portrait, fit: BoxFit.cover, alignment: Alignment.topCenter, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
              Positioned(
                left: 16, top: 14, bottom: 14, right: 150,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('SPOTLIGHT · AGENT OF THE DAY', style: VText.m(10, color: VColors.text)),
                  const SizedBox(height: 4),
                  Text(a.name.toUpperCase(), style: VText.d(38, weight: FontWeight.w900, height: 0.95)),
                  Row(children: [
                    if (a.roleIcon.isNotEmpty) Image.network(a.roleIcon, width: 14, height: 14, color: VColors.text, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                    const SizedBox(width: 6),
                    Text(a.role.toUpperCase(), style: VText.m(11, color: VColors.text)),
                    if (owned) ...[const SizedBox(width: 8), const TagChip('Owned', color: VColors.green)],
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    for (final ab in a.abilities.where((x) => x.icon.isNotEmpty).take(4))
                      Padding(padding: const EdgeInsets.only(right: 8), child: Tooltip(message: ab.name,
                          child: Image.network(ab.icon, width: 26, height: 26, errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
                  ]),
                  const SizedBox(height: 8),
                  Expanded(child: Text('TIP: ${_roleTips[a.role] ?? 'Learn one lineup or setup for each map you play most.'}',
                      overflow: TextOverflow.fade, style: VText.b(12, color: VColors.text))),
                  if (skin != null)
                    InkWell(
                      onTap: () => openSkin(context, skin.id),
                      child: Row(children: [
                        Text('SKIN OF THE DAY ', style: VText.m(9, color: VColors.gold)),
                        Flexible(child: Text(skin.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700))),
                      ]),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- weapons

class WeaponsPage extends StatelessWidget {
  const WeaponsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([DiscoverData.instance, DiscoverLook.simple]),
      builder: (context, _) {
        final dd = DiscoverData.instance;
        final simple = DiscoverLook.simple.value;
        return Scaffold(
          appBar: AppBar(title: Text('WEAPONS · ${dd.weapons.length}')),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            for (final g in kWeaponGroups)
              if (dd.weapons.any((w) => w.category == g)) ...[
                Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Eyebrow(kWeaponGroupNames[g] ?? g)),
                for (final w in dd.weapons.where((w) => w.category == g))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Panel(
                      padding: EdgeInsets.zero,
                      child: InkWell(
                        onTap: () => _push(context, WeaponPage(weapon: w)),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          child: Row(children: [
                            SizedBox(width: simple ? 130 : 110, height: 46,
                                child: Image.network(w.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                            const SizedBox(width: 14),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(w.name.toUpperCase(), style: VText.d(20, weight: FontWeight.w900)),
                              Text('${s.catalog.skinsOf(w.name).length} SKINS', style: VText.m(10)),
                              if (!simple && w.fireRate > 0)
                                Text('${w.fireRate.toStringAsFixed(w.fireRate % 1 == 0 ? 0 : 2)}/s · ${w.magazine} rounds', style: VText.m(10)),
                            ])),
                            if (w.cost > 0) Text(fmt(w.cost), style: VText.d(18, color: VColors.gold)),
                            const Icon(Icons.chevron_right, color: VColors.muted),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ],
          ]),
        );
      },
    );
  }
}

class WeaponPage extends StatelessWidget {
  const WeaponPage({super.key, required this.weapon});
  final WeaponStats weapon;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final w = weapon;
    final skins = s.catalog.skinsOf(w.name);
    Widget stat(String k, String v) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(v, style: VText.d(22, weight: FontWeight.w900)),
          Text(k.toUpperCase(), style: VText.m(9)),
        ]));
    return Scaffold(
      appBar: AppBar(title: Text(w.name.toUpperCase())),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
        SizedBox(height: 120, child: Image.network(w.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
        const SizedBox(height: 8),
        Panel(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              stat('Cost', w.cost > 0 ? fmt(w.cost) : 'Free'),
              stat('Fire rate', w.fireRate > 0 ? '${w.fireRate.toStringAsFixed(w.fireRate % 1 == 0 ? 0 : 2)}/s' : '—'),
              stat('Magazine', w.magazine > 0 ? '${w.magazine}' : '—'),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              stat('Reload', w.reload > 0 ? '${w.reload.toStringAsFixed(2)}s' : '—'),
              stat('Equip', w.equip > 0 ? '${w.equip.toStringAsFixed(2)}s' : '—'),
              stat('Wall pen.', w.penetration.isEmpty ? '—' : w.penetration),
            ]),
            if (w.ranges.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('DAMAGE BY RANGE', style: VText.m(10, color: VColors.red)),
              const SizedBox(height: 6),
              Table(
                columnWidths: const {0: FlexColumnWidth(1.4)},
                children: [
                  TableRow(children: [for (final h in ['RANGE', 'HEAD', 'BODY', 'LEGS']) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(h, style: VText.m(9)))]),
                  for (final r in w.ranges)
                    TableRow(children: [
                      Text('${r.from.round()}–${r.to.round()} m', style: VText.b(13)),
                      Text(r.head.round().toString(), style: VText.d(16, color: VColors.red)),
                      Text(r.body.round().toString(), style: VText.d(16)),
                      Text(r.leg.round().toString(), style: VText.d(16, color: VColors.muted)),
                    ]),
                ],
              ),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => _push(context, WeaponWishlistPage(weapon: w.name)),
          icon: const Icon(Icons.grid_view),
          label: Text('${skins.length} ${w.name.toUpperCase()} SKINS'),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: skins.length.clamp(0, 12),
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (c, i) => SizedBox(width: 170, child: CosmeticCard(item: skins[i], onTap: () => openSkin(context, skins[i].id))),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- agents

class AgentCard extends StatelessWidget {
  const AgentCard({super.key, required this.agent});
  final AgentInfo agent;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final owned = s.data.isRiotProfile && s.data.owns(agent.itemId);
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _push(context, AgentPage(agent: agent)),
        child: Ink(
          decoration: ShapeDecoration(
            shape: cutShape(cut: 10),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [agentColor(agent), agentColor(agent, 3)]),
          ),
          child: Stack(fit: StackFit.expand, children: [
            Image.network(agent.portrait, fit: BoxFit.cover, alignment: Alignment.topCenter, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [Color(0x00080B10), Color(0x00080B10), Color(0xDD080B10)]))),
            Positioned(
              left: 8, right: 8, bottom: 6,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(agent.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(16, weight: FontWeight.w900)),
                Text(agent.role.toUpperCase(), style: VText.m(8, color: VColors.text)),
              ]),
            ),
            if (owned) const Positioned(right: 6, top: 6, child: Icon(Icons.check_circle, size: 16, color: VColors.green)),
          ]),
        ),
      ),
    );
  }
}

class AgentsPage extends StatefulWidget {
  const AgentsPage({super.key});
  @override
  State<AgentsPage> createState() => _AgentsPageState();
}

class _AgentsPageState extends State<AgentsPage> {
  String role = '';
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([DiscoverData.instance, DiscoverLook.simple]),
        builder: (context, _) {
          final dd = DiscoverData.instance;
          final simple = DiscoverLook.simple.value;
          final list = dd.agents.where((a) => role.isEmpty || a.role == role).toList();
          final w = MediaQuery.sizeOf(context).width;
          return Scaffold(
            appBar: AppBar(title: Text('AGENTS · ${dd.agents.length}')),
            body: CustomScrollView(slivers: [
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 46,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), children: [
                    for (final r in ['', ...kRoleOrder])
                      Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(
                        label: Text(r.isEmpty ? 'ALL' : r.toUpperCase()),
                        selected: role == r,
                        onSelected: (_) => setState(() => role = r),
                      )),
                  ]),
                ),
              ),
              if (simple)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
                  sliver: SliverGrid.count(
                    crossAxisCount: w >= 900 ? 6 : w >= 600 ? 4 : 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 0.72,
                    children: [for (final a in list) AgentCard(agent: a)],
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
                  sliver: SliverList.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (c, i) {
                      final a = list[i];
                      return Panel(
                        padding: EdgeInsets.zero,
                        child: InkWell(
                          onTap: () => _push(context, AgentPage(agent: a)),
                          child: Row(children: [
                            Container(width: 76, height: 76, color: agentColor(a), child: Image.network(a.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                            const SizedBox(width: 12),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(a.name.toUpperCase(), style: VText.d(20, weight: FontWeight.w900)),
                              Text(a.role.toUpperCase(), style: VText.m(10)),
                              const SizedBox(height: 4),
                              Row(children: [
                                for (final ab in a.abilities.where((x) => x.icon.isNotEmpty).take(4))
                                  Padding(padding: const EdgeInsets.only(right: 6),
                                      child: Image.network(ab.icon, width: 20, height: 20, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                              ]),
                            ])),
                            if (AppScope.of(context).data.isRiotProfile && AppScope.of(context).data.owns(a.itemId))
                              const Padding(padding: EdgeInsets.only(right: 12), child: TagChip('Owned', color: VColors.green)),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
            ]),
          );
        },
      );
}

class AgentPage extends StatelessWidget {
  const AgentPage({super.key, required this.agent});
  final AgentInfo agent;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final a = agent;
    final riot = s.data.isRiotProfile;
    final owned = riot && s.data.owns(a.itemId);
    return Scaffold(
      appBar: AppBar(title: Text(a.name.toUpperCase())),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: [
        Container(
          height: 300,
          decoration: ShapeDecoration(shape: cutShape(cut: 16), gradient: LinearGradient(colors: [agentColor(a), agentColor(a, 3)])),
          child: Stack(fit: StackFit.expand, children: [
            if (a.background.isNotEmpty) Opacity(opacity: 0.25, child: Image.network(a.background, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
            Image.network(a.portrait, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          if (a.roleIcon.isNotEmpty) Image.network(a.roleIcon, width: 18, height: 18, color: VColors.text, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          const SizedBox(width: 6),
          Text(a.role.toUpperCase(), style: VText.m(12, color: VColors.text)),
          const Spacer(),
          if (riot) TagChip(owned ? 'Owned' : 'Not unlocked', color: owned ? VColors.green : VColors.muted),
        ]),
        const SizedBox(height: 8),
        Text(a.description, style: VText.b(14, color: const Color(0xFFC4CCD2))),
        const SizedBox(height: 16),
        Eyebrow('abilities'),
        const SizedBox(height: 6),
        for (final ab in a.abilities)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Panel(
              padding: const EdgeInsets.all(12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 40, height: 40, child: ab.icon.isEmpty ? const SizedBox.shrink() : Image.network(ab.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(ab.name.toUpperCase(), style: VText.d(17, weight: FontWeight.w800))),
                    TagChip(ab.key, color: ab.slot == 'Ultimate' ? VColors.gold : VColors.red),
                  ]),
                  const SizedBox(height: 4),
                  Text(ab.description, style: VText.b(13, color: const Color(0xFFC4CCD2))),
                ])),
              ]),
            ),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- maps

class MapCard extends StatelessWidget {
  const MapCard({super.key, required this.map});
  final MapInfo map;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        shape: cutShape(cut: 10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _push(context, MapPage(map: map)),
          child: Stack(fit: StackFit.expand, children: [
            Image.network(map.splash, fit: BoxFit.cover, cacheWidth: 900, errorBuilder: (_, __, ___) => const ColoredBox(color: VColors.raised)),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [Color(0x00080B10), Color(0xCC080B10)]))),
            Positioned(left: 12, bottom: 8, right: 12, child: Row(children: [
              Expanded(child: Text(map.name.toUpperCase(), style: VText.d(22, weight: FontWeight.w900))),
              Text('${map.callouts.length} CALLOUTS', style: VText.m(9, color: VColors.text)),
            ])),
          ]),
        ),
      );
}

class MapsPage extends StatelessWidget {
  const MapsPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([DiscoverData.instance, DiscoverLook.simple]),
        builder: (context, _) {
          final dd = DiscoverData.instance;
          final simple = DiscoverLook.simple.value;
          final w = MediaQuery.sizeOf(context).width;
          return Scaffold(
            appBar: AppBar(title: Text('MAPS · ${dd.maps.length}')),
            body: GridView.count(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
              crossAxisCount: simple ? (w >= 900 ? 2 : 1) : (w >= 900 ? 3 : 2),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: simple ? 2.4 : 1.5,
              children: [for (final m in dd.maps) MapCard(map: m)],
            ),
          );
        },
      );
}

class MapPage extends StatefulWidget {
  const MapPage({super.key, required this.map});
  final MapInfo map;
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  Callout? picked;
  @override
  Widget build(BuildContext context) {
    final m = widget.map;
    final areas = <String, List<Callout>>{};
    for (final c in m.callouts) {
      areas.putIfAbsent(c.areaLabel, () => []).add(c);
    }
    const order = ['A Site', 'B Site', 'C Site', 'Mid', 'Attacker Side', 'Defender Side'];
    final keys = areas.keys.toList()..sort((a, b) => (order.contains(a) ? order.indexOf(a) : 99).compareTo(order.contains(b) ? order.indexOf(b) : 99));
    return Scaffold(
      appBar: AppBar(title: Text(m.name.toUpperCase())),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: [
        ClipPath(
          clipper: ShapeBorderClipper(shape: cutShape(cut: 14)),
          child: AspectRatio(aspectRatio: 16 / 9, child: Image.network(m.splash, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: VColors.raised))),
        ),
        if (m.coordinates.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(m.coordinates, style: VText.m(10))),
        if (m.sites.isNotEmpty) Text(m.sites.toUpperCase(), style: VText.m(10, color: VColors.text)),
        const SizedBox(height: 14),
        Eyebrow('${m.callouts.length} callouts'),
        const SizedBox(height: 8),
        // The minimap with a dot per callout; tap a dot or a chip to label it.
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: AspectRatio(
              aspectRatio: 1,
              child: LayoutBuilder(builder: (context, box) {
                final size = box.maxWidth;
                return Stack(clipBehavior: Clip.none, children: [
                  Positioned.fill(child: Image.network(m.minimap, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                  for (final c in m.callouts)
                    Positioned(
                      left: c.x * size - 9,
                      top: c.y * size - 9,
                      child: GestureDetector(
                        onTap: () => setState(() => picked = picked == c ? null : c),
                        child: Container(
                          width: 18,
                          height: 18,
                          alignment: Alignment.center,
                          child: Container(
                            width: picked == c ? 14 : 9,
                            height: picked == c ? 14 : 9,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: picked == c ? VColors.red : VColors.gold,
                                border: Border.all(color: VColors.bg, width: 1.5)),
                          ),
                        ),
                      ),
                    ),
                  if (picked != null)
                    Positioned(
                      left: (picked!.x * size - 70).clamp(0, size - 140),
                      top: (picked!.y * size - 38).clamp(0, size - 28),
                      width: 140,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        color: const Color(0xEE080B10),
                        child: Text(picked!.label, textAlign: TextAlign.center, maxLines: 2, style: VText.b(12, weight: FontWeight.w700)),
                      ),
                    ),
                ]);
              }),
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final k in keys) ...[
          Padding(padding: const EdgeInsets.only(top: 8, bottom: 6), child: Text(k.toUpperCase(), style: VText.m(10, color: VColors.red))),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in areas[k]!)
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(c.region),
                selected: picked == c,
                onSelected: (_) => setState(() => picked = picked == c ? null : c),
              ),
          ]),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------- bundles

class BundleCard extends StatelessWidget {
  const BundleCard({super.key, required this.bundle, this.tall = false});
  final Item bundle;
  final bool tall;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final price = priceLabel(s.data, bundle);
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _push(context, BundlePage(id: bundle.id)),
        child: Stack(fit: StackFit.expand, children: [
          Image.network(bundle.icon, fit: BoxFit.cover, cacheWidth: 900, errorBuilder: (_, __, ___) => const ColoredBox(color: VColors.raised)),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color(0x00080B10), Color(0xDD080B10)]))),
          Positioned(left: 10, right: 10, bottom: 8, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: Text(bundle.name.toUpperCase(), maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(tall ? 22 : 16, weight: FontWeight.w900))),
            if (price.isNotEmpty) Text(price, style: VText.d(tall ? 16 : 13, color: VColors.gold)),
          ])),
        ]),
      ),
    );
  }
}

class BundlesPage extends StatefulWidget {
  const BundlesPage({super.key});
  @override
  State<BundlesPage> createState() => _BundlesPageState();
}

class _BundlesPageState extends State<BundlesPage> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.catalog.ensure('bundles');
    return ValueListenableBuilder<bool>(
      valueListenable: DiscoverLook.simple,
      builder: (context, simple, _) {
        final all = s.catalog.kind('bundles');
        final list = all.where((b) => q.isEmpty || b.name.toLowerCase().contains(q.toLowerCase())).toList();
        final w = MediaQuery.sizeOf(context).width;
        return Scaffold(
          appBar: AppBar(title: Text('BUNDLES · ${all.length}')),
          body: CustomScrollView(slivers: [
            SliverToBoxAdapter(child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(hintText: 'Search bundles', prefixIcon: Icon(Icons.search))),
            )),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
              sliver: SliverGrid.count(
                crossAxisCount: simple ? (w >= 900 ? 2 : 1) : (w >= 900 ? 4 : 2),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: simple ? 2.0 : 1.4,
                children: [for (final b in list) BundleCard(bundle: b, tall: simple)],
              ),
            ),
          ]),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- accessories

class AccessoriesPage extends StatefulWidget {
  const AccessoriesPage({super.key, this.start = 'playercards'});
  final String start;
  static const kinds = [
    ('playercards', 'PLAYER CARDS', Icons.badge_outlined),
    ('buddies', 'GUN BUDDIES', Icons.key_outlined),
    ('sprays', 'SPRAYS', Icons.format_paint_outlined),
    ('playertitles', 'TITLES', Icons.title),
    ('flex', 'FLEX', Icons.sports_martial_arts_outlined),
  ];
  @override
  State<AccessoriesPage> createState() => _AccessoriesPageState();
}

class _AccessoriesPageState extends State<AccessoriesPage> {
  late String kind = widget.start;
  String q = '';
  BrowserPrefs prefs = BrowserPrefs(columns: 3);

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.catalog.ensure(kind);
    return Live(builder: (context, s) {
      final all = s.catalog.kind(kind);
      final items = applyBrowser(all, prefs, s.data, query: q);
      return Scaffold(
        appBar: AppBar(title: const Text('ACCESSORIES')),
        body: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: 46,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), children: [
                for (final k in AccessoriesPage.kinds)
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(
                    avatar: Icon(k.$3, size: 16, color: kind == k.$1 ? VColors.gold : VColors.muted),
                    label: Text('${k.$2}${s.catalog.has(k.$1) ? ' · ${s.catalog.kind(k.$1).length}' : ''}'),
                    selected: kind == k.$1,
                    onSelected: (_) => setState(() => kind = k.$1),
                  )),
              ]),
            ),
          ),
          SliverToBoxAdapter(child: BrowserBar(
            prefs: prefs,
            onChanged: () => setState(() {}),
            count: items.length,
            hint: 'Search',
            skinsOnly: false,
            noun: 'item',
            nouns: 'items',
            onSearch: (v) => setState(() => q = v),
            weapons: const [],
          )),
          if (!s.catalog.has(kind))
            const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
          else if (kind == 'playertitles')
            SliverList.builder(itemCount: items.length, itemBuilder: (c, i) => CosmeticRow(item: items[i], onTap: () => openSkin(context, items[i].id)))
          else
            ...browserSlivers(context, items: items, prefs: prefs, onTap: (it) => openSkin(context, it.id), aspect: kind == 'playercards' ? 0.62 : 1.0),
        ]),
      );
    });
  }
}
