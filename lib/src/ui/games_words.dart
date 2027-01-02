// VALOWISH 46.0: word games: a five-letter word, a word found by its meaning,
// four groups of four, a themed letter board, seven letters and a square of
// letters. All everyday English, with a puzzle for each day.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/multiplayer.dart' show mpLive;
import '../games/game_files.dart';
import 'pack_rip.dart' show sfxPlay;
import 'puzzle_page.dart';
import 'theme.dart';

const _right = VColor(0xFF2FA568), _near = VColor(0xFFD9A032), _no = VColor(0xFF2A333D);

// ---------------------------------------------------------------- five letters

/// 2: right place, 1: in the word, 0: not.
List<int> markFive(String guess, String secret) {
  final out = List.filled(guess.length, 0), left = <String, int>{};
  for (var i = 0; i < guess.length; i++) {
    if (guess[i] == secret[i]) {
      out[i] = 2;
    } else {
      left[secret[i]] = (left[secret[i]] ?? 0) + 1;
    }
  }
  for (var i = 0; i < guess.length; i++) {
    if (out[i] == 0 && (left[guess[i]] ?? 0) > 0) {
      out[i] = 1;
      left[guess[i]] = left[guess[i]]! - 1;
    }
  }
  return out;
}

class FiveLetters extends StatefulWidget {
  const FiveLetters(this.run, this.words, {super.key});
  final PuzzleRun run;
  final FiveWords words;
  @override
  State<FiveLetters> createState() => _FiveLettersState();
}

class _FiveLettersState extends State<FiveLetters> with SingleTickerProviderStateMixin {
  static const tries = 6;
  PuzzleRun get run => widget.run;
  late final String secret = widget.words.answers[run.pick(widget.words.answers.length)];
  late final List<String> guesses = [for (final g in (run.saved?['g'] as List? ?? const [])) '$g'];
  String typed = '', note = '';
  late final AnimationController shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));

  @override
  void dispose() {
    shake.dispose();
    super.dispose();
  }

  void _say(String t) {
    setState(() => note = t);
    shake.forward(from: 0);
    HapticFeedback.lightImpact();
  }

  void _key(String k) {
    if (run.over) return;
    if (k == 'back') {
      if (typed.isNotEmpty) setState(() => typed = typed.substring(0, typed.length - 1));
    } else if (k == 'enter') {
      if (typed.length < 5) return _say('Five letters, please');
      if (!widget.words.allowed.contains(typed)) return _say('That isn\'t in the word list');
      if (guesses.contains(typed)) return _say('You tried that one');
      _guess(typed);
    } else if (typed.length < 5) {
      setState(() {
        typed += k;
        note = '';
      });
    }
  }

  void _guess(String w) {
    sfxPlay('card_flip', volume: 0.5);
    setState(() {
      guesses.add(w);
      typed = '';
      note = '';
    });
    run.keep({'g': guesses});
    final won = w == secret;
    final best = guesses.map((g) => markFive(g, secret).fold(0, (a, b) => a + b)).reduce(math.max);
    mpLive('five', won ? 110 - guesses.length * 10 : best);
    if (!won && guesses.length < tries) return;
    final m = guesses.map((g) => markFive(g, secret).map((x) => x == 2 ? '🟩' : x == 1 ? '🟨' : '⬛').join()).join('\n');
    setState(() => note = won ? const ['In one!', 'Brilliant', 'Great', 'Nice', 'Good', 'Just in time'][guesses.length - 1] : 'The word was ${secret.toUpperCase()}');
    run.finish(score: won ? 110 - guesses.length * 10 : best, won: won, share: m, answer: won ? '' : 'The word was ${secret.toUpperCase()}');
  }

  @override
  Widget build(BuildContext context) {
    final marks = <String, Color>{};
    for (final g in guesses) {
      for (final (i, m) in markFive(g, secret).indexed) {
        final c = m == 2 ? _right : m == 1 ? _near : _no, had = marks[g[i]];
        if (had == null || m == 2 || (m == 1 && had == _no)) marks[g[i]] = c;
      }
    }
    return Column(children: [
      const SizedBox(height: 4),
      PuzzleNote(note, color: note.startsWith('The word') ? VColors.red : VColors.white),
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          final s = math.min((box.maxWidth - 40) / 5, (box.maxHeight - 10) / tries).clamp(26.0, 74.0);
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var r = 0; r < tries; r++)
                AnimatedBuilder(
                  animation: shake,
                  builder: (context, child) => Transform.translate(offset: Offset(r == guesses.length && shake.isAnimating ? math.sin(shake.value * math.pi * 6) * 7 * (1 - shake.value) : 0, 0), child: child),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < 5; i++) _tile(r, i, s),
                  ]),
                ),
            ]),
          );
        }),
      ),
      Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 10), child: LetterKeys(onKey: _key, marks: marks, color: run.color)),
    ]);
  }

  Widget _tile(int r, int i, double s) {
    final done = r < guesses.length, ch = done ? guesses[r][i] : r == guesses.length && i < typed.length ? typed[i] : '';
    final m = done ? markFive(guesses[r], secret)[i] : -1;
    return LetterTile(ch, size: s - 6, color: m == 2 ? _right : m == 1 ? _near : m == 0 ? _no : null, flip: done ? i * 0.12 : null, on: ch.isNotEmpty);
  }
}

/// A square with a letter. [flip]: turns over to its colour after a part of a second.
class LetterTile extends StatelessWidget {
  const LetterTile(this.letter, {super.key, required this.size, this.color, this.flip, this.on = false});
  final String letter;
  final double size;
  final Color? color;
  final double? flip;
  final bool on;
  @override
  Widget build(BuildContext context) {
    Widget face(Color? c) => Container(
          width: size,
          height: size,
          margin: const EdgeInsets.all(3),
          decoration: ShapeDecoration(color: c ?? VColors.panel, shape: cutShape(cut: size * 0.14, side: BorderSide(color: c ?? (on ? VColors.muted : VColors.line), width: 1.6))),
          alignment: Alignment.center,
          child: Text(letter.toUpperCase(), style: VText.d(size * 0.62, weight: FontWeight.w900, color: c == null ? VColors.text : Colors.white)),
        );
    if (flip == null) return AnimatedScale(scale: on ? 1 : 0.96, duration: const Duration(milliseconds: 90), child: face(color));
    return TweenAnimationBuilder<double>(
      key: ValueKey('$letter $flip'),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + (flip! * 1000).round()),
      builder: (context, v, _) {
        final wait = flip! * 1000 / (380 + flip! * 1000), t = ((v - wait) / (1 - wait)).clamp(0.0, 1.0);
        return Transform(alignment: Alignment.center, transform: Matrix4.identity()..rotateX((t < 0.5 ? t : 1 - t) * math.pi), child: face(t < 0.5 ? null : color));
      },
    );
  }
}

// ---------------------------------------------------------------- by its meaning

class WarmerWords extends StatefulWidget {
  const WarmerWords(this.run, this.book, {super.key});
  final PuzzleRun run;
  final Meanings book;
  @override
  State<WarmerWords> createState() => _WarmerWordsState();
}

class _WarmerWordsState extends State<WarmerWords> {
  PuzzleRun get run => widget.run;
  Meanings get b => widget.book;
  late final int secret = b.secrets[run.pick(b.secrets.length)];
  late final List<int> rank = b.ranks(secret);
  late final List<int> said = [for (final w in (run.saved?['g'] as List? ?? const [])) if (b.find('$w') case final i?) i];
  late int hints = (run.saved?['h'] as num?)?.toInt() ?? 0;
  final field = TextEditingController(), focus = FocusNode();
  int? last;
  String note = '';

  @override
  void dispose() {
    field.dispose();
    focus.dispose();
    super.dispose();
  }

  static Color heat(int r) => r <= 100 ? _right : r <= 500 ? const VColor(0xFF8BB83A) : r <= 1500 ? _near : r <= 4000 ? const VColor(0xFFD97732) : const VColor(0xFFC23B4B);

  void _say(String t) => setState(() => note = t);

  void _guess(int i, {bool hint = false}) {
    setState(() {
      said.add(i);
      last = i;
      note = '';
      if (hint) hints++;
    });
    run.keep({'g': [for (final x in said) b.words[x]], 'h': hints});
    final best = said.map((x) => rank[x]).reduce(math.min);
    final won = i == secret, pts = won ? (104 - said.length * 2 - hints * 6).clamp(20, 100) : (18 - math.log(best) * 2).round().clamp(0, 15);
    mpLive('meaning', pts);
    if (won) {
      sfxPlay('hit_3');
      final g = said.where((x) => rank[x] <= 100).length, y = said.where((x) => rank[x] > 100 && rank[x] <= 1500).length, n = said.length - g - y;
      String bar(int k) => k == 0 ? '' : ' $k';
      run.finish(score: pts, won: true, answer: 'The word was ${b.words[secret]}, found in ${said.length} ${said.length == 1 ? 'guess' : 'guesses'}', share: '🟩${bar(g)}\n🟨${bar(y)}\n🟥${bar(n)}${hints > 0 ? '\n💡 $hints' : ''}');
    } else {
      sfxPlay('card_flip', volume: 0.4);
    }
  }

  void _send() {
    final t = field.text.trim();
    field.clear();
    focus.requestFocus();
    if (t.isEmpty || run.over) return;
    final i = b.find(t);
    if (i == null) return _say('I don\'t know "$t"');
    if (said.contains(i)) {
      setState(() => last = i);
      return _say('You tried "${b.words[i]}"');
    }
    _guess(i);
  }

  /// A word twice as close as your best one.
  void _hint() {
    if (run.over) return;
    final best = said.isEmpty ? 1200 : said.map((x) => rank[x]).reduce(math.min);
    var want = math.max(2, best ~/ 2);
    while (want > 1) {
      final i = rank.indexOf(want);
      if (i >= 0 && !said.contains(i) && i != secret) return _guess(i, hint: true);
      want--;
    }
    _say('You are as close as a hint can bring you');
  }

  void _giveUp() {
    if (run.over) return;
    final best = said.isEmpty ? b.words.length : said.map((x) => rank[x]).reduce(math.min);
    setState(() => note = 'The word was ${b.words[secret]}');
    run.finish(score: (18 - math.log(best) * 2).round().clamp(0, 15), won: false, answer: 'The word was ${b.words[secret]}');
  }

  Widget _row(int i, {bool big = false}) {
    final r = rank[i], c = heat(r), part = (1 - math.log(r) / math.log(rank.length)).clamp(0.03, 1.0);
    return Container(
      height: big ? 52 : 42,
      margin: const EdgeInsets.only(bottom: 7),
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 7, side: BorderSide(color: big ? VColors.white : VColors.line, width: big ? 1.6 : 1))),
      child: Stack(children: [
        Positioned.fill(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: part),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: v, child: ColoredBox(color: c.withValues(alpha: 0.85))),
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(children: [
              Expanded(child: Text(b.words[i], style: VText.d(big ? 25 : 21, weight: FontWeight.w800, color: VColors.white))),
              Text('$r', style: VText.d(big ? 25 : 21, weight: FontWeight.w900, color: VColors.white)),
            ]),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = [...said]..sort((a, b) => rank[a].compareTo(rank[b]));
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Column(children: [
            Row(children: [
              Text('${said.length} ${said.length == 1 ? 'guess' : 'guesses'}${hints > 0 ? ', $hints ${hints == 1 ? 'hint' : 'hints'}' : ''}', style: VText.b(14.5, color: VColors.muted)),
              const Spacer(),
              TextButton.icon(onPressed: run.over ? null : _hint, icon: const Icon(Icons.lightbulb_outline, size: 18), label: const Text('Hint')),
              TextButton(onPressed: run.over ? null : _giveUp, child: const Text('Give up')),
            ]),
            TextField(
              controller: field,
              focusNode: focus,
              autofocus: true,
              enabled: !run.over,
              autocorrect: false,
              textInputAction: TextInputAction.send,
              style: VText.d(24, weight: FontWeight.w800),
              decoration: InputDecoration(hintText: 'Type a word', suffixIcon: IconButton(tooltip: 'Guess', onPressed: _send, icon: const Icon(Icons.arrow_forward))),
              onSubmitted: (_) => _send(),
            ),
            PuzzleNote(note, color: VColors.amber),
            if (last != null) _row(last!, big: true),
            Expanded(
              child: said.isEmpty
                  ? Center(child: Text('Guess any word. The number says how close it is\nto the secret one in meaning. 1 is the word itself.', textAlign: TextAlign.center, style: VText.b(15, color: VColors.muted)))
                  : ListView(padding: const EdgeInsets.only(top: 4), children: [for (final i in l) _row(i)]),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- four groups

class FourGroups extends StatefulWidget {
  const FourGroups(this.run, this.data, {super.key});
  final PuzzleRun run;
  final Map data;
  @override
  State<FourGroups> createState() => _FourGroupsState();
}

class _FourGroupsState extends State<FourGroups> with SingleTickerProviderStateMixin {
  static const _colors = [VColor(0xFFD9A032), VColor(0xFF2FA568), VColor(0xFF3D86E0), VColor(0xFF9B5DE5)], _dots = ['🟨', '🟩', '🟦', '🟪'];
  PuzzleRun get run => widget.run;
  late final List<List<String>> groups = () {
    final l = (widget.data[run.level == 'sports' ? 'sports' : 'all'] as List);
    return [for (final g in l[run.pick(l.length)] as List) [for (final w in g as List) '$w']];
  }();
  late List<String> left = [for (final g in groups) ...g.skip(1)]..shuffle(run.rng);
  final List<int> solved = [];
  final Set<String> picked = {};
  final List<List<String>> tried = [];
  String note = '';
  late final AnimationController shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));

  int get lives => 4 - tried.where((t) => t.map(_of).toSet().length > 1).length;
  int _of(String w) => groups.indexWhere((g) => g.skip(1).contains(w));

  @override
  void initState() {
    super.initState();
    for (final t in (run.saved?['t'] as List? ?? const [])) {
      _try([for (final w in t as List) '$w'], quiet: true);
    }
  }

  @override
  void dispose() {
    shake.dispose();
    super.dispose();
  }

  void _try(List<String> w, {bool quiet = false}) {
    tried.add(w);
    final g = w.map(_of).toSet();
    if (g.length == 1) {
      solved.add(g.first);
      left = [for (final x in left) if (!w.contains(x)) x];
      picked.clear();
      note = '';
      if (!quiet) sfxPlay('hit_${math.min(3, solved.length)}');
    } else {
      final most = g.map((i) => w.where((x) => _of(x) == i).length).reduce(math.max);
      note = most == 3 ? 'One away' : 'Not a group';
      if (!quiet) {
        shake.forward(from: 0);
        HapticFeedback.lightImpact();
      }
    }
  }

  void _send() {
    if (picked.length != 4 || run.over) return;
    final w = picked.toList();
    if (tried.any((t) => t.toSet().containsAll(w))) return setState(() => note = 'You tried that already');
    setState(() => _try(w));
    run.keep({'t': tried});
    final pts = solved.length * 20 + (solved.length == 4 ? lives * 5 : 0);
    mpLive('groups', pts);
    if (solved.length == 4 || lives == 0) {
      final won = solved.length == 4;
      if (!won) {
        setState(() {
          for (var i = 0; i < 4; i++) {
            if (!solved.contains(i)) solved.add(i);
          }
          left = [];
        });
      }
      run.finish(score: pts, won: won, share: [for (final t in tried) t.map((x) => _dots[_of(x)]).join()].join('\n'));
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = math.min(box.maxWidth - 24, 640.0), h = ((box.maxHeight - 130) / 4).clamp(56.0, 92.0), tw = (w - 24) / 4;
        return Center(
          child: SizedBox(
            width: w,
            child: SingleChildScrollView(
              child: Column(children: [
                PuzzleNote(note, color: VColors.amber),
                for (final i in solved)
                  TweenAnimationBuilder<double>(
                    key: ValueKey('g$i'),
                    tween: Tween(begin: 0.8, end: 1),
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutBack,
                    builder: (context, v, c) => Transform.scale(scale: v, child: c),
                    child: Container(
                      height: h,
                      width: w,
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: ShapeDecoration(color: _colors[i], shape: cutShape(cut: 10)),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        FittedBox(child: Text(groups[i].first, style: VText.d(23, weight: FontWeight.w900, color: Colors.white))),
                        FittedBox(child: Text(groups[i].skip(1).join(', '), style: VText.b(15, color: Colors.white, weight: FontWeight.w600))),
                      ]),
                    ),
                  ),
                AnimatedBuilder(
                  animation: shake,
                  builder: (context, c) => Transform.translate(offset: Offset(shake.isAnimating ? math.sin(shake.value * math.pi * 6) * 7 * (1 - shake.value) : 0, 0), child: c),
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final x in left)
                      SizedBox(
                        width: tw,
                        height: h,
                        child: Material(
                          color: picked.contains(x) ? run.color : VColors.raised,
                          shape: cutShape(cut: 9, side: BorderSide(color: picked.contains(x) ? VColors.white : VColors.lineHi)),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                note = '';
                                if (!picked.remove(x) && picked.length < 4) picked.add(x);
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 5),
                              child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text(x.toUpperCase(), style: VText.d(22, weight: FontWeight.w900, color: picked.contains(x) && run.color.computeLuminance() > 0.45 ? Colors.black : VColors.text)))),
                            ),
                          ),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 14),
                Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('Mistakes left  ', style: VText.b(14, color: VColors.muted)),
                    for (var i = 0; i < 4; i++) Container(width: 12, height: 12, margin: const EdgeInsets.only(right: 5), transform: Matrix4.skewX(-0.3), color: i < lives ? run.color : VColors.line),
                  ]),
                  OutlinedButton(onPressed: left.isEmpty ? null : () => setState(() => left.shuffle()), child: const Text('Shuffle')),
                  OutlinedButton(onPressed: picked.isEmpty ? null : () => setState(picked.clear), child: const Text('Clear')),
                  FilledButton(onPressed: picked.length == 4 && !run.over ? _send : null, child: const Text('Submit')),
                ]),
                const SizedBox(height: 14),
              ]),
            ),
          ),
        );
      });
}

// ---------------------------------------------------------------- hidden theme

class HiddenTheme extends StatefulWidget {
  const HiddenTheme(this.run, this.data, this.book, {super.key});
  final PuzzleRun run;
  final Map data;
  final WordBook book;
  @override
  State<HiddenTheme> createState() => _HiddenThemeState();
}

class _HiddenThemeState extends State<HiddenTheme> {
  static const cols = 6, rows = 8;
  PuzzleRun get run => widget.run;
  late final List puzzle = () {
    final l = widget.data['all'] as List;
    return l[run.pick(l.length)] as List;
  }();
  late final String letters = '${puzzle[1]}';
  /// Each word and where its letters are. The first is the theme itself.
  late final List<(String, List<int>)> words = [
    for (final x in puzzle.skip(2)) ('$x'.split(' ').first, [for (final n in '$x'.split(' ').skip(1)) int.parse(n)]),
  ];
  late final Set<String> found = {for (final w in (run.saved?['f'] as List? ?? const [])) '$w'};
  late final Set<String> extra = {for (final w in (run.saved?['x'] as List? ?? const [])) '$w'};
  late int hints = (run.saved?['h'] as num?)?.toInt() ?? 0;
  String? shown;
  List<int> path = [];
  String note = '';

  int get _canHint => extra.length ~/ 3 - hints;
  String _word(List<int> p) => p.map((i) => letters[i]).join();
  bool _next(int a, int b) => a != b && (a % cols - b % cols).abs() <= 1 && (a ~/ cols - b ~/ cols).abs() <= 1;
  void _keep() => run.keep({'f': [...found], 'x': [...extra], 'h': hints});

  void _touch(int i, {bool tap = false}) {
    if (run.over) return;
    if (tap && path.isNotEmpty && path.last == i) return _send();
    setState(() {
      note = '';
      if (path.length > 1 && path[path.length - 2] == i) {
        path.removeLast();
      } else if (path.contains(i)) {
        if (tap) path = path.sublist(0, path.indexOf(i) + 1);
      } else if (path.isEmpty || _next(path.last, i)) {
        path.add(i);
      } else if (tap) {
        path = [i];
      }
    });
  }

  void _send() {
    final p = path, w = _word(p);
    setState(() => path = []);
    if (w.length < 4) return setState(() => note = w.length > 1 ? 'Four letters or more' : '');
    final hit = words.where((x) => !found.contains(x.$1) && x.$2.length == p.length && (x.$1 == w || x.$1 == w.split('').reversed.join()) && x.$2.toSet().containsAll(p)).firstOrNull;
    if (hit != null) {
      sfxPlay(hit == words.first ? 'hit_3' : 'hit_1');
      setState(() {
        found.add(hit.$1);
        if (shown == hit.$1) shown = null;
        note = hit == words.first ? 'That\'s the theme!' : '';
      });
      _keep();
      mpLive('theme', found.length * 10);
      if (found.length == words.length) {
        run.finish(score: (100 - hints * 10).clamp(30, 100), won: true, answer: 'The theme was ${words.first.$1.toUpperCase()}', share: [for (final f in found) f == words.first.$1 ? '🟡' : '🔵', ...List.filled(hints, '💡')].join());
      }
      return;
    }
    if (found.contains(w) || extra.contains(w)) return setState(() => note = 'Already found');
    if (!widget.book.has(w)) return setState(() => note = 'Not a word');
    setState(() {
      extra.add(w);
      note = extra.length % 3 == 0 ? 'A word, but not in the theme. You earned a hint' : 'A word, but not in the theme';
    });
    _keep();
  }

  void _hint() {
    final l = words.skip(1).where((x) => !found.contains(x.$1)).toList();
    final w = l.isEmpty ? words.first : l.first;
    setState(() {
      hints++;
      shown = w.$1;
      note = 'These letters make a word';
    });
    _keep();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 2, 16, 4),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
          decoration: ShapeDecoration(color: run.color.withValues(alpha: 0.18), shape: cutShape(cut: 9, side: BorderSide(color: run.color))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Today\'s clue'.replaceFirst('Today\'s', run.daily ? 'Today\'s' : 'The'), style: VText.b(12.5, color: VColors.white70)),
            Text('${puzzle[0]}', textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900)),
          ]),
        ),
        SizedBox(height: 32, child: path.isNotEmpty ? Text(_word(path).toUpperCase(), style: VText.d(27, weight: FontWeight.w900, color: run.color)) : PuzzleNote(note, color: VColors.white70)),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            final c = math.min((box.maxWidth - 24) / cols, (box.maxHeight - 4) / rows).clamp(30.0, 76.0);
            int? at(Offset o) {
              final x = (o.dx / c).floor(), y = (o.dy / c).floor();
              if (x < 0 || y < 0 || x >= cols || y >= rows) return null;
              // Near the middle of the square, so a slanted line doesn't catch its neighbours.
              final d = Offset((x + 0.5) * c, (y + 0.5) * c) - o;
              return d.distance < c * 0.42 ? y * cols + x : null;
            }

            return Center(
              child: GestureDetector(
                onPanStart: (d) {
                  path = [];
                  if (at(d.localPosition) case final i?) _touch(i);
                },
                onPanUpdate: (d) {
                  if (at(d.localPosition) case final i? when path.isEmpty || path.last != i) _touch(i);
                },
                onPanEnd: (_) => path.length > 1 ? _send() : null,
                onTapUp: (d) {
                  if (at(d.localPosition) case final i?) _touch(i, tap: true);
                },
                child: CustomPaint(
                  size: Size(c * cols, c * rows),
                  painter: _ThemePainter(letters, cols, [for (final w in words) if (found.contains(w.$1)) (w.$2, w == words.first ? _near : const VColor(0xFF3D86E0))], path, shown == null ? const [] : words.firstWhere((w) => w.$1 == shown).$2, run.color),
                ),
              ),
            );
          }),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('${found.length} of ${words.length} found', style: VText.b(15, weight: FontWeight.w700)),
            const SizedBox(width: 18),
            FilledButton.tonalIcon(onPressed: _canHint > 0 && shown == null && !run.over ? _hint : null, icon: const Icon(Icons.lightbulb_outline, size: 18), label: Text(_canHint > 0 ? 'Hint ($_canHint)' : 'Hint in ${3 - extra.length % 3} ${extra.length % 3 == 2 ? 'word' : 'words'}')),
          ]),
        ),
      ]);
}

class _ThemePainter extends CustomPainter {
  _ThemePainter(this.letters, this.cols, this.done, this.path, this.hint, this.color);
  final String letters;
  final int cols;
  final List<(List<int>, Color)> done;
  final List<int> path, hint;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.width / cols;
    Offset at(int i) => Offset((i % cols + 0.5) * c, (i ~/ cols + 0.5) * c);
    void line(List<int> p, Color col, double w) {
      if (p.isEmpty) return;
      final l = Path()..moveTo(at(p.first).dx, at(p.first).dy);
      for (final i in p.skip(1)) {
        l.lineTo(at(i).dx, at(i).dy);
      }
      canvas.drawPath(l, Paint()
        ..color = col
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round);
      for (final i in p) {
        canvas.drawCircle(at(i), c * 0.37, Paint()..color = col);
      }
    }

    for (final (p, col) in done) {
      line(p, col, c * 0.16);
    }
    for (final i in hint) {
      canvas.drawCircle(at(i), c * 0.39, Paint()
        ..color = VColors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
    }
    line(path, color, c * 0.16);
    final used = {for (final (p, _) in done) ...p, ...path};
    for (var i = 0; i < letters.length; i++) {
      final t = TextPainter(text: TextSpan(text: letters[i].toUpperCase(), style: VText.d(c * 0.5, weight: FontWeight.w800, color: used.contains(i) ? Colors.white : VColors.text)), textDirection: TextDirection.ltr)..layout();
      t.paint(canvas, at(i) - Offset(t.width / 2, t.height / 2));
    }
  }

  @override
  bool shouldRepaint(_ThemePainter old) => true;
}

// ---------------------------------------------------------------- seven letters

class Honeycomb extends StatefulWidget {
  const Honeycomb(this.run, this.data, {super.key});
  final PuzzleRun run;
  final Map data;
  @override
  State<Honeycomb> createState() => _HoneycombState();
}

class _HoneycombState extends State<Honeycomb> {
  PuzzleRun get run => widget.run;
  late final List puzzle = () {
    final l = widget.data['all'] as List;
    return l[run.pick(l.length)] as List;
  }();
  late final String middle = '${puzzle[0]}'[0];
  late List<String> ring = '${puzzle[0]}'.substring(1).split('');
  late final List<String> words = '${puzzle[1]}'.split(' ');
  late final List<String> found = [for (final w in (run.saved?['f'] as List? ?? const [])) '$w'];
  String typed = '', note = '';
  bool good = false;
  late final bool wasGreat = _points >= _great;

  bool _all(String w) => w.split('').toSet().length == 7;
  int _worth(String w) => (w.length == 4 ? 1 : w.length) + (_all(w) ? 7 : 0);
  late final int total = words.fold(0, (a, w) => a + _worth(w));
  int get _points => found.fold(0, (a, w) => a + _worth(w));
  static const _ranks = [(0.0, 'Starting'), (0.05, 'Warming up'), (0.12, 'Good'), (0.22, 'Solid'), (0.34, 'Nice'), (0.48, 'Great'), (0.6, 'Amazing'), (0.7, 'Genius'), (1.0, 'Queen bee')];
  int get _great => (total * 0.7).ceil();
  (double, String) get _rank => _ranks.lastWhere((r) => _points >= total * r.$1);

  void _key(String k) {
    if (run.over) return;
    if (k == 'enter') return _send();
    if (k == 'back') {
      if (typed.isNotEmpty) setState(() => typed = typed.substring(0, typed.length - 1));
      return;
    }
    if ((k == middle || ring.contains(k)) && typed.length < 16) {
      setState(() {
        typed += k;
        note = '';
      });
    }
  }

  void _send() {
    final w = typed;
    if (w.isEmpty) return;
    setState(() {
      typed = '';
      good = false;
      if (w.length < 4) {
        note = 'Four letters or more';
      } else if (!w.contains(middle)) {
        note = 'The middle letter is missing';
      } else if (found.contains(w)) {
        note = 'Already found';
      } else if (!words.contains(w)) {
        note = 'Not in the list';
      } else {
        good = true;
        found.insert(0, w);
        note = _all(w) ? 'All seven letters! +${_worth(w)}' : '+${_worth(w)}';
      }
    });
    if (!good) {
      HapticFeedback.lightImpact();
      return;
    }
    sfxPlay(_all(w) ? 'hit_3' : 'hit_1', volume: 0.6);
    run.keep({'f': found});
    mpLive('bee', (_points * 100 / total).round());
    if (found.length == words.length) _end();
  }

  void _end() => run.finish(score: (_points * 100 / _great).round(), won: _points >= _great, answer: '${found.length} of ${words.length} words, ${_rank.$2}', share: '🐝 ${_rank.$2}\n$_points of $total points');

  @override
  Widget build(BuildContext context) {
    final part = _points / total;
    final score = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [Text(_rank.$2, style: VText.d(26, weight: FontWeight.w900, color: run.color)), const Spacer(), Text('$_points points', style: VText.b(15, weight: FontWeight.w700))]),
      const SizedBox(height: 7),
      Row(children: [
        for (final (i, r) in _ranks.skip(1).indexed)
          Expanded(child: Container(height: 7, margin: EdgeInsets.only(left: i == 0 ? 0 : 4), transform: Matrix4.skewX(-0.35), color: part >= r.$1 ? run.color : VColors.line)),
      ]),
    ]);
    final list = Container(
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(side: const BorderSide(color: VColors.line))),
      child: SingleChildScrollView(
        child: SizedBox(
          width: double.infinity,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${found.length} words found', style: VText.b(13.5, color: VColors.muted)),
            const SizedBox(height: 8),
            Wrap(spacing: 14, runSpacing: 6, children: [for (final w in [...found]..sort()) Text(firstUpper(w), style: VText.b(16, weight: FontWeight.w700, color: _all(w) ? VColors.gold : VColors.text))]),
            if (run.over) ...[
              const SizedBox(height: 14),
              Text('The ones you missed', style: VText.b(13.5, color: VColors.muted)),
              const SizedBox(height: 8),
              Wrap(spacing: 14, runSpacing: 6, children: [for (final w in words.where((w) => !found.contains(w))) Text(firstUpper(w), style: VText.b(15, color: VColors.muted))]),
            ],
          ]),
        ),
      ),
    );
    final comb = TypeKeys(
      onKey: _key,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        PuzzleNote(note, color: good ? VColors.green : VColors.amber),
        SizedBox(height: 46, child: Text.rich(TextSpan(children: [for (final ch in typed.split('')) TextSpan(text: ch.toUpperCase(), style: VText.d(38, weight: FontWeight.w900, color: ch == middle ? run.color : VColors.text))]))),
        const SizedBox(height: 6),
        SizedBox(
          width: 292,
          height: 300,
          child: Stack(children: [
            for (final (i, l) in [middle, ...ring].indexed)
              () {
                final a = (i - 1) * math.pi / 3 - math.pi / 2, d = i == 0 ? 0.0 : 94.0;
                return Positioned(
                  left: 146 + math.cos(a) * d - 52,
                  top: 150 + math.sin(a) * d - 52,
                  child: _Hex(l, color: i == 0 ? run.color : VColors.raised, onTap: () {
                    HapticFeedback.selectionClick();
                    _key(l);
                  }),
                );
              }(),
          ]),
        ),
        const SizedBox(height: 10),
        Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
          OutlinedButton(onPressed: () => _key('back'), child: const Text('Delete')),
          IconButton.outlined(tooltip: 'Shuffle', onPressed: () => setState(() => ring.shuffle()), icon: const Icon(Icons.refresh)),
          FilledButton(onPressed: run.over ? null : _send, child: const Text('Enter')),
        ]),
        const SizedBox(height: 8),
        TextButton(onPressed: run.over || found.isEmpty ? null : () => setState(_end), child: Text(_points >= _great ? 'Finish as ${_rank.$2}' : 'I\'m done', style: VText.b(14.5, weight: FontWeight.w700, color: _points >= _great ? VColors.green : VColors.muted))),
      ]),
    );
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth >= 820) {
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: Row(children: [
                Expanded(child: Center(child: SingleChildScrollView(child: comb))),
                const SizedBox(width: 26),
                Expanded(child: Column(children: [score, const SizedBox(height: 14), Expanded(child: list)])),
              ]),
            ),
          ),
        );
      }
      return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [score, Center(child: comb), const SizedBox(height: 10), ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260), child: list)]);
    });
  }
}

String firstUpper(String w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1);

class _Hex extends StatelessWidget {
  const _Hex(this.letter, {required this.color, required this.onTap});
  final String letter;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 104,
        height: 104,
        child: Center(
          child: SizedBox(
            width: 90,
            height: 102,
            child: Material(
              color: color,
              shape: const _HexShape(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(onTap: onTap, customBorder: const _HexShape(), child: Center(child: Text(letter.toUpperCase(), style: VText.d(40, weight: FontWeight.w900, color: color.computeLuminance() > 0.45 ? Colors.black : VColors.white)))),
            ),
          ),
        ),
      );
}

class _HexShape extends ShapeBorder {
  const _HexShape();
  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;
  @override
  Path getInnerPath(Rect r, {TextDirection? textDirection}) => getOuterPath(r);
  @override
  Path getOuterPath(Rect r, {TextDirection? textDirection}) => Path()
    ..addPolygon([r.topCenter, Offset(r.right, r.top + r.height / 4), Offset(r.right, r.bottom - r.height / 4), r.bottomCenter, Offset(r.left, r.bottom - r.height / 4), Offset(r.left, r.top + r.height / 4)], true);
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}
  @override
  ShapeBorder scale(double t) => this;
}

// ---------------------------------------------------------------- letter square

class LetterSquare extends StatefulWidget {
  const LetterSquare(this.run, this.data, this.book, {super.key});
  final PuzzleRun run;
  final Map data;
  final WordBook book;
  @override
  State<LetterSquare> createState() => _LetterSquareState();
}

class _LetterSquareState extends State<LetterSquare> {
  PuzzleRun get run => widget.run;
  late final List puzzle = () {
    final l = widget.data['all'] as List;
    return l[run.pick(l.length)] as List;
  }();
  late final String letters = '${puzzle[0]}';
  late final List<String> done = [for (final w in (run.saved?['w'] as List? ?? const [])) '$w'];
  late String typed = done.isEmpty ? '' : done.last[done.last.length - 1];
  String note = '';
  int _side(String l) => letters.indexOf(l) ~/ 3;
  Set<String> get _used => {for (final w in done) ...w.split(''), ...typed.split('')};

  void _key(String k) {
    if (run.over) return;
    if (k == 'enter') return _send();
    if (k == 'back') {
      setState(() {
        note = '';
        if (typed.length > (done.isEmpty ? 0 : 1)) {
          typed = typed.substring(0, typed.length - 1);
        } else if (done.isNotEmpty) {
          typed = done.removeLast();
          run.keep({'w': done});
        }
      });
      return;
    }
    if (!letters.contains(k)) return;
    if (typed.isNotEmpty && _side(typed[typed.length - 1]) == _side(k)) return setState(() => note = 'The next letter is on another side');
    setState(() {
      typed += k;
      note = '';
    });
  }

  void _send() {
    final w = typed;
    if (w.length < 3) return setState(() => note = 'Three letters or more');
    if (!widget.book.has(w)) return setState(() => note = 'Not a word');
    if (done.contains(w)) return setState(() => note = 'Already used');
    sfxPlay('hit_1', volume: 0.6);
    setState(() {
      done.add(w);
      typed = w[w.length - 1];
    });
    run.keep({'w': done});
    final n = _used.length;
    mpLive('square', n == 12 ? 110 - done.length * 10 : n * 2);
    if (n == 12) {
      run.finish(score: (120 - done.length * 10).clamp(30, 100), won: true, answer: 'Solved in ${done.length} words. It can be done in 2: ${'${puzzle[1]}'.replaceAll(' ', ' and ')}', share: '⬜ ${done.length} words');
    } else if (run.match && done.length >= 8) {
      run.finish(score: n * 2, won: false);
    }
  }

  void _giveUp() => setState(() => run.finish(score: _used.length * 2, won: false, answer: 'It can be done with ${'${puzzle[1]}'.replaceAll(' ', ' and ')}'));

  @override
  Widget build(BuildContext context) => TypeKeys(
        onKey: _key,
        child: Column(children: [
          PuzzleNote(note, color: VColors.amber),
          Container(
            constraints: const BoxConstraints(minWidth: 220),
            height: 50,
            alignment: Alignment.center,
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: run.color, width: 2))),
            child: Text(typed.toUpperCase(), style: VText.d(36, weight: FontWeight.w900)),
          ),
          SizedBox(height: 30, child: Center(child: Text(done.join('  ›  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15.5, color: VColors.muted)))),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              final s = math.min(box.maxWidth - 24, box.maxHeight).clamp(200.0, 440.0), pad = s * 0.17, in_ = s - pad * 2;
              Offset at(int i) {
                final side = i ~/ 3, t = pad + in_ * (i % 3 * 2 + 1) / 6;
                return switch (side) { 0 => Offset(t, pad), 1 => Offset(s - pad, t), 2 => Offset(t, s - pad), _ => Offset(pad, t) };
              }

              return Center(
                child: SizedBox(
                  width: s,
                  height: s,
                  child: Stack(children: [
                    Positioned.fill(child: CustomPaint(painter: _SquarePainter(pad, [for (final w in done) [for (final l in w.split('')) at(letters.indexOf(l))]], [for (final l in typed.split('')) at(letters.indexOf(l))], run.color))),
                    for (var i = 0; i < 12; i++)
                      () {
                        final o = at(i), out = switch (i ~/ 3) { 0 => const Offset(0, -1), 1 => const Offset(1, 0), 2 => const Offset(0, 1), _ => const Offset(-1, 0) } * (pad * 0.52);
                        final on = typed.endsWith(letters[i]) && typed.isNotEmpty, used = _used.contains(letters[i]);
                        return Positioned(
                          left: o.dx + out.dx - pad / 2,
                          top: o.dy + out.dy - pad / 2,
                          width: pad,
                          height: pad,
                          child: Material(
                            color: on ? run.color : Colors.transparent,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                _key(letters[i]);
                              },
                              child: Center(child: Text(letters[i].toUpperCase(), style: VText.d(pad * 0.6, weight: FontWeight.w900, color: on ? Colors.white : used ? run.color : VColors.white))),
                            ),
                          ),
                        );
                      }(),
                  ]),
                ),
              );
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
            child: Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
              TextButton(onPressed: run.over ? null : _giveUp, child: const Text('Give up')),
              OutlinedButton(onPressed: run.over ? null : () => _key('back'), child: const Text('Delete')),
              FilledButton(onPressed: run.over ? null : _send, child: const Text('Enter')),
            ]),
          ),
        ]),
      );
}

class _SquarePainter extends CustomPainter {
  _SquarePainter(this.pad, this.done, this.now, this.color);
  final double pad;
  final List<List<Offset>> done;
  final List<Offset> now;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTRB(pad, pad, size.width - pad, size.height - pad);
    canvas.drawRect(r, Paint()..color = VColors.panel);
    void line(List<Offset> l, Color c, double w) {
      if (l.length > 1) canvas.drawPath(Path()..addPolygon(l, false), Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = w..strokeJoin = StrokeJoin.round);
    }

    for (final l in done) {
      line(l, color.withValues(alpha: 0.35), 3);
    }
    line(now, color, 4);
    canvas.drawRect(r, Paint()..color = VColors.white..style = PaintingStyle.stroke..strokeWidth = 3);
    for (final t in const [1, 3, 5]) {
      final k = t / 6;
      for (final o in [Offset(r.left + r.width * k, r.top), Offset(r.right, r.top + r.height * k), Offset(r.left + r.width * k, r.bottom), Offset(r.left, r.top + r.height * k)]) {
        canvas.drawCircle(o, 7, Paint()..color = VColors.bg);
        canvas.drawCircle(o, 7, Paint()..color = VColors.white..style = PaintingStyle.stroke..strokeWidth = 2.5);
      }
    }
  }

  @override
  bool shouldRepaint(_SquarePainter old) => true;
}
