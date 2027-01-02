// VALOWISH 46.0: the crossword in three sizes, sudoku, dominoes with conditions
// and tile match.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/multiplayer.dart' show mpLive;
import '../games/logic.dart';
import 'pack_rip.dart' show sfxPlay;
import 'puzzle_page.dart';
import 'theme.dart';

String clockText(int sec) => '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}';

/// The time a puzzle takes, kept with the puzzle of the day.
mixin PuzzleClock<T extends StatefulWidget> on State<T> {
  PuzzleRun get clockRun;
  late int seconds = (clockRun.saved?['s'] as num?)?.toInt() ?? 0;
  Timer? _clock;
  void saveClock() {}
  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || clockRun.over || ModalRoute.of(context)?.isCurrent == false) return;
      setState(() => seconds++);
      if (seconds % 15 == 0 && clockRun.started) saveClock();
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  /// 100 when it's as fast as [good] seconds, down to 40.
  int byTime(int good) => (100 - math.max(0, seconds - good) * 60 / (good * 4)).round().clamp(40, 100);
}

// ---------------------------------------------------------------- crossword

class Crossword extends StatefulWidget {
  const Crossword(this.run, this.data, {super.key});
  final PuzzleRun run;
  final Map data;
  @override
  State<Crossword> createState() => _CrosswordState();
}

class _CrosswordState extends State<Crossword> with PuzzleClock {
  PuzzleRun get run => widget.run;
  @override
  PuzzleRun get clockRun => run;
  late final List puzzle = () {
    final l = widget.data[run.level] as List;
    return l[run.pick(l.length)] as List;
  }();
  late final String cells = '${puzzle[0]}';
  late final int n = math.sqrt(cells.length).round();
  late final List<String> typed = () {
    final s = '${run.saved?['t'] ?? ''}';
    return s.length == cells.length ? s.split('') : List.filled(cells.length, ' ');
  }();
  late final Set<int> shown = {for (final x in (run.saved?['r'] as List? ?? const [])) (x as num).toInt()};
  final Set<int> wrong = {};
  late int at = cells.indexOf(RegExp('[a-z]'));
  bool down = false;

  bool _black(int i) => cells[i] == '#';
  bool _open(int r, int c) => r >= 0 && c >= 0 && r < n && c < n && !_black(r * n + c);

  /// Each word: (number, down, its cells, clue).
  late final List<(int, bool, List<int>, String)> words = () {
    final out = <(int, bool, List<int>, String)>[];
    var k = 0, a = 0, d = 0;
    for (var i = 0; i < cells.length; i++) {
      if (_black(i)) continue;
      final r = i ~/ n, c = i % n;
      List<int> go(int dr, int dc) {
        final l = <int>[];
        for (var y = r, x = c; _open(y, x); y += dr, x += dc) {
          l.add(y * n + x);
        }
        return l;
      }

      final ac = !_open(r, c - 1) ? go(0, 1) : const <int>[], dn = !_open(r - 1, c) ? go(1, 0) : const <int>[];
      if (ac.length < 3 && dn.length < 3) continue;
      k++;
      if (ac.length >= 3) out.add((k, false, ac, '${(puzzle[1] as List)[a++]}'));
      if (dn.length >= 3) out.add((k, true, dn, '${(puzzle[2] as List)[d++]}'));
    }
    return out;
  }();
  late final Map<int, int> numbers = {for (final w in words) w.$3.first: w.$1};

  (int, bool, List<int>, String) get _now =>
      words.where((w) => w.$2 == down && w.$3.contains(at)).firstOrNull ?? words.firstWhere((w) => w.$3.contains(at), orElse: () => words.first);

  @override
  void saveClock() => run.keep({'t': typed.join(), 's': seconds, 'r': [...shown]});

  void _tap(int i) {
    if (_black(i)) return;
    setState(() {
      if (i == at) down = !down;
      at = i;
      if (!words.any((w) => w.$2 == down && w.$3.contains(at))) down = !down;
    });
  }

  void _word(int step) {
    final l = [...words.where((w) => !w.$2), ...words.where((w) => w.$2)], i = l.indexWhere((w) => w.$1 == _now.$1 && w.$2 == _now.$2);
    final w = l[(i + step) % l.length];
    setState(() {
      down = w.$2;
      at = w.$3.firstWhere((c) => typed[c] == ' ', orElse: () => w.$3.first);
    });
  }

  void _key(String k) {
    if (run.over) return;
    final w = _now.$3, p = w.indexOf(at);
    if (k == 'enter') return _word(1);
    setState(() {
      wrong.clear();
      if (k == 'back') {
        if (typed[at] == ' ' && p > 0) at = w[p - 1];
        if (!shown.contains(at)) typed[at] = ' ';
      } else {
        if (!shown.contains(at)) typed[at] = k;
        if (p < w.length - 1) at = w[p + 1];
      }
    });
    _after();
    if (!run.over && k != 'back' && p == w.length - 1 && w.every((c) => typed[c] != ' ')) _word(1);
  }

  void _after() {
    saveClock();
    final right = Iterable<int>.generate(cells.length).where((i) => !_black(i) && typed[i] == cells[i]).length, all = cells.replaceAll('#', '').length;
    mpLive('cross', right * 60 ~/ all);
    if (right == all) {
      sfxPlay('hit_3');
      final pts = (byTime(switch (run.level) { 'mini' => 60, 'midi' => 240, _ => 600 }) - shown.length * 3).clamp(25, 100);
      run.finish(score: pts, won: true, answer: 'In ${clockText(seconds)}${shown.isEmpty ? '' : ', ${shown.length} letters shown'}', share: '✏️ ${clockText(seconds)}${shown.isEmpty ? '' : ' 💡${shown.length}'}');
    } else if (!typed.asMap().entries.any((e) => e.value == ' ' && !_black(e.key))) {
      setState(() => wrong.addAll([for (var i = 0; i < cells.length; i++) if (!_black(i) && typed[i] != cells[i]) i]));
    }
  }

  void _show(Iterable<int> l) {
    setState(() {
      for (final i in l) {
        if (typed[i] != cells[i]) {
          typed[i] = cells[i];
          shown.add(i);
        }
      }
      wrong.clear();
    });
    _after();
  }

  Widget _clue((int, bool, List<int>, String) w) {
    final on = w.$1 == _now.$1 && w.$2 == _now.$2, full = w.$3.every((c) => typed[c] != ' ');
    return InkWell(
      onTap: () => setState(() {
        down = w.$2;
        at = w.$3.firstWhere((c) => typed[c] == ' ', orElse: () => w.$3.first);
      }),
      child: Container(
        color: on ? run.color.withValues(alpha: 0.28) : null,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 30, child: Text('${w.$1}', style: VText.b(14.5, weight: FontWeight.w800, color: full ? VColors.muted : VColors.white))),
          Expanded(child: Text(w.$4, style: VText.b(14.5, height: 1.3, color: full ? VColors.muted : VColors.text))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = _now;
    final tools = Row(children: [
      const Icon(Icons.timer_outlined, size: 18, color: VColors.muted),
      Text(' ${clockText(seconds)}', style: VText.d(21, weight: FontWeight.w800)),
      const Spacer(),
      PopupMenuButton<String>(
        tooltip: 'Help with the answers',
        enabled: !run.over,
        onSelected: (k) => switch (k) {
          'check' => setState(() => wrong.addAll([for (var i = 0; i < cells.length; i++) if (!_black(i) && typed[i] != ' ' && typed[i] != cells[i]) i])),
          'letter' => _show([at]),
          _ => _show(w.$3),
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'check', child: Text('Mark the wrong letters')),
          PopupMenuItem(value: 'letter', child: Text('Show this letter')),
          PopupMenuItem(value: 'word', child: Text('Show this word')),
        ],
        child: Padding(padding: const EdgeInsets.all(8), child: Row(children: [const Icon(Icons.lightbulb_outline, size: 19), Text(' Help', style: VText.b(14.5, weight: FontWeight.w700))])),
      ),
    ]);
    final grid = LayoutBuilder(builder: (context, box) {
      final s = (math.min(box.maxWidth, box.maxHeight) / n).floorToDouble(), on = w.$3.toSet();
      return Center(
        child: Container(
          color: VColors.line,
          width: s * n + 2,
          height: s * n + 2,
          padding: const EdgeInsets.all(1),
          child: Stack(children: [
            for (var i = 0; i < cells.length; i++)
              if (!_black(i))
                Positioned(
                  left: i % n * s,
                  top: i ~/ n * s,
                  width: s,
                  height: s,
                  child: GestureDetector(
                    onTap: () => _tap(i),
                    child: Container(
                      margin: const EdgeInsets.all(0.7),
                      color: i == at ? run.color : on.contains(i) ? Color.alphaBlend(run.color.withValues(alpha: 0.3), VColors.raised) : VColors.raised,
                      child: Stack(children: [
                        if (numbers[i] case final k?) Positioned(left: 2.5, top: 0, child: Text('$k', style: VText.b(math.max(9, s * 0.24), height: 1.2, color: i == at ? Colors.white : VColors.white60))),
                        Center(
                          child: Padding(
                            padding: EdgeInsets.only(top: s * 0.12),
                            child: Text(typed[i].toUpperCase(), style: VText.d(s * 0.62, weight: FontWeight.w800, color: wrong.contains(i) ? const VColor(0xFFFF7B84) : shown.contains(i) ? VColors.amber : i == at ? Colors.white : VColors.text)),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
          ]),
        ),
      );
    });
    final bar = Container(
      height: 58,
      decoration: ShapeDecoration(color: run.color.withValues(alpha: 0.22), shape: cutShape(cut: 8, side: BorderSide(color: run.color))),
      child: Row(children: [
        IconButton(tooltip: 'The clue before', onPressed: () => _word(-1), icon: const Icon(Icons.chevron_left)),
        Expanded(child: GestureDetector(onTap: () => _tap(at), child: Text('${w.$1} ${w.$2 ? 'down' : 'across'}: ${w.$4}', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w600, height: 1.25)))),
        IconButton(tooltip: 'The next clue', onPressed: () => _word(1), icon: const Icon(Icons.chevron_right)),
      ]),
    );
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth >= 860) {
        Widget list(String t, bool d) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(t, style: VText.d(23, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              Expanded(child: ListView(children: [for (final x in words.where((x) => x.$2 == d)) _clue(x)])),
            ]);
        return TypeKeys(
          onKey: _key,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1240),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 18),
                child: Row(children: [
                  Expanded(flex: 6, child: Column(children: [tools, bar, const SizedBox(height: 12), Expanded(child: grid)])),
                  const SizedBox(width: 24),
                  Expanded(flex: 3, child: list('Across', false)),
                  const SizedBox(width: 12),
                  Expanded(flex: 3, child: list('Down', true)),
                ]),
              ),
            ),
          ),
        );
      }
      return Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: tools),
        Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: grid)),
        Padding(padding: const EdgeInsets.fromLTRB(8, 8, 8, 4), child: bar),
        Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 8), child: LetterKeys(onKey: _key, enter: 'Next', color: run.color)),
      ]);
    });
  }
}

// ---------------------------------------------------------------- sudoku

class SudokuGame extends StatefulWidget {
  const SudokuGame(this.run, {super.key});
  final PuzzleRun run;
  @override
  State<SudokuGame> createState() => _SudokuGameState();
}

class _SudokuGameState extends State<SudokuGame> with PuzzleClock {
  PuzzleRun get run => widget.run;
  @override
  PuzzleRun get clockRun => run;
  late final (List<int>, List<int>) made = makeSudoku(run.rng, switch (run.level) { 'easy' => 40, 'hard' => 26, _ => 32 });
  late final List<int> now = () {
    final s = '${run.saved?['t'] ?? ''}';
    return s.length == 81 ? [for (final c in s.split('')) int.parse(c)] : [...made.$1];
  }();
  final Map<int, Set<int>> notes = {};
  late int misses = (run.saved?['m'] as num?)?.toInt() ?? 0, hints = (run.saved?['h'] as num?)?.toInt() ?? 0;
  int? at;
  bool pencil = false;
  final List<(int, int)> back = [];

  @override
  void saveClock() => run.keep({'t': now.join(), 's': seconds, 'm': misses, 'h': hints});

  void _put(int v) {
    final i = at;
    if (i == null || run.over || made.$1[i] != 0) return;
    if (pencil && v > 0) {
      if (now[i] == 0) setState(() => (notes[i] ??= {}).contains(v) ? notes[i]!.remove(v) : notes[i]!.add(v));
      return;
    }
    if (now[i] == v) v = 0;
    setState(() {
      back.add((i, now[i]));
      now[i] = v;
      if (v != 0) {
        notes.remove(i);
        if (v == made.$2[i]) {
          sfxPlay('card_flip', volume: 0.35);
          // The notes around it that can't be true any more.
          for (var j = 0; j < 81; j++) {
            if (j ~/ 9 == i ~/ 9 || j % 9 == i % 9 || (j ~/ 27 == i ~/ 27 && j % 9 ~/ 3 == i % 9 ~/ 3)) notes[j]?.remove(v);
          }
        } else {
          misses++;
          HapticFeedback.mediumImpact();
        }
      }
    });
    _after();
  }

  void _after() {
    saveClock();
    final right = Iterable<int>.generate(81).where((i) => now[i] == made.$2[i]).length, given = made.$1.where((x) => x != 0).length;
    mpLive('sudoku', (right - given) * 50 ~/ (81 - given));
    if (right < 81) return;
    sfxPlay('hit_3');
    final pts = (byTime(switch (run.level) { 'easy' => 240, 'hard' => 720, _ => 420 }) - misses * 3 - hints * 6).clamp(25, 100);
    run.finish(score: pts, won: true, answer: 'In ${clockText(seconds)}, $misses ${misses == 1 ? 'mistake' : 'mistakes'}', share: '🔢 ${clockText(seconds)}  ❌ $misses${hints > 0 ? '  💡 $hints' : ''}');
  }

  void _hint() {
    final l = [for (var i = 0; i < 81; i++) if (now[i] != made.$2[i]) i];
    if (l.isEmpty || run.over) return;
    final i = at != null && l.contains(at) ? at! : l[math.Random().nextInt(l.length)];
    setState(() {
      at = i;
      now[i] = made.$2[i];
      notes.remove(i);
      hints++;
    });
    _after();
  }

  @override
  Widget build(BuildContext context) {
    final a = at, v = a == null ? 0 : now[a];
    final grid = LayoutBuilder(builder: (context, box) {
      final s = math.min(box.maxWidth, box.maxHeight) / 9;
      return Center(
        child: SizedBox(
          width: s * 9,
          height: s * 9,
          child: CustomPaint(
            foregroundPainter: _SudokuLines(),
            child: Stack(children: [
              for (var i = 0; i < 81; i++)
                Positioned(
                  left: i % 9 * s,
                  top: i ~/ 9 * s,
                  width: s,
                  height: s,
                  child: GestureDetector(
                    onTap: () => setState(() => at = i),
                    child: ColoredBox(
                      color: i == a
                          ? run.color
                          : v != 0 && now[i] == v
                              ? Color.alphaBlend(run.color.withValues(alpha: 0.5), VColors.panel)
                              : a != null && (i ~/ 9 == a ~/ 9 || i % 9 == a % 9 || (i ~/ 27 == a ~/ 27 && i % 9 ~/ 3 == a % 9 ~/ 3))
                                  ? VColors.raised
                                  : VColors.panel,
                      child: now[i] != 0
                          ? Center(child: Text('${now[i]}', style: VText.d(s * 0.66, weight: made.$1[i] != 0 ? FontWeight.w900 : FontWeight.w700, color: now[i] != made.$2[i] ? const VColor(0xFFFF7B84) : i == a ? Colors.white : made.$1[i] != 0 ? VColors.white : Color.lerp(run.color, VColors.white, 0.35)!)))
                          : notes[i] == null
                              ? null
                              : Padding(
                                  padding: EdgeInsets.all(s * 0.06),
                                  child: Column(children: [
                                    for (var r = 0; r < 3; r++)
                                      Expanded(child: Row(children: [for (var c = 1; c < 4; c++) Expanded(child: Center(child: Text(notes[i]!.contains(r * 3 + c) ? '${r * 3 + c}' : '', style: VText.b(s * 0.24, height: 1, color: VColors.white70))))])),
                                  ]),
                                ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
    });
    Widget num(int k) {
      final left = 9 - now.where((x) => x == k).length;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2.5),
          child: Material(
            color: left <= 0 ? VColors.panel : VColors.raised,
            shape: cutShape(cut: 7, side: const BorderSide(color: VColors.lineHi)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: left <= 0 ? null : () => _put(k),
              child: SizedBox(
                height: 58,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('$k', style: VText.d(28, weight: FontWeight.w900, color: left <= 0 ? VColors.dim : pencil ? VColors.white60 : VColors.white)),
                  Text(left <= 0 ? '' : '$left', style: VText.b(12, height: 1, color: VColors.muted)),
                ]),
              ),
            ),
          ),
        ),
      );
    }

    final pad = Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        const Icon(Icons.timer_outlined, size: 18, color: VColors.muted),
        Text(' ${clockText(seconds)}', style: VText.d(21, weight: FontWeight.w800)),
        const Spacer(),
        Text('$misses ${misses == 1 ? 'mistake' : 'mistakes'}', style: VText.b(14.5, color: misses > 0 ? VColors.amber : VColors.muted)),
      ]),
      const SizedBox(height: 10),
      Row(children: [for (var k = 1; k < 10; k++) num(k)]),
      const SizedBox(height: 10),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        TextButton.icon(
          onPressed: back.isEmpty || run.over
              ? null
              : () => setState(() {
                    final (i, x) = back.removeLast();
                    now[i] = x;
                    at = i;
                  }),
          icon: const Icon(Icons.undo, size: 19),
          label: const Text('Undo'),
        ),
        TextButton.icon(onPressed: () => _put(0), icon: const Icon(Icons.backspace_outlined, size: 18), label: const Text('Clear')),
        TextButton.icon(onPressed: () => setState(() => pencil = !pencil), style: TextButton.styleFrom(foregroundColor: pencil ? run.color : null), icon: Icon(pencil ? Icons.edit : Icons.edit_outlined, size: 18), label: Text(pencil ? 'Notes on' : 'Notes')),
        TextButton.icon(onPressed: _hint, icon: const Icon(Icons.lightbulb_outline, size: 18), label: const Text('Hint')),
      ]),
    ]);
    return CallbackShortcuts(
      bindings: {
        for (final (k, key) in const [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit6, LogicalKeyboardKey.digit7, LogicalKeyboardKey.digit8, LogicalKeyboardKey.digit9].indexed) SingleActivator(key): () => _put(k + 1),
        const SingleActivator(LogicalKeyboardKey.backspace): () => _put(0),
        for (final (key, d) in const [(LogicalKeyboardKey.arrowLeft, -1), (LogicalKeyboardKey.arrowRight, 1), (LogicalKeyboardKey.arrowUp, -9), (LogicalKeyboardKey.arrowDown, 9)])
          SingleActivator(key): () => setState(() => at = ((at ?? 40) + d + 81) % 81),
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(builder: (context, box) => box.maxWidth >= 860
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Padding(padding: const EdgeInsets.fromLTRB(24, 6, 24, 20), child: Row(children: [Expanded(flex: 6, child: grid), const SizedBox(width: 28), Expanded(flex: 5, child: pad)])),
                ),
              )
            : Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 12), child: Column(children: [Expanded(child: grid), const SizedBox(height: 12), pad]))),
      ),
    );
  }
}

class _SudokuLines extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 9;
    for (var i = 0; i < 10; i++) {
      final p = Paint()
        ..color = i % 3 == 0 ? VColors.white60 : VColors.line
        ..strokeWidth = i % 3 == 0 ? 2 : 1;
      canvas.drawLine(Offset(i * s, 0), Offset(i * s, size.height), p);
      canvas.drawLine(Offset(0, i * s), Offset(size.width, i * s), p);
    }
  }

  @override
  bool shouldRepaint(_SudokuLines old) => false;
}

// ---------------------------------------------------------------- domino logic

class DominoLogic extends StatefulWidget {
  const DominoLogic(this.run, {super.key});
  final PuzzleRun run;
  @override
  State<DominoLogic> createState() => _DominoLogicState();
}

class _DominoLogicState extends State<DominoLogic> with PuzzleClock {
  static const _tints = [VColor(0xFFE0577A), VColor(0xFF3D86E0), VColor(0xFF2FA568), VColor(0xFFD9A032), VColor(0xFF9B5DE5), VColor(0xFF2BB3B3), VColor(0xFFD97732), VColor(0xFF7A8CA0)];
  PuzzleRun get run => widget.run;
  @override
  PuzzleRun get clockRun => run;
  late final DominoPuzzle p = DominoPuzzle.make(run.rng, switch (run.level) { 'easy' => 5, 'hard' => 13, _ => 8 });

  /// Where each tile lies: (cell of its first half, cell of its second).
  late final Map<int, (int, int)> lies = {
    for (final e in (run.saved?['p'] as Map? ?? const {}).entries) int.parse('${e.key}'): (((e.value as List)[0] as num).toInt(), ((e.value as List)[1] as num).toInt()),
  };
  late final Map<int, int> turned = {};
  int? held;

  Map<int, int> get values => {for (final e in lies.entries) ...{e.value.$1: p.tiles[e.key].$1, e.value.$2: p.tiles[e.key].$2}};
  @override
  void saveClock() => run.keep({'p': {for (final e in lies.entries) '${e.key}': [e.value.$1, e.value.$2]}, 's': seconds});

  /// The second cell of tile [t] with its first at [c].
  int? _other(int t, int c) {
    final w = p.width, k = (turned[t] ?? 0) % 4, x = c % w + const [1, 0, -1, 0][k], y = c ~/ w + const [0, 1, 0, -1][k];
    return x < 0 || y < 0 || x >= w || y >= p.height || !p.cells.contains(y * w + x) ? null : y * w + x;
  }

  void _place(int t, int c) {
    var o = _other(t, c);
    // The other way round when that is the only way it fits.
    for (var k = 0; k < 4 && (o == null || lies.entries.any((e) => e.key != t && (e.value.$1 == o || e.value.$2 == o))); k++) {
      turned[t] = (turned[t] ?? 0) + 1;
      o = _other(t, c);
    }
    if (o == null || lies.entries.any((e) => e.key != t && [e.value.$1, e.value.$2].any((x) => x == c || x == o))) {
      HapticFeedback.lightImpact();
      setState(() {});
      return;
    }
    sfxPlay('chip', volume: 0.5);
    setState(() {
      lies[t] = (c, o!);
      held = null;
    });
    _after();
  }

  void _after() {
    saveClock();
    final v = values;
    mpLive('domino', p.areas.where((a) => a.check(v) == true).length * 50 ~/ p.areas.length);
    if (!p.solved(v)) return;
    sfxPlay('hit_3');
    run.finish(score: byTime(switch (run.level) { 'easy' => 60, 'hard' => 420, _ => 180 }), won: true, answer: 'In ${clockText(seconds)}', share: '🁫 ${clockText(seconds)}');
  }

  void _lift(int t) => setState(() {
        lies.remove(t);
        held = t;
      });

  void _turn(int t) {
    setState(() => turned[t] = (turned[t] ?? 0) + 1);
  }

  Widget _tile(int t, double s, {bool lifted = false}) {
    final (a, b) = p.tiles[t];
    final k = (turned[t] ?? 0) % 4, l = k == 0 || k == 1 ? [a, b] : [b, a];
    final kids = [for (final v in l) CustomPaint(size: Size(s, s), painter: _Pips(v))];
    return Container(
      decoration: BoxDecoration(color: const Color(0xFFF2EDE3), borderRadius: BorderRadius.circular(s * 0.16), border: Border.all(color: lifted ? run.color : const Color(0xFF3A3F47), width: lifted ? 2.5 : 1), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 5, offset: Offset(0, 2))]),
      child: k.isEven ? Row(mainAxisSize: MainAxisSize.min, children: kids) : Column(mainAxisSize: MainAxisSize.min, children: kids),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = values, areaOf = {for (final (i, a) in p.areas.indexed) for (final c in a.cells) c: i};
    final minX = p.cells.map((c) => c % p.width).reduce(math.min), maxX = p.cells.map((c) => c % p.width).reduce(math.max);
    final minY = p.cells.map((c) => c ~/ p.width).reduce(math.min), maxY = p.cells.map((c) => c ~/ p.width).reduce(math.max);
    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.timer_outlined, size: 18, color: VColors.muted), Text(' ${clockText(seconds)}', style: VText.d(21, weight: FontWeight.w800))]),
      Expanded(
        flex: 3,
        child: LayoutBuilder(builder: (context, box) {
          final s = math.min((box.maxWidth - 30) / (maxX - minX + 1), (box.maxHeight - 26) / (maxY - minY + 1)).clamp(24.0, 78.0);
          Offset at(int c) => Offset((c % p.width - minX) * s, (c ~/ p.width - minY) * s);
          return Center(
            child: SizedBox(
              width: s * (maxX - minX + 1),
              height: s * (maxY - minY + 1) + 14,
              child: Stack(clipBehavior: Clip.none, children: [
                for (final c in p.cells)
                  Positioned(
                    left: at(c).dx,
                    top: at(c).dy,
                    width: s,
                    height: s,
                    child: DragTarget<int>(
                      onAcceptWithDetails: (d) => _place(d.data, c),
                      builder: (context, l, _) {
                        final a = p.areas[areaOf[c]!], col = a.rule == DominoRule.none ? VColors.line : _tints[areaOf[c]! % _tints.length];
                        return GestureDetector(
                          onTap: () => held == null ? null : _place(held!, c),
                          child: Container(margin: const EdgeInsets.all(1), color: Color.alphaBlend(col.withValues(alpha: l.isNotEmpty ? 0.75 : 0.38), VColors.panel), child: Container(margin: EdgeInsets.all(s * 0.2), decoration: ShapeDecoration(color: VColors.black26, shape: cutShape(cut: 5)))),
                        );
                      },
                    ),
                  ),
                for (final e in lies.entries)
                  () {
                    final a = at(e.value.$1), b = at(e.value.$2);
                    return Positioned(
                      left: math.min(a.dx, b.dx) + 2,
                      top: math.min(a.dy, b.dy) + 2,
                      child: Draggable<int>(
                        data: e.key,
                        maxSimultaneousDrags: run.over ? 0 : 1,
                        feedback: Material(color: Colors.transparent, child: _tile(e.key, s - 4, lifted: true)),
                        childWhenDragging: Opacity(opacity: 0.25, child: _tile(e.key, s - 4)),
                        onDraggableCanceled: (_, __) => _lift(e.key),
                        child: GestureDetector(onTap: run.over ? null : () => _lift(e.key), child: _tile(e.key, s - 4)),
                      ),
                    );
                  }(),
                // Each area's condition hangs on its last square.
                for (final (i, a) in p.areas.indexed)
                  if (a.rule != DominoRule.none)
                    () {
                      final c = ([...a.cells]..sort()).last, ok = a.check(v);
                      return Positioned(
                        left: at(c).dx + s * 0.56,
                        top: at(c).dy + s * 0.78,
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: ShapeDecoration(color: ok == false ? VColors.red : _tints[i % _tints.length], shape: cutShape(cut: 4, side: const BorderSide(color: VColors.bg, width: 1.5))),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(a.label, style: VText.d(17, weight: FontWeight.w900, color: Colors.white)),
                              if (ok == true) const Padding(padding: EdgeInsets.only(left: 2), child: Icon(Icons.check, size: 14, color: Colors.white)),
                            ]),
                          ),
                        ),
                      );
                    }(),
              ]),
            ),
          );
        }),
      ),
      Text(held == null ? 'Drag a domino onto the board, or tap one to turn it' : 'Tap the board to lay it down, tap it again to turn it', style: VText.b(13.5, color: VColors.muted)),
      Expanded(
        flex: 2,
        child: DragTarget<int>(
          onAcceptWithDetails: (d) => setState(() => lies.remove(d.data)),
          builder: (context, _, __) => Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 12, children: [
                for (var t = 0; t < p.tiles.length; t++)
                  if (!lies.containsKey(t))
                    Draggable<int>(
                      data: t,
                      onDragStarted: () => setState(() => held = t),
                      feedback: Material(color: Colors.transparent, child: _tile(t, 46, lifted: true)),
                      childWhenDragging: Opacity(opacity: 0.2, child: _tile(t, 42)),
                      child: GestureDetector(
                        onTap: () {
                          if (held == t) {
                            _turn(t);
                          } else {
                            setState(() => held = t);
                          }
                        },
                        child: _tile(t, 42, lifted: held == t),
                      ),
                    ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// The dots of one half of a domino, or of a die.
class _Pips extends CustomPainter {
  _Pips(this.n);
  final int n;
  static const _at = {
    1: [(1, 1)],
    2: [(0, 0), (2, 2)],
    3: [(0, 0), (1, 1), (2, 2)],
    4: [(0, 0), (0, 2), (2, 0), (2, 2)],
    5: [(0, 0), (0, 2), (1, 1), (2, 0), (2, 2)],
    6: [(0, 0), (0, 1), (0, 2), (2, 0), (2, 1), (2, 2)],
  };
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    for (final (x, y) in _at[n] ?? const <(int, int)>[]) {
      canvas.drawCircle(Offset(s * (0.24 + x * 0.26), s * (0.24 + y * 0.26)), s * 0.095, Paint()..color = const Color(0xFF1A1E24));
    }
  }

  @override
  bool shouldRepaint(_Pips old) => old.n != n;
}

// ---------------------------------------------------------------- tile match

/// Every tile has three pictures on it. Each move shares a picture with the tile
/// you are on; what matches is lifted away.
class TileMatch extends StatefulWidget {
  const TileMatch(this.run, {super.key});
  final PuzzleRun run;
  @override
  State<TileMatch> createState() => _TileMatchState();
}

class _TileMatchState extends State<TileMatch> {
  static const cols = 5, rows = 6, layers = 3;
  PuzzleRun get run => widget.run;
  late final List<List<int?>> tiles = [for (final t in makeTiles(run.rng, cols * rows, layers, 7)) [...t]];
  int? at;
  int streak = 0, best = 0, breaks = 0, cleared = 0;
  Set<int> flash = {};

  bool _empty(int i) => tiles[i].every((x) => x == null);
  int get _left => tiles.fold(0, (a, t) => a + t.where((x) => x != null).length);

  void _tap(int i) {
    if (run.over || i == at || _empty(i)) return;
    run.started = true;
    final a = at;
    if (a == null || _empty(a)) {
      HapticFeedback.selectionClick();
      return setState(() => at = i);
    }
    final same = [for (var k = 0; k < layers; k++) if (tiles[a][k] != null && tiles[a][k] == tiles[i][k]) k];
    setState(() {
      if (same.isEmpty) {
        breaks++;
        streak = 0;
        at = i;
        HapticFeedback.mediumImpact();
        sfxPlay('lose', volume: 0.3);
      } else {
        for (final k in same) {
          tiles[a][k] = null;
          tiles[i][k] = null;
          cleared += 2;
        }
        streak++;
        best = math.max(best, streak);
        flash = {a, i};
        at = i;
        sfxPlay('hit_${math.min(3, 1 + streak ~/ 5)}', volume: 0.5);
      }
    });
    Future.delayed(const Duration(milliseconds: 240), () => mounted ? setState(() => flash = {}) : null);
    mpLive('tiles', (cleared * 60 ~/ (cols * rows * layers) + best).clamp(0, 99));
    if (_left == 0) {
      run.finish(score: (100 - breaks * 8).clamp(30, 100), won: true, answer: breaks == 0 ? 'One perfect run of $best' : 'Longest run $best', share: '🧩 $best in a row${breaks == 0 ? ', perfect' : ''}');
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 8),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            for (final (v, k) in [('$streak', 'in a row'), ('$best', 'longest'), ('$_left', 'left')])
              Column(children: [Text(v, style: VText.d(28, weight: FontWeight.w900, color: k == 'in a row' ? run.color : VColors.white)), Text(k, style: VText.b(13, color: VColors.muted))]),
          ]),
        ),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            final s = math.min((box.maxWidth - 16) / cols, (box.maxHeight - 16) / rows).clamp(44.0, 112.0);
            return Center(
              child: SizedBox(
                width: s * cols,
                height: s * rows,
                child: Stack(children: [
                  for (var i = 0; i < tiles.length; i++)
                    Positioned(
                      left: i % cols * s,
                      top: i ~/ cols * s,
                      width: s,
                      height: s,
                      child: GestureDetector(
                        onTap: () => _tap(i),
                        child: AnimatedScale(
                          scale: flash.contains(i) ? 1.07 : 1,
                          duration: const Duration(milliseconds: 120),
                          child: Container(
                            margin: const EdgeInsets.all(3),
                            decoration: ShapeDecoration(color: _empty(i) ? VColors.panel2 : VColors.raised, shape: cutShape(cut: 10, side: BorderSide(color: i == at ? VColors.white : VColors.line, width: i == at ? 3 : 1))),
                            child: CustomPaint(painter: _TileArt([...tiles[i]], run.color)),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            );
          }),
        ),
        Padding(padding: const EdgeInsets.all(12), child: Text(at == null ? 'Start on any tile' : _empty(at!) ? 'This one is clear: go on from any tile' : 'Tap a tile that shares a picture', style: VText.b(14.5, color: VColors.muted))),
      ]);
}

class _TileArt extends CustomPainter {
  _TileArt(this.l, this.color);
  final List<int?> l;
  final Color color;
  static const _c = [VColor(0xFFE0577A), VColor(0xFF3D86E0), VColor(0xFF2FA568), VColor(0xFFE0A52E), VColor(0xFF9B5DE5), VColor(0xFF2BB3B3), VColor(0xFFE07A34)];
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width, c = size.center(Offset.zero);
    // Layer 1: the frame. Layer 2: the shape. Layer 3: the middle.
    if (l[0] case final v?) {
      final p = Paint()..color = _c[v]..style = PaintingStyle.stroke..strokeWidth = s * 0.075;
      final r = Rect.fromCenter(center: c, width: s * 0.82, height: s * 0.82);
      if (v.isEven) {
        canvas.drawRect(r, p);
      } else {
        for (final (dx, dy) in const [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)]) {
          final o = Offset(r.left + r.width * dx, r.top + r.height * dy), k = s * 0.26;
          canvas.drawLine(o, o + Offset(dx == 0 ? k : -k, 0), p);
          canvas.drawLine(o, o + Offset(0, dy == 0 ? k : -k), p);
        }
      }
    }
    if (l[1] case final v?) {
      final p = Paint()..color = _c[(v + 2) % 7], k = s * 0.27;
      switch (v) {
        case 0:
          canvas.drawCircle(c, k, p);
        case 1:
          canvas.drawRect(Rect.fromCircle(center: c, radius: k * 0.9), p);
        case 2:
          canvas.drawPath(Path()..addPolygon([c + Offset(0, -k), c + Offset(k, 0), c + Offset(0, k), c + Offset(-k, 0)], true), p);
        case 3:
          canvas.drawPath(Path()..addPolygon([c + Offset(0, -k), c + Offset(k, k * 0.8), c + Offset(-k, k * 0.8)], true), p);
        case 4:
          canvas.drawPath(Path()..addPolygon([for (var i = 0; i < 10; i++) c + Offset.fromDirection(i * math.pi / 5 - math.pi / 2, i.isEven ? k * 1.15 : k * 0.55)], true), p);
        case 5:
          canvas.drawPath(Path()..addPolygon([for (var i = 0; i < 6; i++) c + Offset.fromDirection(i * math.pi / 3, k)], true), p);
        default:
          canvas.drawRect(Rect.fromCenter(center: c, width: k * 2, height: k * 0.7), p);
          canvas.drawRect(Rect.fromCenter(center: c, width: k * 0.7, height: k * 2), p);
      }
    }
    if (l[2] case final v?) {
      canvas.drawCircle(c, s * 0.135, Paint()..color = const Color(0xFF0E131A));
      canvas.drawCircle(c, s * 0.1, Paint()..color = _c[(v + 4) % 7]);
      if (v.isOdd) canvas.drawCircle(c, s * 0.042, Paint()..color = const Color(0xFF0E131A));
    }
  }

  @override
  bool shouldRepaint(_TileArt old) => old.l.join() != l.join();
}
