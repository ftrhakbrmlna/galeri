import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:galeri/motion.dart';

void main() {
  test('only narrow screens shrink the UI', () {
    expect(uiScale(const Size(411, 900)), 1);
    expect(uiScale(const Size(900, 411)), 1);
    expect(uiScale(const Size(800, 1200)), 1);
    expect(uiScale(const Size(360, 780)), closeTo(.876, .001));
    expect(uiScale(const Size(240, 400)), .75);
  });
}
