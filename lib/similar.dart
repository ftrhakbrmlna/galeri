import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'motion.dart';
import 'store.dart';
import 'ui.dart';

/// Difference hash (to compare photos) and sharpness (Laplacian variance).
Future<(int, double)> analyse(AssetEntity a) async {
  final bytes = await a.thumbnailDataWithSize(const ThumbnailSize.square(256));
  final codec = await ui.instantiateImageCodec(bytes!, targetWidth: 128, targetHeight: 128);
  final image = (await codec.getNextFrame()).image;
  final data = (await image.toByteData())!;
  image.dispose();
  codec.dispose();
  int g(int x, int y) => data.getUint8((y * 128 + x) * 4 + 1);
  var hash = 0;
  for (var y = 0; y < 8; y++) {
    var last = 0;
    for (var x = 0; x < 9; x++) {
      var sum = 0;
      for (var j = y * 16; j < y * 16 + 16; j++) {
        for (var i = x * 14; i < x * 14 + 14; i++) {
          sum += g(i, j);
        }
      }
      if (x > 0) hash = (hash << 1) | (sum > last ? 1 : 0);
      last = sum;
    }
  }
  var total = 0.0, squares = 0.0;
  for (var y = 1; y < 127; y++) {
    for (var x = 1; x < 127; x++) {
      final v = 4 * g(x, y) - g(x - 1, y) - g(x + 1, y) - g(x, y - 1) - g(x, y + 1);
      total += v;
      squares += v * v;
    }
  }
  const n = 126 * 126;
  return (hash, squares / n - (total / n) * (total / n));
}

int distance(int a, int b) {
  var x = a ^ b, count = 0;
  while (x != 0) {
    count += x & 1;
    x >>>= 1;
  }
  return count;
}

class SimilarPage extends StatefulWidget {
  const SimilarPage({super.key});
  @override
  State<SimilarPage> createState() => _SimilarPageState();
}

class _SimilarPageState extends State<SimilarPage> {
  final groups = <List<AssetEntity>>[];
  final blurry = <AssetEntity>[];
  final best = <String>{}, picked = <String>{};
  int done = 0, total = 0;

  @override
  void initState() {
    super.initState();
    scan();
  }

  Future<void> scan() async {
    final photos = [
      for (final a in library)
        if (a.type == AssetType.image && !hidden.contains(a.id) && !gone.contains(a.id)) a
    ];
    total = photos.length;
    var group = <AssetEntity>[];
    var sharpest = 0.0;
    var top = '';
    int? last;
    DateTime? taken;
    void close() {
      if (group.length > 1) {
        groups.add(group);
        best.add(top);
      }
      group = [];
      sharpest = 0;
    }

    for (final a in photos) {
      if (!mounted) return;
      try {
        final (hash, sharp) = await analyse(a);
        // Burst shots: taken within a minute and nearly the same picture.
        if (last == null || taken!.difference(a.createDateTime).inSeconds.abs() > 60 || distance(last, hash) > 10) {
          close();
        }
        group.add(a);
        if (sharp >= sharpest) {
          sharpest = sharp;
          top = a.id;
        }
        if (sharp < 60) blurry.add(a);
        last = hash;
        taken = a.createDateTime;
      } catch (_) {
        // Unreadable photo: leave it alone.
      }
      if (++done % 20 == 0 && mounted) setState(() {});
    }
    close();
    if (mounted) setState(() {});
  }

  Future<void> remove() async {
    final all = {for (final a in [...blurry, ...groups.expand((g) => g)]) a.id: a};
    await delete(context, [for (final id in picked) all[id]!]);
    if (!mounted) return;
    setState(() {
      picked.clear();
      blurry.removeWhere((a) => gone.contains(a.id));
      for (final g in groups) {
        g.removeWhere((a) => gone.contains(a.id));
      }
      groups.removeWhere((g) => g.length < 2);
    });
  }

  Widget grid(List<AssetEntity> items) => SliverGrid.count(crossAxisCount: 4, mainAxisSpacing: 2, crossAxisSpacing: 2, children: [
        for (final a in items)
          GestureDetector(
            onTap: () => setState(() => picked.remove(a.id) || picked.add(a.id)),
            child: Stack(fit: StackFit.expand, children: [
              thumb(a),
              if (best.contains(a.id)) const Align(alignment: Alignment.topLeft, child: Icon(CupertinoIcons.star_fill, color: CupertinoColors.systemYellow)),
              if (picked.contains(a.id)) const Align(alignment: Alignment.bottomRight, child: Icon(CupertinoIcons.check_mark_circled_solid)),
            ]),
          ),
      ]);

  Widget title(String text) => SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(12), child: Text(text)));

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: const CupertinoNavigationBar(middle: Text('Mirip & Buram')),
        child: SafeArea(
          child: Column(children: [
            Expanded(
              child: CustomScrollView(slivers: [
                title(done < total ? 'Memeriksa $done dari $total…' : 'Bintang = paling tajam. Ketuk untuk memilih.'),
                for (final g in groups) ...[title('${g.length} foto mirip'), grid(g)],
                if (blurry.isNotEmpty) ...[title('Kemungkinan buram (${blurry.length})'), grid(blurry)],
              ]),
            ),
            if (done >= total)
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                CupertinoButton(
                    onPressed: () => setState(() => picked.addAll([for (final g in groups) for (final a in g) if (!best.contains(a.id)) a.id])),
                    child: const Text('Pilih selain terbaik')),
                if (picked.isNotEmpty) CupertinoButton(onPressed: remove, child: Text('Hapus (${picked.length})')),
              ]),
          ]),
        ),
      );
}
