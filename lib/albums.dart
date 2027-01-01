import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'motion.dart';
import 'store.dart';
import 'ui.dart';

Set<String> pinned() => (prefs.getStringList('pinned') ?? []).toSet();

List<String> albumOrder() {
  final names = albums.keys.toList();
  final mode = prefs.getInt('albumSort') ?? 0;
  if (mode == 1) names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  if (mode == 2) names.sort((a, b) => albums[b]!.length.compareTo(albums[a]!.length));
  final pins = pinned();
  return [...names.where(pins.contains), ...names.where((n) => !pins.contains(n))];
}

Future<void> sortAlbums(BuildContext context) async {
  final mode = await choose(context, 'Urutkan album', {'Dibuat': 0, 'Nama': 1, 'Isi terbanyak': 2});
  if (mode == null) return;
  await prefs.setInt('albumSort', mode);
  await save();
}

AssetEntity coverOf(String name, List<AssetEntity> items) {
  final id = prefs.getString('cover_$name');
  return items.firstWhere((a) => a.id == id, orElse: () => items.first);
}

Future<void> albumMenu(BuildContext context, String name, List<AssetEntity> items) async {
  final pins = pinned();
  final action = await choose(context, name, {
    pins.contains(name) ? 'Lepas sematan' : 'Sematkan': 3,
    if (items.isNotEmpty) 'Ganti sampul': 4,
    'Ganti nama': 1,
    'Hapus album': 2,
  });
  if (action == null || !context.mounted) return;
  if (action == 3) {
    pins.remove(name) || pins.add(name);
  } else if (action == 4) {
    final id = await Navigator.of(context).push(CupertinoPageRoute<String>(
      builder: (c) => CupertinoPageScaffold(
        navigationBar: const CupertinoNavigationBar(middle: Text('Pilih sampul')),
        child: GridView.count(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2, children: [
          for (final a in items) GestureDetector(onTap: () => Navigator.pop(c, a.id), child: thumb(a)),
        ]),
      ),
    ));
    if (id == null) return;
    await prefs.setString('cover_$name', id);
  } else {
    final next = action == 1 ? await askName(context) : null;
    if (action == 1 && (next == null || next.isEmpty || albums.containsKey(next))) return;
    final ids = albums.remove(name)!;
    final cover = prefs.getString('cover_$name');
    await prefs.remove('cover_$name');
    final wasPinned = pins.remove(name);
    if (next != null) {
      albums[next] = ids;
      if (cover != null) await prefs.setString('cover_$next', cover);
      if (wasPinned) pins.add(next);
    }
  }
  await prefs.setStringList('pinned', pins.toList());
  await save();
}
