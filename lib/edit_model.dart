import 'dart:math';
import 'dart:ui';

// name, saturation, contrast, brightness, warmth, tint
const presets = [
  ('Asli', 1.0, 1.0, 0.0, 0.0, 0.0), ('Vivid', 1.4, 1.1, 0.0, 0.0, 0.0),
  ('Vivid Hangat', 1.35, 1.1, 0.0, .5, 0.0), ('Vivid Dingin', 1.35, 1.1, 0.0, -.5, 0.0),
  ('Dramatis', .9, 1.3, -.04, 0.0, 0.0), ('Hangat', 1.0, 1.0, 0.0, .7, 0.0),
  ('Dingin', 1.0, 1.0, 0.0, -.7, 0.0), ('Senja', 1.15, 1.02, 0.0, .9, -.15),
  ('Segar', 1.2, 1.02, .05, -.2, .25), ('Film', .85, .92, .04, .25, .1),
  ('Pudar', 1.0, .8, .08, 0.0, 0.0), ('Mono', 0.0, 1.0, 0.0, 0.0, 0.0),
  ('Silvertone', 0.0, 1.15, .05, 0.0, 0.0), ('Noir', 0.0, 1.45, -.06, 0.0, 0.0),
];

class Edit {
  const Edit({this.turns = 0, this.flip = false, this.b = 0, this.c = 1, this.s = 1, this.filter = 0, this.mix = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], this.point, this.ph = 0, this.ps = 0, this.pl = 0, this.hi = 0, this.lo = 0, this.sharp = 0, this.def = 0, this.angle = 0, this.x = 0, this.w = 0, this.n = 0,
      this.crop = const Rect.fromLTWH(0, 0, 1, 1)});
  final int turns, filter;
  final bool flip;
  final double b, c, s;
  final List<double> mix; // 8 colour bands x (hue, saturation, luminance)
  final int? point; // hue of the picked colour point
  final double ph, ps, pl;
  final double angle; // straighten, degrees
  final double hi, lo, sharp, def; // highlights, shadows, sharpness, definition
  final double x, w, n; // exposure, warmth, tint: -1..1
  final Rect crop;

  Edit copy({int? turns, bool? flip, double? b, double? c, double? s, int? filter, Rect? crop, List<double>? mix, int? point, double? ph, double? ps, double? pl, double? hi, double? lo, double? sharp, double? def, double? angle, double? x, double? w, double? n}) => Edit(
      mix: mix ?? this.mix, point: point ?? this.point, ph: ph ?? this.ph, ps: ps ?? this.ps, pl: pl ?? this.pl,
      hi: hi ?? this.hi, lo: lo ?? this.lo, sharp: sharp ?? this.sharp, def: def ?? this.def,
      angle: angle ?? this.angle, x: x ?? this.x, w: w ?? this.w, n: n ?? this.n,
      turns: turns ?? this.turns, flip: flip ?? this.flip, b: b ?? this.b, c: c ?? this.c, s: s ?? this.s,
      filter: filter ?? this.filter, crop: crop ?? this.crop);

  List<double> get matrix {
    final (_, ps, pc, pb, pw, pn) = presets[filter];
    final sat = s * ps, con = c * pc, warm = w + pw, hue = n + pn;
    final offset = 128 * (1 - con) + (b + pb) * 255;
    final exposure = pow(2, x).toDouble();
    final tone = [1 + .15 * warm, 1 - .15 * hue, 1 - .15 * warm];
    const lum = [.2126, .7152, .0722];
    return [
      for (var r = 0; r < 3; r++) ...[
        for (var k = 0; k < 3; k++) (lum[k] * (1 - sat) + (k == r ? sat : 0)) * con * exposure * tone[r],
        0.0,
        offset * tone[r],
      ],
      0, 0, 0, 1, 0,
    ];
  }
}
