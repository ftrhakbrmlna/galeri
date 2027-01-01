import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'group.dart';

late SharedPreferences prefs;
const files = MethodChannel('galeri/files');
final favorites = ValueNotifier<Set<String>>({});
final changed = ValueNotifier(0);
final themeMode = ValueNotifier(0); // 0 system, 1 light, 2 dark
final reload = ValueNotifier(0);
final gone = <String>{};
Set<String> hidden = {};
Map<String, String> captions = {};
Map<String, Set<String>> albums = {};
List<Map<String, dynamic>> trash = [];
/// Non-null when another app asked us to pick: 'image', 'video' or '*'.
String? picking;
/// Every photo and video, newest first.
List<AssetEntity> library = [];

Future<void> initStore() async {
  prefs = await SharedPreferences.getInstance();
  themeMode.value = prefs.getInt('theme') ?? 0;
  favorites.value = (prefs.getStringList('fav') ?? []).toSet();
  hidden = (prefs.getStringList('hidden') ?? []).toSet();
  captions = (jsonDecode(prefs.getString('captions') ?? '{}') as Map<String, dynamic>).cast<String, String>();
  albums = (jsonDecode(prefs.getString('albums') ?? '{}') as Map<String, dynamic>)
      .map((k, v) => MapEntry(k, (v as List).cast<String>().toSet()));
  trash = (jsonDecode(prefs.getString('trash') ?? '[]') as List).cast<Map<String, dynamic>>();
  if (await files.invokeMethod<bool>('allowed') ?? false) {
    for (final e in trash.where((e) => daysLeft(e) <= 0).toList()) {
      try {
        if (await files.invokeMethod<bool>('sdNeeded', e['p']) ?? false) continue;
        await purge(e);
      } catch (_) {
        // Kept in the list and retried at the next start.
      }
    }
  }
}

Future<void> save() async {
  await prefs.setStringList('fav', favorites.value.toList());
  await prefs.setStringList('hidden', hidden.toList());
  await prefs.setString('albums', jsonEncode(albums.map((k, v) => MapEntry(k, v.toList()))));
  await prefs.setString('captions', jsonEncode(captions));
  await prefs.setString('trash', jsonEncode(trash));
  changed.value++;
  await syncNative();
}

/// The widget and the notification run without Flutter, so they get their own copy.
Future<void> syncNative() async {
  try {
    await files.invokeMethod('sync', {
      'hidden': hidden.toList(),
      'notify': prefs.getBool('notify') ?? false,
      'hour': prefs.getInt('hour') ?? 8,
      'hour': prefs.getInt('hour') ?? 8,
      'lock': prefs.getBool('applock') ?? false,
    });
  } catch (_) {
    // No platform side, as in tests.
  }
}

int daysLeft(Map<String, dynamic> e) =>
    30 - DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(e['t'] as int)).inDays;

/// False while the SD card holding this path is removed.
bool volumePresent(String path) => Directory(volumeRoot(path)).existsSync();

Future<void> needSdAccess(String path) async {
  if (await files.invokeMethod<bool>('sdNeeded', path) ?? false) {
    await files.invokeMethod('sdGrant');
    throw Exception('Pilih folder paling atas kartu SD, lalu ulangi');
  }
}

Future<void> moveToTrash(AssetEntity a) async {
  final from = await files.invokeMethod<String>('path', a.id);
  if (from == null) throw Exception('File tidak ditemukan');
  await needSdAccess(from);
  // One bin per volume, so nothing has to cross storage.
  final dir = '${volumeRoot(from)}/.Sampah';
  final now = DateTime.now().millisecondsSinceEpoch;
  final entry = <String, dynamic>{
    'p': '$dir/${now}_${from.split('/').last}',
    'o': from,
    't': now,
    'video': a.type == AssetType.video,
    'fav': favorites.value.contains(a.id),
    'cap': captions[a.id],
    'hidden': hidden.contains(a.id),
    'albums': [for (final m in albums.entries) if (m.value.contains(a.id)) m.key],
  };
  // Journal first, so a crash mid-move cannot orphan the file.
  trash.add(entry);
  await save();
  try {
    await files.invokeMethod('move', {'from': from, 'to': entry['p']});
  } catch (_) {
    trash.remove(entry);
    await save();
    rethrow;
  }
  gone.add(a.id);
  favorites.value = {...favorites.value}..remove(a.id);
  hidden.remove(a.id);
  for (final s in albums.values) {
    s.remove(a.id);
  }
  await save();
}

Future<void> restore(Map<String, dynamic> e) async {
  var to = e['o'] as String;
  if (!volumePresent(to)) throw Exception('Kartu SD tidak terpasang');
  await needSdAccess(to);
  if (await File(to).exists()) {
    final slash = to.lastIndexOf('/');
    to = '${to.substring(0, slash)}/pulih_${DateTime.now().millisecondsSinceEpoch}_${to.substring(slash + 1)}';
  }
  final id = await files.invokeMethod<String>('move', {'from': e['p'], 'to': to});
  trash.remove(e);
  if (id != null) {
    if (e['fav'] == true) favorites.value = {...favorites.value, id};
    if (e['hidden'] == true) hidden.add(id);
    if (e['cap'] != null) captions[id] = e['cap'] as String;
    for (final name in (e['albums'] as List)) {
      albums[name]?.add(id);
    }
  }
  await save();
  reload.value++;
}

Future<void> purge(Map<String, dynamic> e) async {
  final path = e['p'] as String;
  // A removed card keeps its entry, otherwise the file would be orphaned.
  if (!volumePresent(path)) return;
  await needSdAccess(path);
  await files.invokeMethod('delete', path);
  trash.remove(e);
  await save();
}

Future<bool> unlock() async =>
    !(prefs.getBool('lock') ?? false) || (await files.invokeMethod<bool>('auth') ?? false);

// Backups hold file paths, because media ids may change on another install.
Future<Map<String, String>> _paths() async {
  final rows = await files.invokeListMethod<List<Object?>>('sizes') ?? [];
  return {for (final r in rows) if (r[2] != null) r[0] as String: r[2] as String};
}

Future<String> backupJson() async {
  final path = await _paths();
  List<String> of(Iterable<String> ids) => [for (final id in ids) if (path[id] != null) path[id]!];
  return jsonEncode({
    'kala': 1,
    'fav': of(favorites.value),
    'hidden': of(hidden),
    'albums': albums.map((k, v) => MapEntry(k, of(v))),
    'trash': trash,
    'captions': {for (final c in captions.entries) if (path[c.key] != null) path[c.key]!: c.value},
    'pinned': prefs.getStringList('pinned') ?? [],
    'covers': {
      for (final k in albums.keys)
        if (path[prefs.getString('cover_$k')] != null) k: path[prefs.getString('cover_$k')],
    },
    'template': prefs.getString('template'),
    'settings': {
      for (final k in ['theme', 'cols', 'slide', 'mute', 'confirm', 'albumSort', 'period', 'autoplay', 'hour', 'shareSize'])
        if (prefs.get(k) != null) k: prefs.get(k),
    },
  });
}

/// Merges a backup into what is already there.
Future<void> restoreBackup(String text) async {
  final data = jsonDecode(text) as Map<String, dynamic>;
  if (data['kala'] != 1) throw Exception('Bukan file cadangan Kala');
  final id = {for (final e in (await _paths()).entries) e.value: e.key};
  List<String> of(Object? list) => [for (final p in list as List) if (id[p] != null) id[p]!];
  favorites.value = {...favorites.value, ...of(data['fav'])};
  hidden.addAll(of(data['hidden']));
  (data['albums'] as Map<String, dynamic>).forEach((k, v) => (albums[k] ??= {}).addAll(of(v)));
  for (final c in (data['captions'] as Map<String, dynamic>? ?? {}).entries) {
    if (id[c.key] != null) captions[id[c.key]!] = c.value as String;
  }
  final known = trash.map((e) => e['p']).toSet();
  // Only files inside a bin are accepted, so an edited backup cannot delete other files.
  trash.addAll((data['trash'] as List).cast<Map<String, dynamic>>().where((e) {
    final p = e['p'] as String;
    return !known.contains(p) && p.contains('/.Sampah/') && !p.contains('/../');
  }));
  for (final s in (data['settings'] as Map<String, dynamic>).entries) {
    final v = s.value;
    if (v is bool) await prefs.setBool(s.key, v);
    if (v is int) await prefs.setInt(s.key, v);
  }
  // Older backups do not have these.
  await prefs.setStringList('pinned',
      {...?prefs.getStringList('pinned'), ...(data['pinned'] as List? ?? []).cast<String>()}.toList());
  for (final c in (data['covers'] as Map<String, dynamic>? ?? {}).entries) {
    if (id[c.value] != null) await prefs.setString('cover_${c.key}', id[c.value]!);
  }
  if (data['template'] is String) await prefs.setString('template', data['template'] as String);
  themeMode.value = prefs.getInt('theme') ?? 0;
  await save();
  reload.value++;
}
