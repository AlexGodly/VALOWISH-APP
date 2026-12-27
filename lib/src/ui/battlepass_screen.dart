import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/game_content.dart';
import '../engine/engine.dart' show fmt;
import '../riot/riot_client.dart';
import '../data/catalog.dart' show Catalog;
import 'cosmetics.dart' show TagChip, kKindNames;
import 'icons.dart';
import 'profiles.dart';
import 'riot_screens.dart';
import 'skin_page.dart' show openSkin;
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';

/// One pass reward, resolved for showing (8.3): the best-quality art for its kind,
/// the player card's three looks, a title's real text, and the item page it opens.
class PassReward {
  PassReward({required this.name, required this.kind, required this.art, this.itemId, this.small = '', this.wide = '', this.tall = '', this.anim = ''});
  final String name, kind, art, small, wide, tall, anim;
  final String? itemId;
  bool get isTitle => kind == 'Player Title';
  bool get isCard => kind == 'Player Card';
}

PassReward passReward(AppScope s, ContractLevel l, {String Function(String)? skinName, String Function(String)? skinIcon}) {
  final n = s.content.reward(l.type, l.uuid, skinName: skinName, skinIcon: skinIcon);
  final c = s.catalog;
  switch (l.type) {
    case 'EquippableSkinLevel':
      final id = c.skinForLevel(l.uuid);
      final it = id == null ? null : c.item(id);
      // The full render is the sharpest picture of a skin.
      final render = it == null || it.chromas.isEmpty ? '' : it.chromas.first.render;
      return PassReward(name: it != null && it.known ? it.name : n.name, kind: 'Weapon Skin', art: render.isNotEmpty ? render : (n.icon.isNotEmpty ? n.icon : it?.icon ?? ''), itemId: id);
    case 'EquippableCharmLevel':
      final id = c.idForRiot('buddies', l.uuid);
      final it = id == null ? null : c.item(id);
      return PassReward(name: it != null && it.known ? it.name : n.name, kind: 'Gun Buddy', art: it != null && it.icon.isNotEmpty ? it.icon : n.icon, itemId: id);
    case 'PlayerCard':
      final it = c.item('playercards:${l.uuid.toLowerCase()}');
      return PassReward(
          name: it.known ? it.name : n.name, kind: 'Player Card', art: it.icon.isNotEmpty ? it.icon : n.icon, itemId: it.known ? it.id : null, small: it.small, wide: it.hero, tall: it.icon);
    case 'Spray':
      final it = c.item('sprays:${l.uuid.toLowerCase()}');
      return PassReward(name: it.known ? it.name : n.name, kind: 'Spray', art: it.icon.isNotEmpty ? it.icon : n.icon, itemId: it.known ? it.id : null, anim: it.hero);
    case 'Title':
      final it = c.item('playertitles:${l.uuid.toLowerCase()}');
      return PassReward(name: it.known ? it.name : n.name, kind: 'Player Title', art: '', itemId: it.known ? it.id : null);
    case 'Currency':
      // The large icon is the clean, sharp Radianite logo.
      return PassReward(name: n.name, kind: 'Currency', art: 'https://media.valorant-api.com/currencies/${l.uuid.toLowerCase()}/largeicon.png', small: n.icon);
    case 'Character':
      return PassReward(name: n.name, kind: 'Agent', art: 'https://media.valorant-api.com/agents/${l.uuid.toLowerCase()}/fullportrait.png', small: n.icon);
    case 'Totem':
    case 'Flex':
    case 'EquippableFlex':
      // Riot calls flex items "Totem" inside contracts.
      return _flex(c, l.uuid, n.name);
  }
  // A reward type Riot adds later: find the item in any cosmetic kind by its id.
  final u = l.uuid.toLowerCase();
  for (final k in const ['flex', 'sprays', 'playercards', 'playertitles']) {
    final it = c.item('$k:$u');
    if (it.known) return k == 'flex' ? _flex(c, u, n.name) : PassReward(name: it.name, kind: kKindNames[k] ?? n.extra, art: it.icon, itemId: it.id);
  }
  final b = c.idForRiot('buddies', l.uuid);
  if (b != null && c.item(b).known) return PassReward(name: c.item(b).name, kind: 'Gun Buddy', art: c.item(b).icon, itemId: b);
  return PassReward(name: n.name, kind: n.extra, art: n.icon);
}

PassReward _flex(Catalog c, String uuid, String fallback) {
  final it = c.item('flex:${uuid.toLowerCase()}');
  final icon = it.icon.isNotEmpty ? it.icon : 'https://media.valorant-api.com/flex/${uuid.toLowerCase()}/displayicon.png';
  return PassReward(name: it.known ? it.name : (fallback == 'Totem' || fallback.isEmpty ? 'Flex' : fallback), kind: 'Flex', art: icon, itemId: 'flex:${uuid.toLowerCase()}');
}

/// A reward's picture: right fit for its kind, never cropped, with fallbacks.
class PassArt extends StatelessWidget {
  const PassArt(this.r, {super.key, this.big = false, this.view = 'card'});
  final PassReward r;
  final bool big;
  /// For player cards: 'pfp', 'banner' or 'card'.
  final String view;
  @override
  Widget build(BuildContext context) {
    if (r.isTitle) {
      return Center(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: big ? 22 : 8, vertical: big ? 14 : 8),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [VColor(0xFF2B3644), VColor(0xFF151C24)]),
            border: Border.all(color: VColors.gold.withValues(alpha: 0.6)),
          ),
          child: Text(r.name.toUpperCase(), textAlign: TextAlign.center, maxLines: big ? 2 : 3, overflow: TextOverflow.ellipsis,
              style: VText.d(big ? 30 : 15, weight: FontWeight.w900, color: VColors.gold)),
        ),
      );
    }
    var src = r.art;
    if (r.isCard) src = view == 'pfp' ? (r.small.isNotEmpty ? r.small : r.art) : view == 'banner' ? (r.wide.isNotEmpty ? r.wide : r.art) : (r.tall.isNotEmpty ? r.tall : r.art);
    if (src.isEmpty) return Center(child: Text(r.kind.toUpperCase(), style: VText.m(9, color: VColors.dim)));
    final fallbacks = [if (r.small.isNotEmpty && r.small != src) r.small];
    return webImage(src, fit: BoxFit.contain, fallbacks: fallbacks, filterQuality: FilterQuality.high, errorBuilder: (_, __, ___) => const SizedBox.shrink());
  }
}

Future<void> openPassReward(BuildContext context, PassReward r) async {
  if (r.itemId == null) {
    toast(context, '${r.kind}s have no page of their own.');
    return;
  }
  await openSkin(context, r.itemId!);
}

/// Battle Pass level, rewards and missions from your Riot account.
class BattlePassScreen extends StatelessWidget {
  const BattlePassScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final r = s.riot;
      final a = riotLive(s) ? r.active : null;
      if (a == null) {
        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
          const ScreenTitle('Battle Pass', eyebrow: 'season progress'),
          s.data.isRiotProfile
              ? _SignInCard(text: '${s.data.profileName} isn\'t signed in on this device. Sign in to see its Battle Pass.')
              : r.accounts.isEmpty
                  ? const _SignInCard(text: 'Sign in with Riot to see your Battle Pass level, the next rewards and your weekly missions.')
                  : const _SignInCard(text: 'The Battle Pass belongs to a Riot profile. Switch to one to see it.', switchProfile: true),
        ]);
      }
      if (r.contractsState == null && !r.passBusy && r.passError == null && !a.needsSignIn) {
        WidgetsBinding.instance.addPostFrameCallback((_) => r.loadBattlePass(s.content));
      }
      final st = r.profileFor == a.puuid ? r.contractsState : null;
      final act = r.act;
      ContractDef? def;
      ContractProgress? prog;
      if (st != null) {
        def = s.content.contractForAct(act?.actId ?? '');
        if (def != null) {
          for (final c in st.contracts) {
            if (c.contractId.toLowerCase() == def.uuid.toLowerCase()) prog = c;
          }
        }
      }
      String skinName(String levelId) => s.catalog.item(s.catalog.skinForLevel(levelId) ?? levelId).name;
      String skinIcon(String levelId) => s.catalog.item(s.catalog.skinForLevel(levelId) ?? levelId).icon;
      return RefreshIndicator(
        color: VColors.red,
        onRefresh: () => r.loadBattlePass(s.content, force: true),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
          const ScreenTitle('Battle Pass', eyebrow: 'season progress'),
          if (a.needsSignIn)
            _SignInCard(text: 'Your Riot login for ${a.riotId} expired.', again: true)
          else if (r.passError != null)
            Panel(accent: VColors.amber, child: Text(r.passError!, style: VText.b(13, color: VColors.amber)))
          else if (st == null)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
          else ...[
            if (def != null && prog != null) ...[
              _TopCard(
                def: def,
                prog: prog,
                actName: act?.actName.isNotEmpty == true ? act!.actName : def.name,
                actEnd: act?.actEnd,
                onRewards: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => _RewardsScreen(def: def!, prog: prog!, actName: act?.actName ?? '', skinName: skinName, skinIcon: skinIcon))),
              ),
              const SizedBox(height: 14),
              _Planner(def: def, prog: prog, actEnd: act?.actEnd, weeks: _weeks(s.content, st, act?.actStart, act?.actEnd)),
            ] else
              const Panel(child: Muted('No Battle Pass found for the current act.')),
            const SizedBox(height: 18),
            _CurrentMissions(weeks: _weeks(s.content, st, act?.actStart, act?.actEnd), nextWeek: st.weeklyRefill),
            const SizedBox(height: 18),
            _DailyCheckpoints(milestones: r.dailyTicket),
            const SizedBox(height: 18),
            _AllWeeks(weeks: _weeks(s.content, st, act?.actStart, act?.actEnd), nextWeek: st.weeklyRefill),
          ],
        ]),
      );
    });
  }
}

class _SignInCard extends StatelessWidget {
  const _SignInCard({required this.text, this.again = false, this.switchProfile = false});
  final String text;
  final bool again, switchProfile;
  @override
  Widget build(BuildContext context) => Panel(
        accent: VColors.red,
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const VIcon(VGlyph.battlepass, size: 34, color: VColors.red, active: true),
          const SizedBox(height: 10),
          Text(text, style: VText.b(14)),
          const SizedBox(height: 12),
          switchProfile
              ? FilledButton(onPressed: () => showProfileSwitcher(context), child: const Text('SWITCH PROFILE'))
              : FilledButton(onPressed: () => riotSignIn(context, newAccount: !again), child: Text(again ? 'SIGN IN AGAIN' : 'SIGN IN WITH RIOT')),
        ]),
      );
}

/// The pass by chapter, like the game: level and XP on top, a big preview of the
/// picked reward, chapter dots, then the Premium and Free tracks of that chapter.
class _PassChapters extends StatefulWidget {
  const _PassChapters({super.key, required this.def, required this.prog, required this.actName, required this.skinName, required this.skinIcon});
  final ContractDef def;
  final ContractProgress prog;
  final String actName;
  final String Function(String) skinName, skinIcon;
  @override
  State<_PassChapters> createState() => _PassChaptersState();
}

class _PassChaptersState extends State<_PassChapters> {
  late int chapter;
  /// The picked reward: premium level index, or a free reward index (negative: -1 - i).
  late int picked;
  String cardView = 'card';
  bool sprayAnim = false;
  int variant = 0;

  @override
  void initState() {
    super.initState();
    final lv = widget.prog.level.clamp(0, widget.def.levels.length - 1);
    picked = lv;
    chapter = widget.def.levels.isEmpty ? 0 : widget.def.levels[lv].chapter;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final def = widget.def, prog = widget.prog;
    final total = def.levels.length;
    final level = prog.level;
    final next = level < total ? def.levels[level] : null;
    final need = next?.xp ?? 0;
    final pct = need == 0 ? 1.0 : (prog.xpTowardNext / need).clamp(0.0, 1.0);
    var totalXp = prog.xpTowardNext;
    for (var i = 0; i < level && i < total; i++) {
      totalXp += def.levels[i].xp;
    }
    final chapters = def.chapters;
    final premium = [for (var i = 0; i < total; i++) if (def.levels[i].chapter == chapter) i];
    final free = [for (var i = 0; i < def.free.length; i++) if (def.free[i].chapter == chapter) i];
    final chapterDone = premium.isNotEmpty && level > premium.last;
    final epilogue = premium.isNotEmpty && def.levels[premium.first].epilogue;
    for (final k in const ['skins', 'buddies', 'playercards', 'sprays', 'playertitles']) {
      s.catalog.ensure(k);
    }
    PassReward rewardOf(ContractLevel l) => passReward(s, l, skinName: widget.skinName, skinIcon: widget.skinIcon);

    final pickedLevel = picked >= 0 ? def.levels[picked] : def.free[-1 - picked];
    final pr = rewardOf(pickedLevel);
    final pickedDone = picked >= 0 ? picked < level : level > (premium.isEmpty ? 0 : premium.last);
    final chapterLabel = epilogue ? 'Epilogue' : 'Chapter ${chapter + 1}';
    final width = MediaQuery.sizeOf(context).width;
    final desk = width >= 840;

    Widget tile(int index, ContractLevel l, {required bool isFree, required double w}) {
      final r = rewardOf(l);
      final key = isFree ? -1 - index : index;
      final done = isFree ? chapterDone : index < level;
      final current = !isFree && index == level;
      final sel = picked == key;
      return SizedBox(
        width: w,
        child: Column(children: [
          Material(
            color: done ? const VColor(0x1458C7A7) : VColors.raised,
            shape: cutShape(cut: 6, side: BorderSide(color: sel ? VColors.gold : current ? VColors.red : VColors.line, width: sel ? 2 : 1)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => setState(() {
                picked = key;
                variant = 0;
              }),
              // Hold (or right-click) opens the item's page.
              onLongPress: () => openPassReward(context, r),
              onSecondaryTap: () => openPassReward(context, r),
              child: SizedBox(
                height: w,
                child: Stack(children: [
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.all(r.isCard ? 0 : w * 0.08),
                      // Cards are square like the rest: their picture art.
                      child: r.isCard && r.small.isNotEmpty ? webImage(r.small, fit: BoxFit.cover, filterQuality: FilterQuality.high) : PassArt(r),
                    ),
                  ),
                  if (done) const Positioned(right: 4, top: 4, child: Icon(Icons.check_circle, size: 16, color: VColors.green)),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(isFree ? 'FREE' : 'LV ${index + 1}', style: VText.d(13, color: sel ? VColors.gold : current ? VColors.red : VColors.muted, weight: FontWeight.w800)),
          Text(r.kind.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(7)),
        ]),
      );
    }

    // Premium and free on one line, like the game: premium first, then the free track.
    Widget tracks() => LayoutBuilder(builder: (context, box) {
          final n = premium.length + free.length;
          const gap = 8.0, split = 24.0;
          final fit = (box.maxWidth - (n - 1) * gap - (free.isEmpty ? 0 : split)) / (n == 0 ? 1 : n);
          final w = fit.clamp(84.0, 150.0);
          Widget group(String label, Color color, List<Widget> tiles) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(label, style: VText.m(11, color: color)),
                const SizedBox(height: 6),
                Row(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  for (final (k, tw) in tiles.indexed) Padding(padding: EdgeInsets.only(left: k == 0 ? 0 : gap), child: tw),
                ]),
              ]);
          final row = Row(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            group('PREMIUM', VColors.gold, [for (final i in premium) tile(i, def.levels[i], isFree: false, w: w)]),
            if (free.isNotEmpty) ...[
              Container(width: 1, height: w + 40, margin: const EdgeInsets.symmetric(horizontal: (split - 1) / 2), color: VColors.line),
              group('FREE TRACK', VColors.muted, [for (final i in free) tile(i, def.free[i], isFree: true, w: w)]),
            ],
          ]);
          // Narrow screens: the line scrolls sideways instead of shrinking the rewards.
          return fit < 84 ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: row) : Center(child: row);
        });

    final previewH = desk ? 230.0 : 170.0;
    final chromas = pr.kind == 'Weapon Skin' && pr.itemId != null ? s.catalog.item(pr.itemId!).chromas : const [];
    if (variant >= chromas.length) variant = 0;
    return Panel(
      tint: VColors.red,
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.actName.isNotEmpty) Text(widget.actName.toUpperCase(), textAlign: TextAlign.center, style: VText.m(11, color: VColors.red)),
        Text('LEVEL $level / $total', textAlign: TextAlign.center, style: VText.d(30, color: VColors.gold, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        Bar(next == null ? 1 : pct.toDouble(), VColors.gold),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: Text(next == null ? 'EVERY LEVEL DONE' : 'NEXT LEVEL ${fmt(prog.xpTowardNext)} / ${fmt(need)} XP', style: VText.m(10, color: next == null ? VColors.green : VColors.text))),
          Text('TOTAL ${fmt(totalXp)} XP', style: VText.m(10)),
        ]),
        const SizedBox(height: 14),
        // The picked reward, big, like the game's reward preview.
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SizedBox(
              height: pr.isCard && cardView == 'card' ? previewH * 1.25 : previewH,
              child: pr.anim.isNotEmpty && sprayAnim
                  ? webImage(pr.anim, fit: BoxFit.contain)
                  : chromas.length > 1 && variant > 0 && chromas[variant].render.isNotEmpty
                      ? webImage(chromas[variant].render, fit: BoxFit.contain, filterQuality: FilterQuality.high)
                      : PassArt(pr, big: true, view: cardView),
            ),
          ),
        ),
        if (pr.isCard)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Center(
              child: SizedBox(
                width: 330,
                child: CutTabs(tabs: const [('pfp', 'Picture'), ('banner', 'Banner'), ('card', 'Card')], value: cardView, onChanged: (v) => setState(() => cardView = v)),
              ),
            ),
          ),
        // A skin's variants (chromas): tap one to see it.
        if (chromas.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
              for (final (i, ch) in chromas.indexed)
                Tooltip(
                  message: ch.name,
                  child: InkWell(
                    onTap: () => setState(() => variant = i),
                    child: Container(
                      width: 40,
                      height: 40,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(border: Border.all(color: variant == i ? VColors.gold : VColors.line, width: variant == i ? 2 : 1)),
                      child: ch.swatch.isEmpty ? Center(child: Text('${i + 1}', style: VText.d(14))) : webImage(ch.swatch, fit: BoxFit.cover),
                    ),
                  ),
                ),
            ]),
          ),
        if (chromas.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(variant == 0 ? 'BASE · ${chromas.length - 1} VARIANT${chromas.length == 2 ? '' : 'S'}' : 'VARIANT $variant · ${chromas[variant].name}'.toUpperCase(), textAlign: TextAlign.center, style: VText.m(9, color: VColors.gold)),
          ),
        if (pr.anim.isNotEmpty)
          Center(child: TextButton.icon(onPressed: () => setState(() => sprayAnim = !sprayAnim), icon: Icon(sprayAnim ? Icons.image_outlined : Icons.play_circle_outline, size: 18), label: Text(sprayAnim ? 'STILL' : 'ANIMATED'))),
        const SizedBox(height: 8),
        Text(pr.name, textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
        Text(
          [
            picked >= 0 ? 'PREMIUM · LV ${picked + 1}' : 'FREE TRACK',
            pr.kind.toUpperCase(),
            if (pickedLevel.amount > 1) '× ${fmt(pickedLevel.amount)}',
            pickedDone ? 'UNLOCKED' : picked >= 0 ? 'LOCKED' : 'COMPLETE $chapterLabel TO UNLOCK'.toUpperCase(),
          ].join(' · '),
          textAlign: TextAlign.center,
          style: VText.m(10, color: pickedDone ? VColors.green : VColors.gold),
        ),
        if (pr.itemId != null)
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(onPressed: () => openPassReward(context, pr), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('OPEN PAGE')),
            ),
          ),
        const SizedBox(height: 16),
        Text(chapterLabel.toUpperCase(), textAlign: TextAlign.center, style: VText.d(20, color: VColors.gold, weight: FontWeight.w800)),
        const SizedBox(height: 8),
        // Chapter dots.
        SizedBox(
          height: 38,
          child: Center(
            child: ListView.separated(
              shrinkWrap: true,
              scrollDirection: Axis.horizontal,
              itemCount: chapters,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (c, i) {
                final sel = i == chapter;
                final first = def.levels.indexWhere((l) => l.chapter == i);
                final last = def.levels.lastIndexWhere((l) => l.chapter == i);
                final done = last >= 0 && level > last;
                final epi = first >= 0 && def.levels[first].epilogue;
                return InkWell(
                  onTap: () => setState(() {
                    chapter = i;
                    picked = first < 0 ? picked : (level >= first && level <= last ? level : first);
                  }),
                  child: Container(
                    width: 38,
                    alignment: Alignment.center,
                    decoration: sel
                        ? ShapeDecoration(shape: cutShape(cut: 6, side: const BorderSide(color: VColors.gold, width: 2)))
                        : BoxDecoration(shape: BoxShape.circle, color: done ? const VColor(0x2258C7A7) : null, border: Border.all(color: done ? VColors.green : VColors.line)),
                    child: Text(epi ? 'E' : '${i + 1}', style: VText.d(15, color: sel ? VColors.gold : VColors.text, weight: FontWeight.w800)),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 14),
        tracks(),
        const SizedBox(height: 6),
        const Center(child: Muted('Tap a reward to see it · hold or right-click to open its page', size: 10)),
      ]),
    );
  }
}

/// A thin glowing progress bar.
class Bar extends StatelessWidget {
  const Bar(this.value, this.color, {super.key});
  final double value;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 8,
        child: Stack(children: [
          Container(color: VColors.raised),
          FractionallySizedBox(
            widthFactor: value.isNaN ? 0 : value.clamp(0.0, 1.0),
            child: Container(decoration: BoxDecoration(
              gradient: LinearGradient(colors: [color.withValues(alpha: 0.7), color]),
              boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 8)],
            )),
          ),
        ]),
      );
}

class _AllRewards extends StatelessWidget {
  const _AllRewards({required this.def, required this.prog, required this.skinName, required this.skinIcon});
  final ContractDef def;
  final ContractProgress prog;
  final String Function(String) skinName, skinIcon;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: Panel(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          title: Text('ALL REWARDS · ${def.levels.length}', style: VText.d(18, weight: FontWeight.w800)),
          iconColor: VColors.red,
          collapsedIconColor: VColors.muted,
          children: [
            for (var i = 0; i < def.levels.length; i++)
              Builder(builder: (context) {
                final l = def.levels[i];
                final r = passReward(s, l, skinName: skinName, skinIcon: skinIcon);
                final done = i < prog.level;
                return ListTile(
                  onTap: r.itemId == null ? null : () => openPassReward(context, r),
                  leading: SizedBox(width: r.isTitle ? 90 : 64, height: r.isCard ? 64 : 44, child: r.isCard && r.tall.isNotEmpty ? webImage(r.tall, fit: BoxFit.contain) : PassArt(r)),
                  title: Text(r.name, style: VText.b(13, weight: FontWeight.w700, color: done ? VColors.muted : VColors.text)),
                  subtitle: Text('LEVEL ${i + 1} · ${r.kind.toUpperCase()}${l.epilogue ? ' · EPILOGUE' : ''}', style: VText.m(10)),
                  trailing: done ? const Icon(Icons.check_circle, color: VColors.green, size: 20) : Text('${fmt(l.xp)} XP', style: VText.m(10)),
                );
              }),
          ],
        ),
      ),
    );
  }
}


/// A countdown that ticks every second ("30d 19:40:38").
class _Tick extends StatefulWidget {
  const _Tick({required this.end, required this.builder});
  final DateTime? end;
  final Widget Function(String left) builder;
  @override
  State<_Tick> createState() => _TickState();
}

class _TickState extends State<_Tick> {
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final end = widget.end;
    if (end == null) return const SizedBox.shrink();
    var d = end.difference(DateTime.now());
    if (d.isNegative) d = Duration.zero;
    String two(int v) => v.toString().padLeft(2, '0');
    return widget.builder('${d.inDays > 0 ? '${d.inDays}d ' : ''}${two(d.inHours % 24)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}');
  }
}

/// One mission of a week, with its state.
class _WeekMission {
  _WeekMission(this.def, this.progress, this.done);
  final MissionDef def;
  final int progress;
  final bool done;
}

/// A week of the act's weekly missions.
class _Week {
  _Week(this.number, this.start, this.missions);
  final int number;
  final DateTime start;
  final List<_WeekMission> missions;
  bool get locked => start.isAfter(DateTime.now());
  bool get done => !locked && missions.every((m) => m.done);
  int get xp => missions.fold(0, (a, m) => a + m.def.xp);
}

/// Groups the act's weekly missions by the day they unlock. Missions of a past
/// week that Riot no longer lists as active are done (unfinished ones carry over).
List<_Week> _weeks(GameContent content, ContractsState st, DateTime? actStart, DateTime? actEnd) {
  final active = {for (final m in st.missions) m.id.toLowerCase(): m};
  final from = actStart?.subtract(const Duration(days: 1)) ?? actEnd?.subtract(const Duration(days: 90));
  final byDay = <String, List<MissionDef>>{};
  for (final m in content.missions.values) {
    final at = m.activation;
    if (!m.weekly || at == null) continue;
    if (from != null && at.isBefore(from)) continue;
    if (actEnd != null && !at.isBefore(actEnd)) continue;
    final key = '${at.year}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')}';
    byDay.putIfAbsent(key, () => []).add(m);
  }
  final keys = byDay.keys.toList()..sort();
  return [
    for (var i = 0; i < keys.length; i++)
      _Week(i + 1, byDay[keys[i]]!.first.activation!, [
        for (final m in byDay[keys[i]]!)
          () {
            final p = active[m.uuid.toLowerCase()];
            final locked = m.activation!.isAfter(DateTime.now());
            return _WeekMission(m, p?.progress ?? (locked ? 0 : m.target), !locked && (p == null || p.complete));
          }(),
      ]),
  ];
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Act, countdown, level, XP and the way into every reward.
class _TopCard extends StatelessWidget {
  const _TopCard({required this.def, required this.prog, required this.actName, required this.actEnd, required this.onRewards});
  final ContractDef def;
  final ContractProgress prog;
  final String actName;
  final DateTime? actEnd;
  final VoidCallback onRewards;
  @override
  Widget build(BuildContext context) {
    final total = def.levels.length;
    final level = prog.level;
    final next = level < total ? def.levels[level] : null;
    final need = next?.xp ?? (total == 0 ? 0 : def.levels.last.xp);
    final pct = next == null ? 1.0 : (need == 0 ? 0.0 : (prog.xpTowardNext / need).clamp(0.0, 1.0));
    return Panel(
      tint: VColors.red,
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(actName.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(11, color: VColors.text))),
              _Tick(end: actEnd, builder: (left) => Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.hourglass_bottom, size: 15, color: VColors.muted),
                    const SizedBox(width: 4),
                    Text(left, style: VText.m(12, color: VColors.text)),
                  ])),
            ]),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              // The level inside a ring of four checkpoints, like the game's pass.
              SizedBox(
                width: 78,
                height: 78,
                child: CustomPaint(
                  painter: _CheckpointRing(pct.toDouble()),
                  child: Center(child: Text('$level', style: VText.d(34, weight: FontWeight.w900, height: 0.9))),
                ),
              ),
              Padding(padding: const EdgeInsets.only(left: 8, bottom: 6), child: Text('/ $total', style: VText.d(24, color: VColors.muted))),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('${fmt(next == null ? 0 : prog.xpTowardNext)} / ${fmt(need)} XP', style: VText.m(12, color: VColors.text)),
              ),
            ]),
            const SizedBox(height: 12),
            Bar(pct.toDouble(), VColors.red),
          ]),
        ),
        const Divider(height: 1),
        InkWell(
          onTap: onRewards,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Row(children: [
              Expanded(child: Text('VIEW ALL REWARDS', style: VText.d(16, weight: FontWeight.w800, spacing: 1))),
              const Icon(Icons.chevron_right, color: VColors.muted),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Four arcs around the level: each one fills as you pass a quarter of the
/// XP to the next level.
class _CheckpointRing extends CustomPainter {
  _CheckpointRing(this.pct);
  final double pct;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(4, 4, size.width - 8, size.height - 8);
    const gap = 0.14;
    const quarter = 3.14159265 / 2;
    for (var i = 0; i < 4; i++) {
      final start = -3.14159265 / 2 + i * quarter + gap / 2;
      const sweep = quarter - gap;
      final fill = ((pct - i * 0.25) / 0.25).clamp(0.0, 1.0);
      canvas.drawArc(r, start, sweep, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..color = VColors.line);
      if (fill > 0) {
        canvas.drawArc(r, start, sweep * fill, false, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..color = fill >= 1 ? VColors.red : VColors.gold);
      }
    }
  }

  @override
  bool shouldRepaint(_CheckpointRing old) => old.pct != pct;
}

/// How much XP a day finishes the pass before the act ends.
class _Planner extends StatelessWidget {
  const _Planner({required this.def, required this.prog, required this.actEnd, required this.weeks});
  final ContractDef def;
  final ContractProgress prog;
  final DateTime? actEnd;
  final List<_Week> weeks;
  @override
  Widget build(BuildContext context) {
    final total = def.levels.length;
    var left = 0;
    for (var i = prog.level; i < total; i++) {
      left += def.levels[i].xp;
    }
    if (prog.level < total) left -= prog.xpTowardNext;
    final done = prog.level >= total || left <= 0;
    final days = actEnd == null ? 0 : (actEnd!.difference(DateTime.now()).inHours / 24).ceil().clamp(1, 999);
    final missionXp = weeks.expand((w) => w.missions).where((m) => !m.done).fold(0, (a, m) => a + m.def.xp);
    final missionsLeft = weeks.expand((w) => w.missions).where((m) => !m.done).length;
    final perDay = days == 0 ? 0 : ((left - missionXp).clamp(0, 1 << 31) / days).ceil();
    Widget line(IconData icon, Color color, String text) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: VText.b(14, weight: FontWeight.w600))),
          ]),
        );
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.calendar_month, color: VColors.red, size: 22),
          const SizedBox(width: 8),
          Text('PLANNER', style: VText.d(20, weight: FontWeight.w900)),
        ]),
        if (done)
          line(Icons.check_circle, VColors.green, 'You\'ve reached the last level.')
        else ...[
          line(Icons.trending_up, VColors.gold, '${fmt(left)} XP to the last level${days > 0 ? ' in $days day${days == 1 ? '' : 's'}' : ''}.'),
          if (missionsLeft > 0) line(Icons.flag_outlined, VColors.text, '$missionsLeft weekly mission${missionsLeft == 1 ? '' : 's'} left, worth ${fmt(missionXp)} XP.'),
          if (days > 0) line(Icons.today, VColors.text, perDay <= 0 ? 'Weekly missions alone get you there.' : 'Play about ${fmt(perDay)} XP a day on top of them.'),
        ],
        const Divider(height: 22),
        // Your own goal: reach level X before the act ends.
        ValueListenableBuilder<int>(
          valueListenable: _BpGoal.target,
          builder: (context, goal, _) {
            _BpGoal.load();
            final g = goal.clamp(0, total);
            var need = 0;
            for (var i = prog.level; i < g; i++) {
              need += def.levels[i].xp;
            }
            if (prog.level < g) need -= prog.xpTowardNext;
            final perGoal = days == 0 ? 0 : (need.clamp(0, 1 << 31) / days).ceil();
            return Row(children: [
              const Icon(Icons.flag, color: VColors.red, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  g <= 0
                      ? 'Set a goal level to see the XP a day it takes.'
                      : need <= 0
                          ? 'Goal reached: level $g.'
                          : 'Goal level $g: ${fmt(need)} XP to go${days > 0 ? ', about ${fmt(perGoal)} XP a day' : ''}.',
                  style: VText.b(14, weight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final v = await askText(context, title: 'GOAL LEVEL', initial: g > 0 ? '$g' : '', number: true, hint: '1 – $total');
                  final n = int.tryParse((v ?? '').trim());
                  if (n != null) _BpGoal.set(n.clamp(0, total));
                },
                child: Text(g > 0 ? 'CHANGE' : 'SET GOAL'),
              ),
            ]);
          },
        ),
      ]),
    );
  }
}

/// The Battle Pass goal level, kept on this device.
class _BpGoal {
  static final ValueNotifier<int> target = ValueNotifier(0);
  static bool _loaded = false;
  static void load() {
    if (_loaded) return;
    _loaded = true;
    SharedPreferences.getInstance().then((p) => target.value = p.getInt('valowish_bp_goal') ?? 0);
  }

  static void set(int v) {
    target.value = v;
    SharedPreferences.getInstance().then((p) => p.setInt('valowish_bp_goal', v));
  }
}

/// Four rings that fill with round wins (4 wins each, 16 a day).
class _DailyCheckpoints extends StatelessWidget {
  const _DailyCheckpoints({required this.milestones});
  final List<int>? milestones;
  @override
  Widget build(BuildContext context) {
    final m = [...(milestones ?? const <int>[]), 0, 0, 0, 0].take(4).toList();
    final wins = m.fold(0, (a, b) => a + b.clamp(0, 4));
    final full = m.where((x) => x >= 4).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('DAILY CHECKPOINTS', style: VText.d(22, weight: FontWeight.w900)),
      const SizedBox(height: 8),
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            for (var i = 0; i < 4; i++)
              SizedBox(
                width: 62,
                height: 62,
                child: Stack(alignment: Alignment.center, children: [
                  SizedBox.expand(child: CircularProgressIndicator(value: m[i].clamp(0, 4) / 4, strokeWidth: 6, backgroundColor: VColors.raised,
                      color: m[i] >= 4 ? VColors.green : VColors.red)),
                  m[i] >= 4
                      ? const Icon(Icons.check, color: VColors.green, size: 26)
                      : Text('${i + 1}', style: VText.d(22, weight: FontWeight.w800, color: VColors.text)),
                ]),
              ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            const Icon(Icons.emoji_events_outlined, size: 18, color: VColors.muted),
            const SizedBox(width: 6),
            Expanded(child: Text(milestones == null ? 'Riot didn\'t send today\'s progress.' : '$wins / 16 rounds won today', style: VText.b(14, color: VColors.text))),
            Text('$full/4', style: VText.m(12, color: VColors.text)),
          ]),
        ]),
      ),
    ]);
  }
}

/// This week's missions (and unfinished ones carried over), with progress.
class _CurrentMissions extends StatelessWidget {
  const _CurrentMissions({required this.weeks, required this.nextWeek});
  final List<_Week> weeks;
  final DateTime? nextWeek;
  @override
  Widget build(BuildContext context) {
    final open = [
      for (final w in weeks.where((w) => !w.locked))
        for (final m in w.missions.where((m) => !m.done)) (w, m),
    ];
    final xp = open.fold(0, (a, e) => a + e.$2.def.xp);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('WEEKLY MISSIONS', style: VText.d(22, weight: FontWeight.w900))),
        if (open.isNotEmpty) Text('${fmt(xp)} XP LEFT', style: VText.m(11, color: VColors.gold)),
      ]),
      const SizedBox(height: 8),
      Panel(
        child: open.isEmpty
            ? Row(children: [
                const Icon(Icons.check_circle, color: VColors.green),
                const SizedBox(width: 10),
                Expanded(child: Text(weeks.isEmpty ? 'No weekly missions found for this act yet.' : 'Every unlocked weekly mission is done.', style: VText.b(14))),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (w, m) in open)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(child: Text(m.def.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w600))),
                        if (w != weeks.where((x) => !x.locked).last) Padding(padding: const EdgeInsets.only(right: 8), child: TagChip('WEEK ${w.number}', color: VColors.amber)),
                        Text('${fmt(m.def.xp)} XP', style: VText.m(11, color: VColors.gold)),
                      ]),
                      const SizedBox(height: 4),
                      Row(children: [
                        Expanded(child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: m.def.target == 0 ? 0 : (m.progress / m.def.target).clamp(0, 1).toDouble(),
                            minHeight: 6, backgroundColor: VColors.line, color: VColors.red),
                        )),
                        const SizedBox(width: 8),
                        Text('${fmt(m.progress)}/${fmt(m.def.target)}', style: VText.m(10)),
                      ]),
                    ]),
                  ),
                if (nextWeek != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _Tick(end: nextWeek, builder: (left) => Text('New missions in $left', style: VText.b(12, color: VColors.muted))),
                  ),
              ]),
      ),
    ]);
  }
}

/// Weeks 1–12 with their missions, folding open like ValBuddy.
class _AllWeeks extends StatefulWidget {
  const _AllWeeks({required this.weeks, required this.nextWeek});
  final List<_Week> weeks;
  final DateTime? nextWeek;
  @override
  State<_AllWeeks> createState() => _AllWeeksState();
}

class _AllWeeksState extends State<_AllWeeks> {
  final Set<int> open = {};
  @override
  Widget build(BuildContext context) {
    final weeks = widget.weeks;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('ALL WEEKS', style: VText.d(22, weight: FontWeight.w900))),
        _Tick(end: widget.nextWeek, builder: (left) => Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.schedule, size: 15, color: VColors.muted),
              const SizedBox(width: 4),
              Text('Next week in $left', style: VText.b(13, color: VColors.muted)),
            ])),
      ]),
      const SizedBox(height: 8),
      if (weeks.isEmpty)
        const Panel(child: Muted('No weekly missions found for this act yet.'))
      else
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final w in weeks) ...[
              if (w != weeks.first) const Divider(height: 1),
              InkWell(
                onTap: () => setState(() => open.contains(w.number) ? open.remove(w.number) : open.add(w.number)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
                  child: Row(children: [
                    w.done
                        ? const Icon(Icons.check_circle, color: VColors.green, size: 24)
                        : w.locked
                            ? const Icon(Icons.lock, color: VColors.muted, size: 22)
                            : const Icon(Icons.radio_button_unchecked, color: VColors.red, size: 24),
                    const SizedBox(width: 12),
                    Text('WEEK ${w.number}', style: VText.d(18, weight: FontWeight.w800)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(
                      w.done ? 'Done' : w.locked ? 'From ${_months[w.start.month - 1]} ${w.start.day}' : '${w.missions.where((m) => m.done).length}/${w.missions.length} done',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: VText.b(14, color: VColors.muted),
                    )),
                    Text('${fmt(w.xp)} XP', style: VText.m(12, color: VColors.gold)),
                    Icon(open.contains(w.number) ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
                  ]),
                ),
              ),
              if (open.contains(w.number))
                Padding(
                  padding: const EdgeInsets.fromLTRB(50, 0, 14, 12),
                  child: Column(children: [
                    for (final m in w.missions)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(children: [
                          m.done
                              ? const Icon(Icons.check, size: 18, color: VColors.green)
                              : w.locked
                                  ? const Icon(Icons.circle, size: 7, color: VColors.muted)
                                  : SizedBox(width: 18, height: 18, child: CircularProgressIndicator(
                                      value: m.def.target == 0 ? 0 : (m.progress / m.def.target).clamp(0, 1).toDouble(), strokeWidth: 3,
                                      backgroundColor: VColors.raised, color: VColors.red)),
                          const SizedBox(width: 10),
                          Expanded(child: Text('${m.def.title}${m.def.target > 1 ? ' · ${fmt(m.def.target)}' : ''}',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, color: m.done ? VColors.muted : VColors.text))),
                          if (!m.done && !w.locked && m.def.target > 1)
                            Padding(padding: const EdgeInsets.only(right: 8), child: Text('${fmt(m.progress)}/${fmt(m.def.target)}', style: VText.m(10))),
                          Text('${fmt(m.def.xp)} XP', style: VText.m(11)),
                        ]),
                      ),
                  ]),
                ),
            ],
          ]),
        ),
    ]);
  }
}

/// "View All Rewards": the pass by chapter, then every reward in a list.
class _RewardsScreen extends StatelessWidget {
  const _RewardsScreen({required this.def, required this.prog, required this.actName, required this.skinName, required this.skinIcon});
  final ContractDef def;
  final ContractProgress prog;
  final String actName;
  final String Function(String) skinName, skinIcon;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('ALL REWARDS', style: VText.d(22, weight: FontWeight.w900))),
        body: VBackground(
          // Kept to a comfortable width on desktop, like the game's pass screen.
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
                _PassChapters(key: ValueKey(def.uuid), def: def, prog: prog, actName: actName, skinName: skinName, skinIcon: skinIcon),
                const SizedBox(height: 18),
                _AllRewards(def: def, prog: prog, skinName: skinName, skinIcon: skinIcon),
              ]),
            ),
          ),
        ),
      );
}
