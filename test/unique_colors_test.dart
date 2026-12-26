import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/ui/unique_colors.dart';

void main() {
  test('Minigames cards, games, shop tabs and gambling games each have their own colour', () {
    final all = allUniqueColors();
    final groups = <String, Map<int, String>>{};
    for (final e in all.entries) {
      final g = groups.putIfAbsent(e.key.split(':').first, () => {});
      final v = e.value.toARGB32();
      expect(g.containsKey(v), isFalse, reason: '${e.key} has the same colour as ${g[v]}');
      g[v] = e.key;
    }
    expect(all.length, greaterThan(60));
  });

  test('colours never change between calls', () {
    expect(uniqueColor('hub:shop'), uniqueColor('hub:shop'));
    expect(uniqueColor('game:wordle').toARGB32(), uniqueColor('game:wordle').toARGB32());
  });
}
