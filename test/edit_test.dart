import 'package:flutter_test/flutter_test.dart';
import 'package:galeri/edit_model.dart';

void main() {
  test('every colour cast belongs to a filter', () {
    final names = [for (final p in presets) p.$1];
    expect(names.toSet().length, names.length);
    expect(names, containsAll(lifts.keys));
    expect(const Edit(filter: 14).matrix[4], isNot(0));
  });

  test('default edit leaves colours unchanged', () {
    const identity = [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0];
    final m = const Edit().matrix;
    for (var i = 0; i < 20; i++) {
      expect(m[i], closeTo(identity[i], 1e-9));
    }
  });
}
