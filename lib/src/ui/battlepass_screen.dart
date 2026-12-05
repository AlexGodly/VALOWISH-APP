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
              _PassHero(def: def, prog: prog, skinName: skinName, skinIcon: skinIcon)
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

class _PassHero extends StatelessWidget {
  const _PassHero({required this.def, required this.prog, required this.skinName, required this.skinIcon});
  final ContractDef def;
  final ContractProgress prog;
  final String Function(String) skinName, skinIcon;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final total = def.levels.where((l) => !l.epilogue).length;
    final level = prog.level;
    final next = level < def.levels.length ? def.levels[level] : null;
    final need = next?.xp ?? 0;
    final pct = need == 0 ? 1.0 : (prog.xpTowardNext / need).clamp(0.0, 1.0);
    final upcoming = def.levels.skip(level).take(6).toList();
    return Panel(
      tint: VColors.red,
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(def.name.toUpperCase(), style: VText.m(11, color: VColors.red)),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('$level', style: VText.d(64, weight: FontWeight.w900, height: 0.9)),
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 6),
            child: Text('/ $total${def.levels.length > total ? ' +${def.levels.length - total}' : ''}', style: VText.d(24, color: VColors.muted)),
          ),
          const Spacer(),
          if (next != null)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('${fmt(prog.xpTowardNext)} / ${fmt(need)} XP', style: VText.m(12, color: VColors.text))),
        ]),
        const SizedBox(height: 10),
        Bar(pct.toDouble(), VColors.red),
        if (next == null) Padding(padding: const EdgeInsets.only(top: 10), child: Text('EVERY LEVEL DONE', style: VText.d(16, color: VColors.green, weight: FontWeight.w800))),
        if (upcoming.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('NEXT REWARDS', style: VText.m(11)),
          const SizedBox(height: 8),
          SizedBox(
            height: 128,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: upcoming.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (c, i) {
                final l = upcoming[i];
                final n = s.content.reward(l.type, l.uuid, skinName: skinName, skinIcon: skinIcon);
                return _RewardTile(level: level + i + 1, reward: n, epilogue: l.epilogue);
              },
            ),
          ),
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
    rows.sort((x, y) => (x.p.complete ? 1 : 0).compareTo(y.p.complete ? 1 : 0));
    String kind(String t) => t.contains('Weekly') ? 'WEEKLY' : t.contains('Daily') ? 'DAILY' : t.contains('NPE') ? 'ONBOARDING' : 'MISSION';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('MISSIONS', style: VText.d(24, weight: FontWeight.w900))),
        if (state.weeklyRefill != null) Text('NEW WEEK IN ${_timeLeft(state.weeklyRefill).toUpperCase()}', style: VText.m(10)),
      ]),
      const SizedBox(height: 8),
      for (final r in rows) ...[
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
