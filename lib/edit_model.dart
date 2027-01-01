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
  // Looks in the spirit of Instagram's. Only append: saved templates store the index.
  ('Rio de Janeiro', 1.25, 1.05, 0.01, 0.35, 0.35),
  ('Tokyo', 0.0, 1.2, 0.03, 0.0, 0.0),
  ('Oslo', 0.8, 1.05, 0.05, -0.45, 0.0),
  ('Jakarta', 1.1, 1.08, 0.0, 0.2, -0.15),
  ('New York', 0.75, 1.3, -0.05, -0.1, 0.0),
  ('Paris', 0.95, 0.88, 0.08, 0.15, 0.15),
  ('Los Angeles', 1.25, 1.05, 0.05, 0.35, 0.0),
  ('Melbourne', 0.85, 0.9, 0.04, -0.1, -0.05),
  ('Buenos Aires', 1.05, 0.95, 0.06, 0.4, 0.0),
  ('Abu Dhabi', 1.1, 1.0, 0.05, 0.6, -0.1),
  ('Jaipur', 1.2, 1.0, 0.03, 0.45, 0.3),
  ('Cairo', 0.75, 0.92, 0.04, 0.55, -0.1),
  ('Lagos', 1.45, 1.12, 0.01, 0.3, 0.0),
  ('Clarendon', 1.25, 1.22, 0.01, -0.15, 0.0),
  ('Gingham', 0.85, 0.9, 0.07, -0.05, 0.0),
  ('Juno', 1.35, 1.12, 0.01, 0.25, 0.0),
  ('Lark', 0.95, 0.95, 0.08, -0.2, 0.0),
  ('Reyes', 0.7, 0.82, 0.1, 0.25, 0.0),
  ('Valencia', 1.05, 0.95, 0.05, 0.35, 0.1),
  ('Nashville', 1.15, 1.08, 0.02, 0.25, 0.25),
  ('Lo-Fi', 1.35, 1.35, -0.02, 0.15, 0.0),
  ('Aden', 0.8, 0.88, 0.06, -0.05, 0.2),
  ('Crema', 0.82, 0.94, 0.05, 0.1, -0.05),
  ('Moon', 0.0, 0.92, 0.09, 0.0, 0.0),
  ('Inkwell', 0.0, 1.22, 0.04, 0.0, 0.0),
  ('Slumber', 0.7, 0.95, 0.0, 0.3, 0.1),
  ('Perpetua', 1.1, 0.96, 0.04, -0.25, -0.2),
  ('X-Pro II', 1.3, 1.35, -0.04, 0.4, -0.1),
  ('Sierra', 0.85, 0.85, 0.06, 0.2, 0.0),
  ('Ludwig', 0.92, 1.1, 0.03, 0.15, 0.05),
];

/// Extra red, green, blue (0-255) that gives some looks their colour cast.
const lifts = {
  'Rio de Janeiro': (18.0, -4.0, 28.0),
  'Tokyo': (-2.0, 0.0, 6.0),
  'Oslo': (4.0, 10.0, 18.0),
  'Jakarta': (-6.0, 8.0, 14.0),
  'New York': (0.0, 0.0, 4.0),
  'Paris': (14.0, 6.0, 10.0),
  'Los Angeles': (8.0, 2.0, 0.0),
  'Melbourne': (14.0, 14.0, 8.0),
  'Buenos Aires': (10.0, 4.0, -4.0),
  'Abu Dhabi': (16.0, 8.0, -10.0),
  'Jaipur': (20.0, 0.0, 8.0),
  'Cairo': (18.0, 12.0, -6.0),
  'Lagos': (6.0, -2.0, -6.0),
  'Clarendon': (-4.0, 2.0, 10.0),
  'Gingham': (12.0, 10.0, 14.0),
  'Juno': (0.0, 2.0, -6.0),
  'Lark': (2.0, 8.0, 10.0),
  'Reyes': (20.0, 16.0, 10.0),
  'Valencia': (14.0, 6.0, 0.0),
  'Nashville': (24.0, 8.0, 26.0),
  'Aden': (20.0, 8.0, 16.0),
  'Crema': (10.0, 10.0, 6.0),
  'Moon': (10.0, 10.0, 12.0),
  'Slumber': (18.0, 10.0, 4.0),
  'Perpetua': (0.0, 14.0, 12.0),
  'X-Pro II': (-4.0, 0.0, 20.0),
  'Sierra': (16.0, 12.0, 8.0),
  'Ludwig': (6.0, 2.0, 0.0),
};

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
    final (name, ps, pc, pb, pw, pn) = presets[filter];
    final (lr, lg, lb) = lifts[name] ?? (0.0, 0.0, 0.0);
    final lift = [lr, lg, lb];
    final sat = s * ps, con = c * pc, warm = w + pw, hue = n + pn;
    final offset = 128 * (1 - con) + (b + pb) * 255;
    final exposure = pow(2, x).toDouble();
    final tone = [1 + .15 * warm, 1 - .15 * hue, 1 - .15 * warm];
    const lum = [.2126, .7152, .0722];
    return [
      for (var r = 0; r < 3; r++) ...[
        for (var k = 0; k < 3; k++) (lum[k] * (1 - sat) + (k == r ? sat : 0)) * con * exposure * tone[r],
        0.0,
        offset * tone[r] + lift[r],
      ],
      0, 0, 0, 1, 0,
    ];
  }
}
