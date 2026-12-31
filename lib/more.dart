import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'main.dart';
import 'store.dart';
import 'ui.dart';

Future<void> info(BuildContext context, AssetEntity a) => report(context, () async {
      final path = await files.invokeMethod<String>('path', a.id);
      var size = '-';
      try {
        size = '${(await File(path!).length() / 1048576).toStringAsFixed(2)} MB';
      } catch (_) {}
      if (!context.mounted) return;
      await choose(context, '${a.title}\n${a.createDateTime}\n${a.width} x ${a.height}, $size\n${path ?? ''}',
          const <String, bool>{});
    });

class SearchPage extends StatefulWidget {
  const SearchPage(this.all, {super.key});
  final List<AssetEntity> all;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  String q = '';

  bool match(AssetEntity a) {
    final d = a.createDateTime;
    final names = albums.entries.where((e) => e.value.contains(a.id)).map((e) => e.key).join(' ');
    return '${a.title} ${a.relativePath} $names ${d.day}/${d.month}/${d.year}'.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: CupertinoNavigationBar(
          middle: CupertinoSearchTextField(onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
        ),
        child: SafeArea(
          child: Gallery(title: 'Hasil', empty: q.isEmpty ? 'Ketik nama file, album, atau tanggal' : 'Tidak ada hasil', items: q.isEmpty ? const [] : widget.all.where(match).toList()),
        ),
      );
}

class WallpaperPage extends StatefulWidget {
  const WallpaperPage(this.asset, {super.key});
  final AssetEntity asset;
  @override
  State<WallpaperPage> createState() => _WallpaperPageState();
}

class _WallpaperPageState extends State<WallpaperPage> {
  final area = GlobalKey();
  TransformationController? move;

  @override
  void dispose() {
    move?.dispose();
    super.dispose();
  }

  Future<void> apply() async {
    final which = await choose(context, 'Pasang di', {'Layar utama': 1, 'Layar kunci': 2, 'Keduanya': 3});
    if (which == null || !mounted) return;
    await report(context, () async {
      final box = area.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await files.invokeMethod('wallpaper', {'bytes': data!.buffer.asUint8List(), 'which': which});
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final a = widget.asset;
    final turned = a.orientation % 180 != 0;
    final w = max(1, turned ? a.height : a.width), h = max(1, turned ? a.width : a.height);
    final k = max(screenSize.width / w, screenSize.height / h);
    move ??= TransformationController(
        Matrix4.translationValues((screenSize.width - w * k) / 2, (screenSize.height - h * k) / 2, 0));
    return Stack(children: [
      RepaintBoundary(
        key: area,
        child: InteractiveViewer(
          transformationController: move,
          constrained: false,
          minScale: 1,
          maxScale: 4,
          child: SizedBox(
            width: w * k,
            height: h * k,
            child: AssetEntityImage(a, isOriginal: false, thumbnailSize: const ThumbnailSize(2160, 2160), fit: BoxFit.cover),
          ),
        ),
      ),
      Positioned(
        left: 24,
        right: 24,
        bottom: 40,
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          CupertinoButton.filled(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          CupertinoButton.filled(onPressed: apply, child: const Text('Pasang')),
        ]),
      ),
    ]);
  }
}

class External extends StatefulWidget {
  const External(this.uri, {super.key, required this.video});
  final Uri uri;
  final bool video;
  @override
  State<External> createState() => _ExternalState();
}

class _ExternalState extends State<External> {
  late final bytes = files.invokeMethod<Uint8List>('read', widget.uri.toString());
  final zoom = TransformationController();

  @override
  void dispose() {
    zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        backgroundColor: CupertinoColors.black,
        child: SafeArea(
          child: widget.video
              ? VideoView(uri: widget.uri)
              : FutureBuilder(
                  future: bytes,
                  builder: (context, s) => s.data != null
                      ? Stack(fit: StackFit.expand, children: [
                          InteractiveViewer(
                            transformationController: zoom,
                            maxScale: 8,
                            onInteractionEnd: (d) {
                              if (zoom.value.getMaxScaleOnAxis() <= 1.01 && d.velocity.pixelsPerSecond.dy > 700) {
                                SystemNavigator.pop();
                              }
                            },
                            child: Center(child: Image.memory(s.data!)),
                          ),
                          Align(
                            alignment: Alignment.topRight,
                            child: CupertinoButton(
                              onPressed: () => SharePlus.instance.share(ShareParams(
                                  files: [XFile.fromData(s.data!, mimeType: 'image/jpeg')],
                                  fileNameOverrides: const ['foto.jpg'])),
                              child: const Icon(CupertinoIcons.share),
                            ),
                          ),
                        ])
                      : Center(
                          child: s.connectionState == ConnectionState.done
                              ? const Text('Gagal membuka foto', style: TextStyle(color: CupertinoColors.white))
                              : const CupertinoActivityIndicator()),
                ),
        ),
      );
}
