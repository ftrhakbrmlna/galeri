import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:galeri/detail.dart';

void main() {
  test('zero changes nothing, shadows lift only dark pixels', () {
    final src = Uint8List.fromList([20, 20, 20, 255, 230, 230, 230, 255]);
    expect(detail((src, 2, 1, 0, 0, 0, 0)), src);
    final lifted = detail((src, 2, 1, 0, 1, 0, 0));
    expect(lifted[0], greaterThan(20));
    expect(lifted[4], 230);
  });
}
