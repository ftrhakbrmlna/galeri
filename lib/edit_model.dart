import 'dart:ui';

class Edit {
  const Edit({this.turns = 0, this.flip = false, this.b = 0, this.c = 1, this.s = 1, this.filter = 0,
      this.crop = const Rect.fromLTWH(0, 0, 1, 1)});
  final int turns, filter;
  final bool flip;
  final double b, c, s;
  final Rect crop;

  Edit copy({int? turns, bool? flip, double? b, double? c, double? s, int? filter, Rect? crop}) => Edit(
      turns: turns ?? this.turns, flip: flip ?? this.flip, b: b ?? this.b, c: c ?? this.c, s: s ?? this.s,
      filter: filter ?? this.filter, crop: crop ?? this.crop);

  /// Filters: 0 original, 1 mono, 2 warm, 3 cool, 4 faded.
  List<double> get matrix {
    final sat = filter == 1 ? 0.0 : s;
    final con = filter == 4 ? c * .8 : c;
    final offset = 128 * (1 - con) + (b + (filter == 4 ? .08 : 0)) * 255;
    const lum = [.2126, .7152, .0722];
    final gain = [filter == 2 ? 1.1 : (filter == 3 ? .9 : 1.0), 1.0, filter == 2 ? .9 : (filter == 3 ? 1.1 : 1.0)];
    return [
      for (var r = 0; r < 3; r++) ...[
        for (var k = 0; k < 3; k++) (lum[k] * (1 - sat) + (k == r ? sat : 0)) * con * gain[r],
        0.0,
        offset * gain[r],
      ],
      0, 0, 0, 1, 0,
    ];
  }
}
