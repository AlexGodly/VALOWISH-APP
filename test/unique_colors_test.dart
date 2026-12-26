import 'package:flutter_test/flutter_test.dart';
import 'package:valowish/src/ui/unique_colors.dart';

void main() {
  test('every Minigames section, card, game, shop tab and gambling game has its own colour', () {
    final all = allUniqueColors();
    final seen = <int, String>{};
    for (final e in all.entries) {
      final v = e.value.toARGB32();
      expect(seen.containsKey(v), isFalse, reason: '${e.key} has the same colour as ${seen[v]}');
      seen[v] = e.key;
    }
    expect(all.length, greaterThan(60));
  });
}
