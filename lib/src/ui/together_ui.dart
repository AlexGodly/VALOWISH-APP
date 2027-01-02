// VALOWISH 45.0: a multiplayer match in the same round: one table, one question
// or one Shooting Range for the whole party.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/discover_data.dart';
import '../data/multiplayer.dart';
import '../data/people.dart' show nameOf;
import '../data/perf.dart' show liteEffects;
import '../data/together.dart';
import '../engine/engine.dart' show fmt;
import 'game_stage.dart';
import 'gambling.dart' show BetPicker, GambleTable, LottoBall, ResultLine, playStyle;
import 'gambling_more.dart' show CardView, CrashCurve, PCard, scorePill;
import 'gambling_premium.dart' show CoinSide, CoinToss, Die3D, RouletteBoard, RouletteWheel, dieFaceAngles, rouletteColor;
import 'minigames_screen.dart' show MiniQ, miniDef, questionScene;
import 'minigames_v30.dart' show ValSfx;
import 'net_image.dart';
import 'pack_rip.dart' show sfxPlay;
import 'pack_sfx.dart';
import 'person.dart';
import 'premium_tabs.dart' show PremiumChip;
import 'theme.dart';
import 'ui_sfx.dart' show SfxTag;
import 'unique_colors.dart';
import 'widgets.dart';

/// The page of a match in the same round.
class TogetherGame extends StatelessWidget {
  const TogetherGame({super.key});
  @override
  Widget build(BuildContext context) {
    final mp = Mp.instance;
    if (mp.range != null) return const _Range();
    if (mp.table == null) return const Scaffold(body: SizedBox());
    return mp.table!.quiz ? const _Quiz() : const _Table();
  }
}

/// Counts the match's milliseconds for what is on screen, frame by frame.
mixin _Clocked<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  final now = ValueNotifier<int>(0);
  late final Ticker _ticker;
  (int, TgPhase)? _was;
  final mp = Mp.instance;

  /// A new part of the round began.
  void turned(int round, TgPhase p) {}

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) {
      final ms = mp.matchMs, t = mp.table;
      now.value = ms;
      if (!mp.playing || mp.intro) return;
      if (t != null) {
        final k = (t.at(ms)?.i ?? t.rounds.length, t.phase(ms));
        if (k != _was) {
          _was = k;
          mp.stepTogether();
          turned(k.$1, k.$2);
          if (mounted) setState(() {});
        }
      } else {
        mp.stepTogether();
      }
    })
      ..start();
    mp.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    mp.removeListener(_changed);
    _ticker.dispose();
    now.dispose();
    super.dispose();
  }
}

/// Everyone at the table, with what they did this round.
class _Seats extends StatelessWidget {
  const _Seats({required this.tint, required this.line, this.glow = const {}});
  final Color tint;
  final (String, Color) Function(String who) line;
  final Set<String> glow;
  @override
  Widget build(BuildContext context) {
    // Everyone keeps their seat.
    final mp = Mp.instance, l = mp.starters;
    return Material(type: MaterialType.transparency, child: SizedBox(
      height: 92,
      child: Center(
        child: ListView.separated(
          shrinkWrap: true,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          itemCount: l.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final p = l[i], me = p == mp.me, won = glow.contains(p);
            final (text, c) = line(p);
            return AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 116,
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
              decoration: ShapeDecoration(
                color: Color.alphaBlend((won ? VColors.green : tint).withValues(alpha: won ? 0.26 : 0.08), const Color(0xFF12161D)),
                shape: cutShape(cut: 9, side: BorderSide(color: won ? VColors.green : me ? VColors.gold : Colors.white12, width: won || me ? 1.5 : 1)),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Row(children: [
                  PersonPic(p, pfp: mp.players[p]?.pfp ?? '', size: 30, border: me ? VColors.gold : tint),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(me ? 'You' : nameOf(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, weight: FontWeight.w800, color: Colors.white)),
                      Text(fmt(mp.scores[p] ?? 0), maxLines: 1, style: VText.d(16, weight: FontWeight.w900, color: VColors.gold)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 5),
                SizedBox(height: 17, width: double.infinity, child: FittedBox(fit: BoxFit.scaleDown, child: Text(text.isEmpty ? ' ' : text, style: VText.b(12.5, weight: FontWeight.w800, color: c)))),
              ]),
            );
          },
        ),
      ),
    ));
  }
}

/// What goes on, and how long it still takes.
class _Turn extends StatelessWidget {
  const _Turn({required this.text, required this.left, required this.part, required this.color});
  final String text;
  final int left;
  final double part;
  final Color color;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, b) {
        // The little standings tag floats at the top left: this line starts
        // beside it, never under it.
        final side = (MediaQuery.sizeOf(context).width - b.maxWidth) / 2;
        final from = math.max(16.0, 226 - side);
        final tight = b.maxWidth - from < 330;
        return Padding(
          padding: EdgeInsets.fromLTRB(from, 4, 16, 8),
          child: Column(children: [
            SizedBox(
              height: 34,
              child: Row(children: [
                Expanded(child: Text(text, maxLines: tight ? 2 : 1, overflow: TextOverflow.ellipsis, style: VText.d(tight ? 15 : 20, weight: FontWeight.w900, color: Colors.white).copyWith(height: 1.1))),
                if (left > 0) Text('$left', style: VText.d(24, weight: FontWeight.w900, color: left <= 3 ? VColors.red : color)),
              ]),
            ),
            const SizedBox(height: 5),
            ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: part.clamp(0.0, 1.0), minHeight: 5, color: left <= 3 && left > 0 ? VColors.red : color, backgroundColor: Colors.white10)),
          ]),
        );
      });
}

// ---------------------------------------------------------------- one table

class _Table extends StatefulWidget {
  const _Table();
  @override
  State<_Table> createState() => _TableState();
}

class _TableState extends State<_Table> with SingleTickerProviderStateMixin, _Clocked {
  int bet = 500, number = 17;
  String pick = '';
  TgTable get t => mp.table!;

  @override
  void initState() {
    super.initState();
    final g = mp.table!.game;
    number = g == 'dice' ? 3 : g == 'lucky' ? 50 : 17;
    _first();
  }

  void _first() => pick = switch (t.game) { 'coin' => 'heads', 'dice' || 'roulette' => t.pot ? 'n' : t.game == 'dice' ? 'odd' : 'red', 'lucky' => 'n', 'hilo' => 'high', _ => 'in' };

  @override
  void turned(int round, TgPhase p) {
    if (round >= t.rounds.length) return;
    switch (p) {
      case TgPhase.lock:
        sfxPlay('chip', volume: 0.4);
      case TgPhase.play:
        sfxPlay(switch (t.game) { 'dice' => 'dice_shake', _ => 'card_whoosh' }, volume: 0.5);
        if (t.game == 'crash') PackSfx.instance.loop('card-anticipate', 0.25);
      case TgPhase.rest:
        PackSfx.instance.stopLoop('card-anticipate');
        final d = t.results[round]?[mp.me];
        sfxPlay('spin_land', volume: 0.6);
        if (d != null) PackSfx.instance.play(d > 0 ? (d >= bet * 5 ? 'win-big' : 'win-small') : 'win-fail', 0.5);
        if ((d ?? 0) > 0) HapticFeedback.mediumImpact();
      default:
    }
  }

  @override
  void dispose() {
    PackSfx.instance.stopLoop('card-anticipate');
    super.dispose();
  }

  String _said(String p) => switch (p) {
        'heads' => 'Heads',
        'tails' => 'Tails',
        'high' => t.game == 'hilo' ? 'Higher' : t.game == 'dice' ? '4 to 6' : '19 to 36',
        'low' => t.game == 'hilo' ? 'Lower' : t.game == 'dice' ? '1 to 3' : '1 to 18',
        'odd' => 'Odd',
        'even' => 'Even',
        'red' => 'Red',
        'black' => 'Black',
        'in' => 'In',
        'dozen1' => '1st 12',
        'dozen2' => '2nd 12',
        'dozen3' => '3rd 12',
        'col1' || 'col2' || 'col3' => 'Column ${p.substring(3)}',
        _ => p.startsWith('n') ? 'Number ${p.substring(1)}' : p,
      };

  void _place(int r) {
    final amount = t.pot ? math.min(mp.chips, t.ante(r)) : math.min(bet, mp.chips);
    if (amount <= 0) return toast(context, 'You have no chips left. Watch the others, or finish.');
    if (mp.tgBet(pick == 'n' ? 'n$number' : pick, amount)) {
      sfxPlay('chip', volume: 0.7);
      HapticFeedback.selectionClick();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tint = vivid(uniqueColor('gamble:${t.game}'));
    final small = MediaQuery.sizeOf(context).height < 720;
    return GambleTable(
      title: mp.gameName,
      color: tint,
      bottom: _controls(tint),
      child: ValueListenableBuilder<int>(
        valueListenable: now,
        builder: (context, ms, _) {
          final r = t.at(ms);
          if (r == null || mp.intro) return const SizedBox();
          final ph = t.phase(ms), open = ph == TgPhase.rest;
          final (text, until, all) = switch (ph) {
            TgPhase.bet => (t.move(r.i) == null ? 'Round ${r.i + 1} of ${t.rounds.length}: make your pick' : 'You\'re in. Waiting for the others', r.locked, r.bet),
            TgPhase.lock => ('No more picks', r.shown, r.lock),
            TgPhase.play => (t.game == 'blackjack' ? 'Hit or stand' : t.game == 'crash' ? 'Cash out before it crashes' : 'Here it goes', r.done, r.play),
            _ => (_outcome(r.i), r.end, r.rest),
          };
          final l = t.moves[r.i] ?? const <String, TgMove>{}, res = t.results[r.i];
          return Column(children: [
            _Turn(text: text, left: ph == TgPhase.bet || (ph == TgPhase.play && t.game == 'blackjack') ? ((until - ms) / 1000).ceil() : 0, part: ph == TgPhase.play && t.game == 'crash' ? 0 : (until - ms) / math.max(1, all), color: tint),
            if (t.pot)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.savings_outlined, size: 18, color: VColors.gold),
                  const SizedBox(width: 7),
                  Text('In the pot: ${fmt((open ? 0 : l.values.fold<int>(0, (a, m) => a + m.amount)) + t.carry)}', style: VText.b(14, weight: FontWeight.w800, color: VColors.gold)),
                ]),
              ),
            Expanded(child: LayoutBuilder(builder: (context, b) => Center(child: SizedBox(width: math.min(b.maxWidth, 620), height: math.min(b.maxHeight, t.game == 'crash' ? 900 : 430), child: FittedBox(fit: BoxFit.contain, child: _stage(r, ph, ms, tint, math.min(b.maxWidth, 560), b.maxHeight)))))),
            if (open && res?[mp.me] != null && !small) ResultLine(text: res![mp.me]! > 0 ? '+${fmt(res[mp.me]!)}' : res[mp.me] == 0 ? 'Even' : 'Lost ${fmt(-res[mp.me]!)}', win: res[mp.me]! > 0),
            _Seats(
              tint: tint,
              glow: open ? {for (final e in (res ?? const <String, int>{}).entries) if (e.value > 0) e.key} : const {},
              line: (p) {
                final m = l[p];
                if (open) {
                  final d = res?[p];
                  if (d == null) return ('Sat out', Colors.white54);
                  return (d > 0 ? '+${fmt(d)}' : d == 0 ? 'Even' : '-${fmt(-d)}', d > 0 ? VColors.green : d == 0 ? Colors.white70 : VColors.red);
                }
                if (m == null) return (ph == TgPhase.bet ? 'Thinking' : 'Sits out', Colors.white54);
                // What the others picked shows when nobody can change anymore.
                if (ph == TgPhase.bet && p != mp.me) return ('Ready', VColors.green);
                if (t.game == 'crash' && ph == TgPhase.play) {
                  final late = isBot(p) && TgTable.climb(ms - r.shown) < m.out;
                  return m.out > 0 && !late ? ('Out at ${m.out.toStringAsFixed(2)}×', VColors.green) : ('Still in', Colors.white);
                }
                if (t.game == 'blackjack' && ph == TgPhase.play) {
                  final n = tgTotal(t.hand(r.i, p, 2 + m.hits));
                  return (n > 21 ? 'Bust' : m.stand ? 'Stands at $n' : 'Has $n', n > 21 ? VColors.red : Colors.white);
                }
                return (m.pick == 'in' ? fmt(m.amount) : '${_said(m.pick)}${t.pot ? '' : ', ${fmt(m.amount)}'}', Colors.white);
              },
            ),
            const SizedBox(height: 8),
          ]);
        },
      ),
    );
  }

  String _outcome(int r) => switch (t.game) {
        'coin' => t.heads(r) ? 'Heads' : 'Tails',
        'dice' => 'It\'s a ${t.die(r)}',
        'roulette' => '${t.spin(r)}, ${t.spin(r) == 0 ? 'green' : kTgReds.contains(t.spin(r)) ? 'red' : 'black'}',
        'lucky' => 'The number is ${t.ball(r)}',
        'hilo' => t.card(r + 1) == t.card(r) ? 'The same card: nobody wins' : t.card(r + 1) > t.card(r) ? 'Higher' : 'Lower',
        'crash' => 'Crashed at ${t.crashAt(r).toStringAsFixed(2)}×',
        _ => t.pot ? 'The best hand takes it' : switch (tgTotal(t.dealer(r))) { > 21 => 'The dealer is bust', final n => 'The dealer has $n' },
      } +
      (t.pot && (t.results[r]?.values.every((x) => x <= 0) ?? false) && (t.moves[r]?.isNotEmpty ?? false) ? '. Nobody won: it stays in the pot' : '');

  Widget _stage(TgRound r, TgPhase ph, int ms, Color tint, double w, double h) {
    final v = ph == TgPhase.play ? ((ms - r.shown) / r.play).clamp(0.0, 1.0) : ph == TgPhase.rest ? 1.0 : 0.0;
    final waits = ph == TgPhase.bet || ph == TgPhase.lock;
    switch (t.game) {
      case 'coin':
        // Until it is thrown, the coin shows how the last one fell.
        final last = r.i > 0 && t.heads(r.i - 1);
        return SizedBox(width: 300, height: 330, child: CoinToss(v: waits ? 1 : v, heads: waits ? last : t.heads(r.i), size: 160));
      case 'dice':
        final a = dieFaceAngles(waits ? (r.i > 0 ? t.die(r.i - 1) : 1) : t.die(r.i)), e = Curves.easeOutCubic.transform(waits ? 1 : v), left = 1 - e;
        return SizedBox(width: 300, height: 260, child: Center(child: Transform.translate(offset: Offset(0, -math.sin(v * math.pi * 3).abs() * 60 * left), child: Die3D(rx: a.$1 - left * 2 * math.pi * 3, ry: a.$2 - left * 2 * math.pi * 2, rz: left * 2 * math.pi, size: 130))));
      case 'roulette':
        return RouletteWheel(v: waits ? 1 : v, number: waits ? (r.i > 0 ? t.spin(r.i - 1) : 0) : t.spin(r.i), size: 300);
      case 'lucky':
        final n = ph == TgPhase.rest ? t.ball(r.i) : ph == TgPhase.play ? 1 + (ms ~/ 70 * 37) % 100 : 0;
        return LottoBall(n: n, size: 210);
      case 'hilo':
        return Row(mainAxisSize: MainAxisSize.min, children: [
          CardView(key: ValueKey('a${r.i}'), card: PCard(t.card(r.i), t.rng(r.i, 6).nextInt(4)), width: 130),
          const SizedBox(width: 26),
          CardView(key: ValueKey('b${r.i}'), card: PCard(t.card(r.i + 1), t.rng(r.i + 1, 6).nextInt(4)), width: 130, hidden: waits),
        ]);
      case 'crash':
        final end = t.crashAt(r.i), fly = ms - r.shown, over = ph == TgPhase.rest || (ph == TgPhase.play && fly >= TgTable.flight(end));
        final m = waits ? 1.0 : over ? end : TgTable.climb(fly);
        final until = waits ? 0 : math.min(fly, TgTable.flight(end)), step = math.max(50, until ~/ 200);
        return SizedBox(
          width: w - 24,
          height: math.max(160, h - 8),
          child: Stack(children: [
            Positioned.fill(child: CrashCurve(points: [for (var x = 0; x <= until; x += step) TgTable.climb(x), if (!waits) m], crashed: over)),
            Center(child: Text('${m.toStringAsFixed(2)}×', style: VText.d(68, weight: FontWeight.w900, color: over ? VColors.red : Colors.white).copyWith(shadows: [Shadow(color: (over ? VColors.red : VColors.green).withValues(alpha: 0.6), blurRadius: 20)]))),
          ]),
        );
      default:
        final me = t.move(r.i), mine = me == null ? null : t.hand(r.i, mp.me, 2 + me.hits), d = t.dealer(r.i);
        if (waits) return CardView(key: ValueKey('w${r.i}'), card: const PCard(14, 0), hidden: true, width: 120);
        Widget hand(String who, List<int> l, int salt, {int shown = 99}) => Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (final (i, c) in l.indexed) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: CardView(key: ValueKey('${r.i}$salt$i'), card: PCard(c, (c * 7 + i * 3 + salt + r.i) % 4), width: 78, hidden: i >= shown, dealDelay: i < 2 ? i * 160 : 0)),
              ]),
              const SizedBox(height: 8),
              scorePill(shown < l.length ? who : '$who ${tgTotal(l)}', shown < l.length ? Colors.white : tgTotal(l) > 21 ? VColors.red : VColors.green),
            ]);
        return Column(mainAxisSize: MainAxisSize.min, children: [
          if (!t.pot) ...[hand('Dealer', ph == TgPhase.rest ? d : d.take(2).toList(), 1, shown: ph == TgPhase.rest ? 99 : 1), const SizedBox(height: 16)],
          if (mine != null) hand('You', mine, 2) else Text('You sit this one out', style: VText.b(15, color: Colors.white70)),
        ]);
    }
  }

  // ---------------------------------------------------------------- what you can do

  Widget _controls(Color tint) {
    final ms = mp.matchMs, r = mp.intro ? null : t.at(ms), ph = t.phase(ms);
    if (r == null || mp.finished.contains(mp.me)) return const SizedBox(height: 60);
    final mine = t.move(r.i);
    Widget note(String s) => SizedBox(height: 60, child: Center(child: Text(s, textAlign: TextAlign.center, style: VText.b(14.5, weight: FontWeight.w700, color: Colors.white70))));
    if (ph == TgPhase.play && mine != null) {
      if (t.game == 'crash') {
        if (mine.out > 0) return note('You got out at ${mine.out.toStringAsFixed(2)}×${t.pot ? '. The last one out takes the pot' : ': ${fmt((mine.amount * mine.out).round())} chips'}');
        return ValueListenableBuilder<int>(
          valueListenable: now,
          builder: (context, ms, _) {
            final m = TgTable.climb(ms - r.shown);
            if (m >= t.crashAt(r.i)) return note('Too late');
            return SizedBox(
              width: double.infinity,
              height: 60,
              child: FilledButton(
                style: playStyle(VColors.green),
                onPressed: () {
                  if (mp.tgOut() > 0) {
                    sfxPlay('coin', volume: 0.7);
                    HapticFeedback.mediumImpact();
                  }
                },
                child: Text(t.pot ? 'Get out at ${m.toStringAsFixed(2)}×' : 'Cash out ${fmt((mine.amount * m).round())}'),
              ),
            );
          },
        );
      }
      if (t.game == 'blackjack') {
        final n = tgTotal(t.hand(r.i, mp.me, 2 + mine.hits));
        if (mine.stand) return note(n > 21 ? 'Bust with $n' : 'You stand at $n');
        return Row(children: [
          Expanded(child: FilledButton(style: playStyle(VColors.green), onPressed: () => mp.tgCard(hit: true), child: const Text('Hit'))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton(style: playStyle(VColors.gold), onPressed: () => mp.tgCard(hit: false), child: const Text('Stand'))),
        ]);
      }
    }
    if (ph != TgPhase.bet) return note(mine == null ? 'You sit this round out' : mine.pick == 'in' ? 'You put in ${fmt(mine.amount)}' : 'You picked ${_said(mine.pick)}');
    if (mine != null) return note(mine.pick == 'in' ? 'You put in ${fmt(mine.amount)}' : 'You picked ${_said(mine.pick)}${t.pot ? '' : ' for ${fmt(mine.amount)}'}');
    final ante = math.min(mp.chips, t.ante(r.i));
    final opts = switch (t.game) {
      'coin' => const ['heads', 'tails'],
      'hilo' => const ['high', 'low'],
      'dice' when !t.pot => const ['odd', 'even', 'low', 'high', 'n'],
      _ => const <String>[],
    };
    final a = t.game == 'hilo' ? t.card(r.i) : 0;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (t.game == 'roulette' && !t.pot)
        RouletteBoard(
          kind: pick == 'n' ? 'number' : pick,
          number: number,
          result: -1,
          onPick: (k, [n]) => setState(() {
            sfxPlay('chip', volume: 0.45);
            pick = k == 'number' ? 'n' : k;
            if (n != null) number = n;
          }),
        ),
      if (opts.isNotEmpty)
        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
          for (final o in opts)
            PremiumChip(
              avatar: t.game == 'coin' ? CoinSide(heads: o == 'heads', size: 20) : null,
              label: Text(o == 'n' ? 'A number' : '${_said(o)}${t.game == 'hilo' && !t.pot ? ', pays ${TgTable.hiloPays(a, o == 'high').toStringAsFixed(2)}×' : ''}'),
              selected: pick == o,
              onSelected: t.game == 'hilo' && TgTable.hiloPays(a, o == 'high') == 0 ? null : (_) => setState(() => pick = o),
            ),
        ]),
      if (pick == 'n' && !(t.game == 'roulette' && !t.pot))
        _NumberPick(value: number, from: t.game == 'roulette' ? 0 : 1, to: switch (t.game) { 'dice' => 6, 'roulette' => 36, _ => 100 }, color: t.game == 'roulette' ? rouletteColor(number) : tint, onChanged: (v) => setState(() => number = v)),
      const SizedBox(height: 8),
      if (!t.pot) ...[BetPicker(bet: math.min(bet, math.max(10, mp.chips)), color: tint, onChanged: (v) => setState(() => bet = v)), const SizedBox(height: 8)],
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: playStyle(tint),
          onPressed: mp.chips <= 0 ? null : () => _place(r.i),
          child: Text(mp.chips <= 0
              ? 'No chips left'
              : t.pot
                  ? 'Put in ${fmt(ante)}${pick == 'in' ? '' : ' on ${pick == 'n' ? number : _said(pick).toLowerCase()}'}'
                  : 'Bet ${fmt(math.min(bet, mp.chips))}${pick == 'in' ? '' : ' on ${pick == 'n' ? number : _said(pick).toLowerCase()}'}'),
        ),
      ),
      if (t.pot && const {'dice', 'roulette', 'lucky'}.contains(t.game)) Padding(padding: const EdgeInsets.only(top: 6), child: Text(t.game == 'roulette' ? 'The nearest pocket on the wheel wins' : 'The nearest number wins', style: VText.b(12.5, color: Colors.white60))),
      if (t.game == 'lucky' && !t.pot) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Exact pays 40×, 3 away or less 5×, 10 away or less 1.5×', style: VText.b(12.5, color: Colors.white60))),
    ]);
  }
}

class _NumberPick extends StatelessWidget {
  const _NumberPick({required this.value, required this.from, required this.to, required this.color, required this.onChanged});
  final int value, from, to;
  final Color color;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Row(children: [
        IconButton(tooltip: 'One less', onPressed: value > from ? () => onChanged(value - 1) : null, icon: const Icon(Icons.remove, color: Colors.white)),
        Container(width: 54, height: 42, alignment: Alignment.center, decoration: ShapeDecoration(color: color, shape: cutShape(cut: 8, side: const BorderSide(color: Colors.white38))), child: Text('$value', style: VText.d(24, weight: FontWeight.w900, color: Colors.white).copyWith(shadows: const [Shadow(blurRadius: 4)]))),
        IconButton(tooltip: 'One more', onPressed: value < to ? () => onChanged(value + 1) : null, icon: const Icon(Icons.add, color: Colors.white)),
        Expanded(child: Slider(value: value.clamp(from, to).toDouble(), min: from.toDouble(), max: to.toDouble(), divisions: to - from, onChanged: (v) => onChanged(v.round()))),
      ]);
}

// ---------------------------------------------------------------- the same question

class _Quiz extends StatefulWidget {
  const _Quiz();
  @override
  State<_Quiz> createState() => _QuizState();
}

class _QuizState extends State<_Quiz> with SingleTickerProviderStateMixin, _Clocked {
  final Map<int, MiniQ> _qs = {};
  final Map<int, int> _picked = {};
  TgTable get t => mp.table!;

  MiniQ? _q(AppScope s, int r) {
    final had = _qs[r];
    if (had != null) return had;
    final x = t.rng(r), def = miniDef(t.game);
    for (var k = 0; k < 10; k++) {
      final q = def.make!(s, x);
      if (q != null) return _qs[r] = q;
    }
    return null;
  }

  void _pick(int r, MiniQ q, int i) {
    if (_picked.containsKey(r)) return;
    final ok = i == q.answer;
    if (!mp.tgBet('${ok ? '+' : '-'}${q.options[i].label}', 0)) return;
    ok ? PackSfx.instance.play('chime4', 0.5) : sfxPlay('lose', volume: 0.45);
    ok ? HapticFeedback.lightImpact() : HapticFeedback.mediumImpact();
    setState(() => _picked[r] = i);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), def = miniDef(t.game), ms = mp.matchMs, r = mp.intro ? null : t.at(ms);
    final q = r == null ? null : _q(s, r.i);
    final ph = t.phase(ms), open = ph == TgPhase.rest, pick = r == null ? -1 : _picked[r.i] ?? -1, known = open || pick >= 0;
    final duel = q != null && AnswerBoard.isDuel(q);
    final l = r == null ? const <String, TgMove>{} : t.moves[r.i] ?? const <String, TgMove>{}, res = r == null ? null : t.results[r.i];
    final board = q == null ? null : AnswerBoard(q: q, picked: pick, onPick: (i) => _pick(r!.i, q, i), tint: def.tint);
    return Column(children: [
      Expanded(
        child: ValueListenableBuilder<int>(
          valueListenable: now,
          builder: (context, ms, _) => GameStage(
            id: def.id,
            title: def.title,
            goal: 'Everyone has the same question. The faster you are right, the more it gives',
            tint: def.tint,
            mapBehind: def.section != 'Maps',
            loading: q == null,
            canLeave: true,
            time: r == null || ph != TgPhase.bet ? 0 : (r.locked - ms) / r.bet,
            stats: [
              GStat('Question', '${math.min((r?.i ?? 0) + 1, t.rounds.length)} of ${t.rounds.length}'),
              GStat('Seconds', r == null || ph != TgPhase.bet ? '0' : '${((r.locked - ms) / 1000).ceil()}', color: VColors.white),
              GStat('Your points', fmt(mp.scores[mp.me] ?? 0), color: VColors.gold),
              GStat('Your place', '${mp.ranking.indexOf(mp.me) + 1} of ${mp.ranking.length}', color: VColors.green),
            ],
            bare: duel,
            sceneShare: q != null && q.options.length > 6 ? 0.34 : 0.36,
            scene: q == null
                ? const SizedBox.shrink()
                : duel
                    ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Padding(padding: const EdgeInsets.only(top: 2, bottom: 12), child: Text(q.title, textAlign: TextAlign.center, style: VText.d(28, weight: FontWeight.w900))),
                        Expanded(child: board!),
                      ])
                    : GameScene(
                        question: q.title,
                        reveal: !known ? null : pick < 0 ? 'Time is up. ${q.explain.isEmpty ? 'It was ${q.options[q.answer].label}.' : q.explain}' : q.explain.isEmpty ? (pick == q.answer ? 'Right!' : 'It was ${q.options[q.answer].label}.') : q.explain,
                        right: pick == q.answer,
                        child: KeyedSubtree(key: ValueKey(r!.i), child: questionScene(q, open: known, tint: def.tint)),
                      ),
            side: q == null || duel ? null : board,
          ),
        ),
      ),
      ColoredBox(
        color: const Color(0xFF07090D),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: _Seats(
              tint: def.tint,
              glow: open ? {for (final e in l.entries) if (e.value.pick.startsWith('+')) e.key} : const {},
              line: (p) {
                final m = l[p];
                if (!open) return m == null ? ('Thinking', Colors.white54) : ('Answered', VColors.green);
                if (m == null) return ('No answer', Colors.white54);
                return m.pick.startsWith('+') ? ('+${res?[p] ?? t.points(m)} in ${(m.at / 1000).toStringAsFixed(1)} s', VColors.green) : (m.pick.length > 1 ? m.pick.substring(1) : 'Wrong', VColors.red);
              },
            ),
          ),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- the same targets

class _Range extends StatefulWidget {
  const _Range();
  @override
  State<_Range> createState() => _RangeState();
}

class _RangeState extends State<_Range> with SingleTickerProviderStateMixin, _Clocked {
  final List<(Offset, int, bool)> _misses = [];
  int shots = 0, hits = 0;
  TgRange get g => mp.range!;

  @override
  void initState() {
    super.initState();
    ValSfx.preload(ValSfx.kRange);
    DiscoverData.instance.ensureAgents();
  }

  void _shoot(Offset p, Size size) {
    final ms = mp.matchMs;
    if (mp.intro || ms > TgRange.length || mp.finished.contains(mp.me)) return;
    final r0 = _radius(size);
    shots++;
    var best = -1, near = double.infinity;
    for (var i = 0; i < g.targets.length; i++) {
      final k = g.scale(i, ms);
      if (k <= 0) continue;
      final d = (p - Offset(g.targets[i].x * size.width, g.targets[i].y * size.height)).distance;
      if (d <= r0 * k * 1.08 && d < near) {
        best = i;
        near = d;
      }
    }
    _misses.add((p, ms, best >= 0));
    if (best >= 0) {
      hits++;
      final head = near <= r0 * g.scale(best, ms) * 0.38;
      mp.tgHit(best, head: head);
      ValSfx.play(head ? 'kill_3' : 'kill_1', volume: 0.85);
      HapticFeedback.lightImpact();
    }
    setState(() {});
  }

  static double _radius(Size s) => (s.shortestSide * 0.1).clamp(30.0, 58.0);

  @override
  Widget build(BuildContext context) {
    final agents = [for (final a in DiscoverData.instance.agents) if (a.icon.isNotEmpty) a.icon];
    return Scaffold(
      backgroundColor: const Color(0xFF07090D),
      appBar: AppBar(backgroundColor: Colors.transparent, title: const Text('SHOOTING RANGE'), actions: [TextButton(onPressed: () => Mp.instance.submit(mp.scores[mp.me] ?? 0, final_: true), child: const Text('Finish'))]),
      body: SafeArea(
        top: false,
        child: Column(children: [
          ValueListenableBuilder<int>(valueListenable: now, builder: (_, ms, __) => _Turn(text: 'The first shot takes it. The middle counts double', left: ((TgRange.length - ms) / 1000).ceil().clamp(0, 60), part: 1 - ms / TgRange.length, color: VColors.amber)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: LayoutBuilder(builder: (context, b) {
                final size = Size(b.maxWidth, b.maxHeight), r0 = _radius(size);
                return SfxTag('none', child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) => _shoot(e.localPosition, size),
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: ShapeDecoration(shape: cutShape(cut: 12, side: const BorderSide(color: VColors.lineHi)), gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1C2533), Color(0xFF10151D), Color(0xFF0A0D12)])),
                    child: ValueListenableBuilder<int>(
                      valueListenable: now,
                      builder: (context, ms, _) => Stack(children: [
                        const SizedBox.expand(),
                        for (var i = 0; i < g.targets.length; i++)
                          if (g.scale(i, ms) case final k when k > 0)
                            Positioned(
                              key: ValueKey(i),
                              left: g.targets[i].x * size.width - r0,
                              top: g.targets[i].y * size.height - r0,
                              child: Transform.scale(
                                scale: k,
                                child: Container(
                                  width: r0 * 2,
                                  height: r0 * 2,
                                  clipBehavior: Clip.antiAlias,
                                  decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF222A35), border: Border.all(color: VColors.red, width: 3.5)),
                                  child: agents.isEmpty ? null : webImage(agents[g.targets[i].face % agents.length], fit: BoxFit.cover),
                                ),
                              ),
                            ),
                        // Whose it was, where it stood.
                        for (final e in g.taken.entries)
                          if (ms - e.value.$1 < 900 && ms >= e.value.$1)
                            Positioned(
                              left: g.targets[e.key].x * size.width - 70,
                              top: g.targets[e.key].y * size.height - 14 - (liteEffects ? 0 : (ms - e.value.$1) / 30),
                              width: 140,
                              child: Opacity(opacity: (1 - (ms - e.value.$1) / 900).clamp(0.0, 1.0), child: Text('${e.value.$2 == mp.me ? 'You' : nameOf(e.value.$2)} +${e.value.$3 ? 2 : 1}', textAlign: TextAlign.center, maxLines: 1, style: VText.d(18, weight: FontWeight.w900, color: e.value.$2 == mp.me ? VColors.gold : VColors.red).copyWith(shadows: const [Shadow(blurRadius: 5)]))),
                            ),
                        for (final m in _misses.reversed.take(6))
                          if (!m.$3 && ms - m.$2 < 500) Positioned(left: m.$1.dx - 9, top: m.$1.dy - 9, child: Icon(Icons.close, size: 18, color: Colors.white.withValues(alpha: (1 - (ms - m.$2) / 500).clamp(0.0, 1.0)))),
                      ]),
                    ),
                  ),
                ));
              }),
            ),
          ),
          const SizedBox(height: 8),
          _Seats(tint: VColors.amber, line: (p) => p == mp.me ? (shots == 0 ? '' : '$hits of $shots hit', Colors.white70) : ('${g.taken.values.where((x) => x.$2 == p).length} targets', Colors.white70)),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }
}
