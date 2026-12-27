// 22.0: new guessing games: Agent Wordle, Emoji Agent, Silhouette, Ability
// Tiles, Skin Zoom, Buddy Name, Spike Timer and Shooting Range.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/discover_data.dart';
import '../data/game_content.dart' show RankTier;
import '../data/multiplayer.dart' show mpRng;
import 'minigames_screen.dart' show MiniQ, MiniOpt, showRunResult, gamePad, confirmLeaveRun;
import 'net_image.dart';
import 'pack_rip.dart' show sfxPlay;
import 'minigames_v30.dart';
import 'ui_sfx.dart' show SfxTag;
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
};

const _continent = {
  'USA': 'Americas', 'Mexico': 'Americas', 'Brazil': 'Americas', 'Colombia': 'Americas',
  'Germany': 'Europe', 'Russia': 'Europe', 'UK': 'Europe', 'Sweden': 'Europe', 'France': 'Europe', 'Norway': 'Europe', 'Turkey': 'Europe',
  'China': 'Asia', 'South Korea': 'Asia', 'Japan': 'Asia', 'Philippines': 'Asia', 'India': 'Asia', 'Thailand': 'Asia',
  'Morocco': 'Africa', 'Ghana': 'Africa', 'Australia': 'Oceania',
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
    prompt: SizedBox(
      height: 190,
      child: ColorFiltered(colorFilter: const ColorFilter.mode(Colors.black, BlendMode.srcIn), child: webImage(a.portrait, fit: BoxFit.contain)),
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
  final (opts, i) = _pick(MiniOpt(a.name, image: a.icon, round: true), [for (final w in wrong) MiniOpt(w.name, image: w.icon, round: true)], 4, r);
  return MiniQ(
    title: 'Which agent do these emojis describe?',
    prompt: Padding(padding: const EdgeInsets.symmetric(vertical: 18), child: Text(kAgentEmoji[a.name]!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 42, letterSpacing: 6))),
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
    prompt: ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 170,
        width: double.infinity,
        color: Colors.black26,
        child: FittedBox(fit: BoxFit.cover, alignment: Alignment(ax, ay), clipBehavior: Clip.hardEdge, child: SizedBox(width: 1500, height: 520, child: webImage([for (final c in it.chromas.take(1)) c.render, it.icon].firstWhere((u) => u.isNotEmpty), fallbacks: [it.icon], fit: BoxFit.contain, filterQuality: FilterQuality.high, cacheWidth: 2048))),
      ),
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
  return MiniQ(title: 'What is this gun buddy called?', prompt: SizedBox(height: 120, child: webImage(it.icon, fit: BoxFit.contain)), options: opts, answer: i, explain: 'It\'s the ${it.name}.');
}

// ---------------------------------------------------------------- Agent Wordle

class AgentWordle extends StatefulWidget {
  const AgentWordle({super.key});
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
      secret = ags[r.nextInt(ags.length)];
      guesses.clear();
      q = '';
      over = false;
    });
  }

  void _guess(AgentInfo a) {
    if (over || secret == null || guesses.any((g) => g.id == a.id)) return;
    sfxPlay('card_flip', volume: 0.5);
    setState(() => guesses.add(a));
    final won = a.id == secret!.id;
    if (won || guesses.length >= tries) {
      over = true;
      sfxPlay(won ? 'hit_3' : 'lose');
      Future.delayed(const Duration(milliseconds: 700), () {
        if (!mounted) return;
        showRunResult(context, game: 'wordle', title: 'Agent Wordle', score: won ? (tries + 1 - guesses.length) * 10 : 0, right: won ? 1 : 0, total: 1, again: _new);
      });
    }
  }

  Widget _cell(String text, Color c, {Widget? child, String? arrow}) => Expanded(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 450),
          builder: (context, v, ch) => Transform(alignment: Alignment.center, transform: Matrix4.identity()..rotateX((1 - v) * math.pi / 2), child: ch),
          child: Container(
            height: 58,
            margin: const EdgeInsets.all(2),
            padding: const EdgeInsets.all(4),
            decoration: ShapeDecoration(color: c.withValues(alpha: 0.28), shape: cutShape(cut: 5, side: BorderSide(color: c))),
            child: Center(
              child: child ??
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(11, weight: FontWeight.w800)),
                    if (arrow != null) Text(arrow, style: VText.b(12, weight: FontWeight.w900)),
                  ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ags = _agents();
    if (secret == null && ags.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _new());
    final sec = secret;
    final f = sec == null ? null : kAgentFacts[sec.name];
    final ql = q.toLowerCase();
    final left = ags.where((a) => !guesses.any((g) => g.id == a.id) && (ql.isEmpty || a.name.toLowerCase().contains(ql))).toList()..sort((a, b) => a.name.compareTo(b.name));
    return PopScope(
      canPop: over || guesses.isEmpty,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('AGENT WORDLE')),
        body: sec == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: gamePad(context), children: [
                Row(children: [
                  Badge2('${guesses.length} / $tries GUESSES', VColors.violet),
                  const Spacer(),
                  const Muted('Green: right · Amber: close · Red: wrong', size: 11),
                ]),
                const SizedBox(height: 10),
                Row(children: [for (final h in const ['AGENT', 'ROLE', 'GENDER', 'ORIGIN', 'RELEASE']) Expanded(child: Center(child: Text(h, style: VText.m(9))))]),
                for (final g in guesses.reversed)
                  Builder(builder: (context) {
                    final gf = kAgentFacts[g.name];
                    Color same(bool ok) => ok ? VColors.green : VColors.red;
                    final origin = gf?.$2 ?? '?';
                    final originColor = gf == null || f == null
                        ? VColors.muted
                        : gf.$2 == f.$2
                            ? VColors.green
                            : _continent[gf.$2] != null && _continent[gf.$2] == _continent[f.$2]
                                ? VColors.amber
                                : VColors.red;
                    final year = gf?.$3;
                    final yearColor = year == null || f == null ? VColors.muted : year == f.$3 ? VColors.green : (year - f.$3).abs() == 1 ? VColors.amber : VColors.red;
                    return Row(children: [
                      _cell(g.name, same(g.id == sec.id), child: Column(mainAxisSize: MainAxisSize.min, children: [SizedBox(width: 30, height: 30, child: ClipOval(child: webImage(g.icon, fit: BoxFit.cover))), Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(9, weight: FontWeight.w800))])),
                      _cell(g.role, same(g.role == sec.role)),
                      _cell(gf?.$1 ?? '?', gf == null || f == null ? VColors.muted : same(gf.$1 == f.$1)),
                      _cell(origin, originColor),
                      _cell(year?.toString() ?? '?', yearColor, arrow: year == null || f == null || year == f.$3 ? null : (year < f.$3 ? '▲' : '▼')),
                    ]);
                  }),
                const SizedBox(height: 14),
                if (over)
                  Center(
                    child: Column(children: [
                      SizedBox(width: 90, height: 90, child: ClipOval(child: webImage(sec.icon, fit: BoxFit.cover))),
                      const SizedBox(height: 6),
                      Text(guesses.last.id == sec.id ? 'YOU GOT IT: ${sec.name.toUpperCase()}' : 'IT WAS ${sec.name.toUpperCase()}', style: VText.d(22, weight: FontWeight.w900, color: guesses.last.id == sec.id ? VColors.green : VColors.red)),
                    ]),
                  )
                else ...[
                  TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Type an agent'), onChanged: (v) => setState(() => q = v)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final a in left)
                      InkWell(
                        onTap: () => _guess(a),
                        child: Container(
                          width: 78,
                          padding: const EdgeInsets.all(6),
                          decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 5, side: const BorderSide(color: VColors.line))),
                          child: Column(children: [
                            SizedBox(width: 44, height: 44, child: ClipOval(child: webImage(a.icon, fit: BoxFit.cover))),
                            const SizedBox(height: 4),
                            Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(10, weight: FontWeight.w700)),
                          ]),
                        ),
                      ),
                  ]),
                ],
              ]),
      ),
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
    final ab = ability;
    final size = math.min(260.0, MediaQuery.sizeOf(context).width - 80);
    return PopScope(
      canPop: over || round == 0,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('ABILITY TILES')),
        body: ab == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: gamePad(context), children: [
                Row(children: [Badge2('ROUND ${math.min(round + 1, rounds)} / $rounds', VColors.amber), const Spacer(), Text('$score pts', style: VText.d(20, weight: FontWeight.w900, color: VColors.gold))]),
                const SizedBox(height: 14),
                Center(
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: Stack(children: [
                      Positioned.fill(child: Container(color: Colors.black26, padding: EdgeInsets.all(size * 0.12), child: webImage(ab.icon, fit: BoxFit.contain))),
                      for (var k = 0; k < 16; k++)
                        Positioned(
                          left: (k % 4) * size / 4,
                          top: (k ~/ 4) * size / 4,
                          width: size / 4,
                          height: size / 4,
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 300),
                            opacity: reveal || shown.contains(k) ? 0 : 1,
                            child: Container(margin: const EdgeInsets.all(1.5), decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 4, side: const BorderSide(color: VColors.lineHi)))),
                          ),
                        ),
                    ]),
                  ),
                ),
                const SizedBox(height: 8),
                Center(child: Text(reveal ? '${ab.name} · ${agent!.name}' : 'Whose ability? ${16 - shown.length} points left · ${3 - wrong.length} guesses', style: VText.b(13, color: reveal ? VColors.green : VColors.muted, weight: FontWeight.w700))),
                const SizedBox(height: 12),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.5,
                  children: [
                    for (final a in opts)
                      InkWell(
                        onTap: () => _tap(a),
                        child: Container(
                          decoration: ShapeDecoration(
                            color: reveal && a.id == agent!.id ? VColors.green.withValues(alpha: 0.25) : wrong.contains(a.id) ? VColors.red.withValues(alpha: 0.2) : VColors.panel,
                            shape: cutShape(cut: 6, side: BorderSide(color: reveal && a.id == agent!.id ? VColors.green : wrong.contains(a.id) ? VColors.red : VColors.line)),
                          ),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            SizedBox(width: 38, height: 38, child: ClipOval(child: webImage(a.icon, fit: BoxFit.cover))),
                            Text(a.name, style: VText.b(11, weight: FontWeight.w800)),
                          ]),
                        ),
                      ),
                  ],
                ),
              ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Spike Timer

class SpikeTimer extends StatefulWidget {
  const SpikeTimer({super.key});
  @override
  State<SpikeTimer> createState() => _SpikeTimerState();
}

class _SpikeTimerState extends State<SpikeTimer> with SingleTickerProviderStateMixin {
  static const tries = 5;
  final r = mpRng();
  late final Ticker ticker = createTicker((_) => setState(() {}));
  final sw = Stopwatch();
  int target = 0, attempt = 0, score = 0;
  final List<int> diffs = [];
  bool running = false, over = false;
  int lastBeep = 0, flash = 0;

  @override
  void initState() {
    super.initState();
    ValSfx.preload(ValSfx.kSpike);
    _newTarget();
  }

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  void _newTarget() => target = 3000 + r.nextInt(5000);

  void _press() {
    if (over) return;
    if (!running) {
      sw
        ..reset()
        ..start();
      lastBeep = 0;
      flash = 0;
      ticker.start();
      ValSfx.play('spike_plant', volume: 0.7, fallback: () => sfxPlay('chip', volume: 0.5));
      HapticFeedback.mediumImpact();
      setState(() => running = true);
      return;
    }
    sw.stop();
    ticker.stop();
    final d = (sw.elapsedMilliseconds - target).abs();
    final pts = math.max(0, 100 - d ~/ 10);
    // 30.0: defused, or it went off if you were far too late.
    final late = sw.elapsedMilliseconds - target;
    if (late > 600) {
      ValSfx.play('spike_explode', volume: 0.8, fallback: () => sfxPlay('lose', volume: 0.6));
      HapticFeedback.heavyImpact();
    } else {
      ValSfx.play('spike_defuse', volume: 0.75, fallback: () => sfxPlay(d < 50 ? 'hit_4' : d < 200 ? 'hit_2' : 'spin_land'));
      HapticFeedback.lightImpact();
    }
    setState(() {
      running = false;
      diffs.add(sw.elapsedMilliseconds - target);
      score += pts;
      attempt++;
    });
    if (attempt >= tries) {
      over = true;
      Future.delayed(const Duration(milliseconds: 900), () {
        if (!mounted) return;
        showRunResult(context, game: 'spike', title: 'Spike Timer', score: score, right: diffs.where((x) => x.abs() < 100).length, total: tries, again: _restart);
      });
    } else {
      _newTarget();
    }
  }

  void _restart() => setState(() {
        attempt = 0;
        score = 0;
        diffs.clear();
        over = false;
        _newTarget();
      });

  @override
  Widget build(BuildContext context) {
    final ms = sw.elapsedMilliseconds;
    // The clock hides after a second: count the rest in your head.
    final hidden = running && ms > 1000;
    if (running) {
      // Beeps speed up like the real spike.
      final gap = (900 - ms ~/ 9).clamp(140, 900);
      if (ms - lastBeep >= gap) {
        lastBeep = ms;
        flash = ms;
        ValSfx.play('spike_beep', volume: 0.5, fallback: () => sfxPlay('spin_tick', volume: 0.35));
      }
    }
    final glow = running ? (1 - ((ms - flash) / 220).clamp(0.0, 1.0)) : 0.0;
    final last = diffs.isEmpty ? null : diffs.last;
    return PopScope(
      canPop: over || attempt == 0,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          setState(() => over = true);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('SPIKE TIMER')),
        body: ListView(padding: gamePad(context), children: [
          GameTopBar(section: 'Weapons', color: VColors.red, progress: attempt / tries, chips: [
            hudChip(Icons.flare, 'TRY ${math.min(attempt + 1, tries)} / $tries', VColors.red),
            hudChip(Icons.stars, '$score PTS', VColors.gold),
          ]),
          const SizedBox(height: 18),
          Center(child: Text('DEFUSE AT', style: VText.m(11))),
          Center(child: Text('${(target / 1000).toStringAsFixed(3)} s', style: VText.d(46, weight: FontWeight.w900, color: VColors.red))),
          const SizedBox(height: 12),
          Center(
            child: SfxTag('none', child: GestureDetector(
              onTap: _press,
              child: SizedBox(
                width: 240,
                height: 280,
                child: Stack(alignment: Alignment.center, children: [
                  // The glow pulses with every beep.
                  Container(
                    width: 220,
                    height: 220,
                    decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: VColors.red.withValues(alpha: running ? 0.25 + 0.5 * glow : 0.08), blurRadius: 30 + 30 * glow, spreadRadius: 4 * glow)]),
                  ),
                  RepaintBoundary(child: CustomPaint(size: const Size(150, 230), painter: _SpikePainter(running ? glow : 0, running))),
                  Positioned(
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: ShapeDecoration(color: Colors.black.withValues(alpha: 0.65), shape: cutShape(cut: 6, side: BorderSide(color: running ? VColors.red : VColors.line))),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(hidden ? '?.???' : (ms / 1000).toStringAsFixed(3), style: VText.d(28, weight: FontWeight.w900)),
                        Text(running ? 'TAP TO DEFUSE' : (over ? 'DONE' : 'TAP TO PLANT'), style: VText.m(9, color: running ? VColors.red : VColors.muted)),
                      ]),
                    ),
                  ),
                ]),
              ),
            )),
          ),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: last == null || running
                ? const SizedBox(height: 26)
                : Text(
                    key: ValueKey(diffs.length),
                    last > 600 ? 'DETONATED' : last.abs() < 50 ? 'PERFECT DEFUSE' : last.abs() < 200 ? 'DEFUSED' : 'CLOSE CALL',
                    textAlign: TextAlign.center,
                    style: VText.d(22, weight: FontWeight.w900, color: last > 600 ? VColors.red : last.abs() < 50 ? VColors.green : last.abs() < 200 ? VColors.amber : VColors.text),
                  ),
          ),
          const SizedBox(height: 8),
          const Center(child: Muted('Plant, then count: the clock hides after 1 second. 100 points for a perfect defuse, 1 less for every 10 ms off. Too late and it goes off.', size: 11)),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            for (final (k, d) in diffs.indexed)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: ShapeDecoration(color: Colors.black.withValues(alpha: 0.3), shape: cutShape(cut: 6, side: BorderSide(color: d.abs() < 50 ? VColors.green : d.abs() < 200 ? VColors.amber : VColors.red))),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('TRY ${k + 1}', style: VText.m(7)),
                  Text('${d >= 0 ? '+' : ''}$d ms', style: VText.b(13, weight: FontWeight.w900, color: d.abs() < 50 ? VColors.green : d.abs() < 200 ? VColors.amber : VColors.red)),
                ]),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// The spike: a six-sided core on a base, its lights flashing with the beeps.
class _SpikePainter extends CustomPainter {
  _SpikePainter(this.glow, this.armed);
  final double glow;
  final bool armed;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cx = w / 2;
    final body = Paint()..shader = const LinearGradient(colors: [Color(0xFF2B3038), Color(0xFF59616D), Color(0xFF2B3038)]).createShader(Offset.zero & size);
    final dark = Paint()..color = const Color(0xFF14171C);
    // Base.
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, h * 0.88), width: w * 0.95, height: h * 0.12), const Radius.circular(8)), dark);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, h * 0.84), width: w * 0.82, height: h * 0.1), const Radius.circular(6)), body);
    // Core: a tall hexagon.
    final top = h * 0.06, bottom = h * 0.8, half = w * 0.3;
    final core = Path()
      ..moveTo(cx, top)
      ..lineTo(cx + half, top + h * 0.1)
      ..lineTo(cx + half, bottom - h * 0.06)
      ..lineTo(cx, bottom)
      ..lineTo(cx - half, bottom - h * 0.06)
      ..lineTo(cx - half, top + h * 0.1)
      ..close();
    canvas.drawPath(core, body);
    canvas.drawPath(core, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.black.withValues(alpha: 0.5));
    // The lights.
    final on = armed ? (0.35 + 0.65 * glow) : 0.15;
    final light = Paint()
      ..color = Color.lerp(const Color(0xFF5A0A12), const Color(0xFFFF4655), on)!
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    if (armed) canvas.drawPath(core, Paint()..color = const Color(0xFFFF4655).withValues(alpha: 0.12 * glow));
    canvas.drawLine(Offset(cx, top + h * 0.08), Offset(cx, bottom - h * 0.05), light);
    for (final f in [0.32, 0.5, 0.68]) {
      final y = top + (bottom - top) * f;
      canvas.drawLine(Offset(cx - half * 0.65, y), Offset(cx + half * 0.65, y), light..strokeWidth = 3);
    }
    canvas.drawCircle(Offset(cx, top + h * 0.12), 6, Paint()..color = light.color);
  }

  @override
  bool shouldRepaint(_SpikePainter o) => o.glow != glow || o.armed != armed;
}

// ---------------------------------------------------------------- Shooting Range

class ShootingRange extends StatefulWidget {
  const ShootingRange({super.key});
  @override
  State<ShootingRange> createState() => _ShootingRangeState();
}

class _Target {
  _Target(this.x, this.y, this.born, this.face, this.spin);
  final double x, y, spin;
  final int born;
  final String face;
}

class _Hit {
  _Hit(this.p, this.at, this.head);
  final Offset p;
  final int at;
  final bool head;
}

class _ShootingRangeState extends State<ShootingRange> with SingleTickerProviderStateMixin {
  static const seconds = 30, life = 1500;
  final r = mpRng();
  late final Ticker ticker = createTicker(_tick);
  final sw = Stopwatch();
  final List<_Target> targets = [];
  final List<_Hit> marks = [];
  int hits = 0, shots = 0, heads = 0, nextSpawn = 0, streak = 0, best = 0, aceAt = -10000, bannerAt = -10000, bannerKill = 1;
  bool running = false, over = false;
  List<String> faces = const [];

  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureAgents();
  }

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  void _start() {
    // 30.0: every target is a random agent's face.
    faces = [for (final a in DiscoverData.instance.agents) if (a.icon.isNotEmpty) a.icon];
    for (final f in faces.take(12)) {
      precacheImage(NetworkImage(f), context).catchError((_) {});
    }
    for (var k = 1; k <= 5; k++) {
      precacheImage(AssetImage('assets/images/valorant/kill_banner_$k.png'), context).catchError((_) {});
    }
    ValSfx.preload(ValSfx.kRange);
    setState(() {
      targets.clear();
      marks.clear();
      hits = shots = heads = streak = best = 0;
      nextSpawn = 0;
      aceAt = -10000;
      bannerAt = -10000;
      running = true;
      over = false;
    });
    sw
      ..reset()
      ..start();
    ticker.start();
  }

  void _tick(Duration _) {
    final t = sw.elapsedMilliseconds;
    if (t >= seconds * 1000) {
      ticker.stop();
      sw.stop();
      setState(() {
        running = false;
        over = true;
        targets.clear();
      });
      final acc = shots == 0 ? 0 : hits * 100 ~/ shots;
      showRunResult(context, game: 'range', title: 'Shooting Range', score: hits * 2 + heads * 2 + acc ~/ 5, right: hits, total: shots, again: _start);
      return;
    }
    targets.removeWhere((x) => t - x.born > life);
    marks.removeWhere((m) => t - m.at > 700);
    if (t >= nextSpawn) {
      targets.add(_Target(0.1 + r.nextDouble() * 0.8, 0.12 + r.nextDouble() * 0.76, t, faces.isEmpty ? '' : faces[r.nextInt(faces.length)], r.nextBool() ? 1 : -1));
      // Targets come faster as the clock runs down.
      nextSpawn = t + math.max(330, 750 - t ~/ 60);
    }
    setState(() {});
  }

  double _scale(_Target x, int t) {
    final age = (t - x.born) / life;
    return age < 0.2 ? Curves.easeOutBack.transform(age / 0.2) : 1 - (age - 0.2) / 0.8 * 0.5;
  }

  void _shoot(Offset p, Size size) {
    if (!running) return;
    shots++;
    final t = sw.elapsedMilliseconds;
    final rad = size.shortestSide * 0.085;
    for (final x in targets.reversed.toList()) {
      final scale = _scale(x, t);
      final c = Offset(x.x * size.width, x.y * size.height);
      final d = (p - c).distance;
      if (d <= rad * scale) {
        final head = d <= rad * scale * 0.45;
        hits++;
        streak++;
        best = math.max(best, streak);
        if (head) heads++;
        targets.remove(x);
        marks.add(_Hit(p, t, head));
        // The kill sound for this kill in the streak (VALORANT's, with its
        // headshot ring), and its kill banner.
        final k = ((streak - 1) % 5) + 1;
        if (head && ValSfx.has('headshot')) ValSfx.play('headshot', volume: 0.7);
        bannerAt = t;
        bannerKill = k;
        ValSfx.play('kill_$k', volume: 0.75, fallback: () => sfxPlay(head ? 'reveal_burst_${(k - 1).clamp(0, 5)}' : 'hit_1', volume: 0.5));
        if (k == 5) {
          aceAt = t;
          ValSfx.play('ace', volume: 0.9, fallback: () => sfxPlay('reveal_burst_5', volume: 0.7));
          HapticFeedback.heavyImpact();
        } else {
          HapticFeedback.lightImpact();
        }
        setState(() {});
        return;
      }
    }
    streak = 0;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = sw.elapsedMilliseconds;
    final left = math.max(0, seconds - t ~/ 1000);
    return PopScope(
      canPop: !running,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          ticker.stop();
          setState(() => running = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('SHOOTING RANGE')),
        body: Padding(
          padding: gamePad(context, bottom: 16),
          child: Column(children: [
            GameTopBar(section: 'Weapons', color: VColors.amber, progress: running ? 1 - t / (seconds * 1000) : null, chips: [
              hudChip(Icons.timer_outlined, '$left s', left <= 5 ? VColors.red : VColors.amber, pulse: running && left <= 5),
              hudChip(Icons.gps_fixed, '$hits KILLS', VColors.green),
              hudChip(Icons.face_retouching_natural, '$heads HEADSHOTS', VColors.red),
              hudChip(Icons.percent, shots == 0 ? '—' : '${hits * 100 ~/ shots}%', VColors.violet),
              if (streak >= 2) hudChip(Icons.local_fire_department, '$streak STREAK', VColors.gold, pulse: true),
            ]),
            const SizedBox(height: 10),
            Expanded(
              child: LayoutBuilder(builder: (context, b) {
                final size = Size(b.maxWidth, b.maxHeight);
                final rad = size.shortestSide * 0.085;
                final dpr = MediaQuery.devicePixelRatioOf(context);
                // 31.0: no button click on shots (the game has its own sounds).
                return SfxTag('none', child: GestureDetector(
                  onTapDown: (d) => _shoot(d.localPosition, size),
                  child: Container(
                    decoration: ShapeDecoration(
                      shape: cutShape(cut: 12, side: const BorderSide(color: VColors.lineHi)),
                      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1C2533), Color(0xFF10151D), Color(0xFF0A0D12)]),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(children: [
                      // The range floor lines.
                      Positioned.fill(child: IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: _RangePainter())))),
                      for (final x in targets)
                        Builder(builder: (context) {
                          final age = (t - x.born) / life;
                          final rr = rad * _scale(x, t);
                          // A plate that turns in 3D as it hangs there.
                          final turn = math.sin(age * math.pi * 2) * 0.55 * x.spin;
                          return Positioned(
                            left: x.x * size.width - rr,
                            top: x.y * size.height - rr,
                            width: rr * 2,
                            height: rr * 2,
                            child: IgnorePointer(
                              child: Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.identity()
                                  ..setEntry(3, 2, 0.002)
                                  ..rotateY(turn)
                                  ..rotateX(math.cos(age * math.pi * 2) * 0.18),
                                child: Container(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: const RadialGradient(colors: [Color(0xFF2A303A), Color(0xFF151A21)]),
                                    border: Border.all(color: const Color(0xFFFF4655), width: math.max(2, rr * 0.08)),
                                    boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 14, offset: Offset(0, 6))],
                                  ),
                                  padding: EdgeInsets.all(rr * 0.1),
                                  child: ClipOval(
                                    child: x.face.isEmpty
                                        ? const ColoredBox(color: Color(0xFFFF4655))
                                        : Image.network(x.face, fit: BoxFit.cover, cacheWidth: (rad * 2 * dpr).round().clamp(64, 512), filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFFFF4655))),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      // Hit markers: the headshot icon on a headshot.
                      for (final m in marks)
                        Builder(builder: (context) {
                          final a = ((t - m.at) / 700).clamp(0.0, 1.0);
                          final sz = (m.head ? 56.0 : 30.0) * (1 + a * 0.3);
                          return Positioned(
                            left: m.p.dx - sz / 2,
                            top: m.p.dy - sz / 2 - a * 24,
                            child: IgnorePointer(child: Opacity(opacity: 1 - a, child: HeadshotMarker(size: sz, head: m.head))),
                          );
                        }),
                      // VALORANT's kill banner, with a bar for each kill in the streak.
                      if (t - bannerAt < 1100)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 8,
                          child: IgnorePointer(
                            child: Center(
                              child: Opacity(
                                opacity: (1 - ((t - bannerAt - 700) / 400).clamp(0.0, 1.0)),
                                child: Transform.scale(
                                  scale: 0.7 + Curves.easeOutBack.transform(((t - bannerAt) / 220).clamp(0.0, 1.0)) * 0.3,
                                  child: KillBanner(kill: bannerKill, size: math.min(150.0, size.shortestSide * 0.38)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (t - aceAt < 1400)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Center(
                              child: Opacity(
                                opacity: (1 - (t - aceAt) / 1400).clamp(0.0, 1.0),
                                child: Transform.scale(
                                  scale: 0.8 + Curves.easeOutBack.transform(((t - aceAt) / 300).clamp(0.0, 1.0)) * 0.4,
                                  child: Text('ACE', style: VText.d(96, weight: FontWeight.w900, color: const Color(0xFFFFC23D), spacing: 8)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (!running)
                        Center(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const HeadshotMarker(size: 64),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: VColors.red, padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18)),
                              onPressed: _start,
                              icon: const Icon(Icons.gps_fixed),
                              label: Text(over ? 'GO AGAIN' : 'START · 30 SECONDS'),
                            ),
                            if (over) Padding(padding: const EdgeInsets.only(top: 10), child: Text('Best streak $best', style: VText.b(13, weight: FontWeight.w800, color: VColors.gold))),
                          ]),
                        ),
                    ]),
                  ),
                ));
              }),
            ),
            const SizedBox(height: 8),
            const Muted('Shoot the agents before they shrink away. Hit the face for a headshot (double points). Five kills in a row is an ACE; a miss resets the streak.', size: 11),
          ]),
        ),
      ),
    );
  }
}

class _RangePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.04)
      ..strokeWidth = 1;
    final hz = size.height * 0.35;
    for (var i = 0; i <= 10; i++) {
      final x = size.width * i / 10;
      canvas.drawLine(Offset(size.width / 2 + (x - size.width / 2) * 0.25, hz), Offset(x, size.height), p);
    }
    for (var i = 1; i <= 6; i++) {
      final y = hz + (size.height - hz) * math.pow(i / 6, 1.6);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(_RangePainter o) => false;
}

// ---------------------------------------------------------------- 23.0: quotes and ranks

String _hideName(String text, String name) => text.replaceAll(RegExp(RegExp.escape(name), caseSensitive: false), '▇▇▇');

/// Agent Bio: the agent's official description, name hidden.
MiniQ? qAgentBio(AppScope s, math.Random r) {
  final ags = _agents().where((a) => a.description.length > 40).toList();
  if (ags.length < 4) return null;
  final a = ags[r.nextInt(ags.length)];
  final wrong = ags.where((x) => x.id != a.id).toList()..shuffle(r);
  final (opts, i) = _pick(MiniOpt(a.name, image: a.icon, round: true), [for (final w in wrong) MiniOpt(w.name, image: w.icon, round: true)], 4, r);
  return MiniQ(
    title: 'Whose bio is this?',
    prompt: Padding(padding: const EdgeInsets.all(8), child: Text('“${_hideName(a.description, a.name)}”', textAlign: TextAlign.center, style: VText.b(15, weight: FontWeight.w600).copyWith(fontStyle: FontStyle.italic, height: 1.4))),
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
  final (opts, i) = _pick(MiniOpt('${ab.name} · ${a.name}', image: ab.icon), [for (final w in wrong) MiniOpt('${w.$2.name} · ${w.$1.name}', image: w.$2.icon)], 4, r);
  return MiniQ(
    title: 'Which ability does this describe?',
    prompt: Padding(padding: const EdgeInsets.all(8), child: Text('“${_hideName(_hideName(ab.description, ab.name), a.name)}”', textAlign: TextAlign.center, style: VText.b(14, weight: FontWeight.w600).copyWith(fontStyle: FontStyle.italic, height: 1.4))),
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
  return MiniQ(title: 'Which rank is this badge?', prompt: SizedBox(height: 130, child: webImage(t.icon, fit: BoxFit.contain)), options: opts, answer: i, explain: 'That\'s ${_title(t.name)}.');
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
