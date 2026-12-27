import 'dart:math' as math;
// Discover: weapons and their skins, agents, maps with callouts, bundles and
// accessories, plus Spotlight, Strat Roulette and VALORANT's patch notes.
// Two looks: Default (VALOWISH: rich rows and carousels) and Simple (ValoVault:
// big tiles and grids). The choice is saved on the device.

import 'package:flutter/material.dart';
import '../data/tab_layout.dart';
import '../data/perf.dart';
import '../data/store_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/pass_book.dart';
import '../data/catalog.dart';
import '../data/discover_data.dart';
import '../data/patch_notes.dart';
import '../engine/engine.dart' show fmt;
import 'agent_mastery.dart';
import 'battle_passes_page.dart';
import 'bundle_page.dart';
import 'cosmetics.dart';
import 'command_center.dart';
import 'esports_screen.dart';
import 'shell_tabs.dart';
import 'tab_host.dart';
import 'patch_notes_screen.dart';
import 'skin_page.dart';
import 'strat_roulette.dart';
import 'theme.dart';
import 'weapons_wishlist.dart' show WeaponWishlistPage;
import 'widgets.dart';
import 'net_image.dart';
import 'crosshair_library_screen.dart' show CrosshairLibraryScreen, openCrosshairLibrary;
import 'error_codes_screen.dart';
import 'game_commands_screen.dart';
import 'skin_cup.dart' show SkinCupScreen, openSkinCups;
import 'store_draws.dart' show StoreDrawsScreen;
import 'unique_colors.dart' show reshuffleColors;
import 'minigames_screen.dart' show MinigamesScreen;
import 'minigames_extra.dart' show SkinPicker, TasteSync;
import 'glossary_screen.dart';
import 'playbook_screen.dart';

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

/// 12.0: Discover lists weapons in the same order as Collection's By weapon tab
/// (by type, then the order the catalog keeps), new weapons at the end of their type.
List<WeaponStats> weaponsInOrder(BuildContext context, [String? group]) {
  final names = [for (final n in AppScope.of(context).catalog.weapons) n.toLowerCase()];
  int rank(WeaponStats w) {
    final i = names.indexOf(w.name.toLowerCase());
    return i < 0 ? 9999 : i;
  }
  final out = <WeaponStats>[];
  for (final g in kWeaponGroups) {
    if (group != null && g != group) continue;
    out.addAll([...DiscoverData.instance.weapons.where((w) => w.category == g)]..sort((a, b) => rank(a).compareTo(rank(b))));
  }
  if (group == null) out.addAll(DiscoverData.instance.weapons.where((w) => !kWeaponGroups.contains(w.category)));
  return out;
}

Color agentColor(AgentInfo a, [int i = 0]) => a.colors.isEmpty ? VColors.raised : Color(a.colors[i.clamp(0, a.colors.length - 1)]);

void _push(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

/// The Discover tab.
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key, this.only});

  /// 34.0: just this tab, shown on another page.
  final String? only;
  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  final _q = TextEditingController();
  String q = '';
  /// home · overview · esports · cups · playbook · roulette · glossary · patch
  late String tab = widget.only ?? TabLayout.start('Discover', 'home');

  static const _tabs = [
    ('home', 'Discover', Icons.explore_outlined),
    ('overview', 'Overview', Icons.dashboard_outlined),
    ('esports', 'Esports', Icons.emoji_events_outlined),
    ('cups', 'World Cup', Icons.emoji_events),
    ('draws', 'Store draws', Icons.casino_outlined),
    ('games', 'Minigames', Icons.sports_esports_outlined),
    ('picker', 'Skin Picker', Icons.casino),
    ('taste', 'Taste Sync', Icons.compare_arrows),
    ('crosshairs', 'Crosshairs', Icons.center_focus_strong_outlined),
    ('playbook', 'Playbook', Icons.draw_outlined),
    ('roulette', 'Strat Roulette', Icons.casino_outlined),
    ('glossary', 'Glossary', Icons.menu_book_outlined),
    ('errors', 'Error codes', Icons.report_problem_outlined),
    ('commands', 'Commands', Icons.terminal),
    ('patch', 'Patch Notes', Icons.article_outlined),
  ];

  @override
  void initState() {
    super.initState();
    DiscoverLook.load();
    final dd = DiscoverData.instance;
    dd.ensureAgents();
    dd.ensureMaps();
    dd.ensureWeapons();
    PatchNotes.instance.load();
    StorePrefs.instance.addListener(_mgChanged);
  }

  late bool _mg = minigamesOn();
  void _mgChanged() {
    if (minigamesOn() != _mg && mounted) setState(() => _mg = minigamesOn());
  }

  @override
  void dispose() {
    StorePrefs.instance.removeListener(_mgChanged);
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = ShellTabs.bottom(context);
    // 16.0: Minigames hide while they're off (Settings › Minigames).
    final mg = minigamesOn();
    final tabs = TabLayout.arrange(context, 'Discover', [for (final t in _tabs) if (mg || t.$1 != 'games') t], (t) => TabInfo(t.$1, t.$2, t.$3), make: (t) => (t.id, t.label, t.icon));
    if (tab.contains(':') && !tabs.any((t) => t.$1 == tab)) tab = tabs.first.$1;
    if (!mg && tab == 'games') tab = 'home';
    if (widget.only == null) ShellTabs.publish('Discover', !bottom ? const [] : [
      TabRowSpec([for (final t in tabs) TabEntry(t.$1, t.$2, t.$3)], tab, (id) => setState(() => tab = id)),
    ]);
    final Widget body = switch (tab) {
      _ when tab.contains(':') => TabHost(tab),
      'overview' => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 140), children: const [
          ScreenTitle('Overview', eyebrow: 'your collection at a glance'),
          CommandCenter(),
        ]),
      'esports' => const EsportsScreen(embedded: true),
      'cups' => const SkinCupScreen(embedded: true),
      'draws' => const StoreDrawsScreen(embedded: true),
      'games' => const MinigamesScreen(embedded: true),
      'picker' => const SkinPicker(embedded: true),
      'taste' => const TasteSync(embedded: true),
      'crosshairs' => const CrosshairLibraryScreen(embedded: true, tab: 'pro'),
      'playbook' => const PlaybookScreen(embedded: true),
      'roulette' => const StratRoulettePage(embedded: true),
      'glossary' => const GlossaryScreen(embedded: true),
      'errors' => const ErrorCodesScreen(embedded: true),
      'commands' => const GameCommandsScreen(embedded: true),
      'patch' => const PatchNotesPage(embedded: true),
      _ => _home(context),
    };
    if (bottom || widget.only != null) return body;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), children: [
          for (final t in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                avatar: Icon(t.$3, size: 16, color: tab == t.$1 ? VColors.white : VColors.muted),
                showCheckmark: false,
                label: Text(t.$2.toUpperCase()),
                selected: tab == t.$1,
                onSelected: (_) => setState(() => tab = t.$1),
              ),
            ),
        ]),
      ),
      Expanded(child: body),
    ]);
  }

  Widget _home(BuildContext context) {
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
    final weapons = weaponsInOrder(context).where((w) => hit(w.name)).toList();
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
    Widget img(String url) => url.isEmpty ? const SizedBox.shrink() : webImage(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink());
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

int _today() {
  final now = DateTime.now().toUtc();
  return DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 86400000;
}

T? _pickOfDay<T>(List<T> list, int salt) => list.isEmpty ? null : list[((_today() + salt) * 2654435761 & 0x7fffffff) % list.length];

/// Today's spotlight picks: the same skin, bundle and map everywhere on Discover
/// (the agent of the day card, the Simple home and the Spotlight list).
Item? spotlightSkin(Catalog c) => _pickOfDay(c.kind('skins').where((x) => !x.isDefault && x.tierName.isNotEmpty).toList(), 13);
Item? spotlightBundle(Catalog c) => _pickOfDay(c.kind('bundles').where((b) => b.icon.isNotEmpty).toList(), 11);
T? spotlightMap<T>(List<T> maps) => _pickOfDay(maps, 17);

/// Simple (ValoVault): picture tiles with their names under them, the agent of
/// the day, the latest patch with its main changes, then the daily spotlight.
class _SimpleHome extends StatelessWidget {
  const _SimpleHome();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final dd = DiscoverData.instance;
    final vandal = dd.weapon('Vandal');
    final agent = dd.agentOfTheDay();
    final map = spotlightMap(dd.maps);
    final bundle = spotlightBundle(s.catalog);
    s.catalog.ensure('buddies');
    final buddy = _pickOfDay(s.catalog.kind('buddies').where((b) => b.icon.isNotEmpty).toList(), 7);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _PictureTile(
        title: 'Weapons & Skins',
        height: 190,
        onTap: () => _push(context, const WeaponsPage()),
        child: Stack(fit: StackFit.expand, children: [
          if (bundle != null) Opacity(opacity: 0.55, child: webImage(bundle.icon, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
          if (vandal != null) Padding(padding: const EdgeInsets.all(26), child: webImage(vandal.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
        ]),
      ),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _PictureTile(
          title: 'Agents',
          onTap: () => _push(context, const AgentsPage()),
          child: agent == null
              ? const SizedBox.shrink()
              : ColoredBox(color: agentColor(agent), child: webImage(agent.portrait, fit: BoxFit.cover, alignment: Alignment.topCenter,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink())),
        )),
        const SizedBox(width: 12),
        Expanded(child: _PictureTile(
          title: 'Maps',
          onTap: () => _push(context, const MapsPage()),
          child: map == null ? const SizedBox.shrink() : webImage(map.splash, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
        )),
      ]),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _PictureTile(
          title: 'Bundles',
          onTap: () => _push(context, const BundlesPage()),
          child: bundle == null ? const SizedBox.shrink() : webImage(bundle.icon, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
        )),
        const SizedBox(width: 12),
        Expanded(child: _PictureTile(
          title: 'Accessories',
          onTap: () => _push(context, const AccessoriesPage()),
          child: buddy == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.all(22), child: webImage(buddy.icon, fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox.shrink())),
        )),
      ]),
      const SizedBox(height: 26),
      const _AgentOfTheDay(),
      const SizedBox(height: 26),
      const _LatestPatch(),
      const SizedBox(height: 26),
      const _DailySpotlight(),
      const SizedBox(height: 20),
      const _ExtrasRow(),
    ]);
  }
}

/// A picture with its name and › under it, like ValoVault's Discover.
class _PictureTile extends StatelessWidget {
  const _PictureTile({required this.title, required this.child, required this.onTap, this.height = 130});
  final String title;
  final Widget child;
  final VoidCallback onTap;
  final double height;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipPath(
            clipper: ShapeBorderClipper(shape: cutShape(cut: 12)),
            child: Container(height: height, width: double.infinity, color: VColors.panel2, child: child),
          ),
          const SizedBox(height: 6),
          Row(children: [
            Flexible(child: Text(title.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(22, weight: FontWeight.w900))),
            const Icon(Icons.chevron_right, color: VColors.muted),
          ]),
        ]),
      );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {this.trailing});
  final String text;
  final String? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: Text(text.toUpperCase(), style: VText.m(12, color: VColors.red))),
          if (trailing != null) Text(trailing!, style: VText.m(11, color: VColors.text)),
        ]),
      );
}

/// Agent of the day: the card, the description, then the four abilities with their names.
class _AgentOfTheDay extends StatelessWidget {
  const _AgentOfTheDay();
  @override
  Widget build(BuildContext context) {
    final a = DiscoverData.instance.agentOfTheDay();
    if (a == null) return const SizedBox.shrink();
    final s = AppScope.of(context);
    final owned = s.data.isRiotProfile && s.data.owns(a.itemId);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _SectionLabel('// Agent of the day'),
      InkWell(
        onTap: () => _push(context, AgentPage(agent: a)),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: cutShape(cut: 14)),
          child: Container(
            height: 190,
            decoration: BoxDecoration(gradient: LinearGradient(colors: [agentColor(a), agentColor(a, 3)])),
            child: Stack(children: [
              if (a.background.isNotEmpty) Positioned.fill(child: Opacity(opacity: 0.2, child: webImage(a.background, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
              Positioned(right: 0, top: 0, bottom: 0, width: 200,
                  child: webImage(a.portrait, fit: BoxFit.cover, alignment: Alignment.topCenter, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
              Positioned(
                left: 18, bottom: 16,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text(a.role, style: VText.b(15, weight: FontWeight.w700)),
                    if (owned) ...[const SizedBox(width: 8), const TagChip('Owned', color: VColors.green)],
                  ]),
                  Text(a.name.toUpperCase(), style: VText.d(44, weight: FontWeight.w900, height: 0.95)),
                ]),
              ),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Text(a.description, style: VText.b(14, color: const VColor(0xFFC4CCD2))),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final ab in a.abilities.where((x) => x.icon.isNotEmpty).take(4))
          Expanded(child: Column(children: [
            SizedBox(height: 40, child: webImage(ab.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
            const SizedBox(height: 4),
            Text(ab.name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700)),
          ])),
      ]),
    ]);
  }
}

/// BUFFED / NERFED / ADJUSTED, read from the change's own words.
(String, Color) patchTag(String text) {
  final t = text.toLowerCase();
  if (t.contains('nerf')) return ('NERFED', VColors.red);
  if (t.contains('buff')) return ('BUFFED', VColors.green);
  final up = RegExp(r'increas|raised|upgraded|more |faster|longer').hasMatch(t);
  final down = RegExp(r'decreas|reduc|lowered|fewer|less |slower|shorter').hasMatch(t);
  final costly = RegExp(r'cost|cooldown|price|delay|recovery|wind ?up|equip time|reload').hasMatch(t);
  if (up && !down) return costly ? ('NERFED', VColors.red) : ('BUFFED', VColors.green);
  if (down && !up) return costly ? ('BUFFED', VColors.green) : ('NERFED', VColors.red);
  return ('ADJUSTED', VColors.muted);
}

/// The latest patch: version, date, headline, the first few changes with tags.
class _LatestPatch extends StatelessWidget {
  const _LatestPatch();
  @override
  Widget build(BuildContext context) {
    final notes = PatchNotes.instance.notes;
    if (notes.isEmpty) return const SizedBox.shrink();
    final n = notes.first;
    final changes = <(String, String)>[];
    for (var i = 0; i < n.blocks.length && changes.length < 3; i++) {
      final b = n.blocks[i];
      if (b.type != 'h3') continue;
      final body = n.blocks.skip(i + 1).takeWhile((x) => x.type == 'p' || x.type == 'li').map((x) => x.text).take(2).join(' ');
      if (body.isNotEmpty) changes.add((b.text, body));
    }
    final d = DateTime.tryParse(n.date);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return InkWell(
      onTap: () => _push(context, PatchNotePage(note: n)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _SectionLabel('// Patch ${n.version}', trailing: d == null ? null : '${d.day} ${months[d.month - 1]} ${d.year}'),
        Text(n.summary.isNotEmpty ? n.summary : n.title, style: VText.d(26, weight: FontWeight.w900, height: 1.05)),
        const SizedBox(height: 8),
        for (final (i, c) in changes.indexed) ...[
          if (i > 0) const Divider(height: 18),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(c.$1, style: VText.d(19, weight: FontWeight.w800))),
            Builder(builder: (_) {
              final tag = patchTag('${c.$1} ${c.$2}');
              return Padding(padding: const EdgeInsets.only(left: 8, top: 4), child: Text(tag.$1, style: VText.m(11, color: tag.$2)));
            }),
          ]),
          const SizedBox(height: 2),
          Text(c.$2, maxLines: 4, overflow: TextOverflow.ellipsis, style: VText.b(14, color: const VColor(0xFFC4CCD2))),
        ],
        const SizedBox(height: 10),
        Row(children: [Text('READ THE FULL NOTES', style: VText.d(17, weight: FontWeight.w800)), const Icon(Icons.chevron_right, color: VColors.muted)]),
      ]),
    );
  }
}

/// A bundle, a skin and a map, picked for the day.
class _DailySpotlight extends StatelessWidget {
  const _DailySpotlight();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final dd = DiscoverData.instance;
    final bundle = spotlightBundle(s.catalog);
    final skin = spotlightSkin(s.catalog);
    final map = spotlightMap(dd.maps);
    Widget card(String kind, String name, String? sub, Widget art, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: InkWell(
            onTap: onTap,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipPath(
                clipper: ShapeBorderClipper(shape: cutShape(cut: 14)),
                child: SizedBox(height: 200, width: double.infinity, child: art),
              ),
              const SizedBox(height: 8),
              Text(kind, style: VText.m(11)),
              Text(name, style: VText.d(22, weight: FontWeight.w900)),
              if (sub != null) Text(sub, style: VText.b(14, color: VColors.muted)),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _SectionLabel('// Spotlight'),
      if (bundle != null)
        card('BUNDLE', bundle.name, bundlePriceLabel(s, bundle), webImage(bundle.icon, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            () => _push(context, BundlePage(id: bundle.id))),
      if (skin != null)
        card('SKIN', skin.name, '${skin.weapon} · ${skin.tierName}',
            Container(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFF1A2440), VColor(0xFF0B1015)])),
              padding: const EdgeInsets.all(28),
              child: Art(skin, height: 140),
            ),
            () => openSkin(context, skin.id)),
      if (map != null)
        card('MAP', map.name, 'View callouts', webImage(map.splash, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            () => _push(context, MapPage(map: map))),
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
    final weaponsByGroup = weaponsInOrder(context);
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
                Expanded(child: Center(child: webImage(w.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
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
      Builder(builder: (context) {
        final passes = PassBook.instance.passes.reversed.take(12).toList();
        if (passes.isEmpty) {
          s.content.ensurePasses().then((_) => PassBook.instance.set(s.content.contracts, s.catalog, agents: s.content.agentNames));
          return const SizedBox.shrink();
        }
        return section('BATTLE PASSES', '${PassBook.instance.passes.length}', () => _push(context, const BattlePassesPage()),
            strip(passes.length, 170, (i) => SizedBox(width: 180, child: PassCard(pass: passes[i]))));
      }),
      section('ACCESSORIES', '', () => _push(context, const AccessoriesPage()), const AccessoryTiles()),
      const SizedBox(height: 26),
      const _AgentOfTheDay(),
      const SizedBox(height: 26),
      const _LatestPatch(),
      const SizedBox(height: 26),
      const _DailySpotlight(),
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
    final roulette = card(Icons.casino_outlined, 'STRAT ROULETTE', 'roll a strategy', VColors.red, () => _push(context, const StratRoulettePage()));
    final patch = card(Icons.article_outlined, 'PATCH NOTES', latest == null ? 'VALORANT updates' : 'latest ${latest.version}', VColors.gold,
        () => _push(context, const PatchNotesPage()));
    final esports = card(Icons.emoji_events_outlined, 'ESPORTS', 'teams and Champions', VColors.violet, () => openEsports(context));
    final crosshairs = card(Icons.center_focus_strong_outlined, 'CROSSHAIRS', 'pro, fun and yours', VColors.green, () => openCrosshairLibrary(context, tab: 'pro'));
    final playbook = card(Icons.draw_outlined, 'PLAYBOOK', 'draw your strats', VColors.green, () => _push(context, const PlaybookScreen()));
    final commands = card(Icons.terminal, 'COMMANDS', '/ff, /remake, /cc and more', VColors.green, () => openGameCommands(context));
    final errors = card(Icons.report_problem_outlined, 'ERROR CODES', 'VAL and VAN fixes', VColors.amber, () => openErrorCodes(context));
    final glossary = card(Icons.menu_book_outlined, 'GLOSSARY', 'VALORANT words explained', VColors.violet, () => openGlossary(context));
    final cups = card(Icons.emoji_events, 'SKIN WORLD CUP', 'pick your favorite skin', VColors.gold, () => openSkinCups(context));
    final games = card(Icons.sports_esports_outlined, 'MINIGAMES', 'quizzes, guesses, daily five', VColors.red, () {
      reshuffleColors();
      _push(context, const MinigamesScreen());
    });
    final draws = card(Icons.casino_outlined, 'STORE DRAWS', 'roll a daily store or night market', VColors.violet, () => _push(context, const StoreDrawsScreen()));
    // 17.0: full rows only: the last row's cards share its width, so none
    // sits alone next to an empty gap (and Minigames hide when they're off).
    final tiles = [cups, playbook, roulette, patch, esports, crosshairs, glossary, errors, if (minigamesOn()) games, draws, commands];
    final w = MediaQuery.sizeOf(context).width;
    final cols = w < 600 ? 2 : w < 1400 ? 4 : 6;
    return Column(children: [
      for (var i = 0; i < tiles.length; i += cols) ...[
        if (i > 0) const SizedBox(height: 10),
        Row(children: [
          for (var j = i; j < math.min(i + cols, tiles.length); j++) ...[
            if (j > i) const SizedBox(width: 10),
            tiles[j],
          ],
        ]),
      ],
    ]);
  }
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
    final skin = spotlightSkin(s.catalog);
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 250),
            child: Stack(children: [
              if (a.background.isNotEmpty)
                Positioned.fill(child: Opacity(opacity: 0.18, child: webImage(a.background, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
              Positioned(right: -30, top: 0, bottom: 0, width: 260,
                  child: webImage(a.portrait, fit: BoxFit.cover, alignment: Alignment.topCenter, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
              // A dark fade behind the text so every word stays readable over the portrait.
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [VColors.bg.withValues(alpha: 0.78), VColors.bg.withValues(alpha: 0.45), Colors.transparent], stops: const [0, 0.6, 0.85]),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 120, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('SPOTLIGHT · AGENT OF THE DAY', style: VText.m(10, color: VColors.text)),
                  const SizedBox(height: 4),
                  Text(a.name.toUpperCase(), style: VText.d(38, weight: FontWeight.w900, height: 0.95)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (a.roleIcon.isNotEmpty) webImage(a.roleIcon, width: 14, height: 14, color: VColors.text, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                    Text(a.role.toUpperCase(), style: VText.m(11, color: VColors.text)),
                    if (owned) const TagChip('Owned', color: VColors.green),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    for (final ab in a.abilities.where((x) => x.icon.isNotEmpty).take(4))
                      Tooltip(message: ab.name, child: webImage(ab.icon, width: 26, height: 26, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                  ]),
                  const SizedBox(height: 10),
                  Text('TIP: ${_roleTips[a.role] ?? 'Learn one lineup or setup for each map you play most.'}', style: VText.b(13, color: VColors.text, height: 1.35)),
                  if (skin != null) ...[
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () => openSkin(context, skin.id),
                      child: Text.rich(TextSpan(children: [
                        TextSpan(text: 'SKIN OF THE DAY  ', style: VText.m(9, color: VColors.gold)),
                        TextSpan(text: skin.name, style: VText.b(13, weight: FontWeight.w700)),
                      ])),
                    ),
                  ],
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

class WeaponsPage extends StatefulWidget {
  const WeaponsPage({super.key});
  @override
  State<WeaponsPage> createState() => _WeaponsPageState();
}

/// 13.0: every weapon, by group, with search, group chips, list or grid, and
/// sorting by price, fire rate, damage or magazine.
class _WeaponsPageState extends State<WeaponsPage> {
  String q = '', group = '', sort = 'default';
  bool grid = true;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: DiscoverData.instance,
      builder: (context, _) {
        final dd = DiscoverData.instance;
        final w = MediaQuery.sizeOf(context).width;
        num key(WeaponStats x) => switch (sort) {
              'cost' => -x.cost,
              'rate' => -x.fireRate,
              'head' => -(x.ranges.isEmpty ? 0 : x.ranges.first.head),
              'mag' => -x.magazine,
              _ => 0,
            };
        List<WeaponStats> inGroup(String g) {
          final l = [for (final x in weaponsInOrder(context, g)) if (q.isEmpty || x.name.toLowerCase().contains(q)) x];
          if (sort != 'default') l.sort((a, b) => key(a).compareTo(key(b)));
          return l;
        }
        final total = [for (final g in kWeaponGroups) if (group.isEmpty || group == g) ...inGroup(g)].length;
        Widget tile(WeaponStats x) => Material(
              color: VColors.panel,
              shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
              child: InkWell(
                onTap: () => _push(context, WeaponPage(weapon: x)),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: grid
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: ShapeDecoration(color: const VColor(0x22FF4655), shape: cutShape(cut: 8)),
                              child: webImage(x.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(children: [
                            Expanded(child: Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900))),
                            if (x.cost > 0) Text(fmt(x.cost), style: VText.d(15, color: VColors.gold)),
                          ]),
                          Text(x.ranges.isEmpty ? '${s.catalog.skinsOf(x.name).length} skins' : '${x.ranges.first.head.round()} head · ${x.fireRate.toStringAsFixed(1)}/s · ${s.catalog.skinsOf(x.name).length} skins',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(10)),
                        ])
                      : Row(children: [
                          SizedBox(width: 110, height: 46, child: webImage(x.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                          const SizedBox(width: 14),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(x.name.toUpperCase(), style: VText.d(20, weight: FontWeight.w900)),
                            Text([if (x.fireRate > 0) '${x.fireRate.toStringAsFixed(x.fireRate % 1 == 0 ? 0 : 2)}/s', if (x.magazine > 0) '${x.magazine} rounds', '${s.catalog.skinsOf(x.name).length} skins'].join(' · '), style: VText.m(10)),
                          ])),
                          if (x.cost > 0) Text(fmt(x.cost), style: VText.d(18, color: VColors.gold)),
                          const Icon(Icons.chevron_right, color: VColors.muted),
                        ]),
                ),
              ),
            );
        return Scaffold(
          appBar: AppBar(title: Text('WEAPONS · ${dd.weapons.length}'), actions: [
            PopupMenuButton<String>(
              tooltip: 'Sort',
              icon: const Icon(Icons.sort),
              initialValue: sort,
              onSelected: (v) => setState(() => sort = v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'default', child: Text('Game order')),
                PopupMenuItem(value: 'cost', child: Text('Price')),
                PopupMenuItem(value: 'rate', child: Text('Fire rate')),
                PopupMenuItem(value: 'head', child: Text('Headshot damage')),
                PopupMenuItem(value: 'mag', child: Text('Magazine')),
              ],
            ),
            IconButton(tooltip: grid ? 'List' : 'Grid', icon: Icon(grid ? Icons.view_list : Icons.grid_view), onPressed: () => setState(() => grid = !grid)),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search weapons', isDense: true),
              onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 38,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: const Text('All'), selected: group.isEmpty, showCheckmark: false, onSelected: (_) => setState(() => group = ''))),
                for (final g in kWeaponGroups)
                  if (dd.weapons.any((x) => x.category == g))
                    Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(kWeaponGroupNames[g] ?? g), selected: group == g, showCheckmark: false, onSelected: (_) => setState(() => group = group == g ? '' : g))),
              ]),
            ),
            Padding(padding: const EdgeInsets.only(top: 6), child: Muted('$total weapon${total == 1 ? '' : 's'}', size: 12)),
            for (final g in kWeaponGroups)
              if ((group.isEmpty || group == g) && inGroup(g).isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 8),
                  child: Row(children: [
                    Expanded(child: Text(kWeaponGroupNames[g] ?? g, style: VText.d(22, weight: FontWeight.w900))),
                    Badge2('${inGroup(g).length}', VColors.red, small: true),
                  ]),
                ),
                if (grid)
                  GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: w >= 900 ? 4 : w >= 600 ? 3 : 2,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.05,
                    children: [for (final x in inGroup(g)) tile(x)],
                  )
                else
                  for (final x in inGroup(g)) Padding(padding: const EdgeInsets.only(bottom: 8), child: tile(x)),
              ],
          ]),
        );
      },
    );
  }
}

String _num(double v, [int d = 2]) => v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(d).replaceFirst(RegExp(r'0+$'), '');

String _pretty(String s) => s.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}').replaceAll('_', ' ').trim();

void _showImage(BuildContext context, String url) => showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: VColors.panel,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(children: [
          InteractiveViewer(maxScale: 5, child: Padding(padding: const EdgeInsets.all(24), child: webImage(url, fit: BoxFit.contain))),
          Positioned(right: 4, top: 4, child: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(c))),
        ]),
      ),
    );

/// 13.0: a weapon's full stats: damage by body part and range (with shots to
/// kill), aim-down-sights stats, store info, its icons, a comparison with any
/// other weapon, and its skins.
class WeaponPage extends StatefulWidget {
  const WeaponPage({super.key, required this.weapon});
  final WeaponStats weapon;
  @override
  State<WeaponPage> createState() => _WeaponPageState();
}

class _WeaponPageState extends State<WeaponPage> {
  int range = 0;
  WeaponStats? vs;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final w = widget.weapon;
    final skins = s.catalog.skinsOf(w.name);
    final r = w.ranges.isEmpty ? null : w.ranges[range.clamp(0, w.ranges.length - 1)];
    final maxDmg = [for (final x in w.ranges) x.head].fold<double>(1, (a, b) => b > a ? b : a);
    Widget section(IconData icon, String title, Widget child, {Widget? trailing}) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(width: 36, height: 36, decoration: const BoxDecoration(shape: BoxShape.circle, color: VColor(0x33FF4655)), child: Icon(icon, color: VColors.red, size: 18)),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: VText.d(19, weight: FontWeight.w900))),
                if (trailing != null) trailing,
              ]),
              const SizedBox(height: 10),
              child,
            ]),
          ),
        );
    Widget row(IconData icon, String k, String v, {String? other}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Container(width: 30, height: 30, decoration: ShapeDecoration(color: const VColor(0x22FF4655), shape: cutShape(cut: 5)), child: Icon(icon, size: 16, color: VColors.red)),
            const SizedBox(width: 10),
            Expanded(child: Text(k, style: VText.b(14, color: VColors.muted))),
            Text(v, style: VText.b(15, weight: FontWeight.w800)),
            if (other != null) SizedBox(width: 86, child: Text(other, textAlign: TextAlign.right, style: VText.b(13, color: VColors.amber, weight: FontWeight.w700))),
          ]),
        );
    String? o(String Function(WeaponStats x) f) => vs == null ? null : f(vs!);
    // Shots to kill a 150 HP player (100 health + heavy shields), and a 125 HP one.
    String stk(double dmg, int hp) => dmg <= 0 ? '—' : '${(hp / dmg).ceil()}';
    Widget bodyBar(String label, double v, Color c) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(label, style: VText.b(14, color: VColors.muted))),
              Text(_num(v, 1), style: VText.d(26, weight: FontWeight.w900)),
            ]),
            const SizedBox(height: 4),
            ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: (v / maxDmg).clamp(0, 1), minHeight: 7, backgroundColor: VColors.line, color: c)),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text(w.name.toUpperCase()), actions: [
        IconButton(
          tooltip: 'Compare with…',
          icon: const Icon(Icons.compare_arrows),
          onPressed: () async {
            final all = [for (final x in DiscoverData.instance.weapons) if (x.id != w.id && x.category != 'Melee') x];
            final pick = await showModalBottomSheet<WeaponStats>(
              context: context,
              backgroundColor: VColors.panel,
              builder: (c) => SafeArea(
                child: ListView(shrinkWrap: true, children: [
                  if (vs != null) ListTile(leading: const Icon(Icons.close), title: const Text('Stop comparing'), onTap: () => Navigator.pop(c, w)),
                  for (final x in all)
                    ListTile(leading: SizedBox(width: 60, child: webImage(x.icon, fit: BoxFit.contain)), title: Text(x.name), subtitle: Text(x.category), onTap: () => Navigator.pop(c, x)),
                ]),
              ),
            );
            if (pick != null) setState(() => vs = pick.id == w.id ? null : pick);
          },
        ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            GestureDetector(
              onTap: () => _showImage(context, w.shopImage.isNotEmpty ? w.shopImage : w.icon),
              child: Container(
                height: 150,
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: ShapeDecoration(color: const VColor(0x22FF4655), shape: cutShape(cut: 10)),
                child: Stack(children: [
                  Positioned.fill(child: webImage(w.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                  const Positioned(right: 0, bottom: 0, child: Icon(Icons.open_in_full, size: 18, color: VColors.muted)),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Text(w.name, style: VText.d(34, weight: FontWeight.w900)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Badge2(kWeaponGroupNames[w.category] ?? w.category, VColors.red, small: true),
              if (w.cost > 0) Badge2('${fmt(w.cost)} credits', VColors.gold, small: true) else const Badge2('Free', VColors.green, small: true),
              if (vs != null) Badge2('vs ${vs!.name}', VColors.amber, small: true),
            ]),
          ]),
        ),
        if (w.fireRate > 0)
          section(
            Icons.bar_chart,
            'Weapon stats',
            Column(children: [
              row(Icons.bolt, 'Fire rate', '${_num(w.fireRate)} rounds/sec', other: o((x) => '${_num(x.fireRate)}/s')),
              row(Icons.inventory_2_outlined, 'Magazine', '${w.magazine} rounds', other: o((x) => '${x.magazine}')),
              row(Icons.timer_outlined, 'Equip time', '${_num(w.equip)} sec', other: o((x) => '${_num(x.equip)}s')),
              row(Icons.refresh, 'Reload time', '${_num(w.reload)} sec', other: o((x) => '${_num(x.reload)}s')),
              row(Icons.center_focus_strong_outlined, 'First-shot spread', _num(w.firstShot), other: o((x) => _num(x.firstShot))),
              if (w.pellets > 1 || (vs?.pellets ?? 1) > 1) row(Icons.grain, 'Pellets per shot', '${w.pellets}', other: o((x) => '${x.pellets}')),
              row(Icons.grid_on, 'Wall penetration', w.penetration.isEmpty ? '—' : _pretty(w.penetration), other: o((x) => _pretty(x.penetration))),
              row(Icons.directions_run, 'Movement speed', w.runSpeed > 0 ? '×${_num(w.runSpeed)}' : '—', other: o((x) => '×${_num(x.runSpeed)}')),
              if (w.feature.isNotEmpty && w.feature != 'None') row(Icons.star_outline, 'Feature', _pretty(w.feature)),
            ]),
          ),
        if (r != null)
          section(
            Icons.accessibility_new,
            'Damage by body part',
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 70, height: 150, child: CustomPaint(painter: _BodyPainter())),
                const SizedBox(width: 16),
                Expanded(child: Column(children: [
                  bodyBar('Head', r.head, VColors.red),
                  bodyBar('Body', r.body, const VColor(0xFFE07A84)),
                  bodyBar('Legs', r.leg, const VColor(0xFF9A5A62)),
                ])),
              ]),
              const SizedBox(height: 10),
              Text('SHOTS TO KILL', style: VText.m(10)),
              const SizedBox(height: 4),
              Row(children: [
                for (final (label, d) in [('Head', r.head), ('Body', r.body), ('Legs', r.leg)])
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${stk(d * (w.pellets > 1 ? w.pellets : 1), 150)} / ${stk(d * (w.pellets > 1 ? w.pellets : 1), 125)}', style: VText.d(20, weight: FontWeight.w900)),
                      Text(label.toUpperCase(), style: VText.m(9)),
                    ]),
                  ),
              ]),
              const SizedBox(height: 4),
              Muted('Against heavy shields (150 HP) / light shields (125 HP)${w.pellets > 1 ? ', every pellet hitting' : ''}.', size: 11),
              if (vs != null && vs!.ranges.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('${vs!.name}: ${vs!.ranges.first.head.round()} head · ${vs!.ranges.first.body.round()} body · ${vs!.ranges.first.leg.round()} legs (close range)', style: VText.b(12, color: VColors.amber, weight: FontWeight.w700)),
              ],
            ]),
            trailing: w.ranges.length > 1
                ? PopupMenuButton<int>(
                    initialValue: range,
                    onSelected: (v) => setState(() => range = v),
                    itemBuilder: (_) => [for (var i = 0; i < w.ranges.length; i++) PopupMenuItem(value: i, child: Text('${w.ranges[i].from.round()}–${w.ranges[i].to.round()} m'))],
                    child: Badge2('↔ ${r.from.round()}–${r.to.round()} m', VColors.red, small: true),
                  )
                : Badge2('↔ ${r.from.round()}–${r.to.round()} m', VColors.red, small: true),
          ),
        if (w.adsZoom > 0 || w.altFire.isNotEmpty)
          section(
            Icons.zoom_in,
            'Aiming down sights',
            Column(children: [
              if (w.altFire.isNotEmpty) row(Icons.mouse_outlined, 'Right-click', _pretty(w.altFire).replaceAll('A D S', 'Aim down sights').replaceAll('ADS', 'Aim down sights')),
              if (w.adsZoom > 0) row(Icons.zoom_in, 'Zoom', '${_num(w.adsZoom)}×', other: o((x) => x.adsZoom > 0 ? '${_num(x.adsZoom)}×' : '—')),
              if (w.adsFireRate > 0) row(Icons.bolt, 'Fire rate (aiming)', '${_num(w.adsFireRate)} rounds/sec', other: o((x) => x.adsFireRate > 0 ? '${_num(x.adsFireRate)}/s' : '—')),
              if (w.adsBurst > 0) row(Icons.keyboard_double_arrow_right, 'Burst (aiming)', '${w.adsBurst} round${w.adsBurst == 1 ? '' : 's'}'),
              if (w.adsFirstShot > 0) row(Icons.center_focus_strong_outlined, 'First-shot spread (aiming)', _num(w.adsFirstShot), other: o((x) => x.adsFirstShot > 0 ? _num(x.adsFirstShot) : '—')),
              if (w.adsRunSpeed > 0) row(Icons.directions_walk, 'Movement speed (aiming)', '×${_num(w.adsRunSpeed)}', other: o((x) => x.adsRunSpeed > 0 ? '×${_num(x.adsRunSpeed)}' : '—')),
            ]),
          ),
        section(
          Icons.shopping_bag_outlined,
          'In the buy menu',
          Column(children: [
            row(Icons.payments_outlined, 'Cost', w.cost > 0 ? '${fmt(w.cost)} credits' : 'Free', other: o((x) => x.cost > 0 ? fmt(x.cost) : 'Free')),
            row(Icons.category_outlined, 'Category', w.shopCategory.isNotEmpty ? w.shopCategory : (kWeaponGroupNames[w.category] ?? w.category)),
          ]),
        ),
        if (w.killfeed.isNotEmpty || w.shopImage.isNotEmpty)
          section(
            Icons.image_outlined,
            'Icons',
            Row(children: [
              for (final (label, url) in [('Kill feed icon', w.killfeed), ('Buy menu picture', w.shopImage)])
                if (url.isNotEmpty)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GestureDetector(
                        onTap: () => _showImage(context, url),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(
                            height: 80,
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: ShapeDecoration(color: const VColor(0x22FF4655), shape: cutShape(cut: 8)),
                            child: webImage(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                          ),
                          const SizedBox(height: 4),
                          Text(label, style: VText.b(12, color: VColors.muted)),
                        ]),
                      ),
                    ),
                  ),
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

/// A simple figure: head, body, legs.
class _BodyPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final head = Paint()..color = VColors.red;
    final body = Paint()..color = const VColor(0xFFE07A84).withValues(alpha: 0.75);
    final legs = Paint()..color = const VColor(0xFF9A5A62).withValues(alpha: 0.85);
    canvas.drawCircle(Offset(w / 2, h * 0.09), h * 0.085, head);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.28, h * 0.2, w * 0.44, h * 0.36), const Radius.circular(8)), body);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.1, h * 0.21, w * 0.14, h * 0.3), const Radius.circular(6)), body);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.76, h * 0.21, w * 0.14, h * 0.3), const Radius.circular(6)), body);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.3, h * 0.58, w * 0.18, h * 0.42), const Radius.circular(6)), legs);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.52, h * 0.58, w * 0.18, h * 0.42), const Radius.circular(6)), legs);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
            webImage(agent.portrait, fit: BoxFit.cover, alignment: Alignment.topCenter, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [VColor(0x00080B10), VColor(0x00080B10), VColor(0xDD080B10)]))),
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
                            Container(width: 76, height: 76, color: agentColor(a), child: webImage(a.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                            const SizedBox(width: 12),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(a.name.toUpperCase(), style: VText.d(20, weight: FontWeight.w900)),
                              Text(a.role.toUpperCase(), style: VText.m(10)),
                              const SizedBox(height: 4),
                              Row(children: [
                                for (final ab in a.abilities.where((x) => x.icon.isNotEmpty).take(4))
                                  Padding(padding: const EdgeInsets.only(right: 6),
                                      child: webImage(ab.icon, width: 20, height: 20, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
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
            if (a.background.isNotEmpty) Opacity(opacity: 0.25, child: webImage(a.background, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
            webImage(a.portrait, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          if (a.roleIcon.isNotEmpty) webImage(a.roleIcon, width: 18, height: 18, color: VColors.text, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          const SizedBox(width: 6),
          Text(a.role.toUpperCase(), style: VText.m(12, color: VColors.text)),
          const Spacer(),
          if (riot) TagChip(owned ? 'Owned' : 'Not unlocked', color: owned ? VColors.green : VColors.muted),
        ]),
        // Mastery, portrait upgrades and the lifetime reward track (each reward has its page).
        AgentMasterySection(agent: a),
        const SizedBox(height: 16),
        Text('Abilities', style: VText.d(22, weight: FontWeight.w900)),
        const SizedBox(height: 6),
        for (final ab in a.abilities)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Panel(
              padding: const EdgeInsets.all(12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 40, height: 40, child: ab.icon.isEmpty ? const SizedBox.shrink() : webImage(ab.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(ab.name.toUpperCase(), style: VText.d(17, weight: FontWeight.w800))),
                    TagChip(ab.key, color: ab.slot == 'Ultimate' ? VColors.gold : VColors.red),
                  ]),
                  const SizedBox(height: 4),
                  Text(cleanAbility(ab.description), style: VText.b(13, color: const VColor(0xFFC4CCD2))),
                ])),
              ]),
            ),
          ),
        const SizedBox(height: 16),
        Text('Biography', style: VText.d(22, weight: FontWeight.w900)),
        const SizedBox(height: 6),
        Text(a.description, style: VText.b(14, color: const VColor(0xFFC4CCD2))),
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
            webImage(map.splash, fit: BoxFit.cover, cacheWidth: 900, errorBuilder: (_, __, ___) => const ColoredBox(color: VColors.raised)),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [VColor(0x00080B10), VColor(0xCC080B10)]))),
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
        if (m.sites.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: FilledButton.tonalIcon(onPressed: () => openPlan(context, map: m.id), icon: const Icon(Icons.draw_outlined, size: 18), label: const Text('NEW STRAT')),
          ),
        ClipPath(
          clipper: ShapeBorderClipper(shape: cutShape(cut: 14)),
          child: AspectRatio(aspectRatio: 16 / 9, child: webImage(m.splash, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: VColors.raised))),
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
                  Positioned.fill(child: webImage(m.minimap, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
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
                        color: const VColor(0xEE080B10),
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
    final price = bundlePriceLabel(s, bundle);
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _push(context, BundlePage(id: bundle.id)),
        child: Stack(fit: StackFit.expand, children: [
          webImage(bundle.icon, fit: BoxFit.cover, cacheWidth: 900, errorBuilder: (_, __, ___) => const ColoredBox(color: VColors.raised)),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [VColor(0x00080B10), VColor(0xDD080B10)]))),
          Positioned(left: 10, right: 10, bottom: 8, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: Text(bundle.name.toUpperCase(), maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(tall ? 22 : 16, weight: FontWeight.w900))),
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (bundleDiscount(s, bundle) > 0)
                Container(
                  margin: const EdgeInsets.only(bottom: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  color: VColors.green.withValues(alpha: 0.85),
                  child: Text('−${bundleDiscount(s, bundle)}%', style: VText.m(9, color: VColors.black, spacing: 0.6)),
                ),
              if (price.isNotEmpty) Text(price, style: VText.d(tall ? 16 : 13, color: VColors.gold)),
            ]),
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

/// One picture tile per kind: art, how many there are, how many you own.
class AccessoryTiles extends StatelessWidget {
  const AccessoryTiles({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final w = MediaQuery.sizeOf(context).width;
    for (final k in AccessoriesPage.kinds) {
      s.catalog.ensure(k.$1);
    }
    return GridView.count(
      crossAxisCount: w >= 900 ? 5 : 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.05,
      children: [
        for (final (i, k) in AccessoriesPage.kinds.indexed)
          Builder(builder: (context) {
            final all = s.catalog.kind(k.$1);
            final pics = all.where((x) => (k.$1 == 'playercards' ? x.hero : x.icon).isNotEmpty).toList();
            final pic = _pickOfDay(pics, 21 + i);
            final owned = s.data.isRiotProfile ? all.where((x) => s.data.owns(x.id)).length : null;
            return Material(
              color: Colors.transparent,
              shape: cutShape(cut: 10),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _push(context, AccessoriesPage(start: k.$1)),
                child: Ink(
                  decoration: ShapeDecoration(
                    shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
                    gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFF1C2630), VColor(0xFF0E141B)]),
                  ),
                  child: Stack(fit: StackFit.expand, children: [
                    if (pic != null)
                      k.$1 == 'playercards'
                          ? Opacity(opacity: 0.7, child: webImage(pic.hero, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()))
                          : k.$1 == 'playertitles'
                              ? Center(child: Padding(padding: const EdgeInsets.all(14), child: Text('"${pic.name}"', textAlign: TextAlign.center,
                                  style: VText.d(20, color: VColors.gold, weight: FontWeight.w800))))
                              : Padding(padding: const EdgeInsets.fromLTRB(26, 14, 26, 48), child: webImage(pic.icon, fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                    const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                        colors: [VColor(0x00080B10), VColor(0x00080B10), VColor(0xDD080B10)]))),
                    Positioned(
                      left: 10, right: 10, bottom: 8,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Row(children: [
                          Icon(k.$3, size: 16, color: VColors.gold),
                          const SizedBox(width: 6),
                          Expanded(child: Text(k.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(16, weight: FontWeight.w900))),
                        ]),
                        Text(
                          !s.catalog.has(k.$1) ? 'LOADING…' : owned == null ? '${fmt(all.length)} ITEMS' : '${fmt(owned)} / ${fmt(all.length)} OWNED',
                          style: VText.m(9, color: VColors.text),
                        ),
                        if (owned != null && all.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: LinearProgressIndicator(value: owned / all.length, minHeight: 3, color: VColors.green, backgroundColor: VColors.raised),
                          ),
                      ]),
                    ),
                  ]),
                ),
              ),
            );
          }),
      ],
    );
  }
}

/// The accessories hub: picture tiles per kind, then today's picks of each kind.
class _AccessoriesHub extends StatelessWidget {
  const _AccessoriesHub();
  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        return Scaffold(
          appBar: AppBar(title: const Text('ACCESSORIES')),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            const AccessoryTiles(),
            for (final (i, k) in AccessoriesPage.kinds.indexed)
              if (k.$1 != 'playertitles' && s.catalog.has(k.$1))
                Builder(builder: (context) {
                  final all = s.catalog.kind(k.$1).where((x) => x.icon.isNotEmpty).toList();
                  final picks = <Item>[];
                  for (var j = 0; j < 10 && all.isNotEmpty; j++) {
                    final x = _pickOfDay(all, 100 * (i + 1) + j)!;
                    if (!picks.contains(x)) picks.add(x);
                  }
                  final cards = k.$1 == 'playercards';
                  return Padding(
                    padding: const EdgeInsets.only(top: 22),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Icon(k.$3, size: 18, color: VColors.red),
                        const SizedBox(width: 8),
                        Expanded(child: Text('${k.$2} · PICKS OF THE DAY', style: VText.d(18, weight: FontWeight.w900))),
                        TextButton(onPressed: () => _push(context, AccessoriesPage(start: k.$1)), child: Text('ALL ${fmt(s.catalog.kind(k.$1).length)}')),
                      ]),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: cards ? 250 : 170,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: picks.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 10),
                          itemBuilder: (c, j) => SizedBox(width: cards ? 150 : 150, child: CosmeticCard(item: picks[j], onTap: () => openSkin(context, picks[j].id))),
                        ),
                      ),
                    ]),
                  );
                }),
          ]),
        );
      });
}

class AccessoriesPage extends StatefulWidget {
  /// Without a kind: the hub. With one: that kind's browser.
  const AccessoriesPage({super.key, this.start});
  final String? start;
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
  late String kind = widget.start ?? 'playercards';
  String q = '';
  BrowserPrefs prefs = BrowserPrefs();

  @override
  Widget build(BuildContext context) {
    if (widget.start == null) return const _AccessoriesHub();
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
