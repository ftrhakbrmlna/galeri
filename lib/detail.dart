import 'dart:math';
import 'dart:typed_data';

/// Highlights, shadows, sharpness and definition on raw RGBA pixels (runs in an isolate).
Uint8List detail((Uint8List, int, int, double, double, double, double) args) {
  final (src, w, h, high, low, sharp, definition) = args;
  final lum = Float32List(w * h);
  for (var i = 0; i < w * h; i++) {
    lum[i] = .2126 * src[i * 4] + .7152 * src[i * 4 + 1] + .0722 * src[i * 4 + 2];
  }
  // Wide box blur (two running-sum passes) used by definition.
  final r = max(1, max(w, h) ~/ 100);
  Float32List pass(Float32List from, int lines, int length, int step, int lineStep) {
    final to = Float32List(w * h);
    for (var line = 0; line < lines; line++) {
      final start = line * lineStep;
      var sum = 0.0;
      for (var k = -r; k <= r; k++) {
        sum += from[start + k.clamp(0, length - 1) * step];
      }
      for (var k = 0; k < length; k++) {
        to[start + k * step] = sum / (2 * r + 1);
        sum += from[start + min(k + r + 1, length - 1) * step] - from[start + max(k - r, 0) * step];
      }
    }
    return to;
  }

  final wide = pass(pass(lum, h, w, 1, w), w, h, w, 1);
  final out = Uint8List.fromList(src);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      final l = lum[i], t = l / 255;
      final near = (lum[x > 0 ? i - 1 : i] + lum[x < w - 1 ? i + 1 : i] + lum[y > 0 ? i - w : i] +
              lum[y < h - 1 ? i + w : i]) / 4;
      final add = high * 70 * max(0, t - .5) * 2 +
          low * 70 * max(0, .5 - t) * 2 +
          (l - near) * sharp * 2 +
          (l - wide[i]) * definition;
      for (var c = 0; c < 3; c++) {
        out[i * 4 + c] = (src[i * 4 + c] + add).round().clamp(0, 255);
      }
    }
  }
  return out;
}
