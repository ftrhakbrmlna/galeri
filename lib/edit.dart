import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'detail.dart';
import 'color.dart';
import 'draw.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'edit_model.dart';
import 'layers.dart';
import 'motion.dart';
import 'loading.dart';
import 'store.dart';
import 'batch.dart';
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
  bool peek = false;
  bool saving = false;
  int? corner;
  final layers = <Sticker>[];
  final strokes = <Stroke>[], undone = <Stroke>[];
  int brush = 0;
  int? finger; // pointer that is drawing
  Color ink = const Color(0xFFFF453A);
  double thickness = .012;

  // Crop ratio as (width, height) in portrait; (0, 0) is free and (-1, -1) the photo's own.
  static const ratios = {
    'Bebas': (0, 0), 'Asli': (-1, -1), '1:1': (1, 1), '9:16': (9, 16), '4:5': (4, 5),
    '5:7': (5, 7), '3:4': (3, 4), '3:5': (3, 5), '2:3': (2, 3),
  };
  String aspect = 'Bebas';
  bool landscape = false;

  double get imageRatio => e.turns.isOdd ? image!.height / image!.width : image!.width / image!.height;

  /// Wanted width / height in pixels, or null when the crop is free.
  double? get target {
    final (a, b) = ratios[aspect]!;
    if (a == 0) return null;
    var r = a < 0 ? imageRatio : a / b;
    if (r != 1 && (r > 1) != landscape) r = 1 / r;
    return r;
  }

  void applyRatio() {
    final t = target;
    if (t == null) return;
    final n = t / imageRatio;
    final w = n >= 1 ? 1.0 : n, h = n >= 1 ? 1 / n : 1.0;
    change(e.copy(crop: Rect.fromLTWH((1 - w) / 2, (1 - h) / 2, w, h)));
  }

  ui.Image? detailed;
  late String detailKey = wanted;
  bool working = false;

  String get wanted => '${e.hi} ${e.lo} ${e.sharp} ${e.def} ${e.mix} ${e.point} ${e.ph} ${e.ps} ${e.pl}';
  Float32List? get table => colorTable(e.mix, e.point, e.ph, e.ps, e.pl);
  bool get hasDetail => e.hi != 0 || e.lo != 0 || e.sharp != 0 || e.def != 0 || table != null;

  int band = 0;
  bool pointTab = false;
  final shot = GlobalKey();

  // Reads the colour under the finger from what is on screen.
  Future<void> pickColor(Offset at) async {
    final box = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final picture = await box.toImage();
    final data = await picture.toByteData(format: ui.ImageByteFormat.rawRgba);
    final x = at.dx.round().clamp(0, picture.width - 1), y = at.dy.round().clamp(0, picture.height - 1);
    final i = (y * picture.width + x) * 4;
    picture.dispose();
    final hue = hueOf(data!.getUint8(i) / 255, data.getUint8(i + 1) / 255, data.getUint8(i + 2) / 255);
    if (mounted) change(e.copy(point: hue.round() % 360, ph: 0, ps: 0, pl: 0));
  }

  Widget colorSlider(String label, double value, Edit Function(double) next) => SizedBox(
        height: 32,
        child: Row(children: [
          SizedBox(width: 104, child: Text(label, style: const TextStyle(fontSize: 14))),
          Expanded(
            child: CupertinoSlider(
                value: value,
                min: -1,
                max: 1,
                onChangeStart: (_) => remember(),
                onChanged: (v) => setState(() => e = next(v))),
          ),
        ]),
      );

  List<double> mixed(int channel, double v) => [...e.mix]..[band * 3 + channel] = v;

  Widget dot(Color color, bool on) => Container(
        width: 28,
        height: 28,
        margin: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: on ? CupertinoColors.white : const Color(0x00000000), width: 3)),
      );

  Widget colors() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          CupertinoSlidingSegmentedControl<bool>(
            groupValue: pointTab,
            onValueChanged: (v) => setState(() => pointTab = v!),
            children: const {false: Text('Pencampur'), true: Text('Titik Warna')},
          ),
          const SizedBox(height: 6),
          if (!pointTab) ...[
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < 8; i++)
                GestureDetector(
                  onTap: () => setState(() => band = i),
                  child: dot(HSLColor.fromAHSL(1, bandHues[i].toDouble(), .85, .55).toColor(), i == band),
                ),
            ]),
            colorSlider('Rona', e.mix[band * 3], (v) => e.copy(mix: mixed(0, v))),
            colorSlider('Saturasi', e.mix[band * 3 + 1], (v) => e.copy(mix: mixed(1, v))),
            colorSlider('Luminans', e.mix[band * 3 + 2], (v) => e.copy(mix: mixed(2, v))),
          ] else if (e.point == null)
            const Text('Ketuk warna pada foto')
          else ...[
            dot(HSLColor.fromAHSL(1, e.point!.toDouble(), .85, .55).toColor(), true),
            colorSlider('Rona', e.ph, (v) => e.copy(ph: v)),
            colorSlider('Saturasi', e.ps, (v) => e.copy(ps: v)),
            colorSlider('Luminans', e.pl, (v) => e.copy(pl: v)),
          ],
        ]),
      );

  Future<ui.Image> applyDetail(ui.Image src, int maxSide) async {
    final k = min(1.0, maxSide / max(src.width, src.height));
    final w = (src.width * k).round(), h = (src.height * k).round();
    final values = (e.hi, e.lo, e.sharp, e.def);
    final colorsTable = table;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(src, Offset.zero & Size(src.width.toDouble(), src.height.toDouble()),
        Offset.zero & Size(w.toDouble(), h.toDouble()), Paint()..filterQuality = FilterQuality.medium);
    final picture = recorder.endRecording();
    final scaled = await picture.toImage(w, h);
    picture.dispose();
    final data = await scaled.toByteData(format: ui.ImageByteFormat.rawRgba);
    scaled.dispose();
    final out = await compute(
        process, ((data!.buffer.asUint8List(), w, h, values.$1, values.$2, values.$3, values.$4), colorsTable));
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(out, w, h, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  // Preview of the pixel adjustments on a smaller copy; runs again if the sliders moved meanwhile.
  Future<void> refresh() async {
    if (working) return;
    working = true;
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    final key = wanted;
    final next = hasDetail ? await applyDetail(image!, 1000) : null;
    working = false;
    if (!mounted) return next?.dispose();
    final old = detailed;
    setState(() {
      detailed = next;
      detailKey = key;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  Sticker? selected;
  List<Offset> lasso = [];
  bool lassoOn = false;
  double baseScale = 1, baseAngle = 0;
  bool get dirty => history.isNotEmpty || layers.isNotEmpty || strokes.isNotEmpty;
  final future = <Edit>[];
  int mode = 0, tool = 1; // mode: 0 adjust, 1 filter, 2 crop, 3 text, 4 colour, 5 draw
  final toolScroll = ScrollController(initialScrollOffset: 82);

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
        setState(() {
          image = frame.image;
          landscape = frame.image.width > frame.image.height;
        });
      });

  @override
  void dispose() {
    image?.dispose();
    toolScroll.dispose();
    detailed?.dispose();
    for (final l in layers) {
      l.image?.dispose();
    }
    super.dispose();
  }

  void remember() {
    history.add(e);
    future.clear();
  }

  void undo() => setState(() {
        if (mode == 5) return undone.add(strokes.removeLast());
        aspect = 'Bebas';
        future.add(e);
        e = history.removeLast();
      });
  void redo() => setState(() {
        if (mode == 5) return strokes.add(undone.removeLast());
        aspect = 'Bebas';
        history.add(e);
        e = future.removeLast();
      });

  Future<void> cancel() async {
    if (dirty && await choose(context, 'Buang perubahan?', {'Buang': true}) != true) return;
    if (mounted) Navigator.pop(context);
  }
  void change(Edit next) => setState(() {
        remember();
        e = next;
      });

  // Zoom needed so a tilted photo still fills its frame.
  double cover(ui.Image img) {
    final a = e.angle.abs() * pi / 180;
    final r = img.width / img.height;
    return cos(a) + sin(a) * max(r, 1 / r);
  }

  Future<ui.Image> render({bool withLayers = false}) async {
    final processed = hasDetail ? await applyDetail(image!, 3000) : null;
    final img = processed ?? image!;
    final side = e.turns.isOdd;
    final rw = (side ? img.height : img.width).toDouble(), rh = (side ? img.width : img.height).toDouble();
    final w = max(1, (e.crop.width * rw).round()), h = max(1, (e.crop.height * rh).round());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..save()
      ..translate(-e.crop.left * rw, -e.crop.top * rh)
      ..translate(rw / 2, rh / 2)
      ..rotate(e.angle * pi / 180)
      ..scale(cover(img))
      ..scale(e.flip ? -1 : 1, 1)
      ..rotate(e.turns * pi / 2)
      ..translate(-img.width / 2, -img.height / 2)
      ..drawImage(img, Offset.zero, Paint()
        ..colorFilter = ColorFilter.matrix(e.matrix)
        ..filterQuality = FilterQuality.high)
      ..restore();
    if (withLayers) {
      paintStrokes(canvas, Size(w.toDouble(), h.toDouble()), strokes);
      paintLayers(canvas, Size(w.toDouble(), h.toDouble()), layers);
    }
    final picture = recorder.endRecording();
    final out = await picture.toImage(w, h);
    picture.dispose();
    processed?.dispose();
    return out;
  }

  Future<void> save() async {
    final mode = await choose(context, 'Simpan foto', {
      'Simpan sebagai salinan': 1,
      'Simpan (ganti foto asli)': 2,
      'Salinan + jadikan template warna': 3,
    });
    if (mode == null || !mounted) return;
    if (mode == 2 && !(await files.invokeMethod<bool>('allowed') ?? false)) {
      await files.invokeMethod('request');
      return;
    }
    if (!mounted) return;
    setState(() => saving = true);
    await report(context, () async {
      if (mode == 3) await saveTemplate(e);
      final out = await render(withLayers: true);
      final data = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
      final jpeg = await files.invokeMethod<Uint8List>(
          'jpeg', {'rgba': data!.buffer.asUint8List(), 'w': out.width, 'h': out.height});
      out.dispose();
      final a = widget.asset;
      final folder = a.relativePath;
      final base = (a.title ?? 'foto').replaceAll(RegExp(r'\.[^.]*$'), '');
      final saved = await PhotoManager.editor.saveImage(jpeg!,
          filename: mode == 2 ? '$base.jpg' : 'edit_${DateTime.now().millisecondsSinceEpoch}.jpg',
          relativePath: folder == null || folder.startsWith('/') ? null : folder);
      if (mode == 2) {
        // The new photo takes over favorite and albums; the original goes to the bin, not to oblivion.
        if (favorites.value.contains(a.id)) favorites.value = {...favorites.value, saved.id};
        if (captions[a.id] != null) captions[saved.id] = captions[a.id]!;
        for (final ids in albums.values) {
          if (ids.contains(a.id)) ids.add(saved.id);
        }
        await moveToTrash(a);
      }
      reload.value++;
      if (mounted) Navigator.pop(context);
    });
    if (mounted) setState(() => saving = false);
  }

  void add(Sticker l) => setState(() {
        layers.add(l);
        selected = l;
      });

  /// Turns the area drawn with the finger into a movable sticker.
  Future<void> cutLasso() async {
    final points = lasso;
    setState(() {
      lasso = [];
      lassoOn = false;
    });
    if (points.length < 3) return;
    final full = await render();
    final size = Size(full.width.toDouble(), full.height.toDouble());
    final path = Path()..addPolygon([for (final p in points) Offset(p.dx * size.width, p.dy * size.height)], true);
    final bounds = path.getBounds().intersect(Offset.zero & size);
    if (bounds.width >= 8 && bounds.height >= 8) {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..translate(-bounds.left, -bounds.top)
        ..clipPath(path)
        ..drawImage(full, Offset.zero, Paint());
      final picture = recorder.endRecording();
      final sticker = await picture.toImage(bounds.width.round(), bounds.height.round());
      picture.dispose();
      if (mounted) {
        add(Sticker(
            image: sticker,
            pos: Offset(bounds.center.dx / size.width, bounds.center.dy / size.height),
            scale: bounds.width / size.width / .3));
      }
    }
    full.dispose();
  }

  Widget overlay(Size size, Widget child) {
    final active = mode == 3;
    Offset norm(Offset p) => Offset(p.dx / size.width, p.dy / size.height);
    final gestures = GestureDetector(
      onScaleStart: !active
          ? null
          : (d) {
              if (lassoOn) {
                lasso = [norm(d.localFocalPoint)];
                return;
              }
              final at = norm(d.localFocalPoint);
              // Nearest item under the finger; a second finger keeps the current one.
              final near = [...layers]..sort((a, b) => (a.pos - at).distance.compareTo((b.pos - at).distance));
              if (d.pointerCount == 1 && near.isNotEmpty) setState(() => selected = near.first);
              baseScale = selected?.scale ?? 1;
              baseAngle = selected?.angle ?? 0;
            },
      onScaleUpdate: !active
          ? null
          : (d) => setState(() {
                if (lassoOn) {
                  lasso = [...lasso, norm(d.localFocalPoint)];
                  return;
                }
                final l = selected;
                if (l == null) return;
                l.pos += norm(d.focalPointDelta);
                l.scale = (baseScale * d.scale).clamp(.2, 8.0);
                l.angle = baseAngle + d.rotation;
              }),
      onScaleEnd: !active || !lassoOn ? null : (_) => cutLasso(),
      onTapUp: mode == 4 && pointTab ? (d) => pickColor(d.localPosition) : null,
      child: CustomPaint(
          foregroundPainter: LayerPainter(strokes, layers, active ? selected : null, lasso),
          child: RepaintBoundary(key: shot, child: child)),
    );
    // Raw pointers, so a line starts exactly where the finger lands.
    void lift(PointerEvent d) {
      if (d.pointer == finger) finger = null;
    }

    return Listener(
      onPointerDown: (d) {
        if (mode != 5 || finger != null) return;
        finger = d.pointer;
        setState(() {
          undone.clear();
          strokes.add(Stroke(brush, ink, thickness, norm(d.localPosition)));
        });
      },
      onPointerMove: (d) {
        if (d.pointer != finger || strokes.isEmpty) return;
        setState(() => strokes.last.points.add(norm(d.localPosition)));
      },
      onPointerUp: lift,
      onPointerCancel: lift,
      child: gestures,
    );
  }

  Future<void> addText() async {
    var text = '';
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: const Text('Teks'),
        content: CupertinoTextField(autofocus: true, maxLines: 3, minLines: 1, onChanged: (v) => text = v),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          CupertinoDialogAction(onPressed: () => Navigator.pop(c, true), child: const Text('Tambah')),
        ],
      ),
    );
    if (ok == true && text.trim().isNotEmpty && mounted) add(Sticker(text: text.trim()));
  }

  Future<void> addEmoji() async {
    const all = ['😀 Senang', '😂 Tertawa', '😍 Suka', '😎 Keren', '❤️ Hati', '✨ Kilau', '🔥 Api', '🌸 Bunga'];
    final emoji = await choose(context, 'Stiker', {for (final x in all) x: x.split(' ').first});
    if (emoji != null && mounted) add(Sticker(text: emoji, scale: 2));
  }

  // Any photo can be a sticker; a transparent PNG keeps its shape.
  Future<void> addPhoto() async {
    final photos = library.where((a) => a.type == AssetType.image && !hidden.contains(a.id)).toList();
    final asset = await showCupertinoModalPopup<AssetEntity>(
      context: context,
      builder: (c) => Container(
        height: 360,
        color: const Color(0xFF1C1C1E),
        child: GridView.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4, mainAxisSpacing: 2, crossAxisSpacing: 2),
          itemCount: photos.length,
          itemBuilder: (_, i) => GestureDetector(onTap: () => Navigator.pop(c, photos[i]), child: thumb(photos[i])),
        ),
      ),
    );
    if (asset == null || !mounted) return;
    await report(context, () async {
      final bytes = await (await asset.originFile)!.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1000);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (mounted) add(Sticker(image: frame.image));
    });
  }

  Widget swatches(Color current, void Function(Color) use) =>
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final c in const [0xFFFFFFFF, 0xFF000000, 0xFFFF453A, 0xFFFFD60A, 0xFF32D74B, 0xFF0A84FF, 0xFFFF64D2])
          GestureDetector(
            onTap: () => setState(() => use(Color(c))),
            child: Container(
              width: 28,
              height: 28,
              margin: const EdgeInsets.symmetric(horizontal: 5),
              decoration: BoxDecoration(
                  color: Color(c),
                  shape: BoxShape.circle,
                  border: Border.all(color: current == Color(c) ? yellow : CupertinoColors.systemGrey, width: 2)),
            ),
          ),
      ]);

  Widget doodle() => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final (i, name) in brushes.indexed)
                GestureDetector(
                  onTap: () => setState(() => brush = i),
                  child: Container(
                    alignment: Alignment.center,
                    margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                        color: brush == i ? const Color(0xFF48484A) : null, borderRadius: BorderRadius.circular(20)),
                    child: Text(name, style: TextStyle(fontSize: 15, color: brush == i ? yellow : CupertinoColors.white)),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        swatches(ink, (c) => ink = c),
        const SizedBox(height: 6),
        Row(children: [
          const SizedBox(width: 16),
          Expanded(
            child: CupertinoSlider(
              value: thickness,
              min: .004,
              max: .04,
              activeColor: yellow,
              onChanged: (v) => setState(() => thickness = v),
            ),
          ),
          button(
              CupertinoIcons.trash,
              strokes.isEmpty
                  ? null
                  : () async {
                      if (await choose(context, 'Hapus semua coretan?', {'Hapus': true}) != true || !mounted) return;
                      setState(() {
                        strokes.clear();
                        undone.clear();
                      });
                    }),
          const SizedBox(width: 8),
        ]),
      ]);

  Widget decorate() => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          button(CupertinoIcons.textformat, addText),
          button(CupertinoIcons.smiley, addEmoji),
          button(CupertinoIcons.photo, addPhoto),
          button(CupertinoIcons.lasso, () => setState(() => lassoOn = !lassoOn),
              lassoOn ? yellow : CupertinoColors.white),
          button(
              CupertinoIcons.trash,
              selected == null
                  ? null
                  : () => setState(() {
                        layers.remove(selected);
                        selected = null;
                      })),
        ]),
        if (lassoOn) const Text('Lingkari bagian foto dengan jari', style: TextStyle(fontSize: 17)),
        if (selected?.text != null) ...[
          CupertinoSlidingSegmentedControl<int>(
            groupValue: selected!.font,
            onValueChanged: (v) => setState(() => selected!.font = v!),
            children: {
              for (final (i, f) in fonts.indexed)
                i: Text(f.$1, style: TextStyle(fontFamily: f.$2, fontSize: 18))
            },
          ),
          const SizedBox(height: 8),
          swatches(selected!.color, (c) => selected!.color = c),
        ],
      ]);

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
    } else if (target != null) {
      // Locked ratio: the opposite corner stays put.
      final n = target! / imageRatio;
      final left = corner!.isEven, top = corner! < 2;
      final ax = left ? c.right : c.left, ay = top ? c.bottom : c.top;
      final gx = left ? -d.dx : d.dx, gy = (top ? -d.dy : d.dy) * n;
      final most = min(left ? ax : 1 - ax, (top ? ay : 1 - ay) * n);
      final w = (c.width + (gx.abs() > gy.abs() ? gx : gy)).clamp(min(.1, most), most).toDouble(), h = w / n;
      c = Rect.fromLTWH(left ? ax - w : ax, top ? ay - h : ay, w, h);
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

  static const yellow = Color(0xFFFFB800);

  Widget picture(ui.Image img) => ClipRect(
        child: Transform.rotate(
          angle: e.angle * pi / 180,
          child: Transform.scale(
            scale: cover(img),
            child: ColorFiltered(
              colorFilter: peek
                  ? const ColorFilter.mode(Color(0x00000000), BlendMode.dst)
                  : ColorFilter.matrix(e.matrix),
              child: Transform.flip(
                flipX: e.flip,
                child: RotatedBox(quarterTurns: e.turns, child: RawImage(image: peek ? image : img, fit: BoxFit.fill)),
              ),
            ),
          ),
        ),
      );

  // Crop mode shows the whole photo with the frame; other modes show only the cropped part.
  Widget preview(ui.Image img) {
    final full = e.turns.isOdd ? img.height / img.width : img.width / img.height;
    final cropping = mode == 2;
    return Center(
      child: AspectRatio(
        aspectRatio: cropping ? full : full * e.crop.width / e.crop.height,
        child: LayoutBuilder(builder: (context, box) {
          Offset norm(Offset p) => Offset(p.dx / box.maxWidth, p.dy / box.maxHeight);
          if (cropping) {
            return GestureDetector(
              onPanStart: (d) => dragStart(norm(d.localPosition)),
              onPanUpdate: (d) => drag(norm(d.delta)),
              child: CustomPaint(foregroundPainter: CropPainter(e.crop), child: picture(img)),
            );
          }
          final w = box.maxWidth / e.crop.width, h = box.maxHeight / e.crop.height;
          final cut = ClipRect(
            child: Stack(children: [
              Positioned(left: -e.crop.left * w, top: -e.crop.top * h, width: w, height: h, child: picture(img)),
            ]),
          );
          // While held, text, stickers and drawings are hidden too.
          return peek ? cut : overlay(box.biggest, cut);
        }),
      ),
    );
  }

  Widget button(IconData icon, VoidCallback? onTap, [Color color = CupertinoColors.white]) => CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        onPressed: onTap,
        child: Icon(icon, size: 36, color: onTap == null ? CupertinoColors.systemGrey : color),
      );

  static const tools = [
    ('Otomatis', CupertinoIcons.wand_stars),
    ('Pencahayaan', CupertinoIcons.plus_slash_minus),
    ('Sorotan', CupertinoIcons.sun_max_fill),
    ('Bayangan', CupertinoIcons.moon_fill),
    ('Kontras', CupertinoIcons.circle_lefthalf_fill),
    ('Kecerahan', CupertinoIcons.sun_max),
    ('Saturasi', CupertinoIcons.drop),
    ('Kehangatan', CupertinoIcons.thermometer),
    ('Semburat', CupertinoIcons.eyedropper),
    ('Ketajaman', CupertinoIcons.triangle),
    ('Definisi', CupertinoIcons.circle_grid_hex),
  ];

  /// -1..1 position of an adjustment (tool 0 is Auto and has none).
  double value(int t) => [0.0, e.x, e.hi, e.lo, (e.c - 1) / .5, e.b / .3, e.s - 1, e.w, e.n, e.sharp, e.def][t];
  Edit withValue(double v) => [
        e,
        e.copy(x: v),
        e.copy(hi: v),
        e.copy(lo: v),
        e.copy(c: 1 + v * .5),
        e.copy(b: v * .3),
        e.copy(s: 1 + v),
        e.copy(w: v),
        e.copy(n: v),
        e.copy(sharp: v),
        e.copy(def: v),
      ][tool];

  /// Exposure from the average brightness of a tiny copy, plus a mild lift.
  Future<void> auto() async {
    final img = image!;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(img, Offset.zero & Size(img.width.toDouble(), img.height.toDouble()),
        const Rect.fromLTWH(0, 0, 32, 32), Paint());
    final small = await recorder.endRecording().toImage(32, 32);
    final d = (await small.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    small.dispose();
    var sum = 0.0;
    for (var i = 0; i < d.lengthInBytes; i += 4) {
      sum += .2126 * d.getUint8(i) + .7152 * d.getUint8(i + 1) + .0722 * d.getUint8(i + 2);
    }
    final mean = sum / 1024 / 255;
    if (mounted) change(e.copy(x: ((.5 - mean) * 1.2).clamp(-.4, .4), c: 1.08, s: 1.12));
  }

  void pick(int t) {
    if (t == 0) {
      auto();
      return;
    }
    setState(() => tool = t);
    toolScroll.animateTo(t * 82.0, duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
  }

  Widget adjust() => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        SizedBox(
          height: 68,
          child: ListView.builder(
            controller: toolScroll,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: (MediaQuery.sizeOf(context).width - 82) / 2),
            itemExtent: 82,
            itemCount: tools.length,
            itemBuilder: (_, t) => GestureDetector(
              onTap: () => pick(t),
              child: Center(
                child: Container(
                  width: 62,
                  height: 62,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: t == 0 ? const Color(0xFF48484A) : null,
                    border: t == 0
                        ? null
                        : Border.all(
                            color: value(t).abs() >= .01
                                ? yellow
                                : (t == tool ? CupertinoColors.white : const Color(0xFFB3B3B3)),
                            width: 2),
                  ),
                  child: value(t).abs() < .01
                      ? Icon(tools[t].$2, size: 36, color: CupertinoColors.white)
                      : Text('${(value(t) * 100).round()}',
                          style: const TextStyle(fontSize: 17, color: CupertinoColors.white)),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => remember(),
          onHorizontalDragUpdate: (d) =>
              setState(() => e = withValue((value(tool) - d.delta.dx / 180).clamp(-1.0, 1.0))),
          child: CustomPaint(size: const Size(double.infinity, 40), painter: RulerPainter(value(tool))),
        ),
      ]);

  Widget filters(ui.Image img) => Center(
        child: SizedBox(
          height: 104,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final (i, (name, _, _, _, _, _)) in presets.indexed)
                GestureDetector(
                  onTap: () => change(e.copy(filter: i)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Column(children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                            border: Border.all(color: i == e.filter ? yellow : const Color(0x00000000), width: 2)),
                        child: ColorFiltered(
                          colorFilter: ColorFilter.matrix(Edit(filter: i).matrix),
                          child: RawImage(image: img, fit: BoxFit.cover),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(name,
                          style: TextStyle(fontSize: 17, color: i == e.filter ? yellow : CupertinoColors.white)),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      );

  void turn(Edit next) {
    aspect = 'Bebas';
    change(next);
  }

  void orient(bool wide) {
    setState(() {
      landscape = wide;
      if (aspect == 'Bebas') aspect = 'Asli';
    });
    applyRatio();
  }

  Widget crop() => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          button(CupertinoIcons.arrow_right_arrow_left,
              () => turn(e.copy(flip: !e.flip, crop: const Edit().crop))),
          button(CupertinoIcons.rotate_right,
              () => turn(e.copy(turns: (e.turns + (e.flip ? 3 : 1)) % 4, crop: const Edit().crop))),
          const SizedBox(width: 24),
          button(CupertinoIcons.device_phone_portrait, () => orient(false),
              landscape ? CupertinoColors.systemGrey : yellow),
          button(CupertinoIcons.device_phone_landscape, () => orient(true),
              landscape ? yellow : CupertinoColors.systemGrey),
        ]),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final entry in ratios.entries)
                GestureDetector(
                  onTap: () {
                    setState(() => aspect = entry.key);
                    applyRatio();
                  },
                  child: Container(
                    alignment: Alignment.center,
                    margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                        color: aspect == entry.key ? const Color(0xFF48484A) : null,
                        borderRadius: BorderRadius.circular(20)),
                    // Numbers swap in landscape: 9:16 becomes 16:9.
                    child: Text(
                        landscape && entry.value.$1 > 0 ? '${entry.value.$2}:${entry.value.$1}' : entry.key,
                        style: const TextStyle(fontSize: 15)),
                  ),
                ),
            ],
          ),
        ),
        Text('${e.angle.round()}°', style: const TextStyle(fontSize: 18, color: yellow)),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => remember(),
          onHorizontalDragUpdate: (d) =>
              setState(() => e = e.copy(angle: (e.angle - d.delta.dx / 4).clamp(-45.0, 45.0))),
          child: CustomPaint(size: const Size(double.infinity, 40), painter: RulerPainter(e.angle / 45)),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final img = image;
    if (img != null && wanted != detailKey) refresh();
    const tabs = [
      ('Sesuaikan', CupertinoIcons.timer),
      ('Filter', CupertinoIcons.color_filter),
      ('Potong', CupertinoIcons.crop_rotate),
      ('Teks', CupertinoIcons.textformat),
      ('Warna', CupertinoIcons.eyedropper_halffull),
      ('Coret', CupertinoIcons.pencil),
    ];
    return CupertinoTheme(
      data: CupertinoTheme.of(context).copyWith(brightness: Brightness.dark),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: CupertinoPageScaffold(
          backgroundColor: CupertinoColors.black,
          child: SafeArea(
            child: DefaultTextStyle(
              style: const TextStyle(fontFamily: 'Inter', color: CupertinoColors.white, fontSize: 22),
              child: Column(children: [
                Row(children: [
                  CupertinoButton(
                      onPressed: cancel,
                      child: const Text('Batal', style: TextStyle(color: CupertinoColors.white))),
                  button(CupertinoIcons.arrow_uturn_left, (mode == 5 ? strokes.isEmpty : history.isEmpty) ? null : undo),
                  button(CupertinoIcons.arrow_uturn_right, (mode == 5 ? undone.isEmpty : future.isEmpty) ? null : redo),
                  const Spacer(),
                  if (dirty)
                    CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          layers.clear();
                          strokes.clear();
                          undone.clear();
                          aspect = 'Bebas';
                          selected = null;
                          change(const Edit());
                        },
                        child: const Text('Reset', style: TextStyle(color: CupertinoColors.white))),
                  saving
                      ? const Padding(padding: EdgeInsets.all(16), child: CupertinoActivityIndicator())
                      : CupertinoButton(
                          onPressed: img == null || !dirty ? null : save,
                          child: Text('Selesai',
                              style: TextStyle(
                                  color: !dirty ? CupertinoColors.systemGrey : yellow,
                                  fontWeight: FontWeight.w600))),
                ]),
                if (img == null)
                  const Expanded(child: Shimmer())
                else ...[
                  Expanded(
                    child: Stack(alignment: Alignment.bottomCenter, children: [
                      Padding(padding: const EdgeInsets.all(12), child: GestureDetector(
                        onLongPressStart: mode == 5 || mode == 2 ? null : (_) => setState(() => peek = true),
                        onLongPressEnd: mode == 5 || mode == 2 ? null : (_) => setState(() => peek = false),
                        child: preview(detailed ?? img),
                      )),
                      if (mode == 0)
                        Container(
                          margin: const EdgeInsets.only(bottom: 20),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(color: const Color(0xFF2C2C2E), borderRadius: BorderRadius.circular(5)),
                          child: Text(tools[tool].$1.toUpperCase(),
                              style: const TextStyle(fontSize: 18, letterSpacing: 1.2)),
                        ),
                    ]),
                  ),
                  SizedBox(
                    height: 184,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: KeyedSubtree(
                          key: ValueKey(mode), child: [adjust(), filters(img), crop(), decorate(), colors(), doodle()][mode]),
                    ),
                  ),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    for (final (i, (name, icon)) in tabs.indexed)
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => setState(() => mode = i),
                        child: Column(children: [
                          Icon(CupertinoIcons.arrowtriangle_down_fill,
                              size: 9, color: i == mode ? yellow : const Color(0x00000000)),
                          const SizedBox(height: 6),
                          Icon(icon, size: 34, color: i == mode ? CupertinoColors.white : CupertinoColors.systemGrey),
                          const SizedBox(height: 2),
                          Text(name,
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: i == mode ? CupertinoColors.white : CupertinoColors.systemGrey)),
                        ]),
                      ),
                  ]),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class RulerPainter extends CustomPainter {
  RulerPainter(this.value);
  final double value;
  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.width / 2;
    for (var i = -20; i <= 20; i++) {
      final x = mid + i * 9 - value * 180;
      canvas.drawLine(Offset(x, 22), Offset(x, 34),
          Paint()
            ..strokeWidth = 1.2
            ..color = i % 10 == 0 ? CupertinoColors.white : const Color(0xFF9A9A9E));
    }
    canvas.drawLine(Offset(mid, 2), Offset(mid, 34),
        Paint()
          ..strokeWidth = 1.5
          ..color = CupertinoColors.white);
  }

  @override
  bool shouldRepaint(RulerPainter old) => old.value != value;
}

/// Thirds grid with thick corner brackets.
class CropPainter extends CustomPainter {
  CropPainter(this.crop);
  final Rect crop;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTRB(crop.left * size.width, crop.top * size.height, crop.right * size.width,
        crop.bottom * size.height);
    canvas.drawPath(
        Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRect(r)),
        Paint()..color = const Color(0xAA000000));
    final thin = Paint()..color = const Color(0x88FFFFFF);
    for (var i = 0; i <= 3; i++) {
      final x = r.left + r.width * i / 3, y = r.top + r.height * i / 3;
      canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), thin);
      canvas.drawLine(Offset(r.left, y), Offset(r.right, y), thin);
    }
    final thick = Paint()
      ..color = CupertinoColors.white
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.square;
    for (final (p, dx, dy) in [
      (r.topLeft, 1.0, 1.0),
      (r.topRight, -1.0, 1.0),
      (r.bottomLeft, 1.0, -1.0),
      (r.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawLine(p, p.translate(22 * dx, 0), thick);
      canvas.drawLine(p, p.translate(0, 22 * dy), thick);
    }
  }

  @override
  bool shouldRepaint(CropPainter old) => old.crop != crop;
}
