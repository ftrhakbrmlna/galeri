import 'package:flutter_test/flutter_test.dart';
import 'package:galeri/update.dart';

void main() {
  test('compares versions by number, not by text', () {
    expect(newer('v3.10.0', '3.9.0'), true);
    expect(newer('v3.2.0', '3.2.0'), false);
    expect(newer('v3.1.9', '3.2.0'), false);
    expect(newer('v4', '3.2.0'), true);
  });
}
