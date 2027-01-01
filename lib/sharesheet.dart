import 'dart:typed_data';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:share_plus/share_plus.dart';
import 'motion.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'store.dart';
import 'collage.dart';
import 'ui.dart';

const _wanted = [
  'com.whatsapp', 'com.instagram', 'com.zhiliaoapp.musically', 'com.ss.android.ugc', 'org.telegram',
  'org.thunderdog', 'com.facebook.orca', 'com.facebook.mlite', 'jp.naver.line', 'org.thoughtcrime', 'com.discord',
  'com.snapchat', 'com.twitter', 'com.google.android.apps.messaging', 'com.samsung.android.messaging',
  'com.android.mms', 'com.google.android.gm', 'com.microsoft.office.outlook', 'com.yahoo.mobile.client.android.mail',
  'com.samsung.android.email', 'com.android.email', 'ch.protonmail', 'com.google.android.keep',
  'com.samsung.android.app.notes', 'com.miui.notes', 'com.coloros.note', 'com.oneplus.note', 'com.vivo.notes',
  'com.microsoft.office.onenote', 'notion.id', 'com.samsung.android.app.sharelive', 'com.miui.mishare',
];

bool _messaging(Map<Object?, Object?> app) {
  final pkg = app['pkg'] as String;
  final text = '${app['label']} ${app['name']}'.toLowerCase();
  return _wanted.any(pkg.startsWith) ||
      text.contains('quick share') ||
      (pkg == 'com.google.android.gms' && text.contains('nearby'));
}

class ShareSheet extends StatefulWidget {
  const ShareSheet(this.items, {super.key});
  final List<AssetEntity> items;
  @override
  State<ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<ShareSheet> {
  late final picked = {for (final a in widget.items) a.id};
  final pages = PageController(viewportFraction: .62);
  final cache = <String, Future<List<Map<Object?, Object?>>?>>{};

  bool clean = prefs.getBool('clean') ?? false;
  int size = prefs.getInt('shareSize') ?? 0;

  List<AssetEntity> get chosen => widget.items.where((a) => picked.contains(a.id)).toList();
  bool get onlyImages => chosen.every((a) => a.type == AssetType.image);
  String get mime => onlyImages ? 'image/*' : (chosen.every((a) => a.type == AssetType.video) ? 'video/*' : '*/*');

  Future<List<Map<Object?, Object?>>?> apps() => cache['$mime ${chosen.length > 1}'] ??=
      files.invokeListMethod<Map<Object?, Object?>>('apps', {'mime': mime, 'multiple': chosen.length > 1});

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  Future<void> send(Map<Object?, Object?> app) => report(context, () => files.invokeMethod('send', {
        'ids': [for (final a in chosen) a.id],
        'videos': [for (final a in chosen) a.type == AssetType.video],
        'mime': mime,
        'clean': clean,
        'size': size,
        'pkg': app['pkg'],
        'name': app['name'],
      }));

  Future<void> pdf() => report(context, () async {
        final name = await files.invokeMethod<String>('pdf', [for (final a in chosen) a.id]);
        if (mounted) await choose(context, 'PDF tersimpan di folder Download:\n$name', const <String, bool>{});
      });

  Future<void> system() => report(context, () async {
        final list = <XFile>[];
        for (final a in chosen) {
          if (clean || (size > 0 && a.type == AssetType.image)) {
            final paths = await files.invokeListMethod<String>(
                'clean', {'ids': [a.id], 'videos': [a.type == AssetType.video], 'size': size});
            list.add(XFile(paths!.first));
            continue;
          }
          final f = await a.originFile;
          if (f != null) list.add(XFile(f.path));
        }
        if (list.isNotEmpty) await SharePlus.instance.share(ShareParams(files: list));
      });

  Widget action(String label, IconData icon, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        child: CupertinoButton(
          color: const Color(0xFF2C2C2E),
          borderRadius: BorderRadius.circular(12),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          onPressed: onTap,
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(color: CupertinoColors.white))),
            Icon(icon, color: CupertinoColors.white, size: 31),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final list = chosen;
    return Container(
      height: MediaQuery.sizeOf(context).height * .88,
      decoration: const BoxDecoration(
          color: Color(0xFF1C1C1E), borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      child: SafeArea(
        top: false,
        child: DefaultTextStyle(
          style: const TextStyle(fontFamily: 'Inter', color: CupertinoColors.white, fontSize: 22),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                SizedBox(
                    width: 52,
                    height: 52,
                    child: ClipRRect(borderRadius: BorderRadius.circular(8), child: thumb(widget.items.first))),
                const SizedBox(width: 12),
                Expanded(
                    child: Text('${list.length} item dipilih', style: const TextStyle(fontWeight: FontWeight.w600))),
                CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.pop(context),
                    child: const Icon(CupertinoIcons.xmark_circle_fill, size: 42, color: CupertinoColors.systemGrey)),
              ]),
            ),
            Expanded(
              child: PageView.builder(
                controller: pages,
                itemCount: widget.items.length,
                itemBuilder: (_, i) {
                  final a = widget.items[i];
                  return GestureDetector(
                    onTap: () => setState(() => picked.remove(a.id) || picked.add(a.id)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Center(child: AspectRatio(aspectRatio: ratio(a), child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Stack(fit: StackFit.expand, children: [
                          thumb(a),
                          Image(
                            image: AssetEntityImageProvider(a,
                                isOriginal: false, thumbnailSize: const ThumbnailSize(1440, 1440)),
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                          Positioned(
                            right: 10,
                            bottom: 10,
                            child: Icon(
                                picked.contains(a.id)
                                    ? CupertinoIcons.check_mark_circled_solid
                                    : CupertinoIcons.circle,
                                size: 39,
                                color: picked.contains(a.id) ? CupertinoColors.activeBlue : CupertinoColors.white),
                          ),
                        ]),
                      ))),
                    ),
                  );
                },
              ),
            ),
            if (list.isNotEmpty) ...[
              SizedBox(
                height: 118,
                child: FutureBuilder(
                  future: apps(),
                  builder: (_, s) => ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                    children: [
                      for (final app in (s.data ?? const <Map<Object?, Object?>>[]).where(_messaging))
                        GestureDetector(
                          onTap: () => send(app),
                          child: SizedBox(
                            width: 100,
                            child: Column(children: [
                              ClipRRect(
                                  borderRadius: BorderRadius.circular(14),
                                  child: Image.memory(app['icon'] as Uint8List,
                                      width: 58, height: 58, gaplessPlayback: true)),
                              const SizedBox(height: 4),
                              Text(app['label'] as String,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 15)),
                            ]),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<int>(
                    groupValue: size,
                    children: const {0: Text('Asli'), 2048: Text('Sedang'), 1080: Text('Kecil')},
                    onValueChanged: (v) {
                      setState(() => size = v!);
                      prefs.setInt('shareSize', v!);
                    },
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Row(children: [
                  const Expanded(child: Text('Hapus lokasi')),
                  CupertinoSwitch(
                    value: clean,
                    onChanged: (v) {
                      setState(() => clean = v);
                      prefs.setBool('clean', v);
                    },
                  ),
                ]),
              ),
              if (list.length == 1 && onlyImages)
                action('Salin Foto', CupertinoIcons.doc_on_doc,
                    () => report(context, () => files.invokeMethod('copy', list.first.id))),
              action('Tambah ke Album', CupertinoIcons.rectangle_stack_badge_plus,
                  () => addToAlbum(context, [for (final a in list) a.id])),
              if (onlyImages) action('Simpan sebagai PDF', CupertinoIcons.doc_richtext, pdf),
              if (onlyImages && list.length > 1 && list.length <= 9)
                action('Buat Kolase', CupertinoIcons.square_grid_2x2,
                    () => Navigator.of(context).push(FastRoute<void>(builder: (_) => CollagePage(list)))),
              action('Lainnya…', CupertinoIcons.ellipsis, system),
            ],
          ]),
        ),
      ),
    );
  }
}
