import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'batch.dart';
import 'store.dart';
import 'ui.dart';
import 'tools.dart';
import 'v2.dart';

/// Favorite or hide many items at once.
Future<void> bulk(BuildContext context, List<AssetEntity> items, bool secret) async {
  final ids = [for (final a in items) a.id];
  final allFav = ids.every(favorites.value.contains);
  final pick = await choose(context, '${ids.length} item', {
    allFav ? 'Hapus dari Favorit' : 'Jadikan Favorit': 1,
    secret ? 'Tampilkan lagi' : 'Sembunyikan': 2,
    'Tempel warna template': 3,
    if (!secret) 'Salin ke folder': 5,
    if (!secret) 'Pindahkan ke folder': 6,
    if (items.length == 2 && items.every((a) => a.type == AssetType.image)) 'Bandingkan': 4,
  });
  if (pick == null || !context.mounted) return;
  if (pick == 3) return pasteColor(context, items);
  if (pick == 5 || pick == 6) return report(context, () => toFolder(context, items, keep: pick == 5));
  if (pick == 4) {
    await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => ComparePage(items)));
    return;
  }
  if (pick == 1) {
    favorites.value = allFav ? ({...favorites.value}..removeAll(ids)) : {...favorites.value, ...ids};
  } else {
    secret ? hidden.removeAll(ids) : hidden.addAll(ids);
  }
  await save();
}

Future<void> extras(BuildContext context, AssetEntity a) async {
  final image = a.type == AssetType.image;
  final jpg = RegExp(r'\.jpe?g$', caseSensitive: false).hasMatch(a.title ?? '');
  final pick = await choose(context, 'Lainnya', {
    'Keterangan': 'caption',
    'Ganti nama file': 'rename',
    if (image) 'Baca QR': 'qr',
    if (image) 'Sensor foto': 'censor',
    if (jpg) 'Ubah tanggal & jam': 'date',
    if (image) 'Salin teks dari foto': 'ocr',
    if (!image) 'Simpan tanpa suara': 'mute',
  });
  if (pick == null || !context.mounted) return;
  if (pick == 'caption') return caption(context, a.id);
  if (pick == 'censor') {
    await Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => CensorPage(a)));
    return;
  }
  await report(context, () async {
    if (pick == 'date') await changeDate(context, a);
    if (pick == 'rename') await renameFile(context, a);
    if (pick == 'ocr') {
      final text = await files.invokeMethod<String>('ocr', a.id) ?? '';
      if (!context.mounted) return;
      if (await choose(context, text.isEmpty ? 'Tidak ada teks' : text,
              <String, bool>{if (text.isNotEmpty) 'Salin semua': true}) ==
          true) {
        await Clipboard.setData(ClipboardData(text: text));
      }
    }
    if (pick == 'qr') {
      final text = await files.invokeMethod<String>('qr', a.id) ?? '';
      if (!context.mounted) return;
      final link = text.startsWith('http://') || text.startsWith('https://');
      final next = await choose(context, text.isEmpty ? 'QR tidak ditemukan' : text,
          <String, String>{if (link) 'Buka link': 'open', if (text.isNotEmpty) 'Salin': 'copy'});
      if (next == 'open') await files.invokeMethod('open', text.split('\n').first);
      if (next == 'copy') await Clipboard.setData(ClipboardData(text: text));
    }
    if (pick == 'mute') {
      final out = File((await files.invokeMethod<String>('mute', a.id))!);
      try {
        await PhotoManager.editor.saveVideo(out, title: 'tanpa_suara_${DateTime.now().millisecondsSinceEpoch}.mp4');
      } finally {
        if (await out.exists()) await out.delete();
      }
      reload.value++;
      if (context.mounted) await choose(context, 'Video tanpa suara tersimpan', const <String, bool>{});
    }
  });
}

Future<void> caption(BuildContext context, String id) async {
  final field = TextEditingController(text: captions[id]);
  final ok = await showCupertinoDialog<bool>(
    context: context,
    builder: (c) => CupertinoAlertDialog(
      title: const Text('Keterangan'),
      content: CupertinoTextField(controller: field, autofocus: true, maxLines: 3, minLines: 1),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
        CupertinoDialogAction(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan')),
      ],
    ),
  );
  if (ok != true) return;
  final text = field.text.trim();
  text.isEmpty ? captions.remove(id) : captions[id] = text;
  await save();
}

Future<void> changeDate(BuildContext context, AssetEntity a) async {
  if (!(await files.invokeMethod<bool>('allowed') ?? false)) {
    await files.invokeMethod('request');
    return;
  }
  if (!context.mounted) return;
  final old = a.createDateTime;
  var day = old, time = old;
  Widget wheel(CupertinoDatePickerMode mode, ValueChanged<DateTime> onPick) => Expanded(
        child: CupertinoDatePicker(
          mode: mode,
          initialDateTime: old,
          use24hFormat: true,
          dateOrder: DatePickerDateOrder.dmy,
          onDateTimeChanged: onPick,
        ),
      );
  final ok = await showCupertinoModalPopup<bool>(
    context: context,
    builder: (c) => Container(
      height: 420,
      color: CupertinoColors.systemBackground.resolveFrom(c),
      child: SafeArea(
        top: false,
        child: Column(children: [
          CupertinoButton(onPressed: () => Navigator.pop(c, true), child: const Text('Simpan')),
          wheel(CupertinoDatePickerMode.date, (v) => day = v),
          wheel(CupertinoDatePickerMode.time, (v) => time = v),
        ]),
      ),
    ),
  );
  if (ok != true) return;
  final next = DateTime(day.year, day.month, day.day, time.hour, time.minute);
  await files.invokeMethod('setDate', {'id': a.id, 'time': next.millisecondsSinceEpoch});
  reload.value++;
  if (context.mounted) await choose(context, 'Tanggal diubah', const <String, bool>{});
}

/// Copies or moves items into a real folder on the phone.
Future<void> toFolder(BuildContext context, List<AssetEntity> items, {required bool keep}) async {
  if (!(await files.invokeMethod<bool>('allowed') ?? false)) {
    await files.invokeMethod('request');
    return;
  }
  final paths = await PhotoManager.getAssetPathList(type: RequestType.common, hasAll: false);
  final dirs = <String, String>{};
  for (final album in paths) {
    final first = await album.getAssetListRange(start: 0, end: 1);
    if (first.isEmpty) continue;
    final path = await files.invokeMethod<String>('path', first.first.id);
    if (path != null) dirs[album.name] = path.substring(0, path.lastIndexOf('/'));
  }
  if (!context.mounted) return;
  var dir = await choose(context, 'Pilih folder', <String, String>{'+ Folder baru': '', ...dirs});
  if (dir == null || !context.mounted) return;
  if (dir.isEmpty) {
    var name = '';
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: const Text('Folder baru'),
        content: CupertinoTextField(autofocus: true, onChanged: (v) => name = v),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          CupertinoDialogAction(onPressed: () => Navigator.pop(c, true), child: const Text('Buat')),
        ],
      ),
    );
    name = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    if (ok != true || name.isEmpty) return;
    dir = '${await files.invokeMethod<String>('root')}/Pictures/$name';
  }
  var done = 0;
  try {
    for (final a in items) {
      final from = await files.invokeMethod<String>('path', a.id);
      if (from == null || from.substring(0, from.lastIndexOf('/')) == dir) continue;
      await needSdAccess(from);
      await needSdAccess('$dir/x');
      final file = from.substring(from.lastIndexOf('/') + 1);
      var to = '$dir/$file';
      if (await File(to).exists()) to = '$dir/${DateTime.now().microsecondsSinceEpoch}_$file';
      final id = await files.invokeMethod<String>('move', {'from': from, 'to': to, 'keep': keep});
      done++;
      // A moved file gets a new id, so its marks have to follow it.
      if (keep || id == null || id == a.id) continue;
      if (favorites.value.contains(a.id)) favorites.value = {...favorites.value, id}..remove(a.id);
      if (captions[a.id] != null) captions[id] = captions.remove(a.id)!;
      for (final s in albums.values) {
        if (s.remove(a.id)) s.add(id);
      }
      gone.add(a.id);
    }
  } finally {
    await save();
    reload.value++;
  }
  if (context.mounted) {
    await choose(context, '$done item ${keep ? 'disalin' : 'dipindahkan'}', const <String, bool>{});
  }
}
