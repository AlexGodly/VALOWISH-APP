import 'package:flutter/material.dart';

import '../data/game_content.dart';
import '../engine/engine.dart' show fmt;
import '../riot/riot_client.dart';
import 'icons.dart';
import 'profiles.dart';
import 'riot_screens.dart';
import 'theme.dart';
import 'widgets.dart';

String _timeLeft(DateTime? end) {
  if (end == null) return '';
  final d = end.difference(DateTime.now());
  if (d.isNegative) return 'ended';
  return d.inDays > 0 ? '${d.inDays}d ${d.inHours % 24}h' : '${d.inHours}h ${d.inMinutes % 60}m';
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
          ScreenTitle('Battle Pass', eyebrow: act?.actName.isNotEmpty == true ? act!.actName : 'season progress', trailing: act?.actEnd == null
              ? null
              : Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('ACT ENDS IN', style: VText.m(10)),
                  Text(_timeLeft(act!.actEnd), style: VText.d(22, color: VColors.red, weight: FontWeight.w800)),
                ])),
          if (a.needsSignIn)
            _SignInCard(text: 'Your Riot login for ${a.riotId} expired.', again: true)
          else if (r.passError != null)
            Panel(accent: VColors.amber, child: Text(r.passError!, style: VText.b(13, color: VColors.amber)))
          else if (st == null)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
          else ...[
            if (def != null && prog != null)
              _PassChapters(key: ValueKey(def.uuid), def: def, prog: prog, actName: act?.actName ?? '', skinName: skinName, skinIcon: skinIcon)
            else
              const Panel(child: Muted('No Battle Pass found for the current act.')),
            const SizedBox(height: 18),
            _Missions(state: st),
            if (def != null && prog != null) ...[
              const SizedBox(height: 18),
              _AllRewards(def: def, prog: prog, skinName: skinName, skinIcon: skinIcon),
            ],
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
    Named nameOf(ContractLevel l) => s.content.reward(l.type, l.uuid, skinName: widget.skinName, skinIcon: widget.skinIcon);

    final pickedLevel = picked >= 0 ? def.levels[picked] : def.free[-1 - picked];
    final pickedName = nameOf(pickedLevel);
    final pickedDone = picked >= 0 ? picked < level : level > (premium.isEmpty ? 0 : premium.last);
    final chapterLabel = epilogue ? 'Epilogue' : 'Chapter ${chapter + 1}';

    Widget tile(int index, ContractLevel l, {required bool isFree}) {
      final n = nameOf(l);
      final key = isFree ? -1 - index : index;
      final done = isFree ? chapterDone : index < level;
      final current = !isFree && index == level;
      final sel = picked == key;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Column(children: [
            InkWell(
              onTap: () => setState(() => picked = key),
              child: AspectRatio(
                aspectRatio: 0.92,
                child: Container(
                  decoration: ShapeDecoration(
                    color: done ? const Color(0x1458C7A7) : VColors.raised,
                    shape: cutShape(cut: 6, side: BorderSide(color: sel ? VColors.gold : current ? VColors.red : VColors.line, width: sel ? 2 : 1)),
                  ),
                  padding: const EdgeInsets.all(6),
                  child: Stack(children: [
                    Positioned.fill(
                      child: n.icon.isEmpty
                          ? Center(child: Text(n.extra.toUpperCase(), textAlign: TextAlign.center, style: VText.m(8, color: VColors.dim)))
                          : Image.network(n.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                    ),
                    if (done) const Positioned(right: 0, top: 0, child: Icon(Icons.check_circle, size: 14, color: VColors.green)),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(isFree ? 'FREE' : 'LV ${index + 1}',
                style: VText.d(13, color: sel ? VColors.gold : current ? VColors.red : VColors.muted, weight: FontWeight.w800)),
          ]),
        ),
      );
    }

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
        // Preview of the picked reward.
        SizedBox(
          height: 170,
          child: pickedName.icon.isEmpty
              ? Center(child: Text(pickedName.extra.toUpperCase(), style: VText.m(12, color: VColors.dim)))
              : Image.network(pickedName.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
        ),
        const SizedBox(height: 8),
        Text(pickedName.name, textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
        Text(
          [
            picked >= 0 ? 'PREMIUM · LV ${picked + 1}' : 'FREE TRACK',
            pickedName.extra.toUpperCase(),
            if (pickedLevel.amount > 1) '× ${fmt(pickedLevel.amount)}',
            pickedDone ? 'UNLOCKED' : picked >= 0 ? 'LOCKED' : 'COMPLETE $chapterLabel TO UNLOCK'.toUpperCase(),
          ].join(' · '),
          textAlign: TextAlign.center,
          style: VText.m(10, color: pickedDone ? VColors.green : VColors.gold),
        ),
        const SizedBox(height: 16),
        Text(chapterLabel.toUpperCase(), textAlign: TextAlign.center, style: VText.d(20, color: VColors.gold, weight: FontWeight.w800)),
        const SizedBox(height: 8),
        // Chapter dots.
        SizedBox(
          height: 38,
          child: ListView.separated(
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
                      : BoxDecoration(shape: BoxShape.circle, color: done ? const Color(0x2258C7A7) : null, border: Border.all(color: done ? VColors.green : VColors.line)),
                  child: Text(epi ? 'E' : '${i + 1}', style: VText.d(15, color: sel ? VColors.gold : VColors.text, weight: FontWeight.w800)),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        Text('PREMIUM', style: VText.m(11, color: VColors.gold)),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final i in premium) tile(i, def.levels[i], isFree: false),
          for (var k = premium.length; k < 5; k++) const Expanded(child: SizedBox.shrink()),
        ]),
        if (free.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('FREE TRACK', style: VText.m(11)),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final i in free) tile(i, def.free[i], isFree: true),
            for (var k = free.length; k < 5; k++) const Expanded(child: SizedBox.shrink()),
          ]),
        ],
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

class _RewardTile extends StatelessWidget {
  const _RewardTile({required this.level, required this.reward, required this.epilogue});
  final int level;
  final Named reward;
  final bool epilogue;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 120,
        child: Panel(
          cut: 8,
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('LV $level', style: VText.d(14, color: VColors.red, weight: FontWeight.w800)),
              if (epilogue) ...[const SizedBox(width: 4), Text('EPILOGUE', style: VText.m(8, color: VColors.violet))],
            ]),
            Expanded(
              child: Center(
                child: reward.icon.isEmpty
                    ? Text(reward.extra.toUpperCase(), style: VText.m(10, color: VColors.dim), textAlign: TextAlign.center)
                    : Image.network(reward.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
            ),
            Text(reward.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, weight: FontWeight.w600)),
          ]),
        ),
      );
}

class _Missions extends StatelessWidget {
  const _Missions({required this.state});
  final ContractsState state;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final rows = <({MissionDef def, MissionProgress p})>[];
    for (final m in state.missions) {
      final def = s.content.missions[m.id.toLowerCase()];
      if (def != null) rows.add((def: def, p: m));
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    String kind(String t) => t.contains('Weekly') ? 'WEEKLY' : t.contains('Daily') ? 'DAILY' : t.contains('NPE') ? 'ONBOARDING' : 'MISSION';
    // Weekly first, then daily, then the rest; unfinished before finished.
    int order(String k) => const ['WEEKLY', 'DAILY', 'MISSION', 'ONBOARDING'].indexOf(k);
    rows.sort((x, y) {
      final c = order(kind(x.def.type)).compareTo(order(kind(y.def.type)));
      return c != 0 ? c : (x.p.complete ? 1 : 0).compareTo(y.p.complete ? 1 : 0);
    });
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('MISSIONS', style: VText.d(24, weight: FontWeight.w900))),
        if (state.weeklyRefill != null) Text('NEW WEEK IN ${_timeLeft(state.weeklyRefill).toUpperCase()}', style: VText.m(10)),
      ]),
      const SizedBox(height: 8),
      for (final r in rows) ...[
        if (r == rows.first || kind(r.def.type) != kind(rows[rows.indexOf(r) - 1].def.type))
          Padding(padding: const EdgeInsets.only(top: 4, bottom: 6), child: Text('${kind(r.def.type)} MISSIONS', style: VText.m(11, color: VColors.gold))),
        Panel(
          cut: 8,
          accent: r.p.complete ? VColors.green : null,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(kind(r.def.type), style: VText.m(10, color: VColors.red)),
              const Spacer(),
              Text('+${fmt(r.def.xp)} XP', style: VText.d(15, color: VColors.gold, weight: FontWeight.w800)),
            ]),
            const SizedBox(height: 2),
            Text(r.def.title, style: VText.b(14, weight: FontWeight.w600)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Bar(r.p.complete ? 1 : (r.def.target == 0 ? 0 : r.p.progress / r.def.target), r.p.complete ? VColors.green : VColors.red)),
              const SizedBox(width: 10),
              Text(r.p.complete ? 'DONE' : '${fmt(r.p.progress)} / ${fmt(r.def.target)}', style: VText.m(11, color: r.p.complete ? VColors.green : VColors.text)),
            ]),
          ]),
        ),
        const SizedBox(height: 8),
      ],
    ]);
  }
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
                final n = s.content.reward(l.type, l.uuid, skinName: skinName, skinIcon: skinIcon);
                final done = i < prog.level;
                return ListTile(
                  dense: true,
                  leading: SizedBox(
                    width: 44,
                    height: 36,
                    child: n.icon.isEmpty
                        ? Center(child: Text('${i + 1}', style: VText.d(18, color: VColors.muted)))
                        : Image.network(n.icon, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                  title: Text(n.name, style: VText.b(13, weight: FontWeight.w600, color: done ? VColors.muted : VColors.text)),
                  subtitle: Text('LEVEL ${i + 1} · ${n.extra.toUpperCase()}${l.epilogue ? ' · EPILOGUE' : ''}', style: VText.m(10)),
                  trailing: done ? const Icon(Icons.check_circle, color: VColors.green, size: 20) : Text('${fmt(l.xp)} XP', style: VText.m(10)),
                );
              }),
          ],
        ),
      ),
    );
  }
}
