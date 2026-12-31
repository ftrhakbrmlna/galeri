import 'dart:math';
import 'dart:typed_data';
import 'detail.dart';

const bandHues = [0, 30, 60, 120, 180, 240, 275, 315];

/// (hue, saturation, luminance) change for each of 360 hues, or null when nothing changes.
Float32List? colorTable(List<double> mix, int? point, double ph, double ps, double pl) {
  if (mix.every((v) => v == 0) && (point == null || (ph == 0 && ps == 0 && pl == 0))) return null;
  final table = Float32List(1080);
  for (var h = 0; h < 360; h++) {
    var i = 7;
    while (bandHues[i] > h) {
      i--;
    }
    final next = (i + 1) % 8;
    final f = (h - bandHues[i]) / ((i == 7 ? 360 : bandHues[next]) - bandHues[i]);
    for (var c = 0; c < 3; c++) {
      table[h * 3 + c] = mix[i * 3 + c] * (1 - f) + mix[next * 3 + c] * f;
    }
    if (point != null) {
      var distance = (h - point).abs();
      if (distance > 180) distance = 360 - distance;
      final weight = max(0.0, 1 - distance / 35);
      table[h * 3] += ph * weight;
      table[h * 3 + 1] += ps * weight;
      table[h * 3 + 2] += pl * weight;
    }
  }
  return table;
}

double hueOf(double r, double g, double b) {
  final top = max(r, max(g, b)), d = top - min(r, min(g, b));
  if (d == 0) return 0;
  if (top == r) return 60 * (((g - b) / d) % 6);
  return top == g ? 60 * ((b - r) / d + 2) : 60 * ((r - g) / d + 4);
}

void recolor(Uint8List p, Float32List table) {
  for (var i = 0; i < p.length; i += 4) {
    final r = p[i] / 255, g = p[i + 1] / 255, b = p[i + 2] / 255;
    final top = max(r, max(g, b)), low = min(r, min(g, b)), d = top - low;
    if (d < .02) continue; // greys have no hue
    var h = hueOf(r, g, b);
    final k = (h.round() % 360) * 3;
    final dh = table[k], ds = table[k + 1], dl = table[k + 2];
    if (dh == 0 && ds == 0 && dl == 0) continue;
    var l = (top + low) / 2;
    final s = (d / (1 - (2 * l - 1).abs()) * (1 + ds)).clamp(0.0, 1.0).toDouble();
    l = (l + dl * .25 * min(1.0, d * 3)).clamp(0.0, 1.0).toDouble();
    h = (h + dh * 30) % 360;
    final c = (1 - (2 * l - 1).abs()) * s;
    final x = c * (1 - ((h / 60) % 2 - 1).abs());
    final m = l - c / 2;
    final (cr, cg, cb) = switch (h ~/ 60 % 6) {
      0 => (c, x, 0.0),
      1 => (x, c, 0.0),
      2 => (0.0, c, x),
      3 => (0.0, x, c),
      4 => (x, 0.0, c),
      _ => (c, 0.0, x),
    };
    p[i] = ((cr + m) * 255).round().clamp(0, 255);
    p[i + 1] = ((cg + m) * 255).round().clamp(0, 255);
    p[i + 2] = ((cb + m) * 255).round().clamp(0, 255);
  }
}

/// All per-pixel work, run in an isolate.
Uint8List process(((Uint8List, int, int, double, double, double, double), Float32List?) args) {
  final (pixels, table) = args;
  final out = detail(pixels);
  if (table != null) recolor(out, table);
  return out;
}
