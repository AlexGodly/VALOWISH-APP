// Agent page (4.0): Agent Mastery like VALORANT — act level, last act level,
// lifetime level and points, portrait upgrades, and the lifetime reward track
// (every 5 levels) with each reward's Kingdom Credits price and its own page.
import 'package:flutter/material.dart';

import '../data/catalog.dart';
import '../data/discover_data.dart';
import '../data/pass_book.dart';
import '../riot/riot_profile.dart';
import 'net_image.dart';
import 'profile_tools.dart' show profileApi;
import 'profiles.dart' show riotLive;
import 'skin_page.dart' show openSkin;
import 'theme.dart';
import 'widgets.dart';

/// Riot's mastery track (the same shape for every agent): lifetime level →
/// rewards (kind, label, KC). Agent-specific items fill in from the agent's gear.
const kMasteryTrack = <int, List<(String, String, int)>>{
  5: [('sprays', 'Spray', 4000), ('playertitles', 'Player Title', 2500), ('playercards', 'Player Card', 4500), ('stat', 'K/D stat', 2500), ('quote', 'Agent quote', 5000)],
  10: [('stat', 'MVPs stat', 2500), ('frame', 'Level II frame', 2500), ('stat', 'Headshots stat', 2500), ('background', 'Role background', 6000), ('playercards', 'Player Card', 4500)],
  15: [('skins', 'Sidearm Skin', 8000), ('quote', 'Agent quote', 5000), ('sprays', 'Spray', 4000), ('stat', 'First Bloods stat', 2500)],
  20: [('buddies', 'Gun Buddy', 5500), ('stat', 'Win Rate stat', 2500), ('playertitles', 'Player Title', 2500), ('background', 'VALORANT background', 6000), ('frame', 'Level III frame', 5000)],
  25: [('sprays', 'Spray', 4000), ('stat', 'Clutches stat', 2500), ('background', 'Lore background', 6000), ('pose', 'Mastery I pose', 7500)],
  30: [('playertitles', 'Player Title', 2500), ('quote', 'Agent quote', 5000), ('stat', 'Aces stat', 2500), ('card', 'Mastery Card (animated)', 7500), ('frame', 'Level IV frame', 7500)],
};

const kPortraitUpgrades = [('Level indicator', 1), ('Level indicator upgrade', 4), ('Background upgrade', 7), ('Background animation', 10)];

IconData _icon(String kind) => switch (kind) {
      'sprays' => Icons.card_giftcard,
      'playertitles' => Icons.text_fields,
      'playercards' || 'card' => Icons.portrait,
      'stat' => Icons.bar_chart,
      'quote' => Icons.chat_bubble_outline,
      'frame' => Icons.crop_free,
      'background' => Icons.wallpaper,
      'skins' => Icons.gps_fixed,
      'buddies' => Icons.attachment,
      'pose' => Icons.accessibility_new,
      _ => Icons.star_outline,
    };

/// The agent's own gear items (from its agent contract), by kind, in order.
Map<String, List<Item>> agentGear(AppScope s, AgentInfo a) {
  final out = <String, List<Item>>{};
  for (final c in PassBook.instance.agentContracts) {
    if (c.relationUuid.toLowerCase() != a.id.toLowerCase()) continue;
    const kinds = {'EquippableSkinLevel': 'skins', 'EquippableCharmLevel': 'buddies', 'PlayerCard': 'playercards', 'Spray': 'sprays', 'Title': 'playertitles'};
    for (final l in [...c.levels, ...c.free]) {
      final k = kinds[l.type];
      if (k == null) continue;
      final id = s.catalog.idForRiot(k, l.uuid);
      if (id != null && s.catalog.item(id).known) out.putIfAbsent(k, () => []).add(s.catalog.item(id));
    }
  }
  return out;
}

class AgentMasterySection extends StatefulWidget {
  const AgentMasterySection({super.key, required this.agent});
  final AgentInfo agent;
  @override
  State<AgentMasterySection> createState() => _AgentMasterySectionState();
}

class _AgentMasterySectionState extends State<AgentMasterySection> {
  MasteryAgent? mine;
  bool asked = false, none = false;

  void _load(AppScope s) {
    asked = true;
    final a = riotLive(s) ? s.riot.active : null;
    if (a == null) return;
    profileApi(s).mastery(a).then((list) {
      if (!mounted) return;
      setState(() {
        mine = list.where((m) => m.agent == widget.agent.id.toLowerCase()).firstOrNull;
        none = mine == null;
      });
    }).catchError((_) {
      if (mounted) setState(() => none = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!asked) _load(s);
    for (final k in const ['sprays', 'playercards', 'playertitles', 'buddies']) {
      s.catalog.ensure(k);
    }
    s.content.ensurePasses().then((_) => PassBook.instance.set(s.content.contracts, s.catalog, agents: s.content.agentNames));
    final m = mine;
    final act = m?.act ?? 0, life = m?.lifetime ?? 0;
    final gear = agentGear(s, widget.agent);
    final used = <String, int>{};
    Item? fill(String kind) {
      final list = gear[kind];
      if (list == null) return null;
      final i = used[kind] ?? 0;
      if (i >= list.length) return null;
      used[kind] = i + 1;
      return list[i];
    }

    final signedIn = riotLive(s);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 16),
      Text('Agent Mastery', style: VText.d(22, weight: FontWeight.w900)),
      const SizedBox(height: 8),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            for (final t in [('$act', 'Act Level'), ('${m?.lastAct ?? 0}', 'Last Act Level'), ('$life', 'Lifetime Level')])
              Expanded(child: Column(children: [Text(t.$1, style: VText.d(28, weight: FontWeight.w900)), Text(t.$2, style: VText.b(12, color: VColors.muted))])),
          ]),
          const SizedBox(height: 10),
          Text(!signedIn
              ? 'Sign in with your Riot account to see your mastery.'
              : m == null
                  ? (none ? 'No Agent Mastery with ${widget.agent.name} yet.' : 'Loading your mastery…')
                  : '${m.points} MP earned with ${widget.agent.name}',
              style: VText.b(12, color: VColors.muted)),
          const Divider(height: 22),
          Text('Portrait Upgrades', style: VText.b(15, weight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (final u in kPortraitUpgrades)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                Icon(act >= u.$2 ? Icons.check_circle : Icons.radio_button_unchecked, size: 18, color: act >= u.$2 ? VColors.green : VColors.muted),
                const SizedBox(width: 8),
                Expanded(child: Text(u.$1, style: VText.b(13))),
                Text('Act Lv. ${u.$2}', style: VText.b(12, color: VColors.muted)),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 16),
      Text('Lifetime Rewards', style: VText.d(22, weight: FontWeight.w900)),
      const SizedBox(height: 8),
      for (final e in kMasteryTrack.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('Lifetime Level ${e.key}', style: VText.b(15, weight: FontWeight.w800))),
                if (life < e.key) ...[
                  const Icon(Icons.lock_outline, size: 14, color: VColors.muted),
                  const SizedBox(width: 4),
                  Text('${e.key - life} levels to go', style: VText.b(12, color: VColors.muted)),
                ] else
                  Text('UNLOCKED', style: VText.m(10, color: VColors.green)),
              ]),
              const SizedBox(height: 8),
              LayoutBuilder(builder: (context, box) {
                final cols = box.maxWidth > 700 ? 5 : 3;
                final w = (box.maxWidth - 8 * (cols - 1)) / cols;
                return Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final r in e.value)
                    Builder(builder: (_) {
                      final item = fill(r.$1);
                      return SizedBox(
                        width: w,
                        child: InkWell(
                          onTap: () => item != null
                              ? openSkin(context, item.id)
                              : _rewardSheet(context, r.$2, r.$3, e.key, widget.agent),
                          child: Column(children: [
                            AspectRatio(
                              aspectRatio: 1,
                              child: Container(
                                decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 8)),
                                padding: const EdgeInsets.all(8),
                                child: item != null && (item.icon.isNotEmpty || item.hero.isNotEmpty)
                                    ? webImage(item.icon.isNotEmpty ? item.icon : item.hero, fit: BoxFit.contain)
                                    : Icon(_icon(r.$1), size: 30, color: VColors.muted),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(item?.name ?? r.$2, textAlign: TextAlign.center, maxLines: 2, style: VText.b(12, weight: FontWeight.w700)),
                            Text('${r.$3} KC', style: VText.b(11, color: VColors.muted)),
                          ]),
                        ),
                      );
                    }),
                ]);
              }),
            ]),
          ),
        ),
    ]);
  }

  void _rewardSheet(BuildContext context, String name, int kc, int level, AgentInfo a) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: VText.d(22, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text('${a.name} · Lifetime Level $level', style: VText.b(13, color: VColors.muted)),
              const SizedBox(height: 12),
              Row(children: [const Icon(Icons.toll, color: VColors.gold), const SizedBox(width: 6), Text('$kc Kingdom Credits', style: VText.b(15, weight: FontWeight.w800))]),
              const SizedBox(height: 10),
              Muted('Reach Lifetime Level $level with ${a.name} to buy it from the agent\'s Mastery track in VALORANT. Mastery points come from playing the agent in modes that count (not Deathmatch).', size: 12),
            ]),
          ),
        ),
      );
}

/// Ability texts from Riot carry tags like <whitebold>…</>: plain text here.
String cleanAbility(String t) => t.replaceAll(RegExp(r'<[^>]*>'), '');
