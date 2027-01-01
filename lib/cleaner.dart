import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'motion.dart';
import 'states.dart';
import 'store.dart';
import 'ui.dart';
import 'similar.dart';

/// Biggest files first, to compress or bin them.
class CleanerPage extends StatefulWidget {
  const CleanerPage({super.key});
  @override
  State<CleanerPage> createState() => _CleanerPageState();
}

class _CleanerPageState extends State<CleanerPage> {
  List<(AssetEntity, int)>? list;
  final picked = <String>{};
  String? busy;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() => report(context, () async {
        final rows = await files.invokeListMethod<List<Object?>>('sizes') ?? [];
        final byId = {for (final a in library) a.id: a};
        final next = <(AssetEntity, int)>[
          for (final r in rows)
            if (byId[r[0]] != null && !hidden.contains(r[0]) && !gone.contains(r[0])) (byId[r[0]]!, r[1] as int),
        ]..sort((a, b) => b.$2.compareTo(a.$2));
        if (mounted) setState(() => list = next);
      });

  String mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';
  List<(AssetEntity, int)> get chosen => list!.where((x) => picked.contains(x.$1.id)).toList();

  Future<void> compress() async {
    if (!(await files.invokeMethod<bool>('allowed') ?? false)) {
      await files.invokeMethod('request');
      return;
    }
    if (!mounted) return;
    const note = 'Hasil lebih kecil menggantikan asli. Asli masuk Sampah; tanggal jadi hari ini, lokasi hilang.';
    if (await choose(context, note, {'Kompres': true}) != true || !mounted) return;
    var saved = 0, skipped = 0;
    await report(context, () async {
      for (final (a, size) in chosen) {
        if (!mounted) return;
        setState(() => busy = 'Mengompres ${saved + skipped + 1} dari ${picked.length}…');
        final video = a.type == AssetType.video;
        final portrait = a.orientation % 180 != 0 ? a.width > a.height : a.height > a.width;
        // Small videos and GIFs would gain nothing or lose their animation.
        if ((video && (a.width < a.height ? a.width : a.height) <= 720) || '${a.title}'.toLowerCase().endsWith('.gif')) {
          skipped++;
          continue;
        }
        final path = await files.invokeMethod<String>(
            'compress', {'id': a.id, 'video': video, 'height': portrait ? 1280 : 720});
        final out = File(path!);
        try {
          if (await out.length() > size * .9) {
            skipped++;
            continue;
          }
          final name = 'kecil_${DateTime.now().millisecondsSinceEpoch}';
          final fresh = video
              ? await PhotoManager.editor.saveVideo(out, title: '$name.mp4')
              : await PhotoManager.editor.saveImage(await out.readAsBytes(), filename: '$name.jpg');
          if (favorites.value.contains(a.id)) favorites.value = {...favorites.value, fresh.id};
          for (final ids in albums.values) {
            if (ids.contains(a.id)) ids.add(fresh.id);
          }
          if (captions[a.id] != null) captions[fresh.id] = captions[a.id]!;
          await moveToTrash(a);
          saved++;
        } finally {
          if (await out.exists()) await out.delete();
        }
      }
    });
    reload.value++;
    if (!mounted) return;
    setState(() {
      busy = null;
      picked.clear();
    });
    await choose(context, '$saved dikompres, $skipped dilewati (sudah kecil)', const <String, bool>{});
    await load();
  }

  Future<void> remove() async {
    await delete(context, [for (final x in chosen) x.$1]);
    if (!mounted) return;
    setState(picked.clear);
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final items = list;
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Pembersih'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const SimilarPage())),
          child: const Text('Mirip & Buram'),
        ),
      ),
      child: SafeArea(
        child: items == null
            ? const Center(child: CupertinoActivityIndicator())
            : Column(children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(busy ?? 'Total ${mb(items.fold(0, (s, x) => s + x.$2))}. Ruang baru lega setelah Sampah dikosongkan.',
                      textAlign: TextAlign.center),
                ),
                Expanded(
                  child: items.isEmpty
                      ? const EmptyState(CupertinoIcons.photo, 'Belum ada file')
                      : ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (_, i) {
                            final (a, size) = items[i];
                            return CupertinoListTile(
                              leadingSize: 52,
                              leading: SizedBox(width: 52, height: 52, child: thumb(a)),
                              title: Text(mb(size)),
                              subtitle: Text('${a.type == AssetType.video ? 'Video' : 'Foto'} · ${a.title}'),
                              trailing: Icon(picked.contains(a.id)
                                  ? CupertinoIcons.check_mark_circled_solid
                                  : CupertinoIcons.circle),
                              onTap: () {
                                if (busy == null) setState(() => picked.remove(a.id) || picked.add(a.id));
                              },
                            );
                          },
                        ),
                ),
                if (picked.isNotEmpty && busy == null)
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    CupertinoButton(onPressed: compress, child: Text('Kompres (${picked.length})')),
                    CupertinoButton(
                        onPressed: remove,
                        child: const Text('Hapus', style: TextStyle(color: CupertinoColors.destructiveRed))),
                  ]),
              ]),
      ),
    );
  }
}
