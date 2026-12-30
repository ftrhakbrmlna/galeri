import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'group.dart';
import 'store.dart';
import 'ui.dart';
import 'more.dart';

final screen = GlobalKey();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initStore();
  final launch = await files.invokeMapMethod<String, dynamic>('launch');
  if (launch != null && launch['action'] == 'pick') picking = launch['type'] as String;
  const t = TextStyle(fontFamily: 'Inter', color: CupertinoColors.label, fontSize: 17);
  runApp(CupertinoApp(
    debugShowCheckedModeBanner: false,
    theme: CupertinoThemeData(
      textTheme: CupertinoTextThemeData(
        textStyle: t,
        navTitleTextStyle: t.copyWith(fontWeight: FontWeight.w600),
        navLargeTitleTextStyle: t.copyWith(fontSize: 34, fontWeight: FontWeight.w700),
        actionTextStyle: t.copyWith(color: CupertinoColors.activeBlue),
      ),
    ),
    builder: (_, child) => RepaintBoundary(key: screen, child: child),
    home: launch != null && launch['action'] == 'view' && launch['uri'] != null
        ? External(Uri.parse(launch['uri'] as String), video: launch['type'] == 'video')
        : const Home(),
  ));
}

void toggleFav(String id) {
  final s = {...favorites.value};
  s.remove(id) || s.add(id);
  favorites.value = s;
  save();
}

Future<void> share(Iterable<AssetEntity> items) async {
  final files = <XFile>[];
  for (final a in items) {
    final f = await a.originFile;
    if (f != null) files.add(XFile(f.path));
  }
  if (files.isNotEmpty) await SharePlus.instance.share(ShareParams(files: files));
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  List<AssetEntity> all = [];
  List<AssetPathEntity> folders = [];
  PermissionState? perm;
  int tab = 0, run = 0;
  late final AppLifecycleListener life;

  @override
  void initState() {
    super.initState();
    life = AppLifecycleListener(onResume: load);
    reload.addListener(load);
    load();
  }

  @override
  void dispose() {
    reload.removeListener(load);
    life.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final me = ++run;
    final p = await PhotoManager.requestPermissionExtend();
    if (!mounted || me != run) return;
    setState(() => perm = p);
    if (!p.hasAccess) return;
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      filterOption: FilterOptionGroup(
        orders: const [OrderOption(type: OrderOptionType.createDate, asc: false)],
      ),
    );
    final items = <AssetEntity>[];
    final root = paths.where((e) => e.isAll).firstOrNull;
    for (var page = 0; root != null; page++) {
      final part = await root.getAssetListPaged(page: page, size: 500);
      if (!mounted || me != run) return;
      items.addAll(part);
      // shortcut: publish only the first and final batch to limit rebuilds.
      if (page == 0) setState(() => all = [...items]);
      if (part.length < 500) break;
    }
    if (!mounted || me != run) return;
    setState(() {
      all = items;
      folders = paths.where((e) => !e.isAll).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (perm != null && !perm!.hasAccess) {
      return CupertinoPageScaffold(
        child: Center(
          child: CupertinoButton.filled(
            onPressed: PhotoManager.openSetting,
            child: const Text('Izinkan akses foto'),
          ),
        ),
      );
    }
    return CupertinoPageScaffold(
      child: Stack(children: [
        tab == 0
            ? Gallery(title: 'Library', items: all, filters: true,
                onLimited: perm == PermissionState.limited
                    ? () async {
                        await PhotoManager.presentLimited();
                        await load();
                      }
                    : null)
            : ValueListenableBuilder(valueListenable: changed, builder: (_, __, ___) => collections()),
        Positioned(
          left: 0,
          right: 0,
          bottom: MediaQuery.paddingOf(context).bottom + 12,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
              decoration: BoxDecoration(color: const Color(0xDD1C1C1E), borderRadius: BorderRadius.circular(30)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final (i, label) in ['Library', 'Collections'].indexed)
                  CupertinoButton(
                    onPressed: () => setState(() => tab = i),
                    child: Text(label, style: TextStyle(fontFamily: 'Inter',
                        color: tab == i ? CupertinoColors.activeBlue : CupertinoColors.white)),
                  ),
              ]),
            ),
            CupertinoButton(
              onPressed: () => Navigator.of(context)
                  .push(CupertinoPageRoute<void>(builder: (_) => SearchPage(all))),
              child: const DecoratedBox(
                decoration: BoxDecoration(color: Color(0xDD1C1C1E), shape: BoxShape.circle),
                child: Padding(padding: EdgeInsets.all(12), child: Icon(CupertinoIcons.search, color: CupertinoColors.white)),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget collections() {
    Widget row(String name, IconData icon, Future<List<AssetEntity>> Function() get, {String? album, bool secret = false}) => CupertinoListTile(
          leading: Icon(icon),
          title: Text(name),
          trailing: const CupertinoListTileChevron(),
          onTap: () async {
            final items = await get();
            if (!mounted) return;
            Navigator.of(context).push(CupertinoPageRoute<void>(
                builder: (_) => CupertinoPageScaffold(child: Gallery(title: name, items: items, album: album, secret: secret))));
          },
        );
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        const CupertinoSliverNavigationBar(largeTitle: Text('Collections')),
        SliverList.list(children: [
          for (final name in albums.keys)
            GestureDetector(
              onLongPress: () async {
                final action = await choose(context, name, {'Ganti nama': 1, 'Hapus album': 2});
                if (action == null || !mounted) return;
                final next = action == 1 ? await askName(context) : null;
                if (action == 1 && next == null) return;
                final ids = albums.remove(name)!;
                if (next != null) albums[next] = ids;
                await save();
              },
              child: row(name, CupertinoIcons.rectangle_stack,
                  () async => all.where((a) => albums[name]?.contains(a.id) ?? false).toList(), album: name),
            ),
          CupertinoListTile(
            leading: const Icon(CupertinoIcons.add),
            title: const Text('Album baru'),
            onTap: () async {
              final name = await askName(context);
              if (name == null) return;
              albums[name] = {};
              await save();
            },
          ),
          row('Favorit', CupertinoIcons.heart, () async => all.where((a) => favorites.value.contains(a.id)).toList()),
          row('Video', CupertinoIcons.videocam, () async => all.where((a) => a.type == AssetType.video).toList()),
          row('Disembunyikan', CupertinoIcons.eye_slash, () async => all.where((a) => hidden.contains(a.id)).toList(), secret: true),
          CupertinoListTile(
            leading: const Icon(CupertinoIcons.trash),
            title: const Text('Sampah'),
            onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const TrashPage())),
          ),
          for (final f in folders)
            row(f.name, CupertinoIcons.folder, () async => f.getAssetListRange(start: 0, end: await f.assetCountAsync)),
          const SizedBox(height: 100),
        ]),
      ],
    );
  }
}

class Gallery extends StatefulWidget {
  const Gallery({super.key, required this.title, required this.items, this.filters = false, this.onLimited, this.album, this.secret = false});
  final String? album;
  final bool secret;
  final String title;
  final List<AssetEntity> items;
  final bool filters;
  final VoidCallback? onLimited;
  @override
  State<Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<Gallery> {
  int cols = 4, filter = 0;
  final pointers = <int, Offset>{};
  double? start;
  Set<String>? picked;

  void pinch(PointerEvent e) {
    if (!pointers.containsKey(e.pointer)) return;
    pointers[e.pointer] = e.position;
    if (pointers.length != 2 || start == null) return;
    final d = (pointers.values.first - pointers.values.last).distance;
    final r = d / start!;
    if (r > 1.25 || r < 0.8) {
      setState(() => cols = (cols + (r > 1 ? -1 : 1)).clamp(2, 7));
      start = d;
    }
  }

  void lift(PointerEvent e) => setState(() {
        pointers.remove(e.pointer);
        start = null;
      });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([favorites, changed]),
        builder: (context, _) {
          final fav = favorites.value;
          final source = widget.items
              .where((a) => !gone.contains(a.id) && hidden.contains(a.id) == widget.secret &&
                  (picking == null || picking == '*' || (a.type == AssetType.video) == (picking == 'video')) &&
                  (widget.album == null || (albums[widget.album]?.contains(a.id) ?? false)))
              .toList();
          final since = DateTime.now().subtract(const Duration(days: 30));
          final items = switch (filter) {
            1 => source.where((a) => a.createDateTime.isAfter(since)).toList(),
            2 => source.where((a) => a.type == AssetType.video).toList(),
            3 => source.where((a) => fav.contains(a.id)).toList(),
            _ => source,
          };
          return Listener(
            onPointerDown: (e) => setState(() {
              pointers[e.pointer] = e.position;
              if (pointers.length == 2) start = (pointers.values.first - pointers.values.last).distance;
            }),
            onPointerMove: pinch,
            onPointerUp: lift,
            onPointerCancel: lift,
            child: CustomScrollView(
              physics: pointers.length > 1 ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
              slivers: [
                CupertinoSliverNavigationBar(
                  largeTitle: Text(widget.title),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (picked != null && picked!.isNotEmpty)
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => share(items.where((a) => picked!.contains(a.id))),
                        child: const Icon(CupertinoIcons.share),
                      ),
                    if (picked != null && picked!.isNotEmpty) ...[
                      CupertinoButton(
                        padding: const EdgeInsets.only(left: 12),
                        onPressed: () => addToAlbum(this.context, picked!),
                        child: const Icon(CupertinoIcons.add_circled),
                      ),
                      CupertinoButton(
                        padding: const EdgeInsets.only(left: 12),
                        onPressed: () => delete(this.context, items.where((a) => picked!.contains(a.id)).toList()),
                        child: const Icon(CupertinoIcons.trash, color: CupertinoColors.destructiveRed),
                      ),
                    ],
                    CupertinoButton(
                      padding: const EdgeInsets.only(left: 12),
                      onPressed: () => setState(() => picked = picked == null ? {} : null),
                      child: Text(picked == null ? 'Select' : 'Cancel'),
                    ),
                    if (widget.onLimited != null)
                      CupertinoButton(
                        padding: const EdgeInsets.only(left: 12),
                        onPressed: widget.onLimited,
                        child: const Icon(CupertinoIcons.ellipsis_circle),
                      ),
                  ]),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('${items.length} item'),
                      if (widget.filters)
                        CupertinoSlidingSegmentedControl<int>(
                          groupValue: filter,
                          onValueChanged: (v) => setState(() => filter = v!),
                          children: const {0: Text('Semua'), 1: Text('Terkini'), 2: Text('Video'), 3: Text('Favorit')},
                        ),
                    ]),
                  ),
                ),
                for (final group in groupByDay(items, (a) => a.createDateTime)) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                      child: Text('${group.day.day}/${group.day.month}/${group.day.year}',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ),
                  SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols, mainAxisSpacing: 2, crossAxisSpacing: 2),
                    itemCount: group.items.length,
                    itemBuilder: (context, i) => tile(context, items, group.items[i]),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 100)),
              ],
            ),
          );
        },
      );

  Widget tile(BuildContext context, List<AssetEntity> items, AssetEntity a) => GestureDetector(
        key: ValueKey(a.id),
        onTap: () {
          if (picking != null) {
            files.invokeMethod('pick', {'id': a.id, 'video': a.type == AssetType.video});
          } else if (picked != null) {
            setState(() => picked!.remove(a.id) || picked!.add(a.id));
          } else {
            Navigator.of(context, rootNavigator: true)
                .push(CupertinoPageRoute<void>(builder: (_) => Viewer(items, items.indexOf(a))));
          }
        },
        onLongPress: picking != null ? null : () => menu(this.context, a, widget.album),
        child: Stack(fit: StackFit.expand, children: [
          Hero(
            tag: a.id,
            child: AssetEntityImage(a, isOriginal: false, thumbnailSize: const ThumbnailSize.square(200), fit: BoxFit.cover),
          ),
          if (a.type == AssetType.video)
            Positioned(
              right: 4,
              bottom: 4,
              child: Text('${a.duration ~/ 60}:${(a.duration % 60).toString().padLeft(2, '0')}',
                  style: const TextStyle(fontSize: 12, color: CupertinoColors.white, shadows: [Shadow(blurRadius: 4)])),
            ),
          if (picked?.contains(a.id) ?? false)
            const Align(alignment: Alignment.topRight,
                child: Icon(CupertinoIcons.check_mark_circled_solid, color: CupertinoColors.activeBlue)),
        ]),
      );
}

Future<void> menu(BuildContext context, AssetEntity a, String? album) async {
  // Blur is rendered once into an image, never per frame.
  final box = screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final shot = await box.toImage(pixelRatio: .25);
  final rec = ui.PictureRecorder();
  Canvas(rec).drawImage(shot, Offset.zero,
      Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6, tileMode: TileMode.clamp));
  final picture = rec.endRecording();
  final blurred = await picture.toImage(shot.width, shot.height);
  shot.dispose();
  picture.dispose();
  if (!context.mounted) return;
  final style = CupertinoTheme.of(context).textTheme.textStyle.copyWith(color: CupertinoColors.white);
  await showGeneralDialog<void>(
    context: context,
    pageBuilder: (dialog, _, __) {
      Widget item(String label, IconData icon, VoidCallback onTap, [Color color = CupertinoColors.white]) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Navigator.pop(dialog);
              onTap();
            },
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0x33FFFFFF), width: .5))),
              child: Row(children: [Expanded(child: Text(label, style: TextStyle(color: color))), Icon(icon, color: color, size: 20)]),
            ),
          );
      return DefaultTextStyle(
        style: style,
        child: GestureDetector(
          onTap: () => Navigator.pop(dialog),
          child: Stack(fit: StackFit.expand, children: [
            RawImage(image: blurred, fit: BoxFit.cover),
            const ColoredBox(color: Color(0x88000000)),
            SafeArea(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 20),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: AssetEntityImage(a, isOriginal: false, thumbnailSize: const ThumbnailSize.square(800)),
                    ),
                  ),
                ),
                Flexible(
                  flex: 2,
                  child: SingleChildScrollView(child: Container(
                  width: 250,
                  decoration: BoxDecoration(color: const Color(0xFF2C2C2E), borderRadius: BorderRadius.circular(16)),
                  child: Column(children: [
                    if (a.type == AssetType.image) ...[
                      item('Copy', CupertinoIcons.doc_on_doc,
                          () => report(context, () => files.invokeMethod('copy', a.id))),
                      item('Set as Wallpaper', CupertinoIcons.photo, () => Navigator.of(context)
                          .push(CupertinoPageRoute<void>(builder: (_) => WallpaperPage(a)))),
                    ],
                    item('Info', CupertinoIcons.info, () => info(context, a)),
                    item('Share', CupertinoIcons.share, () => share([a])),
                    item('Favorite', favorites.value.contains(a.id) ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                        () => toggleFav(a.id)),
                    item('Add to Album', CupertinoIcons.add_circled, () => addToAlbum(context, [a.id])),
                    if (album != null)
                      item('Remove from Album', CupertinoIcons.minus_circle, () {
                        albums[album]?.remove(a.id);
                        save();
                      }),
                    item(hidden.contains(a.id) ? 'Unhide' : 'Hide', CupertinoIcons.eye_slash, () {
                      hidden.remove(a.id) || hidden.add(a.id);
                      save();
                    }),
                    item('Delete', CupertinoIcons.trash, () => delete(context, [a]), CupertinoColors.destructiveRed),
                  ]),
                ))),
              ]),
            ),
          ]),
        ),
      );
    },
  );
  // The dialog may still be animating out; the image is left to the GC.
}

class Viewer extends StatefulWidget {
  const Viewer(this.items, this.index, {super.key});
  final List<AssetEntity> items;
  final int index;
  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> {
  late final page = PageController(initialPage: widget.index);
  final zoom = TransformationController();
  late int i = widget.index;
  bool zoomed = false;

  @override
  void dispose() {
    page.dispose();
    zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: CupertinoNavigationBar(
          middle: Text('${i + 1} / ${widget.items.length}'),
          trailing: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => share([widget.items[i]]),
            child: const Icon(CupertinoIcons.share),
          ),
        ),
        child: GestureDetector(
          onVerticalDragEnd: zoomed
              ? null
              : (d) {
                  if ((d.primaryVelocity ?? 0) > 300) Navigator.pop(context);
                },
          child: PageView.builder(
            controller: page,
            physics: zoomed ? const NeverScrollableScrollPhysics() : null,
            itemCount: widget.items.length,
            onPageChanged: (v) => setState(() {
              i = v;
              zoomed = false;
              zoom.value = Matrix4.identity();
            }),
            itemBuilder: (_, n) => widget.items[n].type == AssetType.video
                ? VideoView(asset: widget.items[n])
                : InteractiveViewer(
              transformationController: n == i ? zoom : null,
              panEnabled: zoomed,
              maxScale: 5,
              onInteractionEnd: (_) => setState(() => zoomed = zoom.value.getMaxScaleOnAxis() > 1.01),
              child: Hero(
                tag: widget.items[n].id,
                child: AssetEntityImage(widget.items[n],
                    isOriginal: false, thumbnailSize: const ThumbnailSize(1440, 2560), fit: BoxFit.contain),
              ),
            ),
          ),
        ),
      );
}
