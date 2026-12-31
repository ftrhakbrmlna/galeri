import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:galeri/dedupe.dart';

void main() {
  test('only identical content counts as a duplicate', () async {
    final dir = await Directory.systemTemp.createTemp();
    MediaFile make(String id, String text) {
      final f = File('${dir.path}/$id')..writeAsStringSync(text);
      return (id: id, path: f.path, size: text.length);
    }

    final groups = await findDuplicates([make('a', 'same'), make('b', 'same'), make('c', 'diff')], (_, __) {});
    expect(groups, [
      ['a', 'b']
    ]);
    await dir.delete(recursive: true);
  });
}
