import 'package:flutter_test/flutter_test.dart';
import 'package:galeri/group.dart';

void main() {
  test('groups by day', () {
    final g = groupByDay([DateTime(2026, 1, 2, 9), DateTime(2026, 1, 2, 1), DateTime(2026, 1, 1)], (d) => d);
    expect(g.map((e) => e.items.length), [2, 1]);
  });
}
