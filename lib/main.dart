import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'group.dart';
import 'store.dart';
import 'ui.dart';
import 'more.dart';
import 'motion.dart';
import 'loading.dart';
import 'edit.dart';
import 'states.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter/gestures.dart';
import 'slideshow.dart';
import 'trim.dart';
import 'duplicates.dart';
import 'sharesheet.dart';
import 'settings.dart';
import 'timeline.dart';
import 'extras.dart';
import 'albums.dart';
import 'v2.dart';
import 'info.dart';
import 'tools.dart';
import 'cleaner.dart';
import 'collage.dart';
import 'package:flutter/services.dart';

final screen = GlobalKey();

bool pickMany = false;

/// Opened from another app's "Edit with": edit one photo, then go back.
class EditLaunch extends StatefulWidget {
  const EditLaunch(this.id, {super.key});
  final String? id;
  @override
  State<EditLaunch> createState() => _EditLaunchState();
}

class _EditLaunchState extends State<EditLaunch> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => open());
  }

  Future<void> open() async {
    await PhotoManager.requestPermissionExtend();
    final id = widget.id;
    final a = id == null ? null : await AssetEntity.fromId(id);
    if (!mounted) return;
    if (a != null) {
      await Navigator.push(context, CupertinoPageRoute<void>(builder: (_) => EditPage(a)));
    } else {
      await choose(context, 'Foto ini tidak bisa diedit dari sini', const <String, bool>{});
    }
    await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(color: CupertinoColors.black);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initStore();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 160 << 20;
  final launch = await files.invokeMapMethod<String, dynamic>('launch');
  if (launch != null && launch['action'] == 'pick') {
    picking = launch['type'] as String;
    pickMany = launch['multi'] == true;
  }
  const t = TextStyle(fontFamily: 'Inter', color: CupertinoColors.label, fontSize: 17);
  runApp(ValueListenableBuilder(
    valueListenable: themeMode,
    builder: (_, mode, __) => CupertinoApp(
    debugShowCheckedModeBanner: false,
    title: 'Kala',
    navigatorKey: navigator,
    theme: CupertinoThemeData(
      brightness: const [null, Brightness.light, Brightness.dark][mode],
      textTheme: CupertinoTextThemeData(
        textStyle: t,
        navTitleTextStyle: t.copyWith(fontWeight: FontWeight.w600),
        navLargeTitleTextStyle: t.copyWith(fontSize: 34, fontWeight: FontWeight.w700),
        actionTextStyle: t.copyWith(color: CupertinoColors.activeBlue, fontSize: 23),
      ),
    ),
    builder: (_, child) => FitScreen(child: RepaintBoundary(key: screen, child: LockGate(child: child!))),
    home: launch != null && launch['action'] == 'edit'
        ? EditLaunch(launch['id'] as String?)
        : launch != null && launch['action'] == 'view' && launch['uri'] != null
        ? External(Uri.parse(launch['uri'] as String), video: launch['type'] == 'video')
        : (picking != null ? const Home() : const Splash(Home())),
  )));
}

void toggleFav(String id) {
  final s = {...favorites.value};
  s.remove(id) || s.add(id);
  favorites.value = s;
  save();
}

final navigator = GlobalKey<NavigatorState>();

Future<void> share(Iterable<AssetEntity> items) async {
  final list = items.toList();
  if (list.isEmpty) return;
  await showGeneralDialog<void>(
    context: navigator.currentState!.overlay!.context,
    barrierDismissible: true,
    barrierLabel: 'Tutup',
    barrierColor: const Color(0x88000000),
    transitionDuration: const Duration(milliseconds: 430),
    pageBuilder: (_, __, ___) => Align(alignment: Alignment.bottomCenter, child: ShareSheet(list)),
    transitionBuilder: (_, anim, __, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero)
          .animate(CurvedAnimation(parent: anim, curve: const Cubic(.32, .72, 0, 1), reverseCurve: Curves.easeInCubic)),
      child: child,
    ),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  List<AssetEntity> all = [];
  PermissionState? perm;
  int tab = 0, run = 0, switches = 0;
  bool loaded = false, switching = false;

  Future<void> select(int i) async {
    final me = ++switches;
    setState(() {
      tab = i;
      switching = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (mounted && me == switches) setState(() => switching = false);
  }
  late final AppLifecycleListener life;

  @override
  void initState() {
    super.initState();
    life = AppLifecycleListener(onResume: load);
    reload.addListener(load);
    PhotoManager.addChangeCallback(mediaChanged);
    PhotoManager.startChangeNotify();
    load();
  }

  @override
  void dispose() {
    reload.removeListener(load);
    debounce?.cancel();
    PhotoManager.removeChangeCallback(mediaChanged);
    PhotoManager.stopChangeNotify();
    life.dispose();
    super.dispose();
  }

  Timer? debounce;
  // A burst of camera or download events becomes one reload.
  void mediaChanged(Object? _) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 600), load);
  }

  bool asking = false;

  // Only the first run and the retry button prompt; a resume after "Deny" must not ask again.
  Future<void> load({bool ask = false}) async {
    if (asking) return;
    final me = ++run;
    final PermissionState p;
    asking = true;
    try {
      p = perm != null && !perm!.hasAccess && !ask
          ? await PhotoManager.getPermissionState(requestOption: const PermissionRequestOption())
          : await PhotoManager.requestPermissionExtend();
    } finally {
      asking = false;
    }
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
      if (page == 0 && !loaded) {
        setState(() {
          all = [...items];
          loaded = true;
        });
      }
      if (part.length < 500) break;
    }
    if (!mounted || me != run) return;
    setState(() {
      all = items;
      library = items;
      loaded = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (perm != null && !perm!.hasAccess) return Denied(() => load(ask: true));
    return CupertinoPageScaffold(
      child: Stack(children: [
        for (final (i, page) in [
          Gallery(title: 'Library', items: all, filters: true,
              onLimited: perm == PermissionState.limited
                  ? () async {
                      await PhotoManager.presentLimited();
                      await load();
                    }
                  : null),
          ValueListenableBuilder(valueListenable: changed, builder: (_, __, ___) => albumTab()),
          ValueListenableBuilder(valueListenable: changed, builder: (_, __, ___) => collections()),
        ].indexed)
          IgnorePointer(
            ignoring: tab != i,
            child: HeroMode(
              enabled: tab == i,
              child: AnimatedOpacity(
                opacity: tab == i ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                child: page,
              ),
            ),
          ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: switching || !loaded ? const SkeletonPage() : const SizedBox.shrink(),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: MediaQuery.paddingOf(context).bottom + 10,
          child: BottomBar(
            tab: tab,
            onSelect: select,
            onSearch: () => Navigator.of(context).push(FastRoute<void>(builder: (_) => SearchPage(all))),
          ),
        ),
      ]),
    );
  }

  Widget albumTab() => CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('Album'),
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () async {
                final name = await askName(context);
                if (name == null) return;
                albums[name] = {};
                await save();
              },
              child: const Icon(CupertinoIcons.add),
            ),
          ),
          if (albums.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(CupertinoIcons.rectangle_stack, 'Belum ada album', detail: 'Ketuk + untuk membuat album.'),
            ),
          if (albums.length > 1)
            SliverToBoxAdapter(
                child: CupertinoButton(onPressed: () => sortAlbums(context), child: const Text('Urutkan album'))),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 130),
            sliver: SliverGrid.count(
              crossAxisCount: 2,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              childAspectRatio: .8,
              children: [for (final name in albumOrder()) albumCard(name)],
            ),
          ),
        ],
      );

  Widget albumCard(String name) {
    final items = all.where((a) => albums[name]!.contains(a.id) && !gone.contains(a.id) && !hidden.contains(a.id)).toList();
    return Press(
      onTap: () => Navigator.of(context).push(FastRoute<void>(
          builder: (_) => CupertinoPageScaffold(child: Gallery(title: name, items: items, album: name)))),
      onLongPress: (_) => albumMenu(context, name, items),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox.expand(
              child: items.isEmpty
                  ? const ColoredBox(color: Color(0x22808080), child: Icon(CupertinoIcons.photo_on_rectangle))
                  : thumb(coverOf(name, items)),
            ),
          ),
        ),
        Text(pinned().contains(name) ? '📌 $name' : name, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text('${items.length}', style: const TextStyle(fontSize: 18, color: CupertinoColors.systemGrey)),
      ]),
    );
  }

  Widget collections() {
    Widget row(String name, IconData icon, Future<List<AssetEntity>> Function() get, {String? album, bool secret = false}) => CupertinoListTile(
          leading: Icon(icon),
          title: Text(name),
          trailing: const CupertinoListTileChevron(),
          onTap: () async {
            if (secret && !await unlock()) return;
            final items = await get();
            if (!mounted) return;
            Navigator.of(context).push(FastRoute<void>(
                builder: (_) => CupertinoPageScaffold(child: Gallery(title: name, items: items, album: album, secret: secret))));
          },
        );
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        const CupertinoSliverNavigationBar(largeTitle: Text('Collections')),
        SliverList.list(children: [
          CupertinoListTile(
            leading: const Icon(CupertinoIcons.settings),
            title: const Text('Pengaturan'),
            trailing: const CupertinoListTileChevron(),
            onTap: () => Navigator.of(context).push(FastRoute<void>(builder: (_) => const SettingsPage())),
          ),
          CupertinoListTile(
            leading: const Icon(CupertinoIcons.square_grid_2x2),
            title: const Text('Buat Kolase'),
            trailing: const CupertinoListTileChevron(),
            onTap: () => Navigator.of(context).push(FastRoute<void>(builder: (_) => const PickPage())),
          ),
          CupertinoListTile(
            leading: const Icon(CupertinoIcons.sparkles),
            title: const Text('Kenangan'),
            trailing: const CupertinoListTileChevron(),
            onTap: () => Navigator.of(context).push(FastRoute<void>(builder: (_) {
              final found = memories(all.where((a) => !gone.contains(a.id) && !hidden.contains(a.id)).toList());
              return CupertinoPageScaffold(
                child: CustomScrollView(slivers: [
                  const CupertinoSliverNavigationBar(largeTitle: Text('Kenangan')),
                  if (found.isEmpty)
                    const SliverFillRemaining(
                        hasScrollBody: false,
                        child: EmptyState(CupertinoIcons.sparkles, 'Belum ada kenangan untuk hari ini'))
                  else
                    PeriodCards(found),
                ]),
              );
            })),
          ),
          CupertinoListTile(
            leading: const Icon(CupertinoIcons.chart_pie),
            title: const Text('Pembersih Penyimpanan'),
            trailing: const CupertinoListTileChevron(),
            onTap: () => Navigator.of(context).push(FastRoute<void>(builder: (_) => const CleanerPage())),
          ),
          row('Favorit', CupertinoIcons.heart, () async => all.where((a) => favorites.value.contains(a.id)).toList()),
          row('Video', CupertinoIcons.videocam, () async => all.where((a) => a.type == AssetType.video).toList()),
          row('Disembunyikan', CupertinoIcons.eye_slash, () async => all.where((a) => hidden.contains(a.id)).toList(), secret: true),
          CupertinoListTile(
            leading: const Icon(CupertinoIcons.square_on_square),
            title: const Text('Duplicates'),
            trailing: const CupertinoListTileChevron(),
            onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const DuplicatesPage())),
          ),
          CupertinoListTile(
            leading: const Icon(CupertinoIcons.trash),
            title: const Text('Sampah'),
            onTap: () async {
              if (await unlock() && mounted) {
                Navigator.of(context).push(FastRoute<void>(builder: (_) => const TrashPage()));
              }
            },
          ),
          row('Screenshot', CupertinoIcons.device_phone_portrait, () async => all
              .where((a) => '${a.relativePath} ${a.title}'.toLowerCase().contains('screenshot'))
              .toList()),
          CupertinoListTile(
            leading: const Icon(CupertinoIcons.sort_down),
            title: const Text('Urutkan Semua Foto'),
            trailing: const CupertinoListTileChevron(),
            onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(
                builder: (_) => SortedPage(all.where((a) => !gone.contains(a.id) && !hidden.contains(a.id)).toList()))),
          ),
          CupertinoListTile(
            leading: const Icon(CupertinoIcons.trash_circle),
            title: const Text('Screenshot Lama'),
            trailing: const CupertinoListTileChevron(),
            onTap: () =>
                oldScreenshots(context, all.where((a) => !gone.contains(a.id) && !hidden.contains(a.id)).toList()),
          ),
          const SizedBox(height: 130),
        ]),
      ],
    );
  }
}

class Gallery extends StatefulWidget {
  const Gallery({super.key, required this.title, required this.items, this.filters = false, this.onLimited, this.album, this.secret = false, this.empty});
  final String? empty;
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
  int cols = prefs.getInt('cols') ?? 4, filter = 0, period = prefs.getInt('period') ?? 2; // 0 years, 1 months, 2 all
  final pointers = <int, Offset>{};
  double? start;
  Set<String>? picked = pickMany ? {} : null;

  // Swipe selection: sideways starts it, then the finger can go anywhere.
  final scroll = ScrollController();
  List<AssetEntity> shown = [];
  Set<String> before = {};
  Offset at = Offset.zero;
  int? anchor;
  bool adding = true;
  Timer? edge;

  @override
  void dispose() {
    edge?.cancel();
    scroll.dispose();
    super.dispose();
  }

  int? indexAt(Offset p) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, p, View.of(context).viewId);
    for (final entry in result.path) {
      final t = entry.target;
      if (t is RenderMetaData && t.metaData is AssetEntity) {
        final i = shown.indexOf(t.metaData as AssetEntity);
        return i < 0 ? null : i;
      }
    }
    return null;
  }

  void sweep() {
    final i = indexAt(at), a = anchor;
    if (i == null || a == null || picked == null) return;
    final range = shown.sublist(min(a, i), max(a, i) + 1).map((x) => x.id).toSet();
    setState(() => picked = adding ? {...before, ...range} : before.difference(range));
  }

  void startSwipe(DragStartDetails d) {
    at = d.globalPosition;
    anchor = indexAt(at);
    if (anchor == null) return;
    before = {...picked!};
    adding = !before.contains(shown[anchor!].id);
    sweep();
    final height = realSize(context).height;
    edge?.cancel();
    edge = Timer.periodic(const Duration(milliseconds: 16), (_) {
      final speed = at.dy < 130 ? -12.0 : (at.dy > height - 160 ? 12.0 : 0.0);
      if (speed == 0 || !scroll.hasClients) return;
      scroll.jumpTo((scroll.offset + speed).clamp(0.0, scroll.position.maxScrollExtent));
      sweep();
    });
  }

  void endSwipe() {
    edge?.cancel();
    anchor = null;
  }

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

  void lift(PointerEvent e) {
    final two = pointers.length == 2;
    pointers.remove(e.pointer);
    start = null;
    if (two) setState(() {});
  }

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
          shown = items;
          return GestureDetector(
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: picked == null ? null : startSwipe,
            onHorizontalDragUpdate: picked == null
                ? null
                : (d) {
                    at = d.globalPosition;
                    sweep();
                  },
            onHorizontalDragEnd: picked == null ? null : (_) => endSwipe(),
            onHorizontalDragCancel: picked == null ? null : endSwipe,
            child: Listener(
            onPointerDown: (e) {
              pointers[e.pointer] = e.position;
              if (pointers.length == 2) {
                setState(() => start = (pointers.values.first - pointers.values.last).distance);
              }
            },
            onPointerMove: pinch,
            onPointerUp: lift,
            onPointerCancel: lift,
            child: CustomScrollView(
              controller: scroll,
              cacheExtent: 700,
              physics: pointers.length > 1 ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
              slivers: [
                CupertinoSliverNavigationBar(
                  largeTitle: Text(widget.title),
                  trailing: pickMany
                      ? CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: picked!.isEmpty
                              ? null
                              : () {
                                  final chosen = items.where((a) => picked!.contains(a.id)).toList();
                                  if (chosen.isEmpty) return;
                                  files.invokeMethod('pickMany', {
                                    'ids': [for (final a in chosen) a.id],
                                    'videos': [for (final a in chosen) a.type == AssetType.video],
                                  });
                                },
                          child: Text('Kirim (${picked!.length})'),
                        )
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                    if (picked != null)
                      CupertinoButton(
                        padding: const EdgeInsets.only(right: 12),
                        onPressed: () => setState(() => picked =
                            items.every((a) => picked!.contains(a.id)) ? {} : {for (final a in items) a.id}),
                        child: const Icon(CupertinoIcons.checkmark_alt_circle, semanticLabel: 'Pilih semua'),
                      ),
                    if (picked == null && items.any((a) => a.type == AssetType.image))
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(context, rootNavigator: true).push(
                            zoomRoute(Slideshow(items.where((a) => a.type == AssetType.image).toList()))),
                        child: const Icon(CupertinoIcons.play_circle),
                      ),
                    if (picked != null && picked!.isNotEmpty)
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => share(items.where((a) => picked!.contains(a.id))),
                        child: const Icon(CupertinoIcons.share),
                      ),
                    if (picked != null && picked!.isNotEmpty) ...[
                      CupertinoButton(
                        padding: const EdgeInsets.only(left: 12),
                        onPressed: () async {
                          await bulk(this.context, items.where((a) => picked!.contains(a.id)).toList(), widget.secret);
                          if (mounted) setState(() => picked = null);
                        },
                        child: const Icon(CupertinoIcons.ellipsis_circle),
                      ),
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
                      if (widget.filters) ...[
                        CupertinoSlidingSegmentedControl<int>(
                          groupValue: period,
                          onValueChanged: (v) => setState(() => period = v!),
                          children: const {0: Text('Tahun'), 1: Text('Bulan'), 2: Text('Semua')},
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (widget.filters)
                        CupertinoSlidingSegmentedControl<int>(
                          groupValue: filter,
                          onValueChanged: (v) => setState(() => filter = v!),
                          children: {
                            for (final (n, label) in ['Semua', 'Terkini', 'Video', 'Favorit'].indexed)
                              n: SizedBox(height: 40, child: Center(child: Text(label, style: const TextStyle(fontSize: 18)))),
                          },
                        ),
                    ]),
                  ),
                ),
                if (items.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(CupertinoIcons.photo_on_rectangle,
                        widget.empty ?? (widget.album != null ? 'Album kosong' : 'Belum ada foto')),
                  ),
                if (widget.filters && period < 2) PeriodCards(periods(items, byMonth: period == 1)),
                if (widget.filters && period == 2 && filter == 0 && picked == null && picking == null)
                  PeriodCards(memories(items)),
                for (final group in groupByDay(
                    widget.filters && period < 2 ? <AssetEntity>[] : items, (a) => a.createDateTime)) ...[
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
                const SliverToBoxAdapter(child: SizedBox(height: 130)),
              ],
            ),
          ));
        },
      );

  Widget tile(BuildContext context, List<AssetEntity> items, AssetEntity a) => MetaData(
        key: ValueKey(a.id),
        metaData: a,
        behavior: HitTestBehavior.opaque,
        child: Press(
        onTap: () {
          if (picking != null && !pickMany) {
            files.invokeMethod('pick', {'id': a.id, 'video': a.type == AssetType.video});
          } else if (picked != null) {
            setState(() => picked!.remove(a.id) || picked!.add(a.id));
          } else {
            Navigator.of(context, rootNavigator: true)
                .push(zoomRoute(Viewer(items, items.indexOf(a))));
          }
        },
        onLongPress: picking != null ? null : (origin) => menu(this.context, a, widget.album, origin),
        child: Stack(fit: StackFit.expand, children: [
          hero(a, thumb(a)),
          if (a.type == AssetType.video)
            Positioned(
              right: 4,
              bottom: 4,
              child: Text('${a.duration ~/ 60}:${(a.duration % 60).toString().padLeft(2, '0')}',
                  style: const TextStyle(fontSize: 17, color: CupertinoColors.white, shadows: [Shadow(blurRadius: 4)])),
            ),
          if (isGif(a))
            const Positioned(
              left: 4,
              bottom: 4,
              child: Text('GIF',
                  style: TextStyle(fontSize: 17, color: CupertinoColors.white, shadows: [Shadow(blurRadius: 4)])),
            ),
          if (picked?.contains(a.id) ?? false)
            const Align(alignment: Alignment.topRight,
                child: Icon(CupertinoIcons.check_mark_circled_solid, color: CupertinoColors.activeBlue)),
        ]),
      ));
}

Future<void> menu(BuildContext context, AssetEntity a, String? album, Alignment origin) async {
  HapticFeedback.mediumImpact();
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
    transitionDuration: const Duration(milliseconds: 230),
    transitionBuilder: (_, anim, __, child) =>
        FadeTransition(opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut), child: child),
    pageBuilder: (dialog, anim, __) {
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
              child: Row(children: [Expanded(child: Text(label, style: TextStyle(color: color))), Icon(icon, color: color, size: 28)]),
            ),
          );
      return DefaultTextStyle(
        style: style,
        child: GestureDetector(
          onTap: () => Navigator.pop(dialog),
          child: Stack(fit: StackFit.expand, children: [
            RawImage(image: blurred, fit: BoxFit.cover),
            const ColoredBox(color: Color(0x88000000)),
            ScaleTransition(
              alignment: origin,
              scale: Tween<double>(begin: .7, end: 1).animate(
                  CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic)),
              child: SafeArea(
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
                          .push(FastRoute<void>(builder: (_) => WallpaperPage(a)))),
                    ],
                    if (a.type == AssetType.image)
                      item('Edit', CupertinoIcons.slider_horizontal_3,
                          () => Navigator.of(context).push(zoomRoute(EditPage(a)))),
                    item('Info', CupertinoIcons.info, () => info(context, a)),
                    item('Lainnya', CupertinoIcons.ellipsis, () => extras(context, a)),
                    item('Show in All Photos', CupertinoIcons.photo_on_rectangle,
                        () => Navigator.of(context).push(FastRoute<void>(builder: (_) => AllPhotos(a.id)))),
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
            )),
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

class _ViewerState extends State<Viewer> with SingleTickerProviderStateMixin {
  late final AnimationController animator;
  Animation<Matrix4>? tween;
  Offset tapped = Offset.zero;
  int fingers = 0;
  // While zoomed or pinching, paging and swipe-to-close must not steal the gesture.
  bool get locked => zoomed || fingers > 1;

  void touch(int change) {
    final was = fingers > 1;
    fingers = (fingers + change).clamp(0, 10);
    if (was != (fingers > 1)) {
      setState(() {
        drag = Offset.zero;
        dragging = false;
      });
    }
  }

  void doubleTap() {
    const scale = 2.8;
    final target = zoomed
        ? Matrix4.identity()
        : (Matrix4.translationValues(-tapped.dx * (scale - 1), -tapped.dy * (scale - 1), 0)
          ..multiply(Matrix4.diagonal3Values(scale, scale, 1)));
    tween = Matrix4Tween(begin: zoom.value, end: target)
        .animate(CurvedAnimation(parent: animator, curve: Curves.easeOutCubic));
    setState(() => zoomed = !zoomed);
    animator.forward(from: 0);
  }

  late final page = PageController(initialPage: widget.index);
  final zoom = TransformationController();
  late int i = widget.index;
  bool zoomed = false, dragging = false;
  Offset drag = Offset.zero, grab = Offset.zero;
  late final items = [...widget.items];
  late final strip = ScrollController(initialScrollOffset: widget.index * 32.0);
  bool scrubbing = false, settled = false;
  Animation<double>? opening;

  void opened(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) setState(() => settled = true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (opening != null) return;
    opening = ModalRoute.of(context)?.animation?..addStatusListener(opened);
    settled = opening?.isCompleted ?? true;
  }

  @override
  void initState() {
    super.initState();
    changed.addListener(sync);
    animator = AnimationController(vsync: this, duration: const Duration(milliseconds: 250))
      ..addListener(() => zoom.value = tween!.value);
  }

  void sync() {
    if (!mounted || !items.any((x) => gone.contains(x.id))) return;
    items.removeWhere((x) => gone.contains(x.id));
    if (items.isEmpty) return Navigator.pop(context);
    setState(() {
      if (i >= items.length) i = items.length - 1;
      zoomed = false;
      zoom.value = Matrix4.identity();
    });
    page.jumpToPage(i);
    if (strip.hasClients) strip.jumpTo(i * 32.0);
  }

  @override
  void dispose() {
    changed.removeListener(sync);
    animator.dispose();
    opening?.removeStatusListener(opened);
    page.dispose();
    strip.dispose();
    zoom.dispose();
    super.dispose();
  }

  void release(double velocity) {
    if (drag.dy > 120 || velocity > 700) {
      Navigator.pop(context);
    } else {
      // Swiping up opens the info page.
      final up = drag.dy < -80 || (drag.dy < 0 && velocity < -700);
      setState(() {
        dragging = false;
        drag = Offset.zero;
      });
      if (up) info(context, items[i]);
    }
  }

  Widget media(int n) {
    final a = items[n];
    final video = a.type == AssetType.video;
    final content = Center(
      child: AspectRatio(
        aspectRatio: ratio(a),
        // Neighbouring pages must not fly back to the grid with the open one.
        child: HeroMode(enabled: n == i, child: hero(
          a,
          video
              ? VideoView(asset: a)
              : Stack(fit: StackFit.expand, children: [
                  thumb(a),
                  if (settled) Image(
                    image: AssetEntityImageProvider(a,
                        isOriginal: isGif(a), thumbnailSize: isGif(a)
                            ? null
                            : (zoomed && n == i ? const ThumbnailSize(3200, 3200) : const ThumbnailSize(1440, 2560))),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: broken,
                    frameBuilder: (_, child, frame, sync) => sync || frame != null || zoomed ? child : const Shimmer(),
                  ),
                ]),
        )),
      ),
    );
    if (video) return KeyedSubtree(key: ValueKey(a.id), child: content);
    return Listener(
      key: ValueKey(a.id),
      onPointerDown: (_) => touch(1),
      onPointerUp: (_) => touch(-1),
      onPointerCancel: (_) => touch(-1),
      child: GestureDetector(
        onDoubleTapDown: (d) => tapped = d.localPosition,
        onDoubleTap: doubleTap,
        child: InteractiveViewer(
          transformationController: n == i ? zoom : null,
          panEnabled: zoomed,
          maxScale: 8,
          onInteractionStart: (_) => animator.stop(),
          onInteractionEnd: (_) => setState(() => zoomed = zoom.value.getMaxScaleOnAxis() > 1.01),
          child: content,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final far = (drag.dy / 400).clamp(0.0, 1.0);
    final a = items[i];
    final ink = CupertinoColors.label.resolveFrom(context);
    Widget action(IconData icon, VoidCallback? onTap) => CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          onPressed: onTap,
          child: Icon(icon, size: 36, color: onTap == null ? CupertinoColors.systemGrey : ink),
        );
    Widget pill(List<Widget> children) => Container(
          height: 54,
          constraints: const BoxConstraints(minWidth: 54),
          decoration: BoxDecoration(
            color: const CupertinoDynamicColor.withBrightness(color: Color(0xFFFFFFFF), darkColor: Color(0xFF1C1C1E))
                .resolveFrom(context),
            borderRadius: BorderRadius.circular(27),
            boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 12)],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: children),
        );
    final d = a.createDateTime, now = DateTime.now();
    final age = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
    final day = age == 0 ? 'Hari ini' : (age == 1 ? 'Kemarin' : '${d.day} ${months[d.month - 1]} ${d.year}');
    final time = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: CupertinoTheme.brightnessOf(context) == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: CupertinoPageScaffold(
        backgroundColor: CupertinoColors.systemBackground.resolveFrom(context).withValues(alpha: 1 - far),
        child: SafeArea(
          child: Column(children: [
            Opacity(
              opacity: 1 - far,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  pill([action(CupertinoIcons.chevron_back, () => Navigator.pop(context))]),
                  pill([
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text(day, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600)),
                        Text(time, style: const TextStyle(fontSize: 17)),
                      ]),
                    ),
                  ]),
                  pill([action(CupertinoIcons.ellipsis, () => menu(context, a, null, const Alignment(.85, -.85)))]),
                ]),
              ),
            ),
            Expanded(
              child: GestureDetector(
                onVerticalDragStart: locked
                    ? null
                    : (d) {
                        grab = d.localPosition;
                        page.jumpToPage(i);
                        setState(() => dragging = true);
                      },
                onVerticalDragUpdate: locked ? null : (d) => setState(() => drag = d.localPosition - grab),
                onVerticalDragEnd: locked ? null : (d) => release(d.primaryVelocity ?? 0),
                onVerticalDragCancel: locked ? null : () => release(0),
                child: AnimatedContainer(
                  duration: Duration(milliseconds: dragging ? 0 : 200),
                  curve: Curves.easeOutCubic,
                  transformAlignment: Alignment.center,
                  transform: Matrix4.translationValues(drag.dx, drag.dy, 0)
                    ..multiply(Matrix4.diagonal3Values(1 - far * .3, 1 - far * .3, 1)),
                  child: PageView.builder(
                    controller: page,
                    physics: locked ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
                    itemCount: items.length,
                    onPageChanged: (v) {
                      setState(() {
                        i = v;
                        zoomed = false;
                        zoom.value = Matrix4.identity();
                      });
                      if (!scrubbing && strip.hasClients) {
                        strip.animateTo(v * 32.0,
                            duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
                      }
                    },
                    itemBuilder: (_, n) => Opacity(opacity: dragging && n != i ? 0 : 1, child: media(n)),
                  ),
                ),
              ),
            ),
            Opacity(
              opacity: 1 - far,
              child: Column(children: [
                // Filmstrip: tap a thumbnail or slide the strip to move between photos.
                SizedBox(
                  height: 48,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n is ScrollStartNotification) scrubbing = n.dragDetails != null;
                      if (n is ScrollUpdateNotification && scrubbing) {
                        final t = (n.metrics.pixels / 32).round().clamp(0, items.length - 1);
                        if (t != i) page.jumpToPage(t);
                      }
                      if (n is ScrollEndNotification) scrubbing = false;
                      return false;
                    },
                    child: ListView.builder(
                      controller: strip,
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: (MediaQuery.sizeOf(context).width - 32) / 2),
                      itemExtent: 32,
                      itemCount: items.length,
                      itemBuilder: (_, n) => GestureDetector(
                        onTap: () => page.jumpToPage(n),
                        child: AnimatedPadding(
                          duration: const Duration(milliseconds: 150),
                          padding: EdgeInsets.symmetric(horizontal: n == i ? 0 : 2, vertical: n == i ? 0 : 7),
                          child: ClipRRect(borderRadius: BorderRadius.circular(3), child: thumb(items[n])),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    pill([action(CupertinoIcons.share, () => share([a]))]),
                    pill([
                      ValueListenableBuilder(
                        valueListenable: favorites,
                        builder: (_, fav, __) => action(
                            fav.contains(a.id) ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                            () => toggleFav(a.id)),
                      ),
                      action(CupertinoIcons.info, () => info(context, a)),
                      action(CupertinoIcons.slider_horizontal_3,
                          () => Navigator.of(context).push(zoomRoute(a.type == AssetType.image ? EditPage(a) : TrimPage(a)))),
                    ]),
                    pill([action(CupertinoIcons.trash, () => delete(context, [a]))]),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Plain newest-first grid, opened at the chosen photo.
class AllPhotos extends StatelessWidget {
  const AllPhotos(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) {
    final items = library.where((a) => !gone.contains(a.id) && !hidden.contains(a.id)).toList();
    final index = items.indexWhere((a) => a.id == id);
    final cell = (MediaQuery.sizeOf(context).width - 6) / 4;
    final row = index < 0 ? 0 : index ~/ 4;
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(middle: Text('Semua Foto')),
      child: SafeArea(
        child: GridView.builder(
          controller: ScrollController(initialScrollOffset: (row - 2).clamp(0, row) * (cell + 2)),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4, mainAxisSpacing: 2, crossAxisSpacing: 2),
          itemCount: items.length,
          itemBuilder: (context, n) => Press(
            onTap: () => Navigator.of(context).push(zoomRoute(Viewer(items, n))),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                  border: n == index ? Border.all(color: CupertinoColors.activeBlue, width: 3) : null),
              child: hero(items[n], SizedBox.expand(child: thumb(items[n]))),
            ),
          ),
        ),
      ),
    );
  }
}
