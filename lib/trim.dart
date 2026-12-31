import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';
import 'loading.dart';
import 'store.dart';
import 'ui.dart';

class TrimPage extends StatefulWidget {
  const TrimPage(this.asset, {super.key});
  final AssetEntity asset;
  @override
  State<TrimPage> createState() => _TrimPageState();
}

class _TrimPageState extends State<TrimPage> {
  VideoPlayerController? player;
  List<Uint8List> frames = [];
  double from = 0, to = 1; // fractions of the duration
  bool startHandle = true, saving = false;

  int get length => player!.value.duration.inMilliseconds;
  Duration time(double f) => Duration(milliseconds: (length * f).round());

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async => report(context, () async {
        final file = await widget.asset.originFile;
        final p = VideoPlayerController.file(file!);
        await p.initialize();
        if (!mounted) return p.dispose();
        p.addListener(loop);
        setState(() => player = p);
        await p.play();
        final list = await files.invokeListMethod<Uint8List>('frames', widget.asset.id);
        if (mounted) setState(() => frames = list ?? []);
      });

  // The preview repeats only the selected range.
  void loop() {
    final p = player!;
    if (p.value.isPlaying && p.value.position >= time(to)) p.seekTo(time(from));
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  void drag(double f) {
    final gap = (1000 / length).clamp(0.0, 1.0); // keep at least one second
    setState(() {
      if (startHandle) {
        from = f.clamp(0.0, (to - gap).clamp(0.0, 1.0));
      } else {
        to = f.clamp((from + gap).clamp(0.0, 1.0), 1.0);
      }
    });
    player!.seekTo(time(startHandle ? from : to));
  }

  Future<void> save() async {
    setState(() => saving = true);
    await player!.pause();
    if (!mounted) return;
    await report(context, () async {
      final path = await files.invokeMethod<String>('trim', {
        'id': widget.asset.id,
        'start': time(from).inMilliseconds,
        'end': time(to).inMilliseconds,
      });
      final out = File(path!);
      try {
        // A new gallery entry; the original stays as it is.
        await PhotoManager.editor.saveVideo(out, title: out.uri.pathSegments.last);
      } finally {
        if (await out.exists()) await out.delete();
      }
      reload.value++;
      if (mounted) Navigator.pop(context);
    });
    if (mounted) setState(() => saving = false);
  }

  String clock(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final p = player;
    const white = TextStyle(fontFamily: 'Inter', color: CupertinoColors.white, fontSize: 15);
    const yellow = Color(0xFFFFB800);
    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.black,
      child: SafeArea(
        child: DefaultTextStyle(
          style: white,
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              CupertinoButton(
                  onPressed: saving ? null : () => Navigator.pop(context), child: const Text('Batal', style: white)),
              saving
                  ? const Padding(padding: EdgeInsets.all(16), child: CupertinoActivityIndicator(color: yellow))
                  : CupertinoButton(
                      onPressed: p == null || (from == 0 && to == 1) ? null : save, child: const Text('Simpan')),
            ]),
            if (p == null)
              const Expanded(child: Shimmer())
            else ...[
              Expanded(
                child: GestureDetector(
                  onTap: () => p.value.isPlaying ? p.pause() : p.play(),
                  child: Center(child: AspectRatio(aspectRatio: p.value.aspectRatio, child: VideoPlayer(p))),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text('${clock(time(from))} – ${clock(time(to))}'),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: LayoutBuilder(builder: (context, box) {
                  final w = box.maxWidth;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragDown: (d) {
                      final f = d.localPosition.dx / w;
                      startHandle = (f - from).abs() < (f - to).abs();
                    },
                    onHorizontalDragUpdate: (d) => drag(d.localPosition.dx / w),
                    child: SizedBox(
                      height: 56,
                      child: Stack(fit: StackFit.expand, children: [
                        Row(children: [
                          for (final bytes in frames)
                            Expanded(child: Image.memory(bytes, fit: BoxFit.cover, height: 56)),
                        ]),
                        Positioned(
                          left: w * from,
                          width: w * (to - from),
                          top: 0,
                          bottom: 0,
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border.all(color: yellow, width: 3),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                              SizedBox(width: 10, child: ColoredBox(color: yellow)),
                              SizedBox(width: 10, child: ColoredBox(color: yellow)),
                            ]),
                          ),
                        ),
                      ]),
                    ),
                  );
                }),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
