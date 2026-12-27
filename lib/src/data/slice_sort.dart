// VALOWISH 32.0: long lists worked on in small slices, so the screen keeps
// drawing while tens of thousands of cards are filtered and sorted. (No
// background isolate: this also works on the website.)

/// Lets a frame through whenever the current slice has used up its time.
class Slicer {
  Slicer({this.budgetMs = 5});
  final int budgetMs;
  final _sw = Stopwatch()..start();
  bool get full => _sw.elapsedMilliseconds >= budgetMs;
  Future<void> rest() async {
    await Future<void>.delayed(Duration.zero);
    _sw.reset();
  }
}

/// A stable merge sort in slices. Null when [alive] says a newer request
/// replaced this one.
Future<List<T>?> sliceSort<T>(List<T> list, int Function(T a, T b) compare, bool Function() alive, {Slicer? slicer}) async {
  final s = slicer ?? Slicer();
  final n = list.length;
  var a = List<T>.of(list), b = List<T>.of(list);
  const run = 16;
  for (var i = 0; i < n; i += run) {
    final e = i + run < n ? i + run : n;
    for (var j = i + 1; j < e; j++) {
      final x = a[j];
      var k = j - 1;
      while (k >= i && compare(a[k], x) > 0) {
        a[k + 1] = a[k];
        k--;
      }
      a[k + 1] = x;
    }
    if (i & 1023 == 0 && s.full) {
      await s.rest();
      if (!alive()) return null;
    }
  }
  for (var w = run; w < n; w *= 2) {
    for (var lo = 0; lo < n; lo += 2 * w) {
      final mid = lo + w < n ? lo + w : n, hi = lo + 2 * w < n ? lo + 2 * w : n;
      var i = lo, j = mid;
      for (var k = lo; k < hi; k++) {
        b[k] = i < mid && (j >= hi || compare(a[i], a[j]) <= 0) ? a[i++] : a[j++];
        if (k & 511 == 0 && s.full) {
          await s.rest();
          if (!alive()) return null;
        }
      }
    }
    final t = a;
    a = b;
    b = t;
  }
  return a;
}
