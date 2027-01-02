// 22.0: new guessing games: Agent Wordle, Emoji Agent, Silhouette, Ability
// Tiles, Skin Zoom, Buddy Name, Spike Timer and Shooting Range.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/discover_data.dart';
import '../data/game_content.dart' show RankTier;
import '../data/multiplayer.dart' show Mp, mpLive, mpRng;
import 'game_stage.dart';
import 'minigames_screen.dart' show MiniOpt, MiniQ, agentOpt, miniDef, showRunResult;
import 'games_valorant.dart' show FacePicker;
import 'puzzle_page.dart' show PuzzleRun;
import 'net_image.dart';
import 'pack_rip.dart' show sfxPlay;
import 'theme.dart';
import 'widgets.dart';

// ---------------------------------------------------------------- agent facts

/// Facts for Agent Wordle: gender, where they're from, the year they came out.
/// Agents missing here (new ones) show "?" for those clues.
const kAgentFacts = <String, (String, String, int)>{
  'Brimstone': ('Male', 'USA', 2020),
  'Viper': ('Female', 'USA', 2020),
  'Omen': ('Male', 'Unknown', 2020),
  'Killjoy': ('Female', 'Germany', 2020),
  'Cypher': ('Male', 'Morocco', 2020),
  'Sova': ('Male', 'Russia', 2020),
  'Sage': ('Female', 'China', 2020),
  'Phoenix': ('Male', 'UK', 2020),
  'Jett': ('Female', 'South Korea', 2020),
  'Reyna': ('Female', 'Mexico', 2020),
  'Raze': ('Female', 'Brazil', 2020),
  'Breach': ('Male', 'Sweden', 2020),
  'Skye': ('Female', 'Australia', 2020),
  'Yoru': ('Male', 'Japan', 2021),
  'Astra': ('Female', 'Ghana', 2021),
  'KAY/O': ('Robot', 'Unknown', 2021),
  'Chamber': ('Male', 'France', 2021),
  'Neon': ('Female', 'Philippines', 2022),
  'Fade': ('Female', 'Turkey', 2022),
  'Harbor': ('Male', 'India', 2022),
  'Gekko': ('Male', 'USA', 2023),
  'Deadlock': ('Female', 'Norway', 2023),
  'Iso': ('Male', 'China', 2023),
  'Clove': ('Non-binary', 'UK', 2024),
  'Vyse': ('Female', 'Unknown', 2024),
  'Tejo': ('Male', 'Colombia', 2025),
  'Waylay': ('Female', 'Thailand', 2025),
  'Veto': ('Male', 'Senegal', 2025),
  'Miks': ('Male', 'Croatia', 2026),
  'Hush': ('Female', 'China', 2026),
};

/// The part of the world of each origin.
const kContinent = {
  'USA': 'Americas', 'Mexico': 'Americas', 'Brazil': 'Americas', 'Colombia': 'Americas',
  'Germany': 'Europe', 'Russia': 'Europe', 'UK': 'Europe', 'Sweden': 'Europe', 'France': 'Europe', 'Norway': 'Europe', 'Turkey': 'Europe', 'Croatia': 'Europe',
  'China': 'Asia', 'South Korea': 'Asia', 'Japan': 'Asia', 'Philippines': 'Asia', 'India': 'Asia', 'Thailand': 'Asia',
  'Morocco': 'Africa', 'Ghana': 'Africa', 'Senegal': 'Africa', 'Australia': 'Oceania',
};

/// Emoji clues for Emoji Agent.
const kAgentEmoji = <String, String>{
  'Brimstone': '🚬 📡 ☁️ 🔥',
  'Viper': '🐍 ☣️ 🧪 💚',
  'Omen': '👻 🌑 🌀 🗡️',
  'Killjoy': '🤖 🐝 🔒 🧠',
  'Cypher': '🕵️ 📷 🕸️ 🎩',
  'Sova': '🏹 🦉 ⚡ 👁️',
  'Sage': '❄️ 🧊 💚 🙏',
  'Phoenix': '🔥 🐦 ↩️ 🎤',
  'Jett': '💨 🔪 🌪️ ☁️',
  'Reyna': '👁️ 💜 🧛 🍷',
  'Raze': '💣 🤖 🚀 🎨',
  'Breach': '🦾 💥 🌋 ⚡',
  'Skye': '🐺 🦅 🌿 🐯',
  'Yoru': '🎭 🌀 👣 ⛩️',
  'Astra': '🌌 ⭐ 🔮 🪐',
  'KAY/O': '🤖 ⚔️ 💡 🔌',
  'Chamber': '🎩 🔫 ☕ 🇫🇷',
  'Neon': '⚡ 🏃‍♀️ 💙 🔵',
  'Fade': '😱 🌑 🐺 💭',
  'Harbor': '🌊 💧 🛡️ 🗿',
  'Gekko': '🦎 🐾 💚 🤙',
  'Deadlock': '🕸️ 🧊 🔒 🐺',
  'Iso': '🛡️ 🟣 🥊 🎯',
  'Clove': '🦋 💀 💖 🔁',
  'Vyse': '🌹 🌿 🗡️ ⚙️',
  'Tejo': '🚀 🎯 💥 🧓',
  'Waylay': '💫 ⚡ 🌈 🏃',
  'Veto': '🚫 🧬 🔫 🛡️',
  'Miks': '🎧 🔊 🎶 💃',
  'Hush': '🤫 🧠 🪨 🌀',
};

List<AgentInfo> _agents() => DiscoverData.instance.agents.where((a) => a.icon.isNotEmpty).toList();

(List<MiniOpt>, int) _pick(MiniOpt right, List<MiniOpt> wrong, int n, math.Random r) {
  final opts = [right, ...wrong.take(n - 1)]..shuffle(r);
  return (opts, opts.indexOf(right));
}

// ---------------------------------------------------------------- simple rounds

MiniQ? qSilhouette(AppScope s, math.Random r) {
  final ags = _agents().where((a) => a.portrait.isNotEmpty).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final wrong = ags.where((x) => x.id != a.id).toList()..shuffle(r);
  final (opts, i) = _pick(MiniOpt(a.name, image: a.icon, round: true), [for (final w in wrong) MiniOpt(w.name, image: w.icon, round: true)], 4, r);
  return MiniQ(
    title: 'Whose silhouette is this?',
    // A light behind them, so the shadow stands out.
    prompt: inScene(
      (h) => Container(
        height: h,
        width: h * 1.3,
        decoration: BoxDecoration(gradient: RadialGradient(radius: 0.62, colors: [VColors.white.withValues(alpha: 0.5), Colors.transparent])),
        child: ColorFiltered(colorFilter: const ColorFilter.mode(Color(0xFF05070A), BlendMode.srcIn), child: webImage(a.portrait, fit: BoxFit.contain, filterQuality: FilterQuality.high)),
      ),
      most: 620,
    ),
    options: opts,
    answer: i,
    grid: true,
    explain: 'That was ${a.name}.',
  );
}

MiniQ? qEmojiAgent(AppScope s, math.Random r) {
  final ags = _agents().where((a) => kAgentEmoji.containsKey(a.name)).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final wrong = _agents().where((x) => x.id != a.id).toList()..shuffle(r);
  final (opts, i) = _pick(agentOpt(a), [for (final w in wrong) agentOpt(w)], 4, r);
  return MiniQ(
    title: 'Which agent do these emojis describe?',
    prompt: inScene((h) => FittedBox(fit: BoxFit.scaleDown, child: Text(kAgentEmoji[a.name]!, style: TextStyle(fontSize: (h * 0.42).clamp(44, 92).toDouble(), letterSpacing: 10))), usual: 110),
    options: opts,
    answer: i,
    grid: true,
    explain: 'It was ${a.name}: ${kAgentEmoji[a.name]}',
  );
}

MiniQ? qSkinZoom(AppScope s, math.Random r) {
  final skins = s.catalog.kind('skins').where((x) => !x.isDefault && x.known && x.weapon.isNotEmpty && x.icon.isNotEmpty).toList();
  if (skins.length < 20) return null;
  final it = skins[r.nextInt(skins.length)];
  // Same weapon first, so the gun's shape doesn't give it away.
  final same = skins.where((x) => x.id != it.id && x.weapon == it.weapon).toList()..shuffle(r);
  final other = skins.where((x) => x.id != it.id && x.weapon != it.weapon).toList()..shuffle(r);
  final wrong = [...same, ...other];
  final (opts, i) = _pick(MiniOpt(it.name), [for (final w in wrong) MiniOpt(w.name)], 4, r);
  final ax = r.nextDouble() * 1.4 - 0.7, ay = r.nextDouble() * 0.8 - 0.4;
  return MiniQ(
    title: 'Which skin is this close-up from?',
    prompt: inScene(
      (h) => Container(
        height: h,
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(color: const Color(0xFF0B0F15), shape: cutShape(cut: 14)),
        child: FittedBox(fit: BoxFit.cover, alignment: Alignment(ax, ay), clipBehavior: Clip.hardEdge, child: SizedBox(width: 1500, height: 520, child: webImage([for (final c in it.chromas.take(1)) c.render, it.icon].firstWhere((u) => u.isNotEmpty), fallbacks: [it.icon], fit: BoxFit.contain, filterQuality: FilterQuality.high, cacheWidth: 2048))),
      ),
      most: 460,
    ),
    options: opts,
    answer: i,
    explain: 'That was the ${it.name}.',
  );
}

MiniQ? qBuddyName(AppScope s, math.Random r) {
  final l = s.catalog.kind('buddies').where((x) => x.known && x.icon.isNotEmpty).toList();
  if (l.length < 12) return null;
  final it = l[r.nextInt(l.length)];
  final wrong = l.where((x) => x.id != it.id).toList()..shuffle(r);
  final (opts, i) = _pick(MiniOpt(it.name), [for (final w in wrong) MiniOpt(w.name)], 6, r);
  return MiniQ(title: 'What is this gun buddy called?', prompt: inScene((h) => Art(it, height: h), most: 300), options: opts, answer: i, explain: 'It\'s the ${it.name}.');
}

// ---------------------------------------------------------------- Agent Wordle

class AgentWordle extends StatefulWidget {
  const AgentWordle({super.key, this.run});

  /// 46.0: the agent of the day, on the page of the daily puzzles.
  final PuzzleRun? run;
  @override
  State<AgentWordle> createState() => _AgentWordleState();
}

class _AgentWordleState extends State<AgentWordle> {
  static const tries = 6;
  final r = mpRng();
  AgentInfo? secret;
  final List<AgentInfo> guesses = [];
  String q = '';
  bool over = false;

  void _new() {
    final ags = _agents();
    if (ags.isEmpty) return;
    setState(() {
      final run = widget.run;
      secret = ags[run?.pick(ags.length) ?? r.nextInt(ags.length)];
      guesses.clear();
      if (run != null) guesses.addAll([for (final n in (run.saved?['g'] as List? ?? const [])) ...ags.where((a) => a.name == n)]);
      q = '';
      over = false;
    });
  }

  int get _clues {
    final sec = secret, f = sec == null ? null : kAgentFacts[sec.name];
    if (sec == null || f == null) return 0;
    var best = 0;
    for (final g in guesses) {
      final x = kAgentFacts[g.name];
      if (x == null) continue;
      best = math.max(best, [g.role == sec.role, x.$1 == f.$1, x.$2 == f.$2, x.$3 == f.$3].where((ok) => ok).length);
    }
    return best;
  }

  void _guess(AgentInfo a) {
    if (over || secret == null || guesses.any((g) => g.id == a.id)) return;
    sfxPlay('card_flip', volume: 0.5);
    setState(() {
      guesses.add(a);
      q = '';
    });
    final won = a.id == secret!.id;
    if (widget.run case final run?) {
      run.keep({'g': [for (final g in guesses) g.name]});
      if (won || guesses.length >= tries) {
        over = true;
        final sec = secret!, f = kAgentFacts[sec.name];
        run.finish(
          score: won ? 115 - guesses.length * 15 : _clues * 5,
          won: won,
          answer: 'It was ${sec.name}',
          share: [
            for (final g in guesses)
              [g.role == sec.role, kAgentFacts[g.name]?.$1 == f?.$1, kAgentFacts[g.name]?.$2 == f?.$2, kAgentFacts[g.name]?.$3 == f?.$3].map((ok) => ok ? '🟩' : '🟥').join(),
          ].join('\n'),
        );
      }
      return;
    }
    // 42.1: in a match, what you found out counts too: a point for each clue your
    // best guess got right.
    mpLive('wordle', won ? (tries + 1 - guesses.length) * 10 : _clues);
    if (won || guesses.length >= tries) {
      over = true;
      sfxPlay(won ? 'hit_3' : 'lose');
      Future.delayed(const Duration(milliseconds: 700), () {
        if (!mounted) return;
        showRunResult(context, game: 'wordle', title: 'Agent Wordle', score: won ? (tries + 1 - guesses.length) * 10 : Mp.instance.playingMini('wordle') ? _clues : 0, right: won ? 1 : 0, total: 1, again: _new);
      });
    }
  }

  /// One clue of a guess. [c] null: a try you still have.
  Widget _cell(double h, Color? c, {String text = '', Widget? child, IconData? arrow}) => Expanded(
        child: TweenAnimationBuilder<double>(
          key: ValueKey('$text$c${child != null}'),
          tween: Tween(begin: c == null ? 1 : 0, end: 1),
          duration: const Duration(milliseconds: 420),
          builder: (context, v, ch) => Transform(alignment: Alignment.center, transform: Matrix4.identity()..rotateX((1 - v) * math.pi / 2), child: ch),
          child: Container(
            height: h,
            margin: const EdgeInsets.symmetric(horizontal: 2.5),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: ShapeDecoration(
              color: c == null ? VColors.white.withValues(alpha: 0.035) : Color.alphaBlend(c.withValues(alpha: 0.42), const Color(0xFF12181F)),
              shape: cutShape(cut: 7, side: BorderSide(color: c ?? VColors.white.withValues(alpha: 0.09))),
            ),
            child: Center(
              child: child ??
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(text.replaceFirst(' ', '\n'), textAlign: TextAlign.center, style: VText.b(14, weight: FontWeight.w700, height: 1.1)),
                      if (arrow != null) Icon(arrow, size: 17, color: VColors.white),
                    ]),
                  ),
            ),
          ),
        ),
      );

  Widget _board(AgentInfo sec) => LayoutBuilder(builder: (context, box) {
        final f = kAgentFacts[sec.name], h = ((box.maxHeight - 26 - tries * 6) / tries).clamp(30.0, 84.0);
        Widget row(AgentInfo g) {
          final gf = kAgentFacts[g.name];
          Color same(bool ok) => ok ? VColors.green : VColors.red;
          final originColor = gf == null || f == null
              ? VColors.muted
              : gf.$2 == f.$2
                  ? VColors.green
                  : kContinent[gf.$2] != null && kContinent[gf.$2] == kContinent[f.$2]
                      ? VColors.amber
                      : VColors.red;
          final year = gf?.$3;
          final yearColor = year == null || f == null ? VColors.muted : year == f.$3 ? VColors.green : (year - f.$3).abs() == 1 ? VColors.amber : VColors.red;
          return Row(children: [
            _cell(h, same(g.id == sec.id), child: Tooltip(message: g.name, child: Padding(padding: const EdgeInsets.all(3), child: webImage(g.icon, fit: BoxFit.contain, filterQuality: FilterQuality.high)))),
            _cell(h, same(g.role == sec.role), text: g.role),
            _cell(h, gf == null || f == null ? VColors.muted : same(gf.$1 == f.$1), text: gf?.$1 ?? '?'),
            _cell(h, originColor, text: gf?.$2 ?? '?'),
            _cell(h, yearColor, text: year?.toString() ?? '?', arrow: year == null || f == null || year == f.$3 ? null : (year < f.$3 ? Icons.arrow_upward : Icons.arrow_downward)),
          ]);
        }

        return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(height: 24, child: Row(children: [for (final t in const ['Agent', 'Role', 'Gender', 'Origin', 'Year']) Expanded(child: Center(child: Text(t, style: VText.b(12.5, color: VColors.muted))))])),
          for (var i = 0; i < tries; i++) Padding(padding: const EdgeInsets.only(top: 6), child: i < guesses.length ? row(guesses[i]) : Row(children: [for (var k = 0; k < 5; k++) _cell(h, null)])),
        ]);
      });

  @override
  Widget build(BuildContext context) {
    final ags = _agents();
    if (secret == null && ags.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _new());
    final sec = secret;
    final ql = q.trim().toLowerCase();
    final left = ags.where((a) => ql.isEmpty || a.name.toLowerCase().contains(ql)).toList()..sort((a, b) => a.name.compareTo(b.name));
    final won = sec != null && guesses.isNotEmpty && guesses.last.id == sec.id;
    final tint = miniDef('wordle').tint;
    if (widget.run != null) {
      if (sec == null) return const Center(child: CircularProgressIndicator(strokeWidth: 3));
      return LayoutBuilder(builder: (context, box) {
        final board = Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 10), child: _board(sec));
        final pick = FacePicker(agents: ags, used: {for (final g in guesses) g.id}, onPick: over ? null : _guess);
        return box.maxWidth >= 860
            ? Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1200), child: Row(children: [Expanded(flex: 6, child: board), Expanded(flex: 5, child: Padding(padding: const EdgeInsets.all(16), child: pick))])))
            : Column(children: [Expanded(flex: 6, child: board), Expanded(flex: 5, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: pick))]);
      });
    }
    return GameStage(
      id: 'wordle',
      title: 'Agent Wordle',
      goal: 'Green is right, amber is close, red is wrong',
      tint: tint,
      loading: sec == null,
      canLeave: over || guesses.isEmpty,
      onLeave: () => setState(() => over = true),
      steps: [for (final g in guesses) g.id == sec?.id],
      step: guesses.length,
      stepCount: tries,
      stats: [
        GStat('Tries left', '${tries - guesses.length}', color: tries - guesses.length <= 2 ? VColors.red : VColors.white),
        GStat('Best clues', '$_clues of 4', color: VColors.green),
      ],
      sceneShare: 0.46,
      scene: sec == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.fromLTRB(10, 6, 10, 10), child: _board(sec)),
      side: sec == null
          ? null
          : over
              ? Column(children: [
                  SizedBox(width: 130, height: 130, child: webImage(sec.icon, fit: BoxFit.contain, filterQuality: FilterQuality.high)),
                  const SizedBox(height: 10),
                  Text(won ? 'You got it, ${sec.name}!' : 'It was ${sec.name}', textAlign: TextAlign.center, style: VText.d(30, weight: FontWeight.w900, color: won ? VColors.green : VColors.red)),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(
                    key: ValueKey(guesses.length),
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Type an agent', isDense: true),
                    onChanged: (v) => setState(() => q = v),
                    // Enter takes the only one left.
                    onSubmitted: (_) {
                      final l = left.where((a) => !guesses.contains(a)).toList();
                      if (l.length == 1) _guess(l.single);
                    },
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(builder: (context, box) {
                    final n = (box.maxWidth / 82).floor().clamp(4, 8), w = (box.maxWidth - (n - 1) * 7) / n - 0.01;
                    return Wrap(spacing: 7, runSpacing: 7, children: [
                      for (final a in left) SizedBox(width: w, height: w + 20, child: FaceTile(a.icon, a.name, mark: guesses.any((g) => g.id == a.id) ? false : null, onTap: () => _guess(a))),
                    ]);
                  }),
                ]),
    );
  }
}

// ---------------------------------------------------------------- Ability Tiles

class AbilityTiles extends StatefulWidget {
  const AbilityTiles({super.key});
  @override
  State<AbilityTiles> createState() => _AbilityTilesState();
}

class _AbilityTilesState extends State<AbilityTiles> {
  static const rounds = 5;
  final r = mpRng();
  int round = 0, score = 0, right = 0;
  AgentInfo? agent;
  Ability? ability;
  List<AgentInfo> opts = [];
  final Set<int> shown = {};
  final Set<String> wrong = {};
  bool reveal = false, over = false;
  final List<bool?> marks = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  void _start() {
    setState(() {
      round = 0;
      score = 0;
      right = 0;
      marks.clear();
      over = false;
    });
    _next();
  }

  void _next() {
    final ags = _agents().where((a) => a.abilities.any((x) => x.icon.isNotEmpty)).toList();
    if (ags.length < 6) return;
    final a = ags[r.nextInt(ags.length)];
    final ab = a.abilities.where((x) => x.icon.isNotEmpty).toList();
    final others = ags.where((x) => x.id != a.id).toList()..shuffle(r);
    setState(() {
      agent = a;
      ability = ab[r.nextInt(ab.length)];
      opts = [a, ...others.take(5)]..shuffle(r);
      shown
        ..clear()
        ..addAll((List<int>.generate(16, (k) => k)..shuffle(r)).take(2));
      wrong.clear();
      reveal = false;
    });
  }

  void _tap(AgentInfo a) {
    if (reveal || over || wrong.contains(a.id)) return;
    if (a.id == agent!.id) {
      final pts = 16 - shown.length;
      sfxPlay('hit_2');
      setState(() {
        score += pts;
        right++;
        reveal = true;
      });
      mpLive('abilityTiles', score);
    } else {
      sfxPlay('lose', volume: 0.5);
      HapticFeedback.lightImpact();
      final hidden = [for (var k = 0; k < 16; k++) if (!shown.contains(k)) k]..shuffle(r);
      setState(() {
        wrong.add(a.id);
        shown.addAll(hidden.take(3));
        if (wrong.length >= 3) reveal = true;
      });
    }
    if (reveal) {
      Future.delayed(const Duration(milliseconds: 1400), () {
        if (!mounted) return;
        marks.add(!wrong.contains(a.id));
        if (++round >= rounds) {
          over = true;
          showRunResult(context, game: 'abilityTiles', title: 'Ability Tiles', score: score, right: right, total: rounds, again: _start);
        } else {
          _next();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ab = ability, tint = miniDef('abilityTiles').tint, worth = 16 - shown.length;
    return GameStage(
      id: 'abilityTiles',
      title: 'Ability Tiles',
      goal: 'Fewer tiles lifted, more points',
      tint: tint,
      loading: ab == null,
      canLeave: over || round == 0,
      onLeave: () => setState(() => over = true),
      keys: reveal || ab == null ? const {} : answerKeys(opts.length, (i) => _tap(opts[i])),
      steps: marks,
      step: round,
      stepCount: rounds,
      stats: [
        GStat('Worth now', '$worth', color: worth <= 5 ? VColors.red : VColors.white),
        GStat('Guesses', '${3 - wrong.length}', color: wrong.length >= 2 ? VColors.red : VColors.white, hot: wrong.length >= 2),
        GStat('Points', '$score', color: VColors.gold),
      ],
      scene: ab == null
          ? const SizedBox.shrink()
          : GameScene(
              question: 'Whose ability is under the tiles?',
              reveal: reveal ? '${ab.name} is ${agent!.name}\'s.' : null,
              right: reveal && wrong.length < 3,
              child: inScene((h) {
                final size = h.clamp(120.0, 420.0);
                return SizedBox(
                  width: size,
                  height: size,
                  child: Stack(children: [
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(gradient: RadialGradient(colors: [Color.alphaBlend(tint.withValues(alpha: 0.5), const Color(0xFF151C25)), const Color(0xFF10161D)])),
                        padding: EdgeInsets.all(size * 0.14),
                        child: webImage(ab.icon, fit: BoxFit.contain, filterQuality: FilterQuality.high),
                      ),
                    ),
                    for (var k = 0; k < 16; k++)
                      Positioned(
                        left: (k % 4) * size / 4,
                        top: (k ~/ 4) * size / 4,
                        width: size / 4,
                        height: size / 4,
                        child: IgnorePointer(
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 300),
                            opacity: reveal || shown.contains(k) ? 0 : 1,
                            child: AnimatedScale(
                              duration: const Duration(milliseconds: 300),
                              scale: reveal || shown.contains(k) ? 1.25 : 1,
                              // Nothing of the picture may show between the tiles.
                              child: Container(
                                color: const Color(0xFF12181F),
                                padding: const EdgeInsets.all(1.5),
                                child: DecoratedBox(decoration: ShapeDecoration(
                                  shape: cutShape(cut: size * 0.025, side: const BorderSide(color: VColors.lineHi)),
                                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A3542), Color(0xFF1A222C)]),
                                )),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ]),
                );
              }, usual: 240, most: 420),
            ),
      side: ab == null
          ? null
          : LayoutBuilder(builder: (context, box) {
              final w = (box.maxWidth - 20) / 3 - 0.01;
              return Wrap(spacing: 10, runSpacing: 10, children: [
                for (final a in opts) SizedBox(width: w, height: (w * 1.12).clamp(110.0, 210.0), child: FaceTile(a.icon, a.name, big: true, mark: reveal && a.id == agent!.id ? true : wrong.contains(a.id) ? false : null, onTap: () => _tap(a))),
              ]);
            }),
    );
  }
}

// ---------------------------------------------------------------- 23.0: quotes and ranks

String _hideName(String text, String name) => text.replaceAll(RegExp(RegExp.escape(name), caseSensitive: false), '_____');

/// Agent Bio: the agent's official description, name hidden.
MiniQ? qAgentBio(AppScope s, math.Random r) {
  final ags = _agents().where((a) => a.description.length > 40).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final wrong = ags.where((x) => x.id != a.id).toList()..shuffle(r);
  final (opts, i) = _pick(agentOpt(a), [for (final w in wrong) agentOpt(w)], 4, r);
  return MiniQ(
    title: 'Whose bio is this?',
    prompt: SceneText('“${_hideName(a.description, a.name)}”'),
    options: opts,
    answer: i,
    grid: true,
    explain: 'That\'s ${a.name}\'s bio.',
  );
}

/// Ability Quote: an ability's description, its name hidden. Name the ability.
MiniQ? qAbilityQuote(AppScope s, math.Random r) {
  final all = [for (final a in _agents()) for (final ab in a.abilities) if (ab.description.length > 30 && ab.icon.isNotEmpty) (a, ab)];
  if (all.length < 8) return null;
  final (a, ab) = all[r.nextInt(all.length)];
  final wrong = all.where((x) => x.$2.name != ab.name).toList()..shuffle(r);
  final (opts, i) = _pick(MiniOpt('${ab.name}, ${a.name}', image: ab.icon), [for (final w in wrong) MiniOpt('${w.$2.name}, ${w.$1.name}', image: w.$2.icon)], 4, r);
  return MiniQ(
    title: 'Which ability does this describe?',
    prompt: SceneText('“${_hideName(_hideName(ab.description, ab.name), a.name)}”'),
    options: opts,
    answer: i,
    explain: 'That\'s ${a.name}\'s ${ab.name}.',
  );
}

List<RankTier> _ranks(AppScope s) {
  final seen = <String>{};
  return [
    for (final t in s.content.ranks)
      if (t.tier >= 3 && t.icon.isNotEmpty && t.name.isNotEmpty && seen.add(t.name)) t,
  ];
}

/// Rank Badge: name the rank from its badge.
MiniQ? qRankBadge(AppScope s, math.Random r) {
  final l = _ranks(s);
  if (l.length < 8) return null;
  final t = l[r.nextInt(l.length)];
  // Neighbouring ranks make it harder.
  final i0 = l.indexOf(t);
  final near = [for (var k = 0; k < l.length; k++) if (k != i0) l[k]]..sort((a, b) => (l.indexOf(a) - i0).abs().compareTo((l.indexOf(b) - i0).abs()));
  final (opts, i) = _pick(MiniOpt(_title(t.name)), [for (final w in near.take(6).toList()..shuffle(r)) MiniOpt(_title(w.name))], 4, r);
  return MiniQ(title: 'Which rank is this badge?', prompt: inScene((h) => SizedBox(height: h, child: webImage(t.icon, fit: BoxFit.contain, filterQuality: FilterQuality.high)), most: 250), options: opts, answer: i, explain: 'That\'s ${_title(t.name)}.');
}

/// Higher Rank: which badge is the higher rank? Keep the streak.
MiniQ? qHigherRank(AppScope s, math.Random r) {
  final l = _ranks(s);
  if (l.length < 8) return null;
  final a = l[r.nextInt(l.length)];
  final others = l.where((x) => x.tier != a.tier && (x.tier - a.tier).abs() <= 6).toList();
  if (others.isEmpty) return null;
  final b = others[r.nextInt(others.length)];
  return MiniQ(
    title: 'Which rank is higher?',
    prompt: const SizedBox.shrink(),
    options: [MiniOpt(_title(a.name), image: a.icon), MiniOpt(_title(b.name), image: b.icon)],
    answer: a.tier > b.tier ? 0 : 1,
    grid: true,
    explain: '${_title(a.tier > b.tier ? a.name : b.name)} is higher.',
  );
}

String _title(String n) => n.split(' ').map((w) => w.isEmpty ? w : w[0] + w.substring(1).toLowerCase()).join(' ');
