// VALOWISH 46.0: the page of every puzzle and word game: today's puzzle or as
// many as you like, how to play, your streak, and the result with its reward.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/multiplayer.dart' show Mp, mpRng;
import '../engine/engine.dart' show fmt;
import '../data/minigames.dart';
import '../games/daily.dart';
import 'minigames_screen.dart' show confirmLeaveRun, miniDef, showRunResult;
import 'pack_rip.dart' show sfxPlay;
import 'pack_sfx.dart';
import 'premium_tabs.dart';
import 'theme.dart';
import 'widgets.dart';
import 'wishcoin.dart';

class PuzzleDef {
  const PuzzleDef(this.id, this.how, this.build, {this.daily = true, this.endless = true, this.levels = const []});
  final String id;

  /// How to play, a line each.
  final List<String> how;
  final Widget Function(PuzzleRun run) build;
  final bool daily, endless;

  /// Kinds of it to pick from, each with a daily of its own: (id, name).
  final List<(String, String)> levels;
}

/// One puzzle being played.
class PuzzleRun {
  PuzzleRun({required this.key, required this.daily, required this.day, required this.rng, required this.color, required this.onFinish, required this.onKeep, this.saved, this.level = '', this.match = false});
  final String key, level;
  final bool daily, match;
  final int day;
  final math.Random rng;
  final Color color;
  final Map<String, dynamic>? saved;
  final void Function(int score, bool won, String share, String answer) onFinish;
  final void Function(Map<String, dynamic>) onKeep;
  bool over = false, started = false;

  /// Keeps where you are in today's puzzle.
  void keep(Map<String, dynamic> state) {
    started = true;
    if (daily && !over) onKeep(state);
  }

  /// The end, with a [score] of 0 to 100. [share]: the squares others can see
  /// without the answer. [answer]: shown with the result.
  void finish({required int score, required bool won, String share = '', String answer = ''}) {
    if (over) return;
    over = true;
    onFinish(score.clamp(0, 100), won, share, answer);
  }

  /// The puzzle of a list: today's, or any.
  int pick(int count) => daily ? (day * 7919 % count + count) % count : rng.nextInt(count);
}

class PuzzlePage extends StatefulWidget {
  const PuzzlePage(this.def, {super.key});
  final PuzzleDef def;
  @override
  State<PuzzlePage> createState() => _PuzzlePageState();
}

class _PuzzlePageState extends State<PuzzlePage> {
  PuzzleDef get def => widget.def;
  late String level = def.levels.firstOrNull?.$1 ?? '';
  late bool daily = def.daily;
  int turn = 0;
  PuzzleRun? run;
  (int, bool, String, String, int)? ended;
  final bool match = Mp.instance.playing;
  String get _id => level.isEmpty ? def.id : '${def.id}.$level';

  void _new() {
    final s = AppScope.of(context), d = Dailies(MiniStats(s.data)), g = miniDef(def.id), id = _id, day = dayNumber();
    final today = daily && !match;
    ended = null;
    turn++;
    run = PuzzleRun(
      key: '$id $turn',
      level: level,
      daily: today,
      day: day,
      match: match,
      rng: match ? mpRng() : today ? math.Random(daySeed(id, day)) : math.Random(),
      color: g.tint,
      saved: today ? d.open(id) : null,
      onKeep: (m) => Dailies(MiniStats(s.data)).keep(id, m),
      onFinish: (score, won, share, answer) => _finish(today, id, score, won, share, answer),
    );
  }

  Future<void> _finish(bool today, String id, int score, bool won, String share, String answer) async {
    final title = miniDef(def.id).title;
    await Future<void>.delayed(Duration(milliseconds: match ? 300 : 1100));
    if (!mounted) return;
    if (match || !today) {
      await showRunResult(context, game: def.id, title: title, score: match ? score : (score / 4).round(), right: won ? 1 : 0, total: 1, unit: answer.isEmpty ? 'points' : 'points. $answer', again: () => setState(_new));
      return;
    }
    final paid = Dailies(MiniStats(AppScope.of(context).data)).finish(id, title, score: score, won: won);
    PackSfx.instance.play(won ? 'win-big' : 'win-fail', 0.55);
    if (won) HapticFeedback.mediumImpact();
    setState(() => ended = (score, won, share, answer, paid));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (run == null) _new();
  }

  void _how() => showDialog<void>(
        context: context,
        builder: (c) => Dialog(
          backgroundColor: VColors.panel,
          shape: cutShape(cut: 16, side: BorderSide(color: run!.color)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('How to play', style: VText.d(28, weight: FontWeight.w900)),
                const SizedBox(height: 12),
                for (final h in def.how)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(width: 7, height: 7, margin: const EdgeInsets.only(top: 7, right: 11), transform: Matrix4.skewX(-0.35), color: run!.color),
                      Expanded(child: Text(h, style: VText.b(15))),
                    ]),
                  ),
                const SizedBox(height: 6),
                SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Got it'))),
              ]),
            ),
          ),
        ),
      );

  Widget _result(AppScope s) {
    final d = Dailies(MiniStats(s.data)), id = _id, c = run!.color;
    final (score, won, share, answer, paid) = ended ?? (d.score(id), d.won(id), '', '', 0);
    final left = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day + 1).difference(DateTime.now());
    Widget stat(String v, String k) => Expanded(child: Column(children: [Text(v, style: VText.d(27, weight: FontWeight.w900)), Text(k, textAlign: TextAlign.center, style: VText.b(12.5, color: VColors.muted))]));
    final played = d.played(id);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.92, end: 1),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutBack,
          builder: (context, v, child) => Transform.scale(scale: v, child: child),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 460),
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
            decoration: ShapeDecoration(
              shape: cutShape(cut: 18, side: BorderSide(color: won ? c : VColors.lineHi, width: 1.5)),
              gradient: RadialGradient(center: const Alignment(0, -0.8), radius: 1.3, colors: [Color.alphaBlend(c.withValues(alpha: 0.24), VColors.panel), VColors.panel]),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(won ? 'Solved' : 'Not today', style: VText.d(40, weight: FontWeight.w900, color: won ? c : VColors.white)),
              if (answer.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(answer, textAlign: TextAlign.center, style: VText.b(16, color: VColors.white70))),
              if (share.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: ShareGrid(share)),
              const SizedBox(height: 18),
              Row(children: [stat('$score', 'points'), stat('${d.streak(id)}', 'day streak'), stat('${d.best(id)}', 'best streak'), stat(played == 0 ? '0%' : '${(d.wins(id) * 100 / played).round()}%', 'solved')]),
              if (paid > 0) ...[
                const SizedBox(height: 16),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [const WishCoin(size: 24), Text('  +${fmt(paid)}', style: VText.d(25, color: VColors.gold, weight: FontWeight.w900))]),
              ],
              const SizedBox(height: 16),
              Text('The next one comes in ${left.inHours} h ${left.inMinutes % 60} min', style: VText.b(13.5, color: VColors.muted)),
              const SizedBox(height: 14),
              Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
                if (share.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: 'VALOWISH ${miniDef(def.id).title}, day ${dayNumber()}\n$share'));
                      toast(context, 'Copied, paste it anywhere');
                    },
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Copy my result'),
                  ),
                if (def.endless)
                  FilledButton.icon(
                    onPressed: () => setState(() {
                      daily = false;
                      _new();
                    }),
                    icon: const Icon(Icons.all_inclusive, size: 18),
                    label: const Text('Keep playing'),
                  ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final g = miniDef(def.id), r = run!, d = Dailies(MiniStats(s.data));
        final over = !match && daily && (ended != null || (d.done(_id) && !r.over));
        final busy = r.started && !r.over && !r.daily;
        void change(VoidCallback f) async {
          if (busy && !await confirmLeaveRun(context)) return;
          if (!mounted) return;
          sfxPlay('card_flip', volume: 0.35);
          setState(() {
            f();
            _new();
          });
        }

        return PopScope(
          canPop: !busy,
          onPopInvokedWithResult: (did, _) async {
            if (did || !await confirmLeaveRun(context) || !context.mounted) return;
            setState(() => r.over = true);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) Navigator.pop(context);
            });
          },
          child: Scaffold(
            resizeToAvoidBottomInset: true,
            appBar: AppBar(
              titleSpacing: 0,
              title: Text(g.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (d.streak(_id) > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Row(children: [const Icon(Icons.local_fire_department, size: 20, color: VColors.red), Text(' ${d.streak(_id)}', style: VText.d(20, weight: FontWeight.w900))]),
                  ),
                IconButton(tooltip: 'How to play', onPressed: _how, icon: const Icon(Icons.help_outline)),
                const SizedBox(width: 6),
              ],
            ),
            body: DecoratedBox(
              decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.9), radius: 1.2, colors: [Color.alphaBlend(g.tint.withValues(alpha: 0.17), VColors.bg), VColors.bg])),
              child: Column(children: [
                if (!match && (def.daily && def.endless || def.levels.length > 1))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                    child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                      if (def.daily && def.endless) ...[
                        PremiumChip(label: const Text('Today'), avatar: Icon(d.done(_id) ? Icons.check_circle : Icons.today, size: 17), selected: daily, selectedColor: g.tint, onSelected: (_) => daily ? null : change(() => daily = true)),
                        PremiumChip(label: const Text('Endless'), avatar: const Icon(Icons.all_inclusive, size: 17), selected: !daily, selectedColor: g.tint, onSelected: (_) => daily ? change(() => daily = false) : null),
                      ],
                      if (def.levels.length > 1) ...[
                        const SizedBox(width: 6),
                        for (final l in def.levels) PremiumChip(label: Text(l.$2), selected: level == l.$1, selectedColor: VColors.gold, onSelected: (_) => level == l.$1 ? null : change(() => level = l.$1)),
                      ],
                    ]),
                  ),
                Expanded(child: over ? _result(s) : SafeArea(top: false, child: KeyedSubtree(key: ValueKey(r.key), child: def.build(r)))),
              ]),
            ),
          ),
        );
      });
}

// ---------------------------------------------------------------- shared parts

/// Waits for a puzzle's file, and says so when it can't be reached.
class PuzzleLoad<T extends Object> extends StatefulWidget {
  const PuzzleLoad({super.key, required this.load, required this.builder});
  final Future<T?> Function() load;
  final Widget Function(T x) builder;
  @override
  State<PuzzleLoad<T>> createState() => _PuzzleLoadState<T>();
}

class _PuzzleLoadState<T extends Object> extends State<PuzzleLoad<T>> {
  T? got;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    if (failed) setState(() => failed = false);
    final x = await widget.load();
    if (mounted) setState(() => x == null ? failed = true : got = x);
  }

  @override
  Widget build(BuildContext context) => got != null
      ? widget.builder(got as T)
      : Center(
          child: failed
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.cloud_off, size: 42, color: VColors.muted),
                  const SizedBox(height: 12),
                  Text('The puzzles can\'t be reached right now.', style: VText.b(15)),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _ask, child: const Text('Try again')),
                ])
              : const CircularProgressIndicator(strokeWidth: 3),
        );
}

/// A keyboard on the screen that follows the real one too. [marks]: the colour
/// of a used letter. 'enter' and 'back' are its two other keys.
class LetterKeys extends StatelessWidget {
  const LetterKeys({super.key, required this.onKey, this.marks = const {}, this.enter = 'Enter', this.color = VColors.red});
  final ValueChanged<String> onKey;
  final Map<String, Color> marks;
  final String enter;
  final Color color;

  static const _rows = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'];

  @override
  Widget build(BuildContext context) => TypeKeys(
        onKey: onKey,
        child: LayoutBuilder(builder: (context, box) {
          final w = math.min(box.maxWidth - 8, 620.0), kw = (w - 9 * 5) / 10, kh = MediaQuery.sizeOf(context).height < 700 ? 44.0 : 54.0;
          Widget key(String k, {double? width, Widget? child}) {
            final m = marks[k];
            return SizedBox(
              width: width ?? kw,
              height: kh,
              child: Material(
                color: m ?? (k.length > 1 ? VColors.raised : VColors.lineHi),
                shape: cutShape(cut: 6),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onKey(k);
                  },
                  child: Center(child: child ?? Text(k.toUpperCase(), style: VText.d(22, weight: FontWeight.w800, color: m == null ? VColors.text : Colors.white))),
                ),
              ),
            );
          }

          return Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (i, r) in _rows.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (i == 2) ...[key('enter', width: kw * 1.5 + 2, child: FittedBox(child: Padding(padding: const EdgeInsets.all(4), child: Text(enter, style: VText.d(17, weight: FontWeight.w800, color: color))))), const SizedBox(width: 5)],
                  for (final (k, c) in r.split('').indexed) ...[if (k > 0) const SizedBox(width: 5), key(c)],
                  if (i == 2) ...[const SizedBox(width: 5), key('back', width: kw * 1.5 + 2, child: const Icon(Icons.backspace_outlined, size: 21, color: VColors.text))],
                ]),
              ),
          ]);
        }),
      );
}

/// Letters typed on a real keyboard.
class TypeKeys extends StatefulWidget {
  const TypeKeys({super.key, required this.onKey, required this.child});
  final ValueChanged<String> onKey;
  final Widget child;
  @override
  State<TypeKeys> createState() => _TypeKeysState();
}

class _TypeKeysState extends State<TypeKeys> {
  bool _key(KeyEvent e) {
    if (e is KeyUpEvent || !mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    final k = HardwareKeyboard.instance;
    if (k.isControlPressed || k.isMetaPressed || k.isAltPressed) return false;
    final l = e.logicalKey;
    final c = l == LogicalKeyboardKey.enter || l == LogicalKeyboardKey.numpadEnter
        ? 'enter'
        : l == LogicalKeyboardKey.backspace
            ? 'back'
            : (e.character ?? '').toLowerCase();
    if (c != 'enter' && c != 'back' && !RegExp(r'^[a-z]$').hasMatch(c)) return false;
    widget.onKey(c);
    return true;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The squares of a result, drawn.
class ShareGrid extends StatelessWidget {
  const ShareGrid(this.text, {super.key});
  final String text;
  static const _c = {0x1F7E9: Color(0xFF3FA868), 0x1F7E8: Color(0xFFD9A12E), 0x1F7E6: Color(0xFF3D8BFF), 0x1F7EA: Color(0xFF9B6BFF), 0x1F7E5: Color(0xFFE0483E), 0x1F7E7: Color(0xFFFF8A3D), 0x2B1B: Color(0xFF323B47), 0x2B1C: Color(0xFFE8E3DA)};
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        for (final l in text.split('\n'))
          l.runes.isNotEmpty && l.runes.every((r) => _c.containsKey(r) || r == 0xFE0F)
              ? Row(mainAxisSize: MainAxisSize.min, children: [for (final r in l.runes) if (_c[r] case final c?) Container(width: 19, height: 19, margin: const EdgeInsets.all(1.5), decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)))])
              : Text(l, textAlign: TextAlign.center, style: VText.b(16, weight: FontWeight.w700)),
      ]);
}

/// A short message over a puzzle that goes away by itself.
class PuzzleNote extends StatelessWidget {
  const PuzzleNote(this.text, {super.key, this.color = VColors.white});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 28,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Text(text, key: ValueKey(text), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15.5, weight: FontWeight.w700, color: color)),
        ),
      );
}
