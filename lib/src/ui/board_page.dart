// VALOWISH 46.0: the page of every table game: who you play against, the table
// with everyone around it, whose turn it is, and how it ended.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/discover_data.dart';
import '../data/minigames.dart';
import '../data/multiplayer.dart';
import '../data/people.dart' show nameOf;
import '../engine/engine.dart' show fmt;
import '../games/board_list.dart';
import '../games/board_match.dart';
import '../games/game_files.dart';
import '../games/party.dart' show DungeonTales;
import 'boards_cards.dart';
import 'boards_discs.dart';
import 'boards_grid.dart';
import 'boards_party.dart';
import 'boards_race.dart';
import 'minigames_guess.dart' show kAgentFacts, kContinent;
import 'games_valorant.dart' show playableAgents;
import 'minigames_screen.dart' show MiniGameDef, miniDef;
import 'multiplayer_screen.dart' show partyFor;
import 'pack_rip.dart' show sfxPlay;
import 'pack_sfx.dart';
import 'person.dart';
import 'premium_tabs.dart';
import 'theme.dart';
import 'widgets.dart';
import 'wishcoin.dart';

/// Everyone's colour at a table.
const kSeatColors = [Color(0xFFFF4655), Color(0xFF3FA9F5), Color(0xFF3FD18B), Color(0xFFF2B33D), Color(0xFFB98CFF), Color(0xFFFF8A3D), Color(0xFF35D6D0), Color(0xFFFF7AC6)];
Color seatColor(int s) => s < 0 ? VColors.muted : kSeatColors[s % kSeatColors.length];

/// Puts someone's name in a sentence.
String seatName(BoardTable t, int s) => s < 0 || s >= t.names.length ? '' : s == t.me ? 'You' : nameOf(t.names[s]).replaceAll(' (bot)', '');

/// A line of a game with names in place of "{2}".
String tableText(BoardTable t, String x) => x.replaceAllMapped(RegExp(r'\{(\d+)\}'), (m) => seatName(t, int.parse(m[1]!)));

final _views = <String, Widget Function(BoardTable t)>{
  'chess': ChessView.new, 'checkers': CheckersView.new, 'reversi': ReversiView.new, 'four': FourView.new, 'boxes': BoxesView.new, 'mancala': MancalaView.new, 'go': GoView.new, 'sea': SeaView.new, //
  'backgammon': BackgammonView.new, 'ludo': LudoView.new, 'dominoes': DominoesView.new, 'conquest': ConquestView.new, 'corner': CornerView.new, 'mines': MinesView.new, 'dice': DiceView.new, 'bingo': BingoView.new, 'tycoon': TycoonView.new, //
  'ocho': OchoView.new, 'holdem': HoldemView.new, 'gin': GinView.new, 'gofish': GoFishView.new, 'hearts': TrickView.new, 'spades': TrickView.new, 'cribbage': CribbageView.new, 'truco': TrucoView.new, 'bigtwo': BigTwoView.new, 'bluff': BluffView.new, 'zombie': ZombieView.new, 'legions': LegionsView.new, //
  'werewolf': WerewolfView.new, 'society': SocietyView.new, 'island': IslandView.new, 'blank': BlankView.new, 'bigq': BigQuestionsView.new, 'draw': DrawView.new, 'which': WhichAgentView.new, 'dungeon': DungeonView.new, //
  'words': WordBoardView.new, 'words2': WordBoardView.new, 'monsters': MonstersView.new, 'brawl': BrawlView.new, 'blitz': BlitzView.new, //
  'pool': PoolView.new, 'carrom': CarromView.new, 'slide': SlideView.new, 'soccer': SoccerView.new,
};

Widget boardView(String id, BoardTable t) => _views[id]!(t);

const _icons = <String, IconData>{
  'chess': Icons.castle_outlined, 'checkers': Icons.adjust, 'reversi': Icons.contrast, 'four': Icons.view_comfy_alt_outlined, 'boxes': Icons.border_all, 'mancala': Icons.scatter_plot_outlined, 'go': Icons.grid_4x4, 'sea': Icons.sailing_outlined, //
  'backgammon': Icons.change_history, 'ludo': Icons.casino_outlined, 'dominoes': Icons.view_week_outlined, 'conquest': Icons.hexagon_outlined, 'corner': Icons.auto_awesome_mosaic_outlined, 'mines': Icons.flag_outlined, 'dice': Icons.casino, 'bingo': Icons.confirmation_number_outlined, 'tycoon': Icons.apartment, //
  'ocho': Icons.filter_8, 'holdem': Icons.toll, 'gin': Icons.view_carousel_outlined, 'gofish': Icons.set_meal_outlined, 'hearts': Icons.favorite, 'spades': Icons.eco, 'cribbage': Icons.linear_scale, 'truco': Icons.record_voice_over_outlined, 'bigtwo': Icons.looks_two_outlined, 'bluff': Icons.theater_comedy_outlined, 'zombie': Icons.sentiment_very_dissatisfied, 'legions': Icons.shield_outlined, //
  'werewolf': Icons.nightlight_round, 'society': Icons.groups_outlined, 'island': Icons.beach_access, 'blank': Icons.short_text, 'bigq': Icons.psychology_alt_outlined, 'draw': Icons.brush_outlined, 'which': Icons.contact_support_outlined, 'dungeon': Icons.fort_outlined, //
  'words': Icons.spellcheck, 'words2': Icons.font_download_outlined, 'monsters': Icons.pets, 'brawl': Icons.local_fire_department_outlined, 'blitz': Icons.double_arrow, //
  'pool': Icons.sports_baseball_outlined, 'carrom': Icons.album_outlined, 'slide': Icons.track_changes, 'soccer': Icons.sports_soccer,
};

void openBoard(BuildContext c, String id) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => BoardPage(id)));

final kBoardGames = <MiniGameDef>[
  for (final b in kBoards.values) MiniGameDef(b.id, b.title, b.sub, _icons[b.id] ?? Icons.extension, VColors.gold, b.section, mode: 'table', open: (c) => openBoard(c, b.id)),
];

/// What a game needs: the dictionary, or what is known about the agents.
Future<BoardStuff?> boardStuff(BoardInfo i) async {
  if (i.words) {
    final w = await GameFiles.instance.words();
    return w == null ? null : BoardStuff(words: w);
  }
  if (i.agents) return BoardStuff(agents: {for (final e in kAgentFacts.entries) e.key: {'gender': e.value.$1, 'origin': e.value.$2, 'part of the world': kContinent[e.value.$2] ?? 'Unknown', 'year': '${e.value.$3}', 'first letter': e.key[0]}});
  return const BoardStuff();
}

/// An agent's picture by name, '' while the pictures load.
String agentFace(String name) => playableAgents().where((a) => a.name == name).firstOrNull?.icon ?? '';

class BoardPage extends StatefulWidget {
  const BoardPage(this.id, {super.key});
  final String id;

  /// Tables you left: they wait until you come back.
  static final Map<String, BoardTable> paused = {};
  @override
  State<BoardPage> createState() => _BoardPageState();
}

class _BoardPageState extends State<BoardPage> {
  late final BoardInfo info = kBoards[widget.id]!;
  final bool match = Mp.instance.playing && Mp.instance.board?.info.id != null;
  BoardTable? t;
  static final Map<String, (int, int)> _last = {};
  late int seats = _last[info.id]?.$1 ?? (info.coop ? 3 : info.seats.contains(4) ? 4 : info.seats.first);
  late int level = _last[info.id]?.$2 ?? 1;
  bool paid = false, looking = false;
  ({int xp, int coins, bool best, bool cooldown})? got;
  int _moves = 0;
  bool _mine = false, _left = false;

  @override
  void initState() {
    super.initState();
    if (info.agents) DiscoverData.instance.ensureAgents();
    if (match) {
      _take(Mp.instance.board!);
      Mp.instance.addListener(_matchEnds);
    } else if (BoardPage.paused.remove(info.id) case final p?) {
      _take(p);
    }
  }

  void _take(BoardTable x) {
    t = x;
    _moves = x.log.length;
    x.addListener(_moved);
  }

  @override
  void dispose() {
    final x = t;
    x?.removeListener(_moved);
    if (match) {
      Mp.instance.removeListener(_matchEnds);
    } else if (x != null) {
      // Alone, the table waits for you.
      if (!x.over && x.log.isNotEmpty && !x.timed) {
        BoardPage.paused[info.id] = x;
      } else {
        x.dispose();
      }
    }
    super.dispose();
  }

  void _matchEnds() {
    final mp = Mp.instance;
    if (_left || !mounted || (mp.playing && !mp.finished.contains(mp.me))) return;
    _left = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).popUntil((r) => r.settings.name == 'mp-lobby' || r.isFirst);
    });
  }

  void _moved() {
    final x = t!;
    if (x.log.length != _moves) {
      if (x.log.length == _moves + 1) _sound(x);
      _moves = x.log.length;
    }
    final mine = x.myTurn && x.g!.turns.length == 1;
    if (mine && !_mine && match) HapticFeedback.mediumImpact();
    _mine = mine;
    if (x.over && !paid) {
      paid = true;
      _end(x);
    }
  }

  void _sound(BoardTable x) {
    switch (info.section) {
      case 'Card games':
        sfxPlay('card_flip', volume: 0.35);
      case 'Board games':
        if (const {'ludo', 'dice', 'backgammon', 'tycoon', 'conquest'}.contains(info.id)) {
          sfxPlay('dice_settle', volume: 0.3);
        } else {
          sfxPlay('chip', volume: 0.45);
        }
      default:
        if (info.id != 'draw') sfxPlay('reveal_tap', volume: 0.25);
    }
  }

  void _end(BoardTable x) {
    final won = x.g!.winners.contains(x.me) && (!info.coop || (x.g is DungeonTales && (x.g! as DungeonTales).won)), draw = !info.coop && x.g!.winners.length == x.names.length;
    Future.delayed(Duration(milliseconds: const {'pool', 'carrom', 'slide', 'soccer'}.contains(info.id) ? 2600 : 900), () {
      if (!mounted) return;
      PackSfx.instance.play(won ? 'win-big' : 'win-fail', 0.55);
      if (won) HapticFeedback.mediumImpact();
      if (!match) {
        final score = (draw ? const [8, 16, 30] : won ? const [18, 40, 80] : const [4, 6, 9])[x.level] * info.worth / 2;
        got = MiniStats(AppScope.of(context).data).record(info.id, score: score.round(), right: won ? 1 : 0, total: 1, title: info.title);
      }
      setState(() => looking = false);
      _shown = true;
    });
  }

  bool _shown = false;

  void _start() {
    sfxPlay('card_whoosh', volume: 0.5);
    _last[info.id] = (seats, level);
    final s = AppScope.of(context), r = math.Random(), bots = [...kMpBots]..shuffle(r), me = s.cloud.username.isEmpty ? 'you' : s.cloud.username.toLowerCase();
    final old = t;
    old?.removeListener(_moved);
    old?.dispose();
    final at = info.coop ? 0 : r.nextInt(seats), names = [for (final b in bots.take(seats - 1)) 'bot:${b.toLowerCase()}'];
    names.insert(at, me);
    setState(() {
      paid = looking = _shown = false;
      got = null;
      _moves = 0;
      _take(BoardTable(info: info, names: names, me: at, seed: r.nextInt(1 << 31), level: level, stuff: () => boardStuff(info))..nameOf = nameOf);
    });
  }

  void _how() => showDialog<void>(
        context: context,
        builder: (c) => Dialog(
          backgroundColor: VColors.panel,
          shape: cutShape(cut: 16, side: BorderSide(color: miniDef(info.id).tint)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('How to play', style: VText.d(28, weight: FontWeight.w900)),
                const SizedBox(height: 12),
                HowLines(info.how, miniDef(info.id).tint),
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Got it'))),
              ]),
            ),
          ),
        ),
      );

  Widget _setup(Color c) {
    Widget label(String x) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 8), child: Text(x, style: VText.b(14, color: VColors.muted, weight: FontWeight.w700)));
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
          decoration: ShapeDecoration(
            shape: cutShape(cut: 20, side: BorderSide(color: c.withValues(alpha: 0.75), width: 1.4)),
            gradient: RadialGradient(center: const Alignment(0.9, -1), radius: 1.5, colors: [Color.alphaBlend(c.withValues(alpha: 0.28), VColors.panel), VColors.panel]),
          ),
          child: Stack(children: [
            Positioned(right: -6, top: -6, child: Icon(_icons[info.id], size: 120, color: c.withValues(alpha: 0.28))),
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(info.title, style: VText.d(42, weight: FontWeight.w900)),
              const SizedBox(height: 4),
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: Text(info.sub, style: VText.b(16, color: VColors.white70))),
              if (info.seats.length > 1) ...[
                label(info.coop ? 'How many heroes' : 'Players, you included'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final n in info.seats) PremiumChip(label: Text('$n'), selected: seats == n, selectedColor: c, onSelected: (_) => setState(() => seats = n)),
                ]),
              ],
              if (seats > 1) ...[
                label(info.coop ? 'The bots with you' : 'How good the bots are'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (i, l) in kMpBotLevels.indexed) PremiumChip(label: Text(l), selected: level == i, selectedColor: c, onSelected: (_) => setState(() => level = i)),
                ]),
              ],
              const SizedBox(height: 22),
              Wrap(spacing: 10, runSpacing: 10, children: [
                FilledButton.icon(onPressed: _start, icon: const Icon(Icons.play_arrow), label: const Text('Play')),
                OutlinedButton.icon(onPressed: () => partyFor(context, 'mini:${info.id}', info.title), icon: const Icon(Icons.groups_outlined, size: 19), label: const Text('With friends or online')),
              ]),
              const SizedBox(height: 22),
              HowLines(info.how, c),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _result(BoardTable x, Color c) {
    final g = x.g!, w = g.winners, won = w.contains(x.me), draw = !info.coop && w.length == x.names.length;
    final coopWon = g is DungeonTales && g.won;
    final title = info.coop ? (coopWon ? 'You made it out!' : 'The dungeon won') : draw ? 'A draw' : won ? (w.length > 1 ? 'Your side won!' : 'You won!') : w.length > 1 ? '${w.map((s) => seatName(x, s)).join(' and ')} won' : '${seatName(x, w.first)} won';
    final good = info.coop ? coopWon : won && !draw, s = g.scores, order = [for (var i = 0; i < x.names.length; i++) i]..sort((a, b) => s[b].compareTo(s[a]));
    return Container(
      color: const Color(0x9905070A),
      alignment: Alignment.center,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.88, end: 1),
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutBack,
          builder: (context, v, child) => Transform.scale(scale: v, child: child),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 440),
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
            decoration: ShapeDecoration(
              shape: cutShape(cut: 18, side: BorderSide(color: good ? VColors.gold : VColors.lineHi, width: 1.6)),
              gradient: RadialGradient(center: const Alignment(0, -1), radius: 1.4, colors: [Color.alphaBlend((good ? VColors.gold : c).withValues(alpha: 0.24), VColors.panel), VColors.panel]),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(good ? Icons.emoji_events : draw ? Icons.handshake_outlined : Icons.flag_outlined, size: 46, color: good ? VColors.gold : VColors.muted),
              const SizedBox(height: 8),
              Text(title, textAlign: TextAlign.center, style: VText.d(36, weight: FontWeight.w900, color: good ? VColors.gold : VColors.white)),
              if (g.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tableText(x, g.note), textAlign: TextAlign.center, style: VText.b(15, color: VColors.white70))),
              const SizedBox(height: 16),
              if (!info.coop)
                for (final i in order)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Row(children: [
                      PersonPic(x.names[i], size: 30, border: seatColor(i), pfp: Mp.instance.players[x.names[i]]?.pfp ?? ''),
                      const SizedBox(width: 10),
                      Expanded(child: Text(seatName(x, i), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15.5, weight: FontWeight.w800))),
                      if (info.goal.isNotEmpty) Text('${fmt(s[i])} ${info.goal}', style: VText.d(19, weight: FontWeight.w900, color: w.contains(i) ? VColors.gold : VColors.text)) else if (w.contains(i)) const Icon(Icons.emoji_events, size: 20, color: VColors.gold),
                    ]),
                  ),
              if (got case final r?) ...[
                const SizedBox(height: 10),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const WishCoin(size: 24),
                  Text('  +${fmt(r.coins)}', style: VText.d(25, color: VColors.gold, weight: FontWeight.w900)),
                  const SizedBox(width: 18),
                  Text('+${fmt(r.xp)} XP', style: VText.d(21, color: VColors.white70)),
                ]),
              ],
              const SizedBox(height: 18),
              if (match)
                Text('Back to the party in a moment', style: VText.b(14, color: VColors.muted))
              else
                Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
                  FilledButton.icon(onPressed: _start, icon: const Icon(Icons.replay, size: 19), label: const Text('Play again')),
                  OutlinedButton(onPressed: () => setState(() => looking = true), child: const Text('Look at the table')),
                  OutlinedButton(
                      onPressed: () => setState(() {
                            x.removeListener(_moved);
                            x.dispose();
                            t = null;
                            _shown = false;
                          }),
                      child: const Text('Change the bots')),
                ]),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final def = miniDef(info.id), c = def.tint, x = t;
    return Scaffold(
      resizeToAvoidBottomInset: info.id == 'draw' || info.id == 'bigq',
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(info.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (x != null && info.talk && x.names.where((n) => !isBot(n)).length > 1) IconButton(tooltip: 'Say something', onPressed: () => showTalk(context, x), icon: const Icon(Icons.forum_outlined)),
          if (x != null && !match)
            IconButton(
                tooltip: 'Start over',
                onPressed: () async {
                  if (!x.over && x.log.length > 4 && !await confirm(context, title: 'Start over?', message: 'This game ends without a result.', ok: 'Start over')) return;
                  if (!mounted) return;
                  setState(() {
                    x.removeListener(_moved);
                    x.dispose();
                    t = null;
                    _shown = false;
                  });
                },
                icon: const Icon(Icons.restart_alt)),
          IconButton(tooltip: 'How to play', onPressed: _how, icon: const Icon(Icons.help_outline)),
          const SizedBox(width: 6),
        ],
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.8), radius: 1.2, colors: [Color.alphaBlend(c.withValues(alpha: 0.16), VColors.bg), VColors.bg])),
        child: x == null
            ? _setup(c)
            : ListenableBuilder(
                listenable: x,
                builder: (context, _) {
                  if (x.g == null) {
                    return Center(
                      child: x.failed
                          ? Column(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.cloud_off, size: 42, color: VColors.muted),
                              const SizedBox(height: 12),
                              Text('The game can\'t be reached right now.', style: VText.b(15)),
                              const SizedBox(height: 12),
                              FilledButton(onPressed: x.retry, child: const Text('Try again')),
                            ])
                          : const CircularProgressIndicator(strokeWidth: 3),
                    );
                  }
                  return Stack(children: [
                    Positioned.fill(
                      child: Column(children: [
                        SeatBar(x, goal: info.goal),
                        Expanded(child: SafeArea(top: false, child: KeyedSubtree(key: ObjectKey(x), child: _views[info.id]!(x)))),
                      ]),
                    ),
                    if (x.over && !looking && _shown) Positioned.fill(child: _result(x, c)),
                  ]);
                },
              ),
      ),
    );
  }
}

class HowLines extends StatelessWidget {
  const HowLines(this.lines, this.color, {super.key});
  final List<String> lines;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final h in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 7, height: 7, margin: const EdgeInsets.only(top: 7, right: 11), transform: Matrix4.skewX(-0.35), color: color),
              Expanded(child: Text(h, style: VText.b(15))),
            ]),
          ),
      ]);
}

/// Everyone at the table: who is at it, how they're doing, and the time left.
class SeatBar extends StatelessWidget {
  const SeatBar(this.t, {super.key, this.goal = ''});
  final BoardTable t;
  final String goal;
  @override
  Widget build(BuildContext context) {
    final g = t.g!, turns = g.turns, s = g.scores, left = t.left, now = DateTime.now().millisecondsSinceEpoch;
    final width = MediaQuery.sizeOf(context).width, n = t.names.length, wide = width > 900;
    final rows = !wide && n > 4 ? 2 : 1, per = (n / rows).ceil();
    final w = wide ? 190.0 : math.min(190.0, (width - 20 - (per - 1) * 6) / per), small = w < 130;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 5, children: [
        for (var i = 0; i < n; i++)
          () {
            final on = turns.contains(i), c = seatColor(i), said = t.said.where((x) => x.$1 == i && now - x.$3 < 6000).lastOrNull;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: w,
              height: rows > 1 ? 46 : 54,
              padding: EdgeInsets.symmetric(horizontal: small ? 6 : 8),
              decoration: ShapeDecoration(
                color: Color.alphaBlend(c.withValues(alpha: on ? 0.3 : 0.08), VColors.panel),
                shape: cutShape(cut: 9, side: BorderSide(color: on ? c : VColors.line, width: on ? 1.8 : 1)),
              ),
              child: Row(children: [
                PersonPic(t.names[i], pfp: Mp.instance.players[t.names[i]]?.pfp ?? '', size: small ? 26 : 34, border: c),
                SizedBox(width: small ? 5 : 8),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(seatName(t, i), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13.5, weight: FontWeight.w800)),
                    if (said != null)
                      Text(said.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: VColors.gold, weight: FontWeight.w700))
                    else if (goal.isNotEmpty)
                      Text(small ? fmt(s[i]) : '${fmt(s[i])} $goal', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: VColors.white70)),
                  ]),
                ),
                if (on && left > 0) Text('$left', style: VText.d(20, weight: FontWeight.w900, color: left <= 5 ? VColors.red : VColors.white)) else if (on && !small) Icon(Icons.more_horiz, size: 20, color: c),
              ]),
            );
          }(),
      ]),
    );
  }
}

/// What is going on, in a line. Kept the same height, so nothing jumps.
class TableNote extends StatelessWidget {
  const TableNote(this.t, {super.key, this.mine = 'Your turn', this.text});
  final BoardTable t;
  final String mine;
  final String? text;
  @override
  Widget build(BuildContext context) {
    final g = t.g!, l = g.turns;
    final who = t.over
        ? 'The game is over'
        : l.contains(t.me)
            ? mine
            : l.length == 1
                ? '${seatName(t, l.first)}\'s turn'
                : 'Waiting for the others';
    final s = text ?? who;
    return SizedBox(
      height: 50,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(21, weight: FontWeight.w900, color: l.contains(t.me) && !t.over ? VColors.gold : VColors.text)),
        Text(g.note.isEmpty ? ' ' : tableText(t, g.note), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13.5, color: VColors.white70)),
      ]),
    );
  }
}

/// Quick things to say, about someone or not.
void showTalk(BuildContext context, BoardTable t) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: VColors.panel,
      builder: (c) {
        var about = -1;
        return StatefulBuilder(
          builder: (c, set) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Say something', style: VText.d(24, weight: FontWeight.w900)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var s = 0; s < t.names.length; s++)
                    if (s != t.me) PremiumChip(label: Text(seatName(t, s)), selected: about == s, selectedColor: seatColor(s), onSelected: (_) => set(() => about = about == s ? -1 : s)),
                ]),
                const SizedBox(height: 14),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (i, x) in kTableTalk.indexed)
                    if (!x.contains('@') || about >= 0)
                      OutlinedButton(
                        onPressed: () {
                          t.say(i, about);
                          Navigator.pop(c);
                        },
                        child: Text(x.replaceAll('@', about < 0 ? '' : seatName(t, about))),
                      ),
                ]),
              ]),
            ),
          ),
        );
      },
    );

/// A button under a table.
Widget tableButton(String text, VoidCallback? onTap, {bool main = true, IconData? icon, Color? color}) {
  final label = Text(text);
  final style = color == null ? null : FilledButton.styleFrom(backgroundColor: color);
  return main
      ? (icon == null ? FilledButton(style: style, onPressed: onTap, child: label) : FilledButton.icon(style: style, onPressed: onTap, icon: Icon(icon, size: 19), label: label))
      : (icon == null ? OutlinedButton(onPressed: onTap, child: label) : OutlinedButton.icon(onPressed: onTap, icon: Icon(icon, size: 19), label: label));
}

/// The buttons under a table, kept the same height.
class TableActions extends StatelessWidget {
  const TableActions(this.children, {super.key, this.height = 58});
  final List<Widget> children;
  final double height;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
          child: Center(heightFactor: 1, child: Wrap(alignment: WrapAlignment.center, runAlignment: WrapAlignment.center, spacing: 9, runSpacing: 8, children: children)),
        ),
      );
}
