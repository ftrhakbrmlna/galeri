import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import 'store.dart';
import 'motion.dart';
import 'loading.dart';

Future<T?> choose<T>(BuildContext context, String title, Map<String, T> options) => showCupertinoModalPopup<T>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        title: Text(title),
        actions: [
          for (final o in options.entries)
            CupertinoActionSheetAction(onPressed: () => Navigator.pop(c, o.value), child: Text(o.key)),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
      ),
    );

Future<String?> askName(BuildContext context) async {
  var text = '';
  final ok = await showCupertinoDialog<bool>(
    context: context,
    builder: (c) => CupertinoAlertDialog(
      title: const Text('Nama album'),
      content: CupertinoTextField(autofocus: true, onChanged: (v) => text = v),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
        CupertinoDialogAction(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan')),
      ],
    ),
  );
  final name = text.trim();
  // An existing name is rejected so an album is never overwritten.
  return ok == true && name.isNotEmpty && !albums.containsKey(name) ? name : null;
}

Future<void> addToAlbum(BuildContext context, Iterable<String> ids) async {
  final list = ids.toList();
  var name = await choose(context, 'Tambah ke album', {for (final n in albums.keys) n: n, '+ Album baru': ''});
  if (name == '' && context.mounted) name = await askName(context);
  if (name == null || name.isEmpty) return;
  (albums[name] ??= {}).addAll(list);
  await save();
}

Future<void> report(BuildContext context, Future<void> Function() work) async {
  try {
    await work();
  } catch (e) {
    if (!context.mounted) return;
    await choose(context, 'Gagal: $e', const <String, bool>{});
  }
}

Future<void> delete(BuildContext context, List<AssetEntity> items) async {
  if (!(await files.invokeMethod<bool>('allowed') ?? false)) {
    // The user grants access in Settings, then taps Delete again.
    await files.invokeMethod('request');
    return;
  }
  if (!context.mounted) return;
  if (await choose(context, 'Pindahkan ${items.length} item ke Sampah?', {'Pindahkan': true}) != true) return;
  if (!context.mounted) return;
  await report(context, () async {
    for (final a in items) {
      await moveToTrash(a);
    }
  });
}

class TrashPage extends StatelessWidget {
  const TrashPage({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: changed,
        builder: (context, _, __) => CupertinoPageScaffold(
          navigationBar: CupertinoNavigationBar(
            middle: const Text('Sampah'),
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () async {
                if (await choose(context, 'Hapus permanen semua isi sampah?', {'Hapus permanen': true}) != true) return;
                if (!context.mounted) return;
                await report(context, () async {
                  for (final e in [...trash]) {
                    await purge(e);
                  }
                });
              },
              child: const Text('Kosongkan'),
            ),
          ),
          child: SafeArea(
            child: ListView.builder(
              itemCount: trash.length,
              itemBuilder: (context, i) {
                final e = trash[i];
                return CupertinoListTile(
                  leading: e['video'] == true
                      ? const Icon(CupertinoIcons.videocam)
                      : Image.file(File(e['p'] as String), cacheWidth: 120, fit: BoxFit.cover),
                  title: Text((e['o'] as String).split('/').last),
                  subtitle: Text('${daysLeft(e)} hari lagi'),
                  onTap: () async {
                    final action = await choose(context, 'Item di Sampah', {'Pulihkan': 1, 'Hapus permanen': 2});
                    if (action == null || !context.mounted) return;
                    if (action == 2 && await choose(context, 'Hapus permanen?', {'Hapus': true}) != true) return;
                    if (!context.mounted) return;
                    await report(context, () => action == 1 ? restore(e) : purge(e));
                  },
                );
              },
            ),
          ),
        ),
      );
}

class VideoView extends StatefulWidget {
  const VideoView({super.key, this.asset, this.uri});
  final AssetEntity? asset;
  final Uri? uri;
  @override
  State<VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<VideoView> {
  VideoPlayerController? player;

  @override
  void initState() {
    super.initState();
    open();
  }

  Future<void> open() async {
    final uri = widget.uri;
    final file = uri == null ? await widget.asset!.originFile : (uri.scheme == 'file' ? File.fromUri(uri) : null);
    if (!mounted || (file == null && uri == null)) return;
    final p = file != null ? VideoPlayerController.file(file) : VideoPlayerController.contentUri(uri!);
    await p.initialize();
    if (!mounted) return p.dispose();
    setState(() => player = p);
    await p.play();
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = player;
    if (p == null) {
      return widget.asset != null
          ? Stack(fit: StackFit.expand, children: [thumb(widget.asset!), const Shimmer()])
          : const Shimmer();
    }
    return GestureDetector(
      onTap: () => p.value.isPlaying ? p.pause() : p.play(),
      child: Center(child: AspectRatio(aspectRatio: p.value.aspectRatio, child: VideoPlayer(p))),
    );
  }
}
