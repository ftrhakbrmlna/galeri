import 'dart:isolate';
import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'dedupe.dart';
import 'motion.dart';
import 'states.dart';
import 'store.dart';
import 'ui.dart';

Future<void> _scan((SendPort, List<MediaFile>) args) async {
  final (port, media) = args;
  port.send(await findDuplicates(media, (done, total) => port.send((done, total))));
}

class DuplicatesPage extends StatefulWidget {
  const DuplicatesPage({super.key});
  @override
  State<DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends State<DuplicatesPage> {
  final port = ReceivePort();
  Isolate? isolate;
  List<List<AssetEntity>>? groups;
  final picked = <String>{};
  double progress = 0;

  @override
  void initState() {
    super.initState();
    changed.addListener(prune);
    start();
  }

  @override
  void dispose() {
    changed.removeListener(prune);
    isolate?.kill(priority: Isolate.immediate); // this is also what "Batal" does
    port.close();
    super.dispose();
  }

  Future<void> start() async => report(context, () async {
        final rows = await files.invokeListMethod<List<Object?>>('sizes') ?? [];
        final media = <MediaFile>[
          for (final r in rows)
            if (r[2] != null && !hidden.contains(r[0]))
              (id: r[0] as String, size: r[1] as int, path: r[2] as String),
        ];
        if (!mounted) return;
        port.listen((message) {
          if (!mounted) return;
          if (message is (int, int)) {
            setState(() => progress = message.$2 == 0 ? 0 : message.$1 / message.$2);
          } else {
            final byId = {for (final a in library) a.id: a};
            setState(() => groups = [
                  for (final g in message as List<List<String>>)
                    [for (final id in g) if (byId[id] != null) byId[id]!],
                ].where((g) => g.length > 1).toList());
          }
        });
        isolate = await Isolate.spawn(_scan, (port.sendPort, media));
        if (!mounted) isolate?.kill(priority: Isolate.immediate);
      });

  void prune() {
    if (!mounted || groups == null) return;
    setState(() {
      picked.removeWhere(gone.contains);
      groups = [
        for (final g in groups!) g.where((a) => !gone.contains(a.id)).toList(),
      ].where((g) => g.length > 1).toList();
    });
  }

  // One copy of every group always stays unselected.
  void toggle(List<AssetEntity> group, AssetEntity a) => setState(() {
        if (picked.remove(a.id)) return;
        if (group.where((x) => !picked.contains(x.id)).length > 1) picked.add(a.id);
      });

  Widget results(List<List<AssetEntity>> list) {
    if (list.isEmpty) return const EmptyState(CupertinoIcons.checkmark_seal, 'Tidak ada foto dobel');
    return Column(children: [
      const Padding(
        padding: EdgeInsets.all(8),
        child: Text('Ketuk salinan yang mau dibuang. Satu di tiap grup selalu disisakan.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: list.length,
          itemBuilder: (_, i) => SizedBox(
            height: 120,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
              children: [
                for (final a in list[i])
                  GestureDetector(
                    onTap: () => toggle(list[i], a),
                    child: Container(
                      width: 108,
                      margin: const EdgeInsets.only(right: 4),
                      child: Stack(fit: StackFit.expand, children: [
                        thumb(a),
                        if (picked.contains(a.id))
                          const Align(
                              alignment: Alignment.bottomRight,
                              child: Icon(CupertinoIcons.check_mark_circled_solid, color: CupertinoColors.activeBlue)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      if (picked.isNotEmpty)
        CupertinoButton(
          onPressed: () => delete(context, library.where((a) => picked.contains(a.id)).toList()),
          child: Text('Pindahkan ${picked.length} ke Sampah',
              style: const TextStyle(color: CupertinoColors.destructiveRed)),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: const CupertinoNavigationBar(middle: Text('Duplicates')),
        child: SafeArea(
          child: groups != null
              ? results(groups!)
              : Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('Memeriksa… ${(progress * 100).round()}%'),
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: SizedBox(
                          height: 6,
                          child: ColoredBox(
                            color: const Color(0x33808080),
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: progress,
                              child: const ColoredBox(color: CupertinoColors.activeBlue),
                            ),
                          ),
                        ),
                      ),
                    ),
                    CupertinoButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
                  ]),
                ),
        ),
      );
}
