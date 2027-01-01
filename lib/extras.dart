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
    if (items.length == 2 && items.every((a) => a.type == AssetType.image)) 'Bandingkan': 4,
  });
  if (pick == null || !context.mounted) return;
  if (pick == 3) return pasteColor(context, items);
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
