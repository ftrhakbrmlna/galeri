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
      await choose(context, '${a.title}\n${a.createDateTime}\n${a.width} x ${a.height}, $size\n${path ?? ''}\n${captions[a.id] ?? ''}',
          const <String, bool>{});
    });

class SearchPage extends StatefulWidget {
  const SearchPage(this.all, {super.key});
  final List<AssetEntity> all;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

const _bulan = ['januari', 'februari', 'maret', 'april', 'mei', 'juni', 'juli', 'agustus', 'september',
  'oktober', 'november', 'desember'];

/// Reads 5/1/2026, 05-01-2026, 1/2026, 2026, 5 januari or jan 2026. Null when q is not a date.
bool? dateMatch(DateTime d, String q) {
  int? day, month, year;
  final nums = <int>[];
  for (final w in q.split(RegExp(r'[\s/-]+'))) {
    final m = w.length < 3 ? -1 : _bulan.indexWhere((x) => x.startsWith(w));
    if (m >= 0 && month == null) {
      month = m + 1;
    } else {
      final n = int.tryParse(w);
      if (n == null) return null;
      nums.add(n);
    }
  }
  if (nums.isNotEmpty && nums.last >= 1000) year = nums.removeLast();
  if (nums.length > (month == null ? 2 : 1)) return null;
  if (month != null) {
    if (nums.length == 1) day = nums[0];
  } else if (nums.length == 2) {
    day = nums[0];
    month = nums[1];
  } else if (nums.length == 1) {
    if (year == null) return null;
    month = nums[0];
  } else if (year == null) {
    return null;
  }
  return (day == null || d.day == day) && (month == null || d.month == month) && (year == null || d.year == year);
}

class _SearchPageState extends State<SearchPage> {
  String q = '';
  DateTime? from, to;

  bool match(AssetEntity a) {
    final d = a.createDateTime;
    final day = DateTime(d.year, d.month, d.day);
    if (from != null && day.isBefore(from!)) return false;
    if (to != null && day.isAfter(to!)) return false;
    if (q.isEmpty || dateMatch(d, q) == true) return true;
    final names = albums.entries.where((e) => e.value.contains(a.id)).map((e) => e.key).join(' ');
    return '${a.title} ${a.relativePath} $names ${captions[a.id] ?? ''}'.toLowerCase().contains(q);
  }

  Future<void> pick(bool start) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final now = DateTime.now();
    var value = (start ? from : to) ?? now;
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (context) => Container(
        height: 300,
        color: CupertinoColors.systemBackground.resolveFrom(context),
        child: SafeArea(
          top: false,
          child: Column(children: [
            Align(
              alignment: Alignment.centerRight,
              child: CupertinoButton(onPressed: () => Navigator.pop(context, true), child: const Text('Selesai')),
            ),
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.date,
                dateOrder: DatePickerDateOrder.dmy,
                initialDateTime: value,
                minimumYear: 1970,
                maximumYear: now.year,
                onDateTimeChanged: (v) => value = v,
              ),
            ),
          ]),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      final picked = DateTime(value.year, value.month, value.day);
      start ? from = picked : to = picked;
      // Picked the wrong way round: swap.
      if (from != null && to != null && from!.isAfter(to!)) {
        final first = to;
        to = from;
        from = first;
      }
    });
  }

  Widget dateButton(String label, DateTime? d, bool start) => Expanded(
        child: CupertinoButton(
          onPressed: () => pick(start),
          child: Text(d == null ? label : '${d.day}/${d.month}/${d.year}'),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final idle = q.isEmpty && from == null && to == null;
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: CupertinoSearchTextField(onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
      ),
      child: SafeArea(
        child: Column(children: [
          Row(children: [
            dateButton('Dari tanggal', from, true),
            dateButton('Sampai tanggal', to, false),
            if (from != null || to != null)
              CupertinoButton(
                onPressed: () => setState(() => from = to = null),
                child: const Icon(CupertinoIcons.clear_circled_solid, semanticLabel: 'Hapus filter tanggal'),
              ),
          ]),
          Expanded(
            child: Gallery(
              title: 'Hasil',
              empty: idle ? 'Ketik nama file, album, atau tanggal' : 'Tidak ada hasil',
              items: idle ? const [] : widget.all.where(match).toList(),
            ),
          ),
        ]),
      ),
    );
  }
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
