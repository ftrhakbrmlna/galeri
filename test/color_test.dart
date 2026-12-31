import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:galeri/color.dart';

void main() {
  test('desaturating red leaves blue alone', () {
    final mix = List<double>.filled(24, 0)..[1] = -1;
    final pixels = Uint8List.fromList([200, 20, 20, 255, 20, 20, 200, 255]);
    recolor(pixels, colorTable(mix, null, 0, 0, 0)!);
    expect(pixels[0], pixels[1]);
    expect(pixels.sublist(4), [20, 20, 200, 255]);
  });
}
