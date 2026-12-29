// 22.0: new guessing games: Agent Wordle, Emoji Agent, Silhouette, Ability
// Tiles, Skin Zoom, Buddy Name, Spike Timer and Shooting Range.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/discover_data.dart';
import '../data/game_content.dart' show RankTier;
import '../data/multiplayer.dart' show Mp, mpLive, mpRng;
import 'minigames_screen.dart' show MiniQ, MiniOpt, showRunResult, gamePad, confirmLeaveRun;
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
      child: ColorFiltered(colorFilter: const ColorFilter.mode(VColors.black, BlendMode.srcIn), child: webImage(a.portrait, fit: BoxFit.contain)),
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
        color: VColors.black26,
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
    setState(() => guesses.add(a));
    final won = a.id == secret!.id;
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
                      Positioned.fill(child: Container(color: VColors.black26, padding: EdgeInsets.all(size * 0.12), child: webImage(ab.icon, fit: BoxFit.contain))),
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
