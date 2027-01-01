import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'main.dart';
import 'motion.dart';
import 'store.dart';
import 'ui.dart';

/// Drag over parts of a photo to pixelate them; saved as a copy.
class CensorPage extends StatefulWidget {
  const CensorPage(this.asset, {super.key});
  final AssetEntity asset;
  @override
  State<CensorPage> createState() => _CensorPageState();
}

class _CensorPageState extends State<CensorPage> {
  ui.Image? image, tiny;
  final areas = <Rect>[];
  Offset start = Offset.zero;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    report(context, load);
  }

  Future<ui.Image> decode(int maxSide) async {
    final bytes = await (await widget.asset.originFile)!.readAsBytes();
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
      final k = min(1.0, maxSide / max(w, h));
      return ui.TargetImageSize(width: max(1, (w * k).round()), height: max(1, (h * k).round()));
    });
    final result = (await codec.getNextFrame()).image;
    codec.dispose();
    return result;
  }

  Future<void> load() async {
    // So few pixels that nothing under a covered area can be read back.
    final small = await decode(40);
    final full = await decode(3000);
    if (mounted) {
      setState(() {
        tiny = small;
        image = full;
      });
    }
  }

  Future<void> keep() async {
    setState(() => saving = true);
    await report(context, () async {
      final recorder = ui.PictureRecorder();
      _Censor(image!, tiny!, areas).paint(Canvas(recorder), Size(image!.width.toDouble(), image!.height.toDouble()));
      final result = await recorder.endRecording().toImage(image!.width, image!.height);
      final raw = await result.toByteData(format: ui.ImageByteFormat.rawRgba);
      final jpeg = await files
          .invokeMethod<Uint8List>('jpeg', {'rgba': raw!.buffer.asUint8List(), 'w': result.width, 'h': result.height});
      result.dispose();
      await PhotoManager.editor.saveImage(jpeg!, filename: 'sensor_${DateTime.now().millisecondsSinceEpoch}.jpg');
      reload.value++;
      if (mounted) Navigator.pop(context);
    });
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: CupertinoNavigationBar(
          middle: const Text('Sensor'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            CupertinoButton(
                padding: const EdgeInsets.only(right: 16),
                onPressed: areas.isEmpty ? null : () => setState(areas.removeLast),
                child: const Icon(CupertinoIcons.arrow_uturn_left)),
            CupertinoButton(
                padding: EdgeInsets.zero, onPressed: areas.isEmpty || saving ? null : keep, child: const Text('Simpan')),
          ]),
        ),
        child: SafeArea(
          child: image == null
              ? const Center(child: CupertinoActivityIndicator())
              : Center(
                  child: FittedBox(
                    child: GestureDetector(
                      onPanStart: (d) => setState(() {
                        start = d.localPosition;
                        areas.add(Rect.fromPoints(start, start));
                      }),
                      onPanUpdate: (d) => setState(() => areas.last = Rect.fromPoints(start, d.localPosition)),
                      child: CustomPaint(
                        size: Size(image!.width.toDouble(), image!.height.toDouble()),
                        painter: _Censor(image!, tiny!, List.of(areas)),
                      ),
                    ),
                  ),
                ),
        ),
      );
}

class _Censor extends CustomPainter {
  _Censor(this.image, this.tiny, this.areas);
  final ui.Image image, tiny;
  final List<Rect> areas;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImage(image, Offset.zero, Paint());
    final k = tiny.width / image.width;
    for (final r in areas) {
      final area = r.intersect(Offset.zero & size);
      canvas.drawImageRect(tiny, Rect.fromLTRB(area.left * k, area.top * k, area.right * k, area.bottom * k), area,
          Paint()..filterQuality = FilterQuality.none);
    }
  }

  @override
  bool shouldRepaint(_Censor old) => true;
}

/// Every photo and video in a flat grid, in the chosen order.
class SortedPage extends StatefulWidget {
  const SortedPage(this.all, {super.key});
  final List<AssetEntity> all;
  @override
  State<SortedPage> createState() => _SortedPageState();
}

class _SortedPageState extends State<SortedPage> {
  late List<AssetEntity> items = widget.all;
  int mode = 0;

  Future<void> sort(int next) async {
    final list = [...widget.all];
    if (next == 0) list.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));
    if (next == 1) list.sort((a, b) => a.createDateTime.compareTo(b.createDateTime));
    if (next == 2) {
      final rows = await files.invokeListMethod<List<Object?>>('sizes') ?? [];
      final size = {for (final r in rows) r[0] as String: r[1] as int};
      list.sort((a, b) => (size[b.id] ?? 0).compareTo(size[a.id] ?? 0));
    }
    if (next == 3) list.sort((a, b) => (a.title ?? '').toLowerCase().compareTo((b.title ?? '').toLowerCase()));
    if (mounted) {
      setState(() {
        mode = next;
        items = list;
      });
    }
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: const CupertinoNavigationBar(middle: Text('Urutkan')),
        child: SafeArea(
          child: Column(children: [
            CupertinoSlidingSegmentedControl<int>(
              groupValue: mode,
              children: const {0: Text('Terbaru'), 1: Text('Terlama'), 2: Text('Terbesar'), 3: Text('Nama')},
              onValueChanged: (v) => report(context, () => sort(v!)),
            ),
            Expanded(
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4, mainAxisSpacing: 2, crossAxisSpacing: 2),
                itemCount: items.length,
                itemBuilder: (_, n) => GestureDetector(
                    onTap: () => Navigator.of(context).push(zoomRoute(Viewer(items, n))),
                    child: hero(items[n], SizedBox.expand(child: thumb(items[n])))),
              ),
            ),
          ]),
        ),
      );
}

Future<void> oldScreenshots(BuildContext context, List<AssetEntity> all) async {
  final limit = DateTime.now().subtract(const Duration(days: 30));
  final old = [
    for (final a in all)
      if ('${a.relativePath} ${a.title}'.toLowerCase().contains('screenshot') && a.createDateTime.isBefore(limit)) a
  ];
  final pick = await choose(context, '${old.length} screenshot lebih dari 30 hari',
      <String, int>{if (old.isNotEmpty) 'Lihat dulu': 1, if (old.isNotEmpty) 'Hapus semua': 2});
  if (pick == null || !context.mounted) return;
  if (pick == 2) {
    await delete(context, old);
    return;
  }
  await Navigator.of(context).push(CupertinoPageRoute<void>(
      builder: (_) => CupertinoPageScaffold(child: Gallery(title: 'Screenshot lama', items: old))));
}

Future<void> renameFile(BuildContext context, AssetEntity a) async {
  final name = (await askName(context, 'Nama file baru'))?.replaceAll(RegExp(r'[/\\]'), '') ?? '';
  if (name.isEmpty || !context.mounted) return;
  if (!(await files.invokeMethod<bool>('allowed') ?? false)) {
    await files.invokeMethod('request');
    return;
  }
  final old = a.title ?? '';
  final dot = old.lastIndexOf('.');
  await files.invokeMethod('rename',
      {'id': a.id, 'video': a.type == AssetType.video, 'name': '$name${dot < 0 ? '' : old.substring(dot)}'});
  reload.value++;
}
