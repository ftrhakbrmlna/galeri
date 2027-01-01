import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import 'store.dart';
import 'motion.dart';
import 'loading.dart';
import 'states.dart';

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

Future<String?> askName(BuildContext context, [String title = 'Nama album']) async {
  var text = '';
  final ok = await showCupertinoDialog<bool>(
    context: context,
    builder: (c) => CupertinoAlertDialog(
      title: Text(title),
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
  if ((prefs.getBool('confirm') ?? true) &&
      await choose(context, 'Pindahkan ${items.length} item ke Sampah?', {'Pindahkan': true}) != true) {
    return;
  }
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
            child: trash.isEmpty
                ? const EmptyState(CupertinoIcons.trash, 'Sampah kosong')
                : ListView.builder(
              itemCount: trash.length,
              itemBuilder: (context, i) {
                final e = trash[i];
                return CupertinoListTile(
                  leading: e['video'] == true
                      ? const Icon(CupertinoIcons.videocam)
                      : Image.file(File(e['p'] as String), cacheWidth: 120, fit: BoxFit.cover, errorBuilder: broken),
                  title: Text((e['o'] as String).split('/').last),
                  subtitle: Text(volumePresent(e['p'] as String) ? '${daysLeft(e)} hari lagi' : 'Kartu SD tidak terpasang'),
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context)?.isCurrent == false) player?.pause();
  }

  bool failed = false;
  double tapX = 0, speed = 1;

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
    try {
      await p.initialize();
    } catch (_) {
      await p.dispose();
      if (mounted) setState(() => failed = true);
      return;
    }
    if (!mounted) return p.dispose();
    if (prefs.getBool('mute') ?? false) await p.setVolume(0);
    setState(() => player = p);
    if (prefs.getBool('autoplay') ?? true) await p.play();
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = player;
    if (failed) return const EmptyState(CupertinoIcons.exclamationmark_triangle, 'Video rusak atau tidak didukung');
    if (p == null) {
      return widget.asset != null
          ? Stack(fit: StackFit.expand, children: [thumb(widget.asset!), const Shimmer()])
          : const Shimmer();
    }
    void toggle() => p.value.isPlaying ? p.pause() : p.play();
    return Stack(alignment: Alignment.bottomCenter, children: [
      GestureDetector(
        onTap: toggle,
        behavior: HitTestBehavior.opaque,
        onDoubleTapDown: (d) => tapX = d.localPosition.dx,
        onDoubleTap: () => p.seekTo(p.value.position + Duration(seconds: tapX < context.size!.width / 2 ? -10 : 10)),
        onLongPressStart: (_) {
          speed = p.value.playbackSpeed;
          p.setPlaybackSpeed(2);
        },
        onLongPressEnd: (_) => p.setPlaybackSpeed(speed),
        child: Center(child: AspectRatio(aspectRatio: p.value.aspectRatio, child: VideoPlayer(p))),
      ),
      Container(
        margin: const EdgeInsets.all(8),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(color: const Color(0xAA1C1C1E), borderRadius: BorderRadius.circular(24)),
        child: ValueListenableBuilder(
          valueListenable: p,
          builder: (_, v, __) {
            Widget icon(IconData data, VoidCallback onTap) => CupertinoButton(
                padding: const EdgeInsets.all(10),
                onPressed: onTap,
                child: Icon(data, size: 28, color: CupertinoColors.white));
            return Row(children: [
              icon(v.isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill, toggle),
              Expanded(
                child: VideoProgressIndicator(p,
                    allowScrubbing: true,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    colors: const VideoProgressColors(
                        playedColor: Color(0xFFFFFFFF),
                        bufferedColor: Color(0x55FFFFFF),
                        backgroundColor: Color(0x33FFFFFF))),
              ),
              CupertinoButton(
                padding: const EdgeInsets.all(8),
                onPressed: () => p.setPlaybackSpeed(switch (v.playbackSpeed) { 1.0 => 1.5, 1.5 => 2.0, 2.0 => 0.5, _ => 1.0 }),
                child: Text('${v.playbackSpeed}x', style: const TextStyle(fontSize: 16, color: CupertinoColors.white)),
              ),
              if (widget.asset != null)
                icon(CupertinoIcons.camera, () => report(context, () async {
                      await p.pause();
                      final jpg = await files.invokeMethod<Uint8List>(
                          'frame', {'id': widget.asset!.id, 'ms': v.position.inMilliseconds});
                      await PhotoManager.editor.saveImage(jpg!, filename: 'frame_${DateTime.now().millisecondsSinceEpoch}.jpg');
                      reload.value++;
                      if (context.mounted) await choose(context, 'Frame disimpan sebagai foto', const <String, bool>{});
                    })),
              icon(v.volume == 0 ? CupertinoIcons.speaker_slash_fill : CupertinoIcons.speaker_2_fill,
                  () => p.setVolume(v.volume == 0 ? 1 : 0)),
            ]);
          },
        ),
      ),
    ]);
  }
}
