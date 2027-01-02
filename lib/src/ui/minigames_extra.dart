// 14.0: the bigger Minigames modes: Daily five, Quiz Show, Random Skin Picker,
// Taste Sync, the weekly theme and loadout challenge, coins and leaderboards.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/discover_data.dart';
import '../data/multiplayer.dart' show mpRng;
import '../data/json_util.dart';
import '../data/minigames.dart';
import '../engine/engine.dart' show fmt, uid;
import 'card_shop.dart' show pagePad, ShopClock;
import 'collection_actions.dart' show pickItems, addToTierList;
import 'cosmetics.dart';
import 'minigames_screen.dart';
import 'minigames_v29.dart';
import 'gambling.dart' show CoinShower;
import 'game_stage.dart';
import 'pack_rip.dart' show sfxPlay;
import 'pack_sfx.dart';
import '../data/card_book.dart' show CardBook;
import 'net_image.dart';
import 'skin_cup.dart' show CupPlayScreen, CupState, skinCups;
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';
import 'wishcoin.dart';
import 'premium_tabs.dart';
export 'leaderboards.dart' show showLeaderboards;

// ---------------------------------------------------------------- leaderboards

Future<void> showCoinLog(BuildContext context, MiniStats st) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      builder: (c) => FractionallySizedBox(
        heightFactor: 0.8,
        child: ListView(padding: pagePad(context, top: 16, bottom: 40), children: [
          Row(children: [
            const WishCoin(size: 30),
            const SizedBox(width: 10),
            Expanded(child: Text(wishCoins(st.coins).toUpperCase(), style: VText.d(24, weight: FontWeight.w900))),
          ]),
          const SizedBox(height: 4),
          Text('Earned ${fmt(st.earned)} · spent ${fmt(st.spent)} all time', style: VText.m(9)),
          const Muted('Just for fun: WishCoins have no real value and unlock nothing in VALORANT.', size: 12),
          const SizedBox(height: 8),
          if (st.coinLog.isEmpty) const Muted('Play a minigame or check in to earn your first WishCoins.'),
          for (final x in st.coinLog)
            Builder(builder: (context) {
              final n = (x['n'] as num?)?.toInt() ?? 0;
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: n < 0 ? const Icon(Icons.shopping_bag_outlined, color: VColors.red) : const WishCoin(size: 24),
                title: Text('${x['why']}'),
                subtitle: Text(DateTime.tryParse('${x['at']}')?.toLocal().toString().substring(0, 16) ?? ''),
                trailing: Text('${n < 0 ? '−' : '+'}${fmt(n.abs())}', style: VText.b(14, weight: FontWeight.w800, color: n < 0 ? VColors.red : VColors.gold)),
              );
            }),
        ]),
      ),
    );

// ---------------------------------------------------------------- Daily five

class DailyFive extends StatefulWidget {
  const DailyFive({super.key});
  @override
  State<DailyFive> createState() => _DailyFiveState();
}

class _DailyFiveState extends State<DailyFive> {
  List<MiniQ>? qs;
  final List<int> picks = [];
  int i = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _build());
  }

  void _build() {
    final s = AppScope.of(context);
    ensureMiniData(s);
    final r = seededFor('daily-${MiniStats.today()}');
    final out = <MiniQ>[];
    var tries = 0;
    while (out.length < 5 && tries < 60) {
      tries++;
      final q = kQuestionMakers[r.nextInt(kQuestionMakers.length)](s, r);
      if (q != null) out.add(q);
    }
    if (out.length < 5) {
      Future.delayed(const Duration(milliseconds: 800), () {
        if (mounted) _build();
      });
      return;
    }
    final saved = MiniStats(s.data).part('daily');
    setState(() {
      qs = out;
      if (saved['day'] == MiniStats.today()) {
        picks.addAll([for (final x in asList(saved['picks'])) (x as num).toInt()]);
        i = 5;
      }
    });
  }

  void _pick(int k) {
    if (picks.length > i) return;
    // 29.0: a chime for right, a thud for wrong.
    final right = k == qs![i].answer;
    if (right) {
      final streak = [for (var j = 0; j < picks.length; j++) picks[j] == qs![j].answer].reversed.takeWhile((x) => x).length;
      PackSfx.instance.play('chime${(streak + 1).clamp(1, 6)}', 0.5);
      HapticFeedback.lightImpact();
    } else {
      sfxPlay('lose', volume: 0.45);
      HapticFeedback.mediumImpact();
    }
    setState(() => picks.add(k));
  }

  void _finish() {
    final s = AppScope.of(context);
    final right = [for (var k = 0; k < 5; k++) picks[k] == qs![k].answer].where((x) => x).length;
    final st = MiniStats(s.data);
    st.putPart('daily', {'day': MiniStats.today(), 'score': right, 'picks': picks});
    st.record('daily', score: right * 2, right: right, total: 5, title: 'Daily five');
    PackSfx.instance.play(right >= 5 ? 'win-huge' : right >= 4 ? 'win-big' : right >= 2 ? 'win-small' : 'win-fail', 0.55);
    setState(() => i = 5);
  }

  static const _accent = VColor(0xFFFF4D6D);

  Widget _results(List<MiniQ> l) {
    final right = [for (var k = 0; k < 5; k++) picks[k] == l[k].answer].where((x) => x).length;
    final c = right >= 4 ? VColors.gold : right >= 2 ? VColors.green : VColors.red;
    final verdict = switch (right) { 5 => 'A perfect day', 4 => 'So close', 3 => 'Nice work', 2 => 'Not bad', 1 => 'Tough one', _ => 'Tomorrow is yours' };
    final top = Container(
      decoration: ShapeDecoration(
        shape: cutShape(cut: 20, side: BorderSide(color: c.withValues(alpha: 0.8), width: 1.5)),
        gradient: RadialGradient(center: const Alignment(0, -0.5), radius: 1.2, colors: [Color.alphaBlend(c.withValues(alpha: 0.26), VColors.panel), VColors.panel]),
      ),
      padding: const EdgeInsets.fromLTRB(18, 28, 18, 24),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: right.toDouble()),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${v.round()} of 5', style: VText.d(72, weight: FontWeight.w900, color: c)),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var k = 0; k < 5; k++) Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: Icon(k < v.round() ? Icons.star_rounded : Icons.star_outline_rounded, size: 36, color: k < v.round() ? c : VColors.dim)),
          ]),
          const SizedBox(height: 14),
          Text(verdict, style: VText.d(28, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Five new questions in ', style: VText.b(14, color: VColors.muted)),
            ShopClock(seconds: CardBook.secondsToNextDay, color: VColors.white),
          ]),
        ]),
      ),
    );
    final answers = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var k = 0; k < 5; k++)
        Container(
          margin: EdgeInsets.only(top: k == 0 ? 0 : 9),
          decoration: ShapeDecoration(color: const Color(0xF0171E27), shape: cutShape(cut: 11, side: BorderSide(color: (picks[k] == l[k].answer ? VColors.green : VColors.red).withValues(alpha: 0.6)))),
          padding: const EdgeInsets.all(13),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: picks[k] == l[k].answer ? VColors.green : VColors.red, shape: cutShape(cut: 6)),
              child: Icon(picks[k] == l[k].answer ? Icons.check : Icons.close, size: 18, color: VColors.black),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l[k].title, style: VText.b(13, color: VColors.muted)),
                Text(l[k].options[l[k].answer].label, style: VText.b(16, weight: FontWeight.w700)),
                if (picks[k] != l[k].answer) Text('You said ${l[k].options[picks[k]].label}', style: VText.b(13, color: VColors.red)),
                if (l[k].explain.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(l[k].explain, style: VText.b(13, color: VColors.muted))),
              ]),
            ),
          ]),
        ),
    ]);
    return Scaffold(
      appBar: AppBar(title: Text('Daily five', style: VText.d(23, weight: FontWeight.w900))),
      body: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 900;
        return ListView(padding: pagePad(context, top: 12, bottom: 40), children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1180),
              child: wide
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 5, child: top), const SizedBox(width: 20), Expanded(flex: 6, child: answers)])
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [top, const SizedBox(height: 16), answers]),
            ),
          ),
        ]);
      }),
    );
  }

  void _on() {
    if (picks.length <= i) return;
    sfxPlay('card_whoosh', volume: 0.35);
    i == 4 ? _finish() : setState(() => i++);
  }

  @override
  Widget build(BuildContext context) {
    final l = qs;
    if (l != null && i >= 5) return _results(l);
    final q = l?[i], answered = picks.length > i, duel = q != null && AnswerBoard.isDuel(q);
    final ok = answered && picks[i] == q!.answer;
    final next = GameButton(i == 4 ? 'See my score' : 'Next question', color: _accent, onTap: answered ? _on : null);
    return GameStage(
      id: 'daily',
      title: 'Daily five',
      goal: 'The same five questions for everyone today',
      tint: _accent,
      mapBehind: false,
      loading: q == null,
      keys: q == null ? const {} : answered ? {LogicalKeyboardKey.enter: _on} : answerKeys(q.options.length, _pick),
      steps: [for (var k = 0; k < picks.length; k++) picks[k] == l![k].answer],
      step: i,
      stepCount: 5,
      stats: [
        GStat('Question', '${i + 1} of 5'),
        GStat('Right', '${[for (var k = 0; k < picks.length; k++) picks[k] == l![k].answer].where((x) => x).length}', color: VColors.green),
      ],
      bare: duel,
      scene: q == null
          ? const SizedBox.shrink()
          : AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              child: duel
                  ? Column(key: ValueKey(i), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Padding(padding: const EdgeInsets.only(top: 2, bottom: 12), child: Text(q.title, textAlign: TextAlign.center, style: VText.d(28, weight: FontWeight.w900))),
                      Expanded(child: AnswerBoard(q: q, picked: answered ? picks[i] : -1, onPick: _pick, tint: _accent)),
                    ])
                  : GameScene(key: ValueKey(i), question: q.title, reveal: answered ? (q.explain.isEmpty ? (ok ? 'Right!' : 'Not quite') : q.explain) : null, right: ok, child: q.prompt),
            ),
      side: q == null || duel
          ? null
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AnswerBoard(q: q, picked: answered ? picks[i] : -1, onPick: _pick, tint: _accent),
              const SizedBox(height: 14),
              next,
            ]),
      below: duel ? next : null,
    );
  }
}

// ---------------------------------------------------------------- Quiz Show

class _Quiz {
  _Quiz(this.answer, this.topic, this.clues, this.image);
  final String answer, topic, image;
  final List<String> clues;
}

List<_Quiz> _quizPool(AppScope s) {
  final dd = DiscoverData.instance;
  final out = <_Quiz>[];
  for (final a in dd.agents) {
    out.add(_Quiz(a.name, 'Agent', [
      'An agent whose name starts with "${a.name[0]}"',
      'Role: ${a.role}',
      if (a.abilities.length >= 2) 'Abilities include ${a.abilities.take(2).map((x) => x.name).join(' and ')}',
    ], a.portrait.isNotEmpty ? a.portrait : a.icon));
    for (final b in a.abilities) {
      if (b.name.isEmpty) continue;
      out.add(_Quiz(b.name, 'Ability', [
        'An ability starting with "${b.name[0]}"',
        'It belongs to ${a.name} (${b.slot})',
        if (b.description.isNotEmpty) b.description.replaceAll(b.name, '___').split('.').first,
      ], b.icon));
    }
  }
  for (final m in dd.maps.where((m) => m.sites.isNotEmpty)) {
    final calls = [for (final c in m.callouts) c.region]..shuffle();
    out.add(_Quiz(m.name, 'Map', [
      'A map starting with "${m.name[0]}"',
      'Sites: ${m.sites}',
      if (calls.length >= 3) 'Callouts include ${calls.take(3).join(', ')}',
    ], m.splash));
  }
  for (final w in dd.weapons.where((w) => w.category != 'Melee')) {
    out.add(_Quiz(w.name, 'Weapon', [
      'A weapon starting with "${w.name[0]}"',
      '${w.category}, ${w.cost > 0 ? '${fmt(w.cost)} credits' : 'free'}',
      'Fires ${w.fireRate.toStringAsFixed(2)} times a second, ${w.magazine} bullets, reloads in ${w.reload} s',
    ], w.icon));
  }
  return out;
}

class QuizShow extends StatefulWidget {
  const QuizShow({super.key});
  @override
  State<QuizShow> createState() => _QuizShowState();
}

class _QuizShowState extends State<QuizShow> {
  String topic = 'Mix';
  _Quiz? q;
  int hints = 1;
  bool done = false, right = false, typos = true, excludeSeen = true, showImage = false;
  final c = TextEditingController();
  final r = mpRng();

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _next(AppScope s) {
    final st = MiniStats(s.data).part('quiz');
    final seen = {for (final x in asList(st['seen'])) '$x'};
    var pool = _quizPool(s).where((x) => topic == 'Mix' || x.topic == topic).toList();
    if (excludeSeen) {
      final fresh = pool.where((x) => !seen.contains(x.answer)).toList();
      if (fresh.isNotEmpty) pool = fresh;
    }
    if (pool.isEmpty) return;
    setState(() {
      q = pool[r.nextInt(pool.length)];
      hints = 1;
      done = false;
      right = false;
      showImage = false;
      c.clear();
    });
  }

  void _check(AppScope s, {bool giveUp = false}) {
    final cur = q;
    if (cur == null || done) return;
    final ok = !giveUp && answerMatches(c.text, cur.answer, typos: typos);
    final ms = MiniStats(s.data);
    final st = ms.part('quiz');
    final streak = ok ? ((st['streak'] as num?) ?? 0) + 1 : 0;
    ms.putPart('quiz', {
      ...st,
      'solved': ((st['solved'] as num?) ?? 0) + (ok ? 1 : 0),
      'asked': ((st['asked'] as num?) ?? 0) + 1,
      'streak': streak,
      'bestStreak': math.max((st['bestStreak'] as num?)?.toInt() ?? 0, streak.toInt()),
      'seen': {...asList(st['seen']).map((x) => '$x'), cur.answer}.toList().reversed.take(300).toList(),
    });
    if (ok) ms.record('quiz', score: math.max(1, 4 - hints), right: 1, total: 1, title: 'Quiz Show');
    setState(() {
      done = true;
      right = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      ensureMiniData(s);
      final st = MiniStats(s.data).part('quiz');
      final solved = (st['solved'] as num?)?.toInt() ?? 0, asked = (st['asked'] as num?)?.toInt() ?? 0;
      final cur = q, tint = VColors.violet;
      final topics = Wrap(alignment: WrapAlignment.center, spacing: 7, runSpacing: 7, children: [
        for (final t in const ['Mix', 'Agent', 'Ability', 'Map', 'Weapon'])
          PremiumChip(label: Text(switch (t) { 'Mix' => 'Everything', 'Agent' => 'Agents', 'Ability' => 'Abilities', 'Map' => 'Maps', _ => 'Weapons' }), selected: topic == t, onSelected: (_) {
            setState(() {
              topic = t;
              q = null;
            });
            _next(s);
          }),
      ]);
      return GameStage(
        id: 'quiz',
        title: 'Quiz Show',
        goal: 'Type the answer. Fewer clues, more points',
        tint: tint,
        mapBehind: false,
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Options',
            icon: const Icon(Icons.tune),
            onSelected: (v) => setState(() => v == 'typos' ? typos = !typos : excludeSeen = !excludeSeen),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: 'typos', checked: typos, child: const Text('Allow small typos')),
              CheckedPopupMenuItem(value: 'seen', checked: excludeSeen, child: const Text('Skip questions I\'ve seen')),
            ],
          ),
        ],
        stats: [
          GStat('In a row', '${st['streak'] ?? 0}', color: VColors.gold),
          GStat('Best', '${st['bestStreak'] ?? 0}'),
          GStat(quizRank(solved), '$solved of $asked', color: tint),
        ],
        sceneShare: 0.42,
        scene: cur == null
            ? GameScene(
                question: 'Who, what or where is it?',
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.quiz_outlined, size: 64, color: VColors.violet),
                  const SizedBox(height: 12),
                  Text('You get a clue, and up to two more if you need them.', textAlign: TextAlign.center, style: VText.b(15, color: VColors.muted)),
                ]),
              )
            : GameScene(
                key: ValueKey('${cur.topic}${cur.answer}'),
                question: switch (cur.topic) { 'Agent' => 'Which agent is it?', 'Ability' => 'Which ability is it?', 'Map' => 'Which map is it?', _ => 'Which weapon is it?' },
                reveal: done ? (right ? 'Yes, ${cur.answer}!' : 'It was ${cur.answer}.') : null,
                right: right,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (showImage || done) Flexible(child: Padding(padding: const EdgeInsets.only(bottom: 12), child: webImage(cur.image, fit: BoxFit.contain, filterQuality: FilterQuality.high))),
                  for (final (i, clue) in cur.clues.take(done ? cur.clues.length : hints).indexed)
                    if (!done || i < 2)
                      Padding(
                        padding: const EdgeInsets.only(top: 7),
                        child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(width: 24, height: 24, alignment: Alignment.center, decoration: ShapeDecoration(color: tint, shape: cutShape(cut: 5)), child: Text('${i + 1}', style: VText.d(15, weight: FontWeight.w900, color: VColors.white))),
                          const SizedBox(width: 10),
                          Flexible(child: Text(clue, style: VText.b(16, weight: FontWeight.w600, height: 1.35))),
                        ]),
                      ),
                ]),
              ),
        side: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (cur == null)
            GameButton('Start', icon: Icons.play_arrow_rounded, color: tint, onTap: () => _next(s))
          else if (done) ...[
            GameButton('Next question', color: tint, onTap: () => _next(s)),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: 'VALOWISH Quiz Show (${cur.topic}):\n${cur.clues.map((x) => '• $x').join('\n')}\nCan you guess it?'));
                toast(context, 'Question copied. Send it to a friend.');
              },
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy the question for a friend'),
            ),
          ] else ...[
            TextField(
              controller: c,
              autofocus: MediaQuery.sizeOf(context).width >= 900,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _check(s),
              style: VText.b(18, weight: FontWeight.w700),
              decoration: const InputDecoration(hintText: 'Type your answer'),
            ),
            const SizedBox(height: 11),
            GameButton('Check', color: tint, onTap: () => _check(s)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: hints < cur.clues.length ? () => setState(() => hints++) : null, child: Text(hints < cur.clues.length ? 'One more clue' : 'No more clues'))),
              const SizedBox(width: 9),
              Expanded(child: OutlinedButton(onPressed: showImage ? null : () => setState(() => showImage = true), child: const Text('See the picture'))),
            ]),
            TextButton(onPressed: () => _check(s, giveUp: true), child: const Text('I don\'t know')),
          ],
          const SizedBox(height: 18),
          topics,
        ]),
      );
    });
  }
}

// ---------------------------------------------------------------- Random Skin Picker

class SkinPicker extends StatefulWidget {
  const SkinPicker({super.key, this.embedded = false});
  /// 14.1.2: its own Discover tab (no app bar there).
  final bool embedded;
  @override
  State<SkinPicker> createState() => _SkinPickerState();
}

class _SkinPickerState extends State<SkinPicker> {
  static const eds = ['Select', 'Deluxe', 'Premium', 'Exclusive', 'Ultra', ''];
  final Set<String> editions = {...eds};
  Set<String>? weapons;
  bool ownedOnly = false, wishOnly = false, skipStandard = true, spinning = false;
  List<Item> reel = [];
  Item? result;
  final scroll = ScrollController();
  final r = mpRng();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  List<Item> _pool(AppScope s) => s.catalog.kind('skins').where((x) {
        if (!x.known || x.icon.isEmpty || x.weapon.isEmpty) return false;
        if (skipStandard && x.isDefault) return false;
        if (!editions.contains(x.edition)) return false;
        if (weapons != null && !weapons!.contains(x.weapon)) return false;
        if (ownedOnly && !s.data.owns(x.id)) return false;
        if (wishOnly && !s.data.wishlist.contains(x.id)) return false;
        return true;
      }).toList();

  Future<void> _spin(AppScope s) async {
    final pool = _pool(s);
    if (pool.isEmpty) {
      toast(context, 'No skins match these filters');
      return;
    }
    final win = pool[r.nextInt(pool.length)];
    setState(() {
      reel = [for (var i = 0; i < 40; i++) pool[r.nextInt(pool.length)], win, for (var i = 0; i < 3; i++) pool[r.nextInt(pool.length)]];
      result = null;
      spinning = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!scroll.hasClients) return;
    scroll.jumpTo(0);
    final w = context.size?.width ?? 400;
    const tile = 150.0;
    await scroll.animateTo(40 * tile - (w - 32) / 2 + tile / 2, duration: const Duration(milliseconds: 3200), curve: Curves.easeOutQuart);
    if (mounted) setState(() {
      result = win;
      spinning = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure('skins');
      final allWeapons = {for (final x in s.catalog.kind('skins')) if (x.weapon.isNotEmpty) x.weapon}.toList()..sort();
      final res = result;
      return Scaffold(
        backgroundColor: widget.embedded ? Colors.transparent : null,
        appBar: widget.embedded ? null : AppBar(title: const Text('Random skin picker')),
        body: ListView(padding: gamePad(context), children: [
          SizedBox(
            height: 170,
            child: Stack(children: [
              ListView.builder(
                controller: scroll,
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: reel.isEmpty ? 6 : reel.length,
                itemBuilder: (c, i) => Container(
                  width: 142,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  padding: const EdgeInsets.all(8),
                  decoration: ShapeDecoration(color: reel.isEmpty ? VColors.panel : itemColor(reel[i]).withValues(alpha: 0.18), shape: cutShape(cut: 8, side: BorderSide(color: reel.isEmpty ? VColors.line : itemColor(reel[i])))),
                  child: reel.isEmpty ? const Icon(Icons.help_outline, color: VColors.muted) : Column(children: [Expanded(child: Art(reel[i], height: 80)), Text(reel[i].name, maxLines: 2, textAlign: TextAlign.center, style: VText.b(11, weight: FontWeight.w700))]),
                ),
              ),
              Center(child: Container(width: 3, color: VColors.gold)),
            ]),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
            onPressed: spinning ? null : () => _spin(s),
            icon: const Icon(Icons.casino_outlined),
            label: Text(res == null ? 'Spin' : 'Spin again'),
          ),
          Center(child: Muted('${_pool(s).length} skins in the reel', size: 11)),
          if (res != null) ...[
            const SizedBox(height: 14),
            Panel(
              accent: itemColor(res),
              child: Column(children: [
                SizedBox(height: 120, child: Art(res, height: 120)),
                Text(res.name, textAlign: TextAlign.center, style: VText.d(26, weight: FontWeight.w900)),
                Text([if (res.edition.isNotEmpty) '${res.edition} Edition', if (priceOf(s.data, res) != null) '${fmt(priceOf(s.data, res)!)} VP'].join(' · '), style: VText.b(13, color: VColors.muted)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                  OutlinedButton.icon(onPressed: () => s.data.toggle('wishlist', res.id), icon: Icon(s.data.wishlist.contains(res.id) ? Icons.favorite : Icons.favorite_border, size: 18), label: Text(s.data.wishlist.contains(res.id) ? 'In wishlist' : 'Add to wishlist')),
                  OutlinedButton.icon(onPressed: () => addToTierList(context, [res.id]), icon: const Icon(Icons.leaderboard_outlined, size: 18), label: const Text('Add to tier list')),
                  OutlinedButton.icon(onPressed: () => openSkin(context, res.id), icon: const Icon(Icons.info_outline, size: 18), label: const Text('Details')),
                ]),
              ]),
            ),
          ],
          const SizedBox(height: 16),
          Text('Editions', style: VText.m(10)),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in eds) PremiumChip(label: Text(e.isEmpty ? 'No edition' : e), selected: editions.contains(e), onSelected: (v) => setState(() => v ? editions.add(e) : editions.remove(e))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Text('Weapons', style: VText.m(10)),
            const Spacer(),
            TextButton(onPressed: () => setState(() => weapons = null), child: const Text('Select all')),
            TextButton(onPressed: () => setState(() => weapons = {}), child: const Text('Clear all')),
          ]),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final w in allWeapons)
              PremiumChip(label: Text(w), selected: weapons == null || weapons!.contains(w), onSelected: (v) => setState(() {
                    weapons ??= {...allWeapons};
                    v ? weapons!.add(w) : weapons!.remove(w);
                  })),
          ]),
          const SizedBox(height: 6),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: ownedOnly, onChanged: (v) => setState(() => ownedOnly = v), title: const Text('Only skins I own')),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: wishOnly, onChanged: (v) => setState(() => wishOnly = v), title: const Text('Only my wishlist')),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: skipStandard, onChanged: (v) => setState(() => skipStandard = v), title: const Text('Skip Standard skins')),
        ]),
      );
    });
  }
}

// ---------------------------------------------------------------- Taste Sync

const kTasteLinkBase = 'https://alexgodly.github.io/VALOWISH/app/?taste=';

String tasteCode(Map<String, dynamic> t) => 'VWS1.${base64Url.encode(utf8.encode(jsonEncode(t))).replaceAll('=', '')}';
Map<String, dynamic>? readTaste(String text) {
  var t = text.trim();
  final m = RegExp(r'taste=([A-Za-z0-9._\-]+)').firstMatch(t);
  if (m != null) t = m[1]!;
  if (!t.startsWith('VWS1.')) return null;
  try {
    var b = t.substring(5);
    while (b.length % 4 != 0) {
      b += '=';
    }
    final j = asMap(jsonDecode(utf8.decode(base64Url.decode(b))));
    return asList(j['q']).isEmpty ? null : Map<String, dynamic>.from(j);
  } catch (_) {
    return null;
  }
}

void openTasteFromStartLink(BuildContext context) {
  if (!kIsWeb) return;
  final code = Uri.base.queryParameters['taste'];
  if (code == null || code.isEmpty) return;
  final t = readTaste('VWS1.${code.startsWith('VWS1.') ? code.substring(5) : code}') ?? readTaste(code);
  if (t != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => TastePlay(taste: t, friend: true)));
}

class TasteSync extends StatelessWidget {
  const TasteSync({super.key, this.embedded = false});
  /// 14.1.2: its own Discover tab (no app bar there).
  final bool embedded;
  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final recent = [for (final x in asList(MiniStats(s.data).part('taste')['recent'])) if (x is Map) Map<String, dynamic>.from(x)];
      return Scaffold(
        backgroundColor: embedded ? Colors.transparent : null,
        appBar: embedded ? null : AppBar(title: const Text('Taste sync')),
        body: ListView(padding: gamePad(context), children: [
          const Muted('Pick between two options a few times, then send the link. Your friend picks the same pairs and you both see how much your tastes match. The link holds everything: no account, never expires.', size: 12),
          const SizedBox(height: 12),
          for (final (k, label, icon) in const [('skins', 'Skins', Icons.style_outlined), ('sprays', 'Sprays', Icons.format_paint_outlined), ('playercards', 'Player cards', Icons.badge_outlined), ('custom', 'Make your own', Icons.edit_note)])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                padding: EdgeInsets.zero,
                child: ListTile(leading: Icon(icon, color: VColors.green), title: Text(label, style: VText.b(15, weight: FontWeight.w800)), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TasteCreate(kind: k)))),
              ),
            ),
          OutlinedButton.icon(
            onPressed: () async {
              final t = await askText(context, title: 'Open a comparison', hint: 'Paste the link or code');
              if (t == null || !context.mounted) return;
              final j = readTaste(t);
              if (j == null) return toast(context, 'That isn\'t a Taste Sync link');
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => TastePlay(taste: j, friend: true)));
            },
            icon: const Icon(Icons.download),
            label: const Text('Open a friend\'s link'),
          ),
          if (recent.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Recent comparisons', style: VText.m(10)),
            for (final x in recent)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.compare_arrows),
                title: Text('${x['t']}'),
                subtitle: Text(x['match'] == null ? 'Made by you · waiting for your friend' : '${x['match']}% match with ${x['with'] ?? 'a friend'}'),
                trailing: IconButton(
                  tooltip: 'Copy link',
                  icon: const Icon(Icons.link),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: '$kTasteLinkBase${tasteCode(Map<String, dynamic>.from(asMap(x['code'])))}'));
                    toast(context, 'Link copied');
                  },
                ),
              ),
          ],
        ]),
      );
    });
  }
}

class TasteCreate extends StatefulWidget {
  const TasteCreate({super.key, required this.kind});
  final String kind;
  @override
  State<TasteCreate> createState() => _TasteCreateState();
}

class _TasteCreateState extends State<TasteCreate> {
  final title = TextEditingController(), name = TextEditingController();
  int count = 5;
  final List<Map<String, dynamic>> custom = [];

  @override
  void dispose() {
    title.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> _addCustom() async {
    final type = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final (k, l) in const [('text', 'Text'), ('skins', 'Skin'), ('sprays', 'Spray'), ('playercards', 'Card')]) ListTile(title: Text(l), onTap: () => Navigator.pop(c, k)),
      ])),
    );
    if (type == null || !mounted) return;
    if (type == 'text') {
      final a = await askText(context, title: 'Option a');
      if (a == null || !mounted) return;
      final b = await askText(context, title: 'Option B');
      if (b == null) return;
      setState(() => custom.add({'y': 'text', 'a': a.trim(), 'b': b.trim()}));
    } else {
      final ids = await pickItems(context, title: 'Pick two', kinds: [type], max: 2);
      if (ids == null || ids.length < 2) return;
      setState(() => custom.add({'y': type, 'a': ids[0], 'b': ids[1]}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.catalog.ensure(widget.kind == 'custom' ? 'skins' : widget.kind);
    return Scaffold(
      appBar: AppBar(title: Text(widget.kind == 'custom' ? 'Make your own' : 'New comparison')),
      body: ListView(padding: gamePad(context), children: [
        TextField(controller: title, maxLength: 50, decoration: const InputDecoration(labelText: 'Title', hintText: 'e.g. Which Vandal would you pick?')),
        TextField(controller: name, maxLength: 24, decoration: const InputDecoration(labelText: 'Your name')),
        if (widget.kind != 'custom') ...[
          const Text('Number of pairs'),
          Wrap(spacing: 6, children: [for (final n in const [5, 10, 15]) PremiumChip(label: Text('$n'), selected: count == n, onSelected: (_) => setState(() => count = n))]),
        ] else ...[
          Row(children: [Text('${custom.length} / 15 questions', style: VText.b(14, weight: FontWeight.w800)), const Spacer(), TextButton.icon(onPressed: custom.length >= 15 ? null : _addCustom, icon: const Icon(Icons.add), label: const Text('Add'))]),
          for (final (i, q) in custom.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(q['y'] == 'text' ? '${q['a']} vs ${q['b']}' : '${s.catalog.item('${q['a']}').name} vs ${s.catalog.item('${q['b']}').name}'),
              trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => custom.removeAt(i))),
            ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () {
            List<Map<String, dynamic>> qs;
            if (widget.kind == 'custom') {
              if (custom.isEmpty) return toast(context, 'Add at least one question');
              qs = custom;
            } else {
              final pool = s.catalog.kind(widget.kind).where((x) => x.known && x.icon.isNotEmpty && !x.isDefault).toList()..shuffle();
              if (pool.length < count * 2) return toast(context, 'Still loading, try again in a moment');
              qs = [for (var i = 0; i < count; i++) {'y': widget.kind, 'a': pool[i * 2].id, 'b': pool[i * 2 + 1].id}];
            }
            final t = {'v': 1, 't': title.text.trim().isEmpty ? 'Taste Sync' : title.text.trim(), 'n': name.text.trim().isEmpty ? 'A friend' : name.text.trim(), 'q': qs};
            Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => TastePlay(taste: t)));
          },
          child: const Text('Start choosing'),
        ),
      ]),
    );
  }
}

class TastePlay extends StatefulWidget {
  const TastePlay({super.key, required this.taste, this.friend = false});
  final Map<String, dynamic> taste;
  /// Answering someone else's link (the creator's picks are inside it).
  final bool friend;
  @override
  State<TastePlay> createState() => _TastePlayState();
}

class _TastePlayState extends State<TastePlay> {
  final List<int> picks = [];

  List<Map> get qs => [for (final x in asList(widget.taste['q'])) if (x is Map) x];

  void _save(AppScope s, Map<String, dynamic>? code, int? match) {
    final ms = MiniStats(s.data);
    final p = ms.part('taste');
    final recent = [for (final x in asList(p['recent'])) if (x is Map) x];
    ms.putPart('taste', {
      ...p,
      'recent': [
        {'id': uid(), 't': widget.taste['t'], 'with': widget.friend ? widget.taste['n'] : null, 'match': match, 'code': code},
        ...recent,
      ].take(30).toList(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    for (final k in {for (final q in qs) '${q['y']}'}) {
      if (k != 'text') s.catalog.ensure(k);
    }
    final done = picks.length >= qs.length;
    final theirs = [for (final x in asList(widget.taste['p'])) (x as num).toInt()];
    if (done) return Scaffold(appBar: AppBar(title: Text('${widget.taste['t']}')), body: _result(s, theirs));
    final q = qs[picks.length], text = q['y'] == 'text';
    Widget words(int i) => Expanded(
          child: Material(
            color: const Color(0xF0171E27),
            shape: cutShape(cut: 18, side: BorderSide(color: VColors.white.withValues(alpha: 0.13), width: 1.2)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => setState(() => picks.add(i)),
              child: Center(child: Padding(padding: const EdgeInsets.all(16), child: Text('${q[i == 0 ? 'a' : 'b']}', textAlign: TextAlign.center, style: VText.d(32, weight: FontWeight.w900)))),
            ),
          ),
        );
    return GameStage(
      id: 'taste',
      title: '${widget.taste['t']}',
      goal: widget.friend ? 'Pick yours, then see how much you match ${widget.taste['n']}' : 'Pick the one you like more',
      tint: VColors.green,
      steps: [for (final _ in picks) null],
      step: picks.length,
      stepCount: qs.length,
      bare: true,
      scene: text
          ? LayoutBuilder(builder: (context, box) {
              final kids = [words(0), const SizedBox(width: 14, height: 14), words(1)];
              return box.maxWidth < 620 ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: kids) : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: kids);
            })
          : AnswerBoard(
              key: ValueKey(picks.length),
              q: MiniQ(prompt: const SizedBox.shrink(), grid: true, answer: 0, options: [for (final k in const ['a', 'b']) MiniOpt(s.catalog.item('${q[k]}').name, item: s.catalog.item('${q[k]}'))]),
              picked: -1,
              onPick: (i) => setState(() => picks.add(i)),
              tint: VColors.green,
            ),
      below: picks.isEmpty ? null : Center(child: TextButton.icon(onPressed: () => setState(picks.removeLast), icon: const Icon(Icons.undo), label: const Text('Undo'))),
    );
  }

  Widget _result(AppScope s, List<int> theirs) {
    if (!widget.friend) {
      final code = {...widget.taste, 'p': picks};
      final link = '$kTasteLinkBase${tasteCode(code)}';
      return ListView(padding: pagePad(context, top: 16, bottom: 40), children: [
        const Icon(Icons.check_circle, color: VColors.green, size: 56),
        Text('Your picks are in the link', textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        const Muted('Send it to a friend. They pick the same pairs and see your match.', size: 12),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: link));
            _save(s, code, null);
            toast(context, 'Link copied');
          },
          icon: const Icon(Icons.link),
          label: const Text('Copy link'),
        ),
      ]);
    }
    var same = 0;
    for (var i = 0; i < picks.length && i < theirs.length; i++) {
      if (picks[i] == theirs[i]) same++;
    }
    final match = theirs.isEmpty ? 0 : (same * 100 / math.min(picks.length, theirs.length)).round();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_saved) {
        _saved = true;
        _save(s, null, match);
      }
    });
    return ListView(padding: pagePad(context, top: 16, bottom: 40), children: [
      Text('$match%', textAlign: TextAlign.center, style: VText.d(56, weight: FontWeight.w900, color: match >= 70 ? VColors.green : match >= 40 ? VColors.amber : VColors.red)),
      Text('match with ${widget.taste['n']}', textAlign: TextAlign.center, style: VText.b(15, color: VColors.muted)),
      const SizedBox(height: 14),
      Text('You agree on', style: VText.d(21, weight: FontWeight.w900)),
      for (var i = 0; i < picks.length && i < theirs.length; i++)
        if (picks[i] == theirs[i])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.favorite, color: VColors.green),
            title: Text(qs[i]['y'] == 'text' ? '${qs[i][picks[i] == 0 ? 'a' : 'b']}' : s.catalog.item('${qs[i][picks[i] == 0 ? 'a' : 'b']}').name),
          ),
    ]);
  }

  bool _saved = false;
}

// ---------------------------------------------------------------- weekly

String weekKey([DateTime? at]) {
  final t = (at ?? DateTime.now()).toUtc();
  final thursday = t.add(Duration(days: 4 - (t.weekday)));
  final first = DateTime.utc(thursday.year, 1, 1);
  final week = ((thursday.difference(first).inDays) / 7).floor() + 1;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

const _themes = [
  ('Favorite Vandal skin', 'skins', 'Vandal'),
  ('Favorite Phantom skin', 'skins', 'Phantom'),
  ('Favorite Sheriff skin', 'skins', 'Sheriff'),
  ('Favorite knife', 'skins', 'Melee'),
  ('Favorite Operator skin', 'skins', 'Operator'),
  ('Favorite Classic skin', 'skins', 'Classic'),
  ('Favorite spray', 'sprays', ''),
  ('Favorite player card', 'playercards', ''),
  ('Favorite gun buddy', 'buddies', ''),
  ('Favorite Ghost skin', 'skins', 'Ghost'),
];

/// WishCoins for finishing the week's theme World Cup.
const kWeeklyReward = 100;

class WeeklyCards extends StatefulWidget {
  const WeeklyCards({super.key, required this.stats});
  final MiniStats stats;
  @override
  State<WeeklyCards> createState() => _WeeklyCardsState();
}

class _WeeklyCardsState extends State<WeeklyCards> {
  int _shower = 0;
  MiniStats get stats => widget.stats;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final wk = weekKey();
    final r = seededFor('week-$wk');
    final theme = _themes[r.nextInt(_themes.length)];
    s.catalog.ensure(theme.$2);
    final cups = skinCups(s.data).where((c) => c['weekly'] == wk).toList();
    final cup = cups.firstOrNull;
    final st = cup == null ? null : CupState(cup);
    final done = cups.where((c) => CupState(c).finished).toList();
    final claimed = stats.part('weekly')['claimed'] == wk;
    final winner = done.isEmpty ? null : s.catalog.item(CupState(done.first).winner!);
    // 29.0: a fan of this week's contenders (or a preview of the theme).
    var faces = <Item>[];
    if (cup != null) {
      faces = [for (final id in asList(cup['entries']).take(8)) s.catalog.item('$id')].where((x) => x.icon.isNotEmpty).take(4).toList();
    } else {
      final pool = s.catalog.kind(theme.$2).where((x) => x.known && x.icon.isNotEmpty && !x.isDefault && (theme.$3.isEmpty || x.weapon == theme.$3)).toList()..sort((a, b) => a.id.compareTo(b.id));
      if (pool.isNotEmpty) faces = ([...pool]..shuffle(seededFor('entries-$wk'))).take(4).toList();
    }
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final status = claimed
        ? 'Reward collected. A new theme comes on Monday.'
        : winner != null
            ? 'Your winner: ${winner.name}. Collect your reward!'
            : st == null
                ? 'Pick your favourite in a bracket of 8. Finish it for the reward.'
                : '${st.roundName} · match ${st.match + 1} of ${st.matches}';

    final fan = SizedBox(
      width: wide ? 230 : double.infinity,
      height: wide ? 120 : 92,
      child: LayoutBuilder(builder: (context, box) {
        final n = winner != null ? 1 : faces.length;
        if (n == 0) return const Center(child: Icon(Icons.emoji_events, color: VColors.gold, size: 48));
        final w = math.min(box.maxWidth / (n * 0.75 + 0.4), box.maxHeight * 1.7);
        return Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
          for (var k = 0; k < n; k++)
            Transform.translate(
              offset: Offset((k - (n - 1) / 2) * w * 0.68, ((k - (n - 1) / 2).abs()) * 6),
              child: Transform.rotate(
                angle: (k - (n - 1) / 2) * 0.1,
                child: Container(
                  width: w,
                  height: box.maxHeight * 0.92,
                  padding: const EdgeInsets.all(6),
                  decoration: ShapeDecoration(
                    color: VColors.panel2,
                    shape: cutShape(cut: 8, side: BorderSide(color: VColors.gold.withValues(alpha: winner != null ? 1 : 0.55), width: winner != null ? 2 : 1)),
                    shadows: const [BoxShadow(color: VShadow(0xDD000000), blurRadius: 10, offset: Offset(0, 4))],
                  ),
                  child: Art(winner ?? faces[k], height: box.maxHeight * 0.7),
                ),
              ),
            ),
        ]);
      }),
    );

    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        const Icon(Icons.emoji_events, size: 14, color: VColors.gold),
        const SizedBox(width: 4),
        Text('Weekly world cup', style: VText.m(9, color: VColors.gold)),
      ]),
      Text(theme.$1.toUpperCase(), maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(wide ? 26 : 22, weight: FontWeight.w900)),
      const SizedBox(height: 2),
      Text(status, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)),
      const SizedBox(height: 10),
      CupSteps(done: st?.done ?? 0, finished: winner != null),
    ]);

    final action = claimed
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: ShapeDecoration(color: VColors.green.withValues(alpha: 0.14), shape: cutShape(cut: 8, side: const BorderSide(color: VColors.green))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.check, color: VColors.green, size: 18), const SizedBox(width: 6), Text('Collected', style: VText.d(15, weight: FontWeight.w900, color: VColors.green))]),
          )
        : winner != null
            ? FilledButton(
                style: FilledButton.styleFrom(backgroundColor: VColors.gold, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
                onPressed: () {
                  stats.putPart('weekly', {'claimed': wk});
                  stats.earn(kWeeklyReward, 'Weekly theme: ${theme.$1}', xp: 10000);
                  weeklyClaimFx();
                  setState(() => _shower++);
                  toast(context, '+${wishCoins(kWeeklyReward)} and 10,000 XP');
                },
                child: Row(mainAxisSize: MainAxisSize.min, children: [const WishCoin(size: 18), const SizedBox(width: 6), Text('Collect +$kWeeklyReward', style: VText.d(15, weight: FontWeight.w900, color: VColors.black))]),
              )
            : FilledButton(
                style: FilledButton.styleFrom(backgroundColor: VColors.red, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
                onPressed: () => _open(context, s, wk, theme),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.play_arrow_rounded, size: 20),
                  Text(st == null ? 'Play' : 'Continue', style: VText.d(15, weight: FontWeight.w900, color: VColors.white)),
                  const SizedBox(width: 10),
                  const WishCoin(size: 15),
                  Text(' +$kWeeklyReward', style: VText.b(13, weight: FontWeight.w900, color: VColors.gold)),
                ]),
              );

    return Stack(clipBehavior: Clip.none, children: [
      Material(
        color: VColors.panel,
        shape: cutShape(cut: 16, side: BorderSide(color: VColors.gold.withValues(alpha: 0.85), width: 1.5)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: claimed || winner != null ? null : () => _open(context, s, wk, theme),
          child: Sheen(
            color: const VColor(0xFFFFE6A3),
            strength: claimed ? 0 : 0.12,
            child: Container(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFF33270E), VColors.panel, VColor(0xFF2A1015)])),
              padding: const EdgeInsets.all(16),
              child: wide
                  ? Row(children: [fan, const SizedBox(width: 20), Expanded(child: text), const SizedBox(width: 14), action])
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [fan, const SizedBox(height: 14), text, const SizedBox(height: 14), action]),
            ),
          ),
        ),
      ),
      if (_shower > 0) Positioned.fill(child: IgnorePointer(child: CoinShower(key: ValueKey(_shower)))),
    ]);
  }

  void _open(BuildContext context, AppScope s, String wk, (String, String, String) theme) {
    sfxPlay('card_whoosh', volume: 0.4);
    _playTheme(context, s, wk, theme);
  }

  void _playTheme(BuildContext context, AppScope s, String wk, (String, String, String) theme) {
    s.catalog.ensure(theme.$2);
    final cups = skinCups(s.data);
    final open = cups.where((c) => c['weekly'] == wk && !CupState(c).finished).firstOrNull;
    if (open != null) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CupPlayScreen(id: '${open['id']}')));
      return;
    }
    final pool = s.catalog.kind(theme.$2).where((x) => x.known && x.icon.isNotEmpty && !x.isDefault && (theme.$3.isEmpty || x.weapon == theme.$3)).toList();
    if (pool.length < 8) {
      toast(context, 'Still loading this week\'s theme, try again in a moment');
      return;
    }
    final r = seededFor('entries-$wk');
    pool.sort((a, b) => a.id.compareTo(b.id));
    final entries = ([...pool]..shuffle(r)).take(8).map((x) => x.id).toList();
    final now = DateTime.now().toUtc().toIso8601String();
    final c = {
      'id': uid(), 'name': '$wk · ${theme.$1}', 'by': 'VALOWISH', 'note': 'This week\'s theme', 'kind': theme.$2, 'entries': entries,
      'picks': <String>[], 'shared': true, 'fav': false, 'plays': 0, 'at': now, 'used': now, 'weekly': wk,
    };
    s.data.db['skinCups'] = [c, ...cups];
    s.data.save();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CupPlayScreen(id: '${c['id']}')));
  }
}
