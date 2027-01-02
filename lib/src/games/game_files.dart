// VALOWISH 46.0: what the word games and puzzles are made from. Words, puzzles
// and word meanings are files on the website; each is read once and kept.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/big_store.dart';

class GameFiles {
  GameFiles._();
  static final GameFiles instance = GameFiles._();
  static const _site = 'https://alexgodly.github.io/VALOWISH/data/games/', version = 1;
  http.Client client = http.Client();

  final Map<String, Future<String?>> _busy = {};

  /// A file's text, null when it can't be reached and was never here.
  Future<String?> text(String name) => _busy[name] ??= () async {
        final key = 'games.$version.$name', had = BigStore.instance.getString(key);
        if (had != null && had.isNotEmpty) return had;
        try {
          final r = await client.get(Uri.parse('$_site$name?v=$version')).timeout(const Duration(seconds: 40));
          if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
          final t = utf8.decode(r.bodyBytes);
          // ignore: unawaited_futures
          BigStore.instance.setString(key, t);
          return t;
        } catch (e) {
          debugPrint('GameFiles $name: $e');
          // Asked again the next time.
          Future.delayed(const Duration(seconds: 2), () => _busy.remove(name));
          return null;
        }
      }();

  final Map<String, Object> _made = {};
  Future<T?> _make<T extends Object>(String name, T Function(String t) f) async {
    final had = _made[name];
    if (had is T) return had;
    final t = await text(name);
    if (t == null) return null;
    final x = f(t);
    _made[name] = x;
    return x;
  }

  Future<Map?> json(String name) => _make(name, (t) => jsonDecode(t) as Map);
  Future<WordBook?> words() async {
    final all = await text('words.txt'), common = await text('common.txt');
    if (all == null || common == null) return null;
    return _make('words.txt', (_) => WordBook(all.split('\n'), common.split('\n')));
  }

  Future<Meanings?> meanings() => _make('meaning.json', (t) => Meanings(jsonDecode(t) as Map));
  Future<FiveWords?> five() => _make('five.json', (t) => FiveWords(jsonDecode(t) as Map));
}

/// Every English word, in alphabetical order, and the everyday ones.
class WordBook {
  WordBook(this.all, this.common);
  final List<String> all, common;

  static int _from(List<String> l, String w) {
    var a = 0, b = l.length;
    while (a < b) {
      final m = (a + b) >> 1;
      l[m].compareTo(w) < 0 ? a = m + 1 : b = m;
    }
    return a;
  }

  static bool _in(List<String> l, String w) {
    final i = _from(l, w);
    return i < l.length && l[i] == w;
  }

  bool has(String w) => _in(all, w);
  bool isCommon(String w) => _in(common, w);

  /// Whether a word starts with [p].
  bool starts(String p, {bool easy = false}) {
    final l = easy ? common : all, i = _from(l, p);
    return i < l.length && l[i].startsWith(p);
  }
}

class FiveWords {
  FiveWords(Map j)
      : answers = _cut('${j['answers']}'),
        allowed = {..._cut('${j['allowed']}'), ..._cut('${j['answers']}')};
  final List<String> answers;
  final Set<String> allowed;
  static List<String> _cut(String s) => [for (var i = 0; i + 5 <= s.length; i += 5) s.substring(i, i + 5)];
}

/// How close words are in meaning: each word is a point in 100 directions
/// (learned from how words are used together), close words point the same way.
class Meanings {
  Meanings(Map j)
      : dim = (j['dim'] as num).toInt(),
        words = '${j['words']}'.split(' '),
        secrets = [for (final x in j['secrets'] as List) (x as num).toInt()],
        _v = Int8List.view(base64Decode('${j['vec']}').buffer) {
    for (final (i, w) in words.indexed) {
      _at[w] = i;
    }
    _len = Float32List(words.length);
    for (var i = 0; i < words.length; i++) {
      var s = 0;
      for (var k = i * dim; k < (i + 1) * dim; k++) {
        s += _v[k] * _v[k];
      }
      _len[i] = s == 0 ? 1 : s.toDouble();
    }
  }
  final int dim;
  final List<String> words;
  final List<int> secrets;
  final Int8List _v;
  late final Float32List _len;
  final Map<String, int> _at = {};

  /// A typed word's place in the list, its plural and other forms included.
  int? find(String typed) {
    final w = typed.trim().toLowerCase();
    if (_at[w] case final i?) return i;
    for (final (end, to) in const [('ies', 'y'), ('es', ''), ('s', ''), ('ing', ''), ('ing', 'e'), ('ed', ''), ('ed', 'e'), ('er', ''), ('er', 'e')]) {
      if (w.endsWith(end) && w.length - end.length >= 3) {
        if (_at['${w.substring(0, w.length - end.length)}$to'] case final i?) return i;
      }
    }
    return null;
  }

  /// Every word's place from the closest to [secret] (1, itself) to the furthest.
  Int32List ranks(int secret) {
    final n = words.length, score = Float64List(n);
    for (var i = 0; i < n; i++) {
      var s = 0;
      for (var k = 0; k < dim; k++) {
        s += _v[i * dim + k] * _v[secret * dim + k];
      }
      // Squared and signed: the same order as the angle, without roots.
      score[i] = s * s.abs() / _len[i];
    }
    score[secret] = double.infinity;
    final order = List<int>.generate(n, (i) => i)..sort((a, b) => score[b].compareTo(score[a]));
    final out = Int32List(n);
    for (final (p, i) in order.indexed) {
      out[i] = p + 1;
    }
    return out;
  }
}
