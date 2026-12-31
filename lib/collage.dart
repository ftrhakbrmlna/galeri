import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'motion.dart';
import 'states.dart';
import 'store.dart';
import 'ui.dart';

class CollagePage extends StatefulWidget {
  const CollagePage(this.items, {super.key});
  final List<AssetEntity> items;
  @override
  State<CollagePage> createState() => _CollagePageState();
}

class _CollagePageState extends State<CollagePage> {
  late final items = [...widget.items];
  final area = GlobalKey();
  int layout = 0, shape = 0, color = 0;
  double gap = 6;
  int? first;
  bool saving = false;

  static const shapes = [('1:1', 1.0), ('4:5', .8), ('9:16', .5625), ('16:9', 1.7778)];
  static const colors = [Color(0xFFFFFFFF), Color(0xFF000000), Color(0xFFF2D7D9), Color(0xFFD6E4F0)];

  /// Photos per row for: grid, rows, columns, one large on top.
  List<int> get rows {
    final n = items.length;
    if (layout == 1) return List.filled(n, 1);
    if (layout == 2) return [n];
    if (layout == 3) return [1, n - 1];
    final cols = sqrt(n).ceil();
    return [for (var i = 0; i < n; i += cols) min(cols, n - i)];
  }

  // Long-press two photos to swap them.
  void swap(int i) => setState(() {
        final a = first;
        if (a == null) {
          first = i;
          return;
        }
        final held = items[a];
        items[a] = items[i];
        items[i] = held;
        first = null;
      });

  Widget cell(int i) => Expanded(
        child: GestureDetector(
          key: ValueKey('${items[i].id} $layout $shape'),
          onLongPress: () => swap(i),
          child: ClipRect(
            child: InteractiveViewer(
              maxScale: 4,
              child: SizedBox.expand(
                child: Opacity(
                  opacity: first == i ? .5 : 1,
                  child: Image(
                    image: AssetEntityImageProvider(items[i],
                        isOriginal: false, thumbnailSize: const ThumbnailSize(1200, 1200)),
                    fit: BoxFit.cover,
                    errorBuilder: broken,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget canvas() {
    var next = 0;
    return ColoredBox(
      color: colors[color],
      child: Padding(
        padding: EdgeInsets.all(gap / 2),
        child: Column(children: [
          for (final count in rows)
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var k = 0; k < count; k++) ...[
                  cell(next++),
                  if (k < count - 1) SizedBox(width: gap),
                ],
              ]),
            ),
        ].expand((row) => [row, SizedBox(height: gap)]).toList()
          ..removeLast()),
      ),
    );
  }

  Future<void> save() async {
    setState(() {
      saving = true;
      first = null;
    });
    await report(context, () async {
      await WidgetsBinding.instance.endOfFrame;
      final box = area.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 2048 / max(box.size.width, box.size.height));
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final jpeg = await files.invokeMethod<Uint8List>(
          'jpeg', {'rgba': data!.buffer.asUint8List(), 'w': image.width, 'h': image.height});
      image.dispose();
      await PhotoManager.editor.saveImage(jpeg!, filename: 'kolase_${DateTime.now().millisecondsSinceEpoch}.jpg');
      reload.value++;
      if (mounted) Navigator.pop(context);
    });
    if (mounted) setState(() => saving = false);
  }

  Widget choice(List<String> names, int value, ValueChanged<int> onChanged) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: CupertinoSlidingSegmentedControl<int>(
          groupValue: value,
          onValueChanged: (v) => setState(() => onChanged(v!)),
          children: {for (final (i, n) in names.indexed) i: Text(n, style: const TextStyle(fontSize: 18))},
        ),
      );

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: CupertinoNavigationBar(
          middle: const Text('Kolase'),
          trailing: saving
              ? const CupertinoActivityIndicator()
              : CupertinoButton(padding: EdgeInsets.zero, onPressed: save, child: const Text('Simpan')),
        ),
        child: SafeArea(
          child: Column(children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: AspectRatio(aspectRatio: shapes[shape].$2, child: RepaintBoundary(key: area, child: canvas())),
                ),
              ),
            ),
            const Text('Cubit untuk zoom, tekan lama dua foto untuk menukar', style: TextStyle(fontSize: 17)),
            choice(const ['Grid', 'Baris', 'Kolom', 'Utama'], layout, (v) => layout = v),
            choice([for (final s in shapes) s.$1], shape, (v) => shape = v),
            choice(const ['Putih', 'Hitam', 'Pink', 'Biru'], color, (v) => color = v),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Row(children: [
                const Text('Jarak'),
                Expanded(child: CupertinoSlider(value: gap, max: 24, onChanged: (v) => setState(() => gap = v))),
              ]),
            ),
          ]),
        ),
      );
}

/// Choose 2-9 photos for a collage.
class PickPage extends StatefulWidget {
  const PickPage({super.key});
  @override
  State<PickPage> createState() => _PickPageState();
}

class _PickPageState extends State<PickPage> {
  final picked = <AssetEntity>[];
  late final photos =
      library.where((a) => a.type == AssetType.image && !gone.contains(a.id) && !hidden.contains(a.id)).toList();

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: CupertinoNavigationBar(
          middle: Text('${picked.length} dipilih'),
          trailing: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: picked.length < 2
                ? null
                : () => Navigator.of(context)
                    .push(CupertinoPageRoute<void>(builder: (_) => CollagePage([...picked]))),
            child: const Text('Buat'),
          ),
        ),
        child: SafeArea(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4, mainAxisSpacing: 2, crossAxisSpacing: 2),
            itemCount: photos.length,
            itemBuilder: (_, i) {
              final a = photos[i];
              return GestureDetector(
                onTap: () => setState(() {
                  if (!picked.remove(a) && picked.length < 9) picked.add(a);
                }),
                child: Stack(fit: StackFit.expand, children: [
                  thumb(a),
                  if (picked.contains(a))
                    const Align(
                        alignment: Alignment.topRight,
                        child: Icon(CupertinoIcons.check_mark_circled_solid, color: CupertinoColors.activeBlue)),
                ]),
              );
            },
          ),
        ),
      );
}
