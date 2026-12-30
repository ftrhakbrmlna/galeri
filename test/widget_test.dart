import 'package:flutter_test/flutter_test.dart';
import 'package:galeri/group.dart';

void main() {
  test('finds the storage volume', () {
    expect(volumeRoot('/storage/emulated/0/DCIM/a.jpg'), '/storage/emulated/0');
    expect(volumeRoot('/storage/1A2B-3C4D/DCIM/a.jpg'), '/storage/1A2B-3C4D');
  });

  test('groups by day', () {
    final g = groupByDay([DateTime(2026, 1, 2, 9), DateTime(2026, 1, 2, 1), DateTime(2026, 1, 1)], (d) => d);
    expect(g.map((e) => e.items.length), [2, 1]);
  });
}
