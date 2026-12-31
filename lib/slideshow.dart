import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'states.dart';
import 'store.dart';

bool isGif(AssetEntity a) => '${a.mimeType} ${a.title}'.toLowerCase().contains('gif');

class Slideshow extends StatefulWidget {
  const Slideshow(this.items, {super.key});
  final List<AssetEntity> items;
  @override
  State<Slideshow> createState() => _SlideshowState();
}

class _SlideshowState extends State<Slideshow> {
  int i = 0, seconds = prefs.getInt('slide') ?? 3;
  bool repeat = true, playing = true, controls = true;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    files.invokeMethod('awake', true);
    schedule();
  }

  @override
  void dispose() {
    timer?.cancel();
    files.invokeMethod('awake', false);
    super.dispose();
  }

  void schedule() {
    timer?.cancel();
    if (!playing) return;
    timer = Timer(Duration(seconds: seconds), () {
      final last = i == widget.items.length - 1;
      setState(() {
        if (last && !repeat) {
          playing = false;
          controls = true;
        } else {
          i = last ? 0 : i + 1;
        }
      });
      schedule();
    });
  }

  void change(VoidCallback f) {
    setState(f);
    schedule();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.items[i];
    Widget button(IconData icon, VoidCallback onTap, {bool on = true}) => CupertinoButton(
        onPressed: onTap, child: Icon(icon, color: on ? CupertinoColors.white : CupertinoColors.systemGrey));
    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.black,
      child: Stack(fit: StackFit.expand, children: [
        GestureDetector(
          onTap: () => setState(() => controls = !controls),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 500),
            child: SizedBox.expand(
              key: ValueKey(a.id),
              child: Image(
                image: AssetEntityImageProvider(a,
                    isOriginal: isGif(a), thumbnailSize: isGif(a) ? null : const ThumbnailSize(1440, 2560)),
                fit: BoxFit.contain,
                errorBuilder: broken,
              ),
            ),
          ),
        ),
        if (controls)
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: const Color(0xDD1C1C1E), borderRadius: BorderRadius.circular(24)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    button(CupertinoIcons.xmark, () => Navigator.pop(context)),
                    button(playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                        () => change(() => playing = !playing)),
                    button(CupertinoIcons.repeat, () => change(() => repeat = !repeat), on: repeat),
                  ]),
                  CupertinoSlidingSegmentedControl<int>(
                    backgroundColor: const Color(0xFF3A3A3C),
                    thumbColor: const Color(0xFF636366),
                    groupValue: seconds,
                    onValueChanged: (v) => change(() => seconds = v!),
                    children: {
                      for (final s in [2, 3, 5, 10])
                        s: Text('$s dtk', style: const TextStyle(color: CupertinoColors.white, fontSize: 19)),
                    },
                  ),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}
