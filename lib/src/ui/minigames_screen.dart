// 14.0: Minigames, a Discover tab. A hub (level, XP, coins, day streak, Daily
// five) and quick games about agents, maps, skins and weapons, plus Quiz Show,
// Random Skin Picker, Taste Sync and the weekly challenges (minigames_extra).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/discover_data.dart';
import '../data/minigames.dart';
import '../engine/engine.dart' show fmt;
import 'cosmetics.dart';
import 'minigames_extra.dart';
import 'net_image.dart';
import 'skin_cup.dart' show openSkinCups;
import 'theme.dart';
import 'widgets.dart';

// ---------------------------------------------------------------- questions

class MiniOpt {
  const MiniOpt(this.label, {this.image = '', this.item, this.round = false});
  final String label, image;
  final Item? item;
  final bool round;
}

class MiniQ {
  const MiniQ({required this.prompt, required this.options, required this.answer, this.explain = '', this.title = '', this.grid = false, this.pixel = ''});
  final String title, explain;
  final Widget prompt;
  final List<MiniOpt> options;
  final int answer;
  final bool grid;
  /// Agent Guess: the picture that starts pixelated and clears up.
  final String pixel;
}

class MiniGameDef {
  const MiniGameDef(this.id, this.title, this.sub, this.icon, this.color, this.section, {this.mode = 'rounds', this.make, this.open});
  final String id, title, sub, section;
  final IconData icon;
  final Color color;
  /// rounds (10), streak (until wrong), lives (2), timed (60 s).
  final String mode;
  final MiniQ? Function(AppScope s, math.Random r)? make;
  final void Function(BuildContext context)? open;
}

Widget _pic(String url, {double h = 120, bool round = false}) => SizedBox(
      height: h,
      child: url.isEmpty
          ? const Icon(Icons.image_not_supported_outlined, color: VColors.muted)
          : round
              ? ClipOval(child: AspectRatio(aspectRatio: 1, child: webImage(url, fit: BoxFit.cover)))
              : webImage(url, fit: BoxFit.contain),
    );

List<T> _pickN<T>(List<T> l, int n, math.Random r) => ([...l]..shuffle(r)).take(n).toList();

/// Four options with the right one somewhere.
(List<MiniOpt>, int) _four(MiniOpt right, List<MiniOpt> wrong, math.Random r) {
  final opts = [right, ...wrong.take(3)]..shuffle(r);
  return (opts, opts.indexOf(right));
}

List<Item> _skins(AppScope s) => s.catalog.kind('skins').where((x) => !x.isDefault && x.known && x.weapon.isNotEmpty && x.icon.isNotEmpty).toList();
List<Item> _pricedSkins(AppScope s) => _skins(s).where((x) => (priceOf(s.data, x) ?? 0) > 0).toList();
String collectionOf(Item it) => it.name.replaceAll(it.weapon, '').replaceAll(RegExp(r'\s+'), ' ').trim();

MiniQ? qAbilityMaster(AppScope s, math.Random r) {
  final ags = DiscoverData.instance.agents.where((a) => a.abilities.length >= 4).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final ab = a.abilities.where((x) => x.icon.isNotEmpty).toList()..shuffle(r);
  if (ab.isEmpty) return null;
  final right = ab.first;
  final wrong = [for (final x in ags) ...x.abilities].where((x) => x.name != right.name).toList()..shuffle(r);
  final (opts, i) = _four(MiniOpt(right.name), [for (final w in wrong) MiniOpt(w.name)], r);
  return MiniQ(title: 'Name this ability', prompt: _pic(right.icon, h: 90), options: opts, answer: i, explain: '${right.name} is ${a.name}\'s ${right.slot == 'Ultimate' ? 'ultimate' : 'ability'}. ${right.description}');
}

MiniQ? qKitMaster(AppScope s, math.Random r) {
  final ags = DiscoverData.instance.agents.where((a) => a.abilities.isNotEmpty).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final ab = a.abilities.where((x) => x.icon.isNotEmpty).toList()..shuffle(r);
  if (ab.isEmpty) return null;
  final wrong = ags.where((x) => x.id != a.id).toList()..shuffle(r);
  final (opts, i) = _four(MiniOpt(a.name, image: a.icon, round: true), [for (final w in wrong) MiniOpt(w.name, image: w.icon, round: true)], r);
  return MiniQ(title: 'Whose ability is this?', prompt: Column(children: [_pic(ab.first.icon, h: 80), Text(ab.first.name, style: VText.b(14, color: VColors.muted))]), options: opts, answer: i, grid: true, explain: '${ab.first.name} belongs to ${a.name}.');
}

MiniQ? qKitCheck(AppScope s, math.Random r) {
  final ags = DiscoverData.instance.agents.where((a) => a.abilities.length >= 4).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final right = a.abilities[r.nextInt(a.abilities.length)];
  final wrong = [for (final x in ags.where((x) => x.id != a.id)) ...x.abilities].where((x) => x.icon.isNotEmpty).toList()..shuffle(r);
  final (opts, i) = _four(MiniOpt(right.name, image: right.icon), [for (final w in wrong) MiniOpt(w.name, image: w.icon)], r);
  return MiniQ(title: 'Which one is ${a.name}\'s?', prompt: _pic(a.portrait.isNotEmpty ? a.portrait : a.icon, h: 140), options: opts, answer: i, grid: true, explain: '${right.name} is ${a.name}\'s.');
}

MiniQ? qAgentGuess(AppScope s, math.Random r) {
  final ags = DiscoverData.instance.agents.where((a) => a.icon.isNotEmpty).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final opts = [for (final x in ags) MiniOpt(x.name, image: x.icon, round: true)];
  return MiniQ(title: 'Who is it?', prompt: const SizedBox.shrink(), pixel: a.icon, options: opts, answer: ags.indexOf(a), grid: true, explain: 'It was ${a.name}.');
}

MiniQ? qRecon(AppScope s, math.Random r) {
  final maps = DiscoverData.instance.maps.where((m) => m.splash.isNotEmpty && m.sites.isNotEmpty).toList();
  if (maps.length < 4) return null;
  final m = maps[r.nextInt(maps.length)];
  final ax = r.nextDouble() * 2 - 1, ay = r.nextDouble() * 2 - 1;
  final wrong = maps.where((x) => x.id != m.id).toList()..shuffle(r);
  final (opts, i) = _four(MiniOpt(m.name), [for (final w in wrong) MiniOpt(w.name)], r);
  return MiniQ(
    title: 'Which map is this?',
    prompt: ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 170,
        width: double.infinity,
        child: FittedBox(fit: BoxFit.cover, alignment: Alignment(ax, ay), clipBehavior: Clip.hardEdge, child: SizedBox(width: 1400, height: 800, child: webImage(m.splash, fit: BoxFit.cover))),
      ),
    ),
    options: opts,
    answer: i,
    explain: 'That was ${m.name}.',
  );
}

MiniQ? qHigherLower(AppScope s, math.Random r) {
  final l = _pricedSkins(s);
  if (l.length < 2) return null;
  for (var t = 0; t < 20; t++) {
    final a = l[r.nextInt(l.length)], b = l[r.nextInt(l.length)];
    final pa = priceOf(s.data, a)!, pb = priceOf(s.data, b)!;
    if (pa == pb) continue;
    return MiniQ(
      title: 'Which costs more?',
      prompt: const SizedBox.shrink(),
      options: [MiniOpt(a.name, item: a), MiniOpt(b.name, item: b)],
      answer: pa > pb ? 0 : 1,
      grid: true,
      explain: '${a.name}: ${fmt(pa)} VP · ${b.name}: ${fmt(pb)} VP',
    );
  }
  return null;
}

MiniQ? qTierGuess(AppScope s, math.Random r) {
  final l = _skins(s).where((x) => x.edition.isNotEmpty).toList();
  if (l.isEmpty) return null;
  final it = l[r.nextInt(l.length)];
  const eds = ['Select', 'Deluxe', 'Premium', 'Exclusive', 'Ultra'];
  final opts = [for (final e in eds) MiniOpt(e)];
  final i = eds.indexOf(it.edition);
  if (i < 0) return null;
  return MiniQ(title: 'Which edition is it?', prompt: Column(children: [SizedBox(height: 110, child: Art(it, height: 110)), Text(it.name, style: VText.b(14, weight: FontWeight.w800))]), options: opts, answer: i, explain: '${it.name} is a${it.edition.startsWith(RegExp('[AEIOU]')) ? 'n' : ''} ${it.edition} Edition skin.');
}

MiniQ? qBundleGuess(AppScope s, math.Random r) {
  final l = _skins(s).where((x) => collectionOf(x).length >= 3 && x.theme.isNotEmpty).toList();
  if (l.length < 4) return null;
  final it = l[r.nextInt(l.length)];
  final right = collectionOf(it);
  final names = {for (final x in l) collectionOf(x)}..remove(right);
  final wrong = names.toList()..shuffle(r);
  final (opts, i) = _four(MiniOpt(right), [for (final w in wrong) MiniOpt(w)], r);
  return MiniQ(title: 'Which collection is this?', prompt: Column(children: [SizedBox(height: 110, child: Art(it, height: 110)), Text(it.weapon, style: VText.b(14, color: VColors.muted))]), options: opts, answer: i, explain: 'It\'s the ${it.name}.');
}

MiniQ? qFireRate(AppScope s, math.Random r) {
  final w = DiscoverData.instance.weapons.where((x) => x.fireRate > 0).toList();
  if (w.length < 2) return null;
  for (var t = 0; t < 20; t++) {
    final a = w[r.nextInt(w.length)], b = w[r.nextInt(w.length)];
    if (a.fireRate == b.fireRate) continue;
    return MiniQ(
      title: 'Which fires faster?',
      prompt: const SizedBox.shrink(),
      options: [MiniOpt(a.name, image: a.icon), MiniOpt(b.name, image: b.icon)],
      answer: a.fireRate > b.fireRate ? 0 : 1,
      grid: true,
      explain: '${a.name}: ${a.fireRate.toStringAsFixed(2)}/s · ${b.name}: ${b.fireRate.toStringAsFixed(2)}/s',
    );
  }
  return null;
}

final kMiniGames = <MiniGameDef>[
  const MiniGameDef('ability', 'Ability Master', 'Name the ability from its icon', Icons.bolt, VColors.red, 'Agents', make: qAbilityMaster),
  const MiniGameDef('agentGuess', 'Agent Guess', 'A blurry agent clears up: who is it?', Icons.blur_on, VColors.violet, 'Agents', make: qAgentGuess),
  const MiniGameDef('kitMaster', 'Kit Master', 'Whose ability? Beat the clock', Icons.timer_outlined, VColors.amber, 'Agents', mode: 'timed', make: qKitMaster),
  const MiniGameDef('kitCheck', 'Kit Check', 'Which ability is theirs? 2 lives', Icons.favorite_border, VColors.green, 'Agents', mode: 'lives', make: qKitCheck),
  MiniGameDef('callout', 'Callout Rush', 'Tap where the callout is', Icons.my_location, VColors.red, 'Maps', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const CalloutRush()))),
  const MiniGameDef('recon', 'Recon', 'A zoomed-in spot: which map?', Icons.zoom_in, VColors.violet, 'Maps', make: qRecon),
  MiniGameDef('bounty', 'Bounty Hunter', 'Slide to guess the price', Icons.payments_outlined, VColors.gold, 'Skins', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const BountyHunter()))),
  MiniGameDef('ladder', 'Price Ladder', 'Tap from cheapest to priciest', Icons.stairs_outlined, VColors.amber, 'Skins', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const PriceLadder()))),
  const MiniGameDef('higher', 'Higher or Lower', 'Which costs more? Keep the streak', Icons.unfold_more, VColors.green, 'Skins', mode: 'streak', make: qHigherLower),
  const MiniGameDef('bundle', 'Bundle Guess', 'Which collection is it from?', Icons.inventory_2_outlined, VColors.violet, 'Skins', make: qBundleGuess),
  const MiniGameDef('tier', 'Tier Guess', 'Which edition is it?', Icons.diamond_outlined, VColors.red, 'Skins', make: qTierGuess),
  const MiniGameDef('fireRate', 'Fire Rate', 'Which fires faster? Keep the streak', Icons.speed, VColors.amber, 'Weapons', mode: 'streak', make: qFireRate),
  MiniGameDef('buddy', 'Buddy Match', 'Find the gun buddy pairs', Icons.style_outlined, VColors.green, 'Weapons', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const BuddyMatch()))),
];

MiniGameDef miniDef(String id) => kMiniGames.firstWhere((g) => g.id == id);

/// Every question kind, for the Daily five (custom games left out).
final kQuestionMakers = <MiniQ? Function(AppScope, math.Random)>[qAbilityMaster, qKitCheck, qRecon, qTierGuess, qBundleGuess, qHigherLower, qFireRate, qKitMaster];

void ensureMiniData(AppScope s) {
  DiscoverData.instance.ensureAgents();
  DiscoverData.instance.ensureMaps();
  DiscoverData.instance.ensureWeapons();
  s.catalog.ensure('skins');
  s.catalog.ensure('buddies');
}

// ---------------------------------------------------------------- hub

class MinigamesScreen extends StatelessWidget {
  const MinigamesScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      ensureMiniData(s);
      final st = MiniStats(s.data);
      final w = MediaQuery.sizeOf(context).width;
      final daily = st.part('daily');
      final doneToday = daily['day'] == MiniStats.today();
      Widget section(String name) {
        final games = kMiniGames.where((g) => g.section == name).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.only(top: 16, bottom: 8), child: Text(name.toUpperCase(), style: VText.d(20, weight: FontWeight.w900))),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: w >= 900 ? 4 : w >= 600 ? 3 : 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.25,
            children: [for (final g in games) _GameTile(def: g, stats: st.game(g.id))],
          ),
        ]);
      }

      final body = ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        Row(children: [
          Expanded(child: Text('MINIGAMES', style: VText.d(28, weight: FontWeight.w900))),
          IconButton(tooltip: 'Coin history', icon: const Icon(Icons.receipt_long_outlined), onPressed: () => showCoinLog(context, st)),
          IconButton(tooltip: 'Leaderboards', icon: const Icon(Icons.leaderboard_outlined), onPressed: () => showLeaderboards(context)),
        ]),
        Panel(
          accent: VColors.gold,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: ShapeDecoration(color: VColors.gold.withValues(alpha: 0.18), shape: cutShape(cut: 8, side: const BorderSide(color: VColors.gold))),
                child: Text('${st.level}', style: VText.d(24, weight: FontWeight.w900, color: VColors.gold)),
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('LEVEL ${st.level}', style: VText.d(18, weight: FontWeight.w900)),
                const SizedBox(height: 4),
                ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: st.levelProgress, minHeight: 7, backgroundColor: VColors.line, color: VColors.gold)),
                const SizedBox(height: 2),
                Text('${fmt(st.xp)} XP · ${fmt(MiniStats.xpFor(st.level + 1) - st.xp)} to level ${st.level + 1}', style: VText.m(9)),
              ])),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _stat(Icons.local_fire_department, '${st.streak}', 'DAY STREAK', VColors.red),
              _stat(Icons.toll, fmt(st.coins), 'COINS', VColors.gold),
              _stat(Icons.sports_esports_outlined, '${kMiniGames.fold<num>(0, (n, g) => n + ((st.game(g.id)['plays'] as num?) ?? 0))}', 'PLAYS', VColors.violet),
            ]),
            const SizedBox(height: 4),
            const Muted('Coins are just for fun and have no value.', size: 10),
          ]),
        ),
        const SizedBox(height: 12),
        // Today: the Daily five, the same five questions for everyone.
        Material(
          color: VColors.panel,
          shape: cutShape(cut: 12, side: BorderSide(color: doneToday ? VColors.green : VColors.red)),
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DailyFive())),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Icon(doneToday ? Icons.check_circle : Icons.today, color: doneToday ? VColors.green : VColors.red, size: 34),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('TODAY · ${MiniStats.today()}', style: VText.m(9)),
                  Text('DAILY FIVE', style: VText.d(20, weight: FontWeight.w900)),
                  Text(doneToday ? 'You got ${daily['score']}/5 today. Tap to review.' : 'Five questions, the same for everyone today, with explanations.', style: VText.b(12, color: VColors.muted)),
                ])),
                const Icon(Icons.chevron_right),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('PLAY THIS WEEK', style: VText.d(20, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        WeeklyCards(stats: st),
        section('Agents'),
        section('Maps'),
        section('Skins'),
        section('Weapons'),
        Padding(padding: const EdgeInsets.only(top: 16, bottom: 8), child: Text('MORE', style: VText.d(20, weight: FontWeight.w900))),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: w >= 900 ? 4 : w >= 600 ? 3 : 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.25,
          children: [
            _ExtraTile(Icons.quiz_outlined, 'Quiz Show', 'Type the answer from clues', VColors.violet, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const QuizShow()))),
            _ExtraTile(Icons.casino_outlined, 'Random Skin Picker', 'Spin the reel', VColors.red, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SkinPicker()))),
            _ExtraTile(Icons.compare_arrows, 'Taste Sync', 'Compare tastes with a friend', VColors.green, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TasteSync()))),
            _ExtraTile(Icons.emoji_events, 'Skin World Cup', 'Your own theme, share it', VColors.gold, () => openSkinCups(context)),
          ],
        ),
      ]);
      if (embedded) return body;
      return Scaffold(appBar: AppBar(title: const Text('MINIGAMES')), body: body);
    });
  }

  Widget _stat(IconData i, String v, String k, Color c) => Expanded(
        child: Row(children: [
          Icon(i, color: c, size: 20),
          const SizedBox(width: 6),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(v, style: VText.d(18, weight: FontWeight.w900)), Text(k, style: VText.m(8))]),
        ]),
      );
}

class _GameTile extends StatelessWidget {
  const _GameTile({required this.def, required this.stats});
  final MiniGameDef def;
  final Map<String, dynamic> stats;
  @override
  Widget build(BuildContext context) {
    final plays = (stats['plays'] as num?)?.toInt() ?? 0, best = (stats['best'] as num?)?.toInt() ?? 0;
    final total = (stats['total'] as num?)?.toInt() ?? 0, right = (stats['right'] as num?)?.toInt() ?? 0;
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 10, side: BorderSide(color: def.color.withValues(alpha: 0.45))),
      child: InkWell(
        onTap: () => def.open != null ? def.open!(context) : Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuestionGame(def: def))),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(def.icon, color: def.color),
              const Spacer(),
              if (def.mode != 'rounds') Text(def.mode.toUpperCase(), style: VText.m(8, color: def.color)),
            ]),
            const Spacer(),
            Text(def.title, style: VText.d(16, weight: FontWeight.w900)),
            Text(def.sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
            const SizedBox(height: 4),
            Text(plays == 0 ? 'NEW' : 'BEST $best · ${total == 0 ? '' : '${(right * 100 / total).round()}% · '}$plays PLAY${plays == 1 ? '' : 'S'}', style: VText.m(8, color: plays == 0 ? VColors.green : VColors.muted)),
          ]),
        ),
      ),
    );
  }
}

class _ExtraTile extends StatelessWidget {
  const _ExtraTile(this.icon, this.title, this.sub, this.color, this.onTap);
  final IconData icon;
  final String title, sub;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: VColors.panel,
        shape: cutShape(cut: 10, side: BorderSide(color: color.withValues(alpha: 0.45))),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: color),
              const Spacer(),
              Text(title, style: VText.d(16, weight: FontWeight.w900)),
              Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
            ]),
          ),
        ),
      );
}

// ---------------------------------------------------------------- shared run pieces

/// Asks before leaving a run that isn't finished.
Future<bool> confirmLeaveRun(BuildContext context) =>
    confirm(context, title: 'LEAVE THIS RUN?', message: 'You\'ll lose this run and its score.', ok: 'LEAVE', danger: true);

/// The end of a run: score, best, what it earned, play again.
Future<void> showRunResult(BuildContext context, {required String game, required String title, required int score, int right = 0, int total = 0, String unit = 'points', VoidCallback? again}) async {
  final s = AppScope.of(context);
  final st = MiniStats(s.data);
  final r = st.record(game, score: score, right: right, total: total, title: title);
  submitScore(game, score);
  final best = (st.game(game)['best'] as num?)?.toInt() ?? score;
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: Text(r.best ? 'NEW BEST!' : 'RUN OVER'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$score $unit', style: VText.d(36, weight: FontWeight.w900, color: r.best ? VColors.gold : VColors.text)),
        if (total > 0) Text('$right of $total right (${(right * 100 / total).round()}%)', style: VText.b(14, color: VColors.muted)),
        Text('Best: $best', style: VText.b(14, color: VColors.muted)),
        const SizedBox(height: 10),
        if (r.cooldown)
          Text('No XP or coins for ${MiniStats(s.data).cooldownLeft(game)} s more (cooldown between plays).', style: VText.b(12, color: VColors.amber))
        else
          Text('+${r.xp} XP · +${r.coins} coins', style: VText.b(14, color: VColors.gold, weight: FontWeight.w800)),
      ]),
      actions: [
        TextButton(onPressed: () {
          Navigator.pop(c);
          Navigator.pop(context);
        }, child: const Text('DONE')),
        if (again != null)
          FilledButton(onPressed: () {
            Navigator.pop(c);
            again();
          }, child: const Text('PLAY AGAIN')),
      ],
    ),
  );
}

// ---------------------------------------------------------------- question game

class QuestionGame extends StatefulWidget {
  const QuestionGame({super.key, required this.def});
  final MiniGameDef def;
  @override
  State<QuestionGame> createState() => _QuestionGameState();
}

class _QuestionGameState extends State<QuestionGame> {
  final r = math.Random();
  MiniQ? q;
  int round = 0, right = 0, lives = 2, picked = -1, timeLeft = 60;
  bool over = false;
  Timer? clock;
  DateTime shownAt = DateTime.now();
  static const rounds = 10;

  MiniGameDef get def => widget.def;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    clock?.cancel();
    super.dispose();
  }

  void _start() {
    clock?.cancel();
    setState(() {
      round = 0;
      right = 0;
      lives = 2;
      over = false;
      timeLeft = 60;
    });
    if (def.mode == 'timed') {
      clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => timeLeft--);
        if (timeLeft <= 0) _finish();
      });
    }
    _next();
  }

  void _next() {
    final s = AppScope.of(context);
    MiniQ? n;
    for (var t = 0; t < 10 && n == null; t++) {
      n = def.make!(s, r);
    }
    setState(() {
      q = n;
      picked = -1;
      shownAt = DateTime.now();
    });
  }

  void _pick(int i) {
    if (picked >= 0 || q == null || over) return;
    final ok = i == q!.answer;
    setState(() {
      picked = i;
      if (ok) right++;
      round++;
      if (!ok && def.mode == 'lives') lives--;
    });
    final end = switch (def.mode) {
      'streak' => !ok,
      'lives' => lives <= 0,
      'timed' => false,
      _ => round >= rounds,
    };
    Future.delayed(Duration(milliseconds: ok ? 650 : 1500), () {
      if (!mounted) return;
      end ? _finish() : _next();
    });
  }

  void _finish() {
    if (over) return;
    clock?.cancel();
    setState(() => over = true);
    final score = switch (def.mode) { 'streak' => right, _ => right };
    showRunResult(context, game: def.id, title: def.title, score: score, right: right, total: round, unit: def.mode == 'streak' ? 'in a row' : 'right', again: _start);
  }

  @override
  Widget build(BuildContext context) {
    final cur = q;
    final w = MediaQuery.sizeOf(context).width;
    return PopScope(
      canPop: over || round == 0,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (await confirmLeaveRun(context) && context.mounted) {
          clock?.cancel();
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(def.title.toUpperCase())),
        body: cur == null
            ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 10), Muted('Loading the game data…')]))
            : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
                Row(children: [
                  Badge2(switch (def.mode) {
                    'streak' => 'STREAK $right',
                    'lives' => '${'♥' * lives}${'♡' * (2 - lives)}  ·  $right RIGHT',
                    'timed' => '0:${timeLeft.toString().padLeft(2, '0')}  ·  $right RIGHT',
                    _ => 'QUESTION ${math.min(round + 1, rounds)} / $rounds',
                  }, def.color),
                  const Spacer(),
                  Text('$right right', style: VText.b(13, color: VColors.muted, weight: FontWeight.w700)),
                ]),
                if (def.mode == 'rounds') ...[
                  const SizedBox(height: 6),
                  ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: round / rounds, minHeight: 5, backgroundColor: VColors.line, color: def.color)),
                ],
                const SizedBox(height: 14),
                Text(cur.title, textAlign: TextAlign.center, style: VText.d(22, weight: FontWeight.w900)),
                const SizedBox(height: 10),
                if (cur.pixel.isNotEmpty) _Pixelated(key: ValueKey(shownAt), url: cur.pixel, revealed: picked >= 0) else Center(child: cur.prompt),
                const SizedBox(height: 14),
                if (cur.grid && cur.options.length == 2 && cur.options.first.item != null)
                  Row(children: [for (var i = 0; i < 2; i++) Expanded(child: Padding(padding: EdgeInsets.only(left: i == 1 ? 6 : 0, right: i == 0 ? 6 : 0), child: _optCard(cur, i)))])
                else if (cur.grid)
                  GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: cur.options.length > 6 ? (w >= 700 ? 8 : 5) : 2,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    childAspectRatio: cur.options.length > 6 ? 0.8 : (cur.options.first.image.isEmpty ? 3 : 1.4),
                    children: [for (var i = 0; i < cur.options.length; i++) _optCard(cur, i)],
                  )
                else
                  for (var i = 0; i < cur.options.length; i++) Padding(padding: const EdgeInsets.only(bottom: 8), child: _optCard(cur, i)),
                if (picked >= 0 && cur.explain.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(cur.explain, textAlign: TextAlign.center, style: VText.b(13, color: picked == cur.answer ? VColors.green : VColors.amber)),
                ],
              ]),
      ),
    );
  }

  Widget _optCard(MiniQ cur, int i) {
    final o = cur.options[i];
    final isRight = i == cur.answer, isPicked = i == picked;
    final c = picked < 0 ? VColors.line : isRight ? VColors.green : isPicked ? VColors.red : VColors.line;
    final small = cur.options.length > 6;
    return Material(
      color: picked >= 0 && isRight ? VColors.green.withValues(alpha: 0.15) : picked >= 0 && isPicked ? VColors.red.withValues(alpha: 0.15) : VColors.panel,
      shape: cutShape(cut: 8, side: BorderSide(color: c, width: picked >= 0 && (isRight || isPicked) ? 2 : 1)),
      child: InkWell(
        onTap: () => _pick(i),
        child: Padding(
          padding: EdgeInsets.all(small ? 4 : 12),
          child: o.item != null
              ? Column(children: [SizedBox(height: 110, child: Art(o.item!, height: 110)), const SizedBox(height: 6), Text(o.label, textAlign: TextAlign.center, maxLines: 2, style: VText.b(13, weight: FontWeight.w800))])
              : o.image.isNotEmpty
                  ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Expanded(child: o.round ? ClipOval(child: AspectRatio(aspectRatio: 1, child: webImage(o.image, fit: BoxFit.cover))) : webImage(o.image, fit: BoxFit.contain)),
                      const SizedBox(height: 4),
                      Text(o.label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(small ? 10 : 13, weight: FontWeight.w700)),
                    ])
                  : Center(child: Text(o.label, textAlign: TextAlign.center, style: VText.b(15, weight: FontWeight.w700))),
        ),
      ),
    );
  }
}

/// Agent Guess: a picture that starts as big blocks and sharpens over 8 seconds.
class _Pixelated extends StatefulWidget {
  const _Pixelated({super.key, required this.url, required this.revealed});
  final String url;
  final bool revealed;
  @override
  State<_Pixelated> createState() => _PixelatedState();
}

class _PixelatedState extends State<_Pixelated> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 8))..forward();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
        child: AnimatedBuilder(
          animation: c,
          builder: (context, _) {
            final t = widget.revealed ? 1.0 : c.value;
            final px = (6 + (t * t) * 120).round();
            return SizedBox(
              width: 160,
              height: 160,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(80),
                child: Image.network(widget.url, fit: BoxFit.cover, cacheWidth: px, filterQuality: FilterQuality.none, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
            );
          },
        ),
      );
}

// ---------------------------------------------------------------- Callout Rush

class CalloutRush extends StatefulWidget {
  const CalloutRush({super.key});
  @override
  State<CalloutRush> createState() => _CalloutRushState();
}

class _CalloutRushState extends State<CalloutRush> {
  final r = math.Random();
  MapInfo? map;
  Callout? target;
  Offset? tap;
  int round = 0, score = 0;
  bool over = false;
  static const rounds = 8;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  void _next() {
    final maps = DiscoverData.instance.maps.where((m) => m.callouts.length >= 5 && m.minimap.isNotEmpty).toList();
    if (maps.isEmpty) {
      Future.delayed(const Duration(seconds: 1), () {
        if (mounted) _next();
      });
      return;
    }
    final m = map ?? maps[r.nextInt(maps.length)];
    setState(() {
      map = m;
      target = m.callouts[r.nextInt(m.callouts.length)];
      tap = null;
    });
  }

  void _tapAt(Offset p) {
    if (tap != null || target == null) return;
    final d = math.sqrt(math.pow(p.dx - target!.x, 2) + math.pow(p.dy - target!.y, 2));
    final pts = d < 0.04 ? 100 : d < 0.08 ? 70 : d < 0.14 ? 40 : d < 0.22 ? 15 : 0;
    setState(() {
      tap = p;
      score += pts;
      round++;
    });
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      if (round >= rounds) {
        over = true;
        showRunResult(context, game: 'callout', title: 'Callout Rush', score: (score / 10).round(), unit: 'points', again: () {
          setState(() {
            round = 0;
            score = 0;
            over = false;
            map = null;
          });
          _next();
        });
      } else {
        _next();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = map, t = target;
    return PopScope(
      canPop: over || round == 0,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('CALLOUT RUSH')),
        body: m == null || t == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [Badge2('${m.name.toUpperCase()} · ${math.min(round + 1, rounds)} / $rounds', VColors.red), const Spacer(), Text('${(score / 10).round()} pts', style: VText.b(14, weight: FontWeight.w800))]),
                const SizedBox(height: 10),
                Text('Tap: ${t.area.isEmpty ? '' : '${t.area} '}${t.region}', textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
                const SizedBox(height: 10),
                AspectRatio(
                  aspectRatio: 1,
                  child: LayoutBuilder(builder: (context, box) {
                    final size = box.biggest;
                    return GestureDetector(
                      onTapDown: (e) => _tapAt(Offset(e.localPosition.dx / size.width, e.localPosition.dy / size.height)),
                      child: Stack(children: [
                        Positioned.fill(child: ColoredBox(color: const Color(0xFF0F1923), child: webImage(m.minimap, fit: BoxFit.fill))),
                        if (tap != null) ...[
                          Positioned(left: t.x * size.width - 10, top: t.y * size.height - 10, child: const Icon(Icons.check_circle, color: VColors.green, size: 20)),
                          Positioned(left: tap!.dx * size.width - 9, top: tap!.dy * size.height - 9, child: const Icon(Icons.close, color: VColors.red, size: 18)),
                          Positioned(left: t.x * size.width + 12, top: t.y * size.height - 8, child: Container(color: Colors.black54, padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(t.region, style: VText.b(11, color: Colors.white)))),
                        ],
                      ]),
                    );
                  }),
                ),
                const SizedBox(height: 8),
                const Muted('Closer taps score more. The green tick shows the right spot.', size: 11),
              ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Bounty Hunter

class BountyHunter extends StatefulWidget {
  const BountyHunter({super.key});
  @override
  State<BountyHunter> createState() => _BountyHunterState();
}

class _BountyHunterState extends State<BountyHunter> {
  final r = math.Random();
  Item? it;
  double guess = 1775;
  bool shown = false, over = false;
  int round = 0, score = 0;
  static const rounds = 6;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  void _next() {
    final s = AppScope.of(context);
    final l = _pricedSkins(s);
    if (l.isEmpty) {
      Future.delayed(const Duration(seconds: 1), () {
        if (mounted) _next();
      });
      return;
    }
    setState(() {
      it = l[r.nextInt(l.length)];
      guess = 1775;
      shown = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cur = it;
    final price = cur == null ? 0 : (priceOf(s.data, cur) ?? 0).toDouble();
    final off = (guess - price).abs();
    final pts = math.max(0, 100 - (off / 25).round());
    return PopScope(
      canPop: over || round == 0,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('BOUNTY HUNTER')),
        body: cur == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [Badge2('SKIN ${math.min(round + 1, rounds)} / $rounds', VColors.gold), const Spacer(), Text('$score pts', style: VText.b(14, weight: FontWeight.w800))]),
                const SizedBox(height: 14),
                SizedBox(height: 150, child: Art(cur, height: 150)),
                Text(cur.name, textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
                const SizedBox(height: 18),
                Text('${fmt(guess.round())} VP', textAlign: TextAlign.center, style: VText.d(36, weight: FontWeight.w900, color: VColors.gold)),
                Slider(min: 500, max: 7000, divisions: 260, value: guess, onChanged: shown ? null : (v) => setState(() => guess = v)),
                const SizedBox(height: 8),
                if (shown)
                  Column(children: [
                    Text('It costs ${fmt(price.round())} VP · ${cur.edition} Edition', style: VText.b(15, weight: FontWeight.w800)),
                    Text('${fmt(off.round())} VP off · +$pts', style: VText.b(14, color: pts >= 70 ? VColors.green : pts >= 30 ? VColors.amber : VColors.red)),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: () {
                        if (round >= rounds) {
                          over = true;
                          showRunResult(context, game: 'bounty', title: 'Bounty Hunter', score: (score / 10).round(), again: () {
                            setState(() {
                              round = 0;
                              score = 0;
                              over = false;
                            });
                            _next();
                          });
                        } else {
                          _next();
                        }
                      },
                      child: Text(round >= rounds ? 'SEE RESULT' : 'NEXT SKIN'),
                    ),
                  ])
                else
                  FilledButton(
                    onPressed: () => setState(() {
                      shown = true;
                      score += pts;
                      round++;
                    }),
                    child: const Text('LOCK IN GUESS'),
                  ),
              ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Price Ladder

class PriceLadder extends StatefulWidget {
  const PriceLadder({super.key});
  @override
  State<PriceLadder> createState() => _PriceLadderState();
}

class _PriceLadderState extends State<PriceLadder> {
  final r = math.Random();
  List<Item> set = [];
  final List<Item> order = [];
  int round = 0, score = 0;
  bool done = false, over = false;
  static const rounds = 5;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  void _next() {
    final s = AppScope.of(context);
    final l = _pricedSkins(s);
    if (l.length < 4) {
      Future.delayed(const Duration(seconds: 1), () {
        if (mounted) _next();
      });
      return;
    }
    List<Item> pick;
    do {
      pick = _pickN(l, 4, r);
    } while ({for (final x in pick) priceOf(s.data, x)}.length < 4);
    setState(() {
      set = pick;
      order.clear();
      done = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final sorted = [...set]..sort((a, b) => (priceOf(s.data, a) ?? 0).compareTo(priceOf(s.data, b) ?? 0));
    return PopScope(
      canPop: over || round == 0,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('PRICE LADDER')),
        body: set.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [Badge2('LADDER ${math.min(round + 1, rounds)} / $rounds', VColors.amber), const Spacer(), Text('$score right', style: VText.b(14, weight: FontWeight.w800))]),
                const SizedBox(height: 10),
                Text(done ? 'Cheapest to priciest' : 'Tap from cheapest to priciest', textAlign: TextAlign.center, style: VText.d(20, weight: FontWeight.w900)),
                const SizedBox(height: 10),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.1,
                  children: [
                    for (final it in set)
                      Builder(builder: (context) {
                        final pos = order.indexOf(it);
                        final ok = done && pos >= 0 && sorted[pos] == it;
                        return Material(
                          color: VColors.panel,
                          shape: cutShape(cut: 8, side: BorderSide(color: !done ? (pos >= 0 ? VColors.amber : VColors.line) : ok ? VColors.green : VColors.red, width: 2)),
                          child: InkWell(
                            onTap: done || pos >= 0
                                ? null
                                : () {
                                    setState(() => order.add(it));
                                    if (order.length == 4) {
                                      var good = 0;
                                      for (var i = 0; i < 4; i++) {
                                        if (order[i] == sorted[i]) good++;
                                      }
                                      setState(() {
                                        done = true;
                                        score += good;
                                        round++;
                                      });
                                    }
                                  },
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(children: [
                                Row(children: [if (pos >= 0) Badge2('#${pos + 1}', VColors.amber, small: true), const Spacer(), if (done) Text('${fmt(priceOf(s.data, it) ?? 0)} VP', style: VText.b(12, color: VColors.gold, weight: FontWeight.w800))]),
                                Expanded(child: Art(it, height: 80)),
                                Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700)),
                              ]),
                            ),
                          ),
                        );
                      }),
                  ],
                ),
                const SizedBox(height: 12),
                if (done)
                  FilledButton(
                    onPressed: () {
                      if (round >= rounds) {
                        over = true;
                        showRunResult(context, game: 'ladder', title: 'Price Ladder', score: score, right: score, total: rounds * 4, unit: 'right', again: () {
                          setState(() {
                            round = 0;
                            score = 0;
                            over = false;
                          });
                          _next();
                        });
                      } else {
                        _next();
                      }
                    },
                    child: Text(round >= rounds ? 'SEE RESULT' : 'NEXT LADDER'),
                  )
                else if (order.isNotEmpty)
                  TextButton(onPressed: () => setState(order.clear), child: const Text('START THIS LADDER OVER')),
              ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Buddy Match

class BuddyMatch extends StatefulWidget {
  const BuddyMatch({super.key});
  @override
  State<BuddyMatch> createState() => _BuddyMatchState();
}

class _BuddyMatchState extends State<BuddyMatch> {
  final r = math.Random();
  List<Item> cards = [];
  final Set<int> open = {}, found = {};
  int flips = 0;
  bool busy = false, over = false;
  static const pairs = 8, limit = 36;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _deal());
  }

  void _deal() {
    final s = AppScope.of(context);
    final l = s.catalog.kind('buddies').where((x) => x.icon.isNotEmpty && x.known).toList();
    if (l.length < pairs) {
      Future.delayed(const Duration(seconds: 1), () {
        if (mounted) _deal();
      });
      return;
    }
    final pick = _pickN(l, pairs, r);
    setState(() {
      cards = [...pick, ...pick]..shuffle(r);
      open.clear();
      found.clear();
      flips = 0;
      over = false;
    });
  }

  void _flip(int i) {
    if (busy || open.contains(i) || found.contains(i) || over) return;
    setState(() {
      open.add(i);
      flips++;
    });
    if (open.length == 2) {
      busy = true;
      final [a, b] = open.toList();
      final same = cards[a].id == cards[b].id;
      Future.delayed(Duration(milliseconds: same ? 350 : 800), () {
        if (!mounted) return;
        setState(() {
          if (same) found.addAll([a, b]);
          open.clear();
          busy = false;
        });
        if (found.length == cards.length || flips >= limit) {
          over = true;
          final p = found.length ~/ 2;
          showRunResult(context, game: 'buddy', title: 'Buddy Match', score: p * 10 + (found.length == cards.length ? math.max(0, limit - flips) * 2 : 0), right: p, total: pairs, again: _deal);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return PopScope(
      canPop: over || flips == 0,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('BUDDY MATCH')),
        body: cards.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [Badge2('${found.length ~/ 2} / $pairs PAIRS', VColors.green), const Spacer(), Text('${limit - flips} flips left', style: VText.b(14, weight: FontWeight.w800, color: limit - flips <= 6 ? VColors.red : VColors.text))]),
                const SizedBox(height: 12),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: w >= 700 ? 8 : 4,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  children: [
                    for (var i = 0; i < cards.length; i++)
                      GestureDetector(
                        onTap: () => _flip(i),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.all(8),
                          decoration: ShapeDecoration(
                            color: found.contains(i) ? VColors.green.withValues(alpha: 0.15) : open.contains(i) ? VColors.panel2 : VColors.red.withValues(alpha: 0.2),
                            shape: cutShape(cut: 6, side: BorderSide(color: found.contains(i) ? VColors.green : open.contains(i) ? VColors.lineHi : VColors.red.withValues(alpha: 0.6))),
                          ),
                          child: open.contains(i) || found.contains(i) ? Art(cards[i], height: 50) : const Icon(Icons.help_outline, color: VColors.red),
                        ),
                      ),
                  ],
                ),
              ]),
      ),
    );
  }
}
