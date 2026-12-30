import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'edit_model.dart';
import 'loading.dart';
import 'store.dart';
import 'ui.dart';

class EditPage extends StatefulWidget {
  const EditPage(this.asset, {super.key});
  final AssetEntity asset;
  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  ui.Image? image;
  Edit e = const Edit();
  final history = <Edit>[];
  bool saving = false;
  int? corner;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async => report(context, () async {
        final file = await widget.asset.originFile;
        final buffer = await ui.ImmutableBuffer.fromUint8List(await file!.readAsBytes());
        // Longest side is capped so low-end phones do not run out of memory.
        final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
          if (max(w, h) <= 3000) return const ui.TargetImageSize();
          return w >= h ? const ui.TargetImageSize(width: 3000) : const ui.TargetImageSize(height: 3000);
        });
        final frame = await codec.getNextFrame();
        codec.dispose();
        if (!mounted) return frame.image.dispose();
        setState(() => image = frame.image);
      });

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  void remember() => history.add(e);
  void change(Edit next) => setState(() {
        remember();
        e = next;
      });

  Future<void> save() async {
    final img = image!;
    setState(() => saving = true);
    await report(context, () async {
      final side = e.turns.isOdd;
      final rw = (side ? img.height : img.width).toDouble(), rh = (side ? img.width : img.height).toDouble();
      final w = max(1, (e.crop.width * rw).round()), h = max(1, (e.crop.height * rh).round());
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..translate(-e.crop.left * rw, -e.crop.top * rh)
        ..translate(rw / 2, rh / 2)
        ..scale(e.flip ? -1 : 1, 1)
        ..rotate(e.turns * pi / 2)
        ..translate(-img.width / 2, -img.height / 2)
        ..drawImage(img, Offset.zero, Paint()
          ..colorFilter = ColorFilter.matrix(e.matrix)
          ..filterQuality = FilterQuality.high);
      final picture = recorder.endRecording();
      final out = await picture.toImage(w, h);
      final data = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
      out.dispose();
      picture.dispose();
      final jpeg = await files.invokeMethod<Uint8List>('jpeg', {'rgba': data!.buffer.asUint8List(), 'w': w, 'h': h});
      // Always a new file; the original is never touched.
      await PhotoManager.editor.saveImage(jpeg!, filename: 'edit_${DateTime.now().millisecondsSinceEpoch}.jpg');
      reload.value++;
      if (mounted) Navigator.pop(context);
    });
    if (mounted) setState(() => saving = false);
  }

  void dragStart(Offset p) {
    remember();
    final c = e.crop;
    final points = [c.topLeft, c.topRight, c.bottomLeft, c.bottomRight];
    var best = 0;
    for (var i = 1; i < 4; i++) {
      if ((points[i] - p).distance < (points[best] - p).distance) best = i;
    }
    // Far from every corner means: move the whole frame.
    corner = (points[best] - p).distance < .15 ? best : null;
  }

  void drag(Offset d) {
    var c = e.crop;
    if (corner == null) {
      c = c.shift(Offset(d.dx.clamp(-c.left, 1 - c.right), d.dy.clamp(-c.top, 1 - c.bottom)));
    } else {
      final left = corner!.isEven, top = corner! < 2;
      c = Rect.fromLTRB(
        left ? (c.left + d.dx).clamp(0, c.right - .1) : c.left,
        top ? (c.top + d.dy).clamp(0, c.bottom - .1) : c.top,
        left ? c.right : (c.right + d.dx).clamp(c.left + .1, 1),
        top ? c.bottom : (c.bottom + d.dy).clamp(c.top + .1, 1),
      );
    }
    setState(() => e = e.copy(crop: c));
  }

  Widget preview(ui.Image img) {
    final ratio = e.turns.isOdd ? img.height / img.width : img.width / img.height;
    return Center(
      child: AspectRatio(
        aspectRatio: ratio,
        child: LayoutBuilder(builder: (context, box) {
          Offset norm(Offset p) => Offset(p.dx / box.maxWidth, p.dy / box.maxHeight);
          return GestureDetector(
            onPanStart: (d) => dragStart(norm(d.localPosition)),
            onPanUpdate: (d) => drag(norm(d.delta)),
            child: CustomPaint(
              foregroundPainter: CropPainter(e.crop),
              child: ColorFiltered(
                colorFilter: ColorFilter.matrix(e.matrix),
                child: Transform.flip(
                  flipX: e.flip,
                  child: RotatedBox(quarterTurns: e.turns, child: RawImage(image: img, fit: BoxFit.fill)),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget button(IconData icon, VoidCallback? onTap) =>
      CupertinoButton(onPressed: onTap, child: Icon(icon, size: 28));

  Widget slider(String label, double value, double min, double max, Edit Function(double) set) => Row(children: [
        SizedBox(width: 90, child: Text(label, style: const TextStyle(fontSize: 14))),
        Expanded(
          child: CupertinoSlider(
              value: value,
              min: min,
              max: max,
              onChangeStart: (_) => remember(),
              onChanged: (v) => setState(() => e = set(v))),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final img = image;
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: const Text('Edit'),
        trailing: saving
            ? const CupertinoActivityIndicator()
            : CupertinoButton(padding: EdgeInsets.zero, onPressed: img == null ? null : save, child: const Text('Simpan')),
      ),
      child: SafeArea(
        child: img == null
            ? const Shimmer()
            : Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  Expanded(child: preview(img)),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    button(CupertinoIcons.rotate_right,
                        () => change(e.copy(turns: (e.turns + (e.flip ? 3 : 1)) % 4, crop: const Edit().crop))),
                    button(CupertinoIcons.arrow_right_arrow_left,
                        () => change(e.copy(flip: !e.flip, crop: const Edit().crop))),
                    button(CupertinoIcons.arrow_uturn_left,
                        history.isEmpty ? null : () => setState(() => e = history.removeLast())),
                    CupertinoButton(onPressed: () => change(const Edit()), child: const Text('Reset')),
                  ]),
                  CupertinoSlidingSegmentedControl<int>(
                    groupValue: e.filter,
                    onValueChanged: (v) => change(e.copy(filter: v)),
                    children: {
                      for (final (i, name) in ['Asli', 'Mono', 'Hangat', 'Dingin', 'Pudar'].indexed)
                        i: Text(name, style: const TextStyle(fontSize: 13)),
                    },
                  ),
                  slider('Kecerahan', e.b, -.3, .3, (v) => e.copy(b: v)),
                  slider('Kontras', e.c, .5, 1.5, (v) => e.copy(c: v)),
                  slider('Saturasi', e.s, 0, 2, (v) => e.copy(s: v)),
                ]),
              ),
      ),
    );
  }
}

class CropPainter extends CustomPainter {
  CropPainter(this.crop);
  final Rect crop;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTRB(crop.left * size.width, crop.top * size.height, crop.right * size.width,
        crop.bottom * size.height);
    canvas.drawPath(
        Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRect(r)),
        Paint()..color = const Color(0x99000000));
    canvas.drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = CupertinoColors.white);
    for (final p in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
      canvas.drawCircle(p, 8, Paint()..color = CupertinoColors.white);
    }
  }

  @override
  bool shouldRepaint(CropPainter old) => old.crop != crop;
}
