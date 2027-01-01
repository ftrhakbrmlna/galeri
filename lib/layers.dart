import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'draw.dart';

/// Android families that need no bundled font files.
const fonts = [('Modern', 'Inter'), ('Serif', 'serif'), ('Tik', 'monospace'), ('Tulis', 'cursive')];

/// A text or sticker. [pos] is its centre as a fraction of the finished picture.
class Sticker {
  Sticker({this.text, this.image, this.pos = const Offset(.5, .5), this.scale = 1});
  final String? text;
  final ui.Image? image;
  Offset pos;
  double scale, angle = 0;
  int font = 0;
  Color color = CupertinoColors.white;
}

/// Used for both the preview and the saved file, so they always match.
void paintLayers(Canvas canvas, Size size, List<Sticker> layers, [Sticker? selected]) {
  for (final l in layers) {
    canvas.save();
    canvas.translate(l.pos.dx * size.width, l.pos.dy * size.height);
    canvas.rotate(l.angle);
    Size drawn;
    final img = l.image;
    if (img != null) {
      final w = size.width * .3 * l.scale;
      drawn = Size(w, w * img.height / img.width);
      canvas.drawImageRect(
          img,
          Offset.zero & Size(img.width.toDouble(), img.height.toDouble()),
          Rect.fromCenter(center: Offset.zero, width: drawn.width, height: drawn.height),
          Paint()..filterQuality = FilterQuality.high);
    } else {
      final t = TextPainter(
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        text: TextSpan(
          text: l.text,
          style: TextStyle(
              fontFamily: fonts[l.font].$2,
              fontSize: size.width * .09 * l.scale,
              fontWeight: FontWeight.w600,
              color: l.color),
        ),
      )..layout();
      drawn = t.size;
      t.paint(canvas, Offset(-t.width / 2, -t.height / 2));
      t.dispose();
    }
    if (l == selected) {
      canvas.drawRect(
          Rect.fromCenter(center: Offset.zero, width: drawn.width, height: drawn.height),
          Paint()
            ..style = PaintingStyle.stroke
            ..color = const Color(0xFFFFB800));
    }
    canvas.restore();
  }
}

class LayerPainter extends CustomPainter {
  LayerPainter(this.strokes, this.layers, this.selected, this.lasso);
  final List<Stroke> strokes;
  final List<Sticker> layers;
  final Sticker? selected;
  final List<Offset> lasso;
  @override
  void paint(Canvas canvas, Size size) {
    paintStrokes(canvas, size, strokes);
    paintLayers(canvas, size, layers, selected);
    if (lasso.length > 1) {
      canvas.drawPath(
          Path()..addPolygon([for (final p in lasso) Offset(p.dx * size.width, p.dy * size.height)], false),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = const Color(0xFFFFB800));
    }
  }

  @override
  bool shouldRepaint(LayerPainter old) => true;
}
