import 'dart:math';
import 'dart:ui';

const brushes = [
  'Pulpen', 'Spidol', 'Stabilo', 'Pensil', 'Neon', 'Kaligrafi', 'Putus-putus', 'Titik', 'Semprot', 'Penghapus',
];

/// One finger stroke. Positions and width are fractions of the finished picture,
/// so the preview and the saved file match.
class Stroke {
  Stroke(this.brush, this.color, this.width, Offset start) : points = [start];
  final int brush;
  final Color color;
  final double width;
  final List<Offset> points;
}

// shortcut: every stroke is repainted on each frame; cache finished ones in a Picture if long drawings lag.
void paintStrokes(Canvas canvas, Size size, List<Stroke> strokes) {
  if (strokes.isEmpty) return;
  // Own layer, so the eraser removes drawing and never the photo.
  canvas.saveLayer(Offset.zero & size, Paint());
  canvas.clipRect(Offset.zero & size);
  for (final s in strokes) {
    _stroke(canvas, size, s);
  }
  canvas.restore();
}

void _stroke(Canvas canvas, Size size, Stroke s) {
  final w = s.width * size.width;
  final points = [for (final p in s.points) Offset(p.dx * size.width, p.dy * size.height)];
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (var i = 1; i < points.length; i++) {
    final mid = (points[i - 1] + points[i]) / 2;
    path.quadraticBezierTo(points[i - 1].dx, points[i - 1].dy, mid.dx, mid.dy);
  }
  // The extra hair makes a single tap visible.
  path.lineTo(points.last.dx + w * .02, points.last.dy);

  Paint pen(double width, {Color? color, StrokeCap cap = StrokeCap.round}) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = cap
    ..strokeJoin = StrokeJoin.round
    ..color = color ?? s.color;

  void walk(double step, void Function(Offset) visit) {
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d <= m.length; d += step) {
        visit(m.getTangentForOffset(d)!.position);
      }
    }
  }

  // Same seed on every repaint, so grain and spray do not flicker.
  final random = Random(7);
  void scatter(double step, int count, double radius, double dot, double alpha) {
    final dots = <Offset>[];
    walk(step, (p) {
      for (var i = 0; i < count; i++) {
        dots.add(p + Offset.fromDirection(random.nextDouble() * 2 * pi, sqrt(random.nextDouble()) * radius));
      }
    });
    canvas.drawPoints(PointMode.points, dots, pen(dot, color: s.color.withValues(alpha: alpha)));
  }

  switch (s.brush) {
    case 0: // Pulpen
      canvas.drawPath(path, pen(w));
    case 1: // Spidol
      canvas.drawPath(path, pen(w * 2, cap: StrokeCap.square));
    case 2: // Stabilo
      canvas.drawPath(path, pen(w * 3.5, color: s.color.withValues(alpha: .4), cap: StrokeCap.square));
    case 3: // Pensil
      scatter(w * .25, 4, w * .7, w * .25, .7);
    case 4: // Neon
      canvas.drawPath(path, pen(w * 2.2)..maskFilter = MaskFilter.blur(BlurStyle.normal, w));
      canvas.drawPath(path, pen(w * .6, color: const Color(0xFFFFFFFF)));
    case 5: // Kaligrafi: a slanted flat nib
      for (var k = -4; k <= 4; k++) {
        canvas.drawPath(path.shift(Offset(k * w / 5, -k * w / 5)), pen(w * .4));
      }
    case 6: // Putus-putus
      for (final m in path.computeMetrics()) {
        for (var d = 0.0; d < m.length; d += w * 4) {
          canvas.drawPath(m.extractPath(d, d + w * 2), pen(w));
        }
      }
    case 7: // Titik
      walk(w * 2.5, (p) => canvas.drawCircle(p, w * .8, Paint()..color = s.color));
    case 8: // Semprot
      scatter(w * .5, 12, w * 2.5, w * .3, .8);
    default: // Penghapus
      canvas.drawPath(path, pen(w * 3)..blendMode = BlendMode.clear);
  }
}
