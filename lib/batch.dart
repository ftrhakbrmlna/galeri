import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'color.dart';
import 'edit_model.dart';
import 'store.dart';
import 'ui.dart';

/// Keeps only the colour settings; crop, rotation and stickers belong to one photo.
Future<void> saveTemplate(Edit e) => prefs.setString(
    'template',
    jsonEncode({
      'b': e.b, 'c': e.c, 's': e.s, 'filter': e.filter, 'mix': e.mix, 'point': e.point, 'ph': e.ph, 'ps': e.ps,
      'pl': e.pl, 'hi': e.hi, 'lo': e.lo, 'sharp': e.sharp, 'def': e.def, 'x': e.x, 'w': e.w, 'n': e.n,
    }));

Edit? loadTemplate() {
  final text = prefs.getString('template');
  if (text == null) return null;
  final m = jsonDecode(text) as Map<String, dynamic>;
  double v(String k) => (m[k] as num).toDouble();
  return Edit(
      b: v('b'), c: v('c'), s: v('s'), filter: m['filter'] as int,
      mix: [for (final x in m['mix'] as List) (x as num).toDouble()],
      point: m['point'] as int?, ph: v('ph'), ps: v('ps'), pl: v('pl'),
      hi: v('hi'), lo: v('lo'), sharp: v('sharp'), def: v('def'), x: v('x'), w: v('w'), n: v('n'));
}

Future<ui.Image> _decode(Uint8List pixels, int w, int h) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(pixels, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// Saves a recoloured copy of one photo, using the same steps as the editor.
Future<void> _apply(AssetEntity a, Edit e) async {
  final file = await a.originFile;
  final buffer = await ui.ImmutableBuffer.fromUint8List(await file!.readAsBytes());
  final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
    if (max(w, h) <= 3000) return const ui.TargetImageSize();
    return w >= h ? const ui.TargetImageSize(width: 3000) : const ui.TargetImageSize(height: 3000);
  });
  var image = (await codec.getNextFrame()).image;
  codec.dispose();

  final table = colorTable(e.mix, e.point, e.ph, e.ps, e.pl);
  if (e.hi != 0 || e.lo != 0 || e.sharp != 0 || e.def != 0 || table != null) {
    final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final out = await compute(
        process, ((raw!.buffer.asUint8List(), image.width, image.height, e.hi, e.lo, e.sharp, e.def), table));
    final next = await _decode(out, image.width, image.height);
    image.dispose();
    image = next;
  }

  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImage(image, Offset.zero, Paint()..colorFilter = ColorFilter.matrix(e.matrix));
  final picture = recorder.endRecording();
  final result = await picture.toImage(image.width, image.height);
  picture.dispose();
  image.dispose();
  final raw = await result.toByteData(format: ui.ImageByteFormat.rawRgba);
  final jpeg = await files.invokeMethod<Uint8List>(
      'jpeg', {'rgba': raw!.buffer.asUint8List(), 'w': result.width, 'h': result.height});
  result.dispose();
  final folder = a.relativePath;
  await PhotoManager.editor.saveImage(jpeg!,
      filename: 'warna_${DateTime.now().millisecondsSinceEpoch}.jpg',
      relativePath: folder == null || folder.startsWith('/') ? null : folder);
}

Future<void> pasteColor(BuildContext context, List<AssetEntity> items) async {
  final e = loadTemplate();
  final photos = [
    for (final a in items)
      if (a.type == AssetType.image && !'${a.title}'.toLowerCase().endsWith('.gif')) a
  ];
  if (e == null || photos.isEmpty) {
    await choose(context, e == null ? 'Belum ada template. Edit satu foto, tekan Selesai, lalu pilih jadikan template.' : 'Tidak ada foto yang bisa diwarnai',
        const <String, bool>{});
    return;
  }
  final done = ValueNotifier(0);
  var stop = false, failed = 0;
  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(showCupertinoDialog<void>(
    context: context,
    builder: (_) => PopScope(
      canPop: false,
      child: CupertinoAlertDialog(
        title: ValueListenableBuilder(
            valueListenable: done, builder: (_, n, __) => Text('$n dari ${photos.length} foto selesai')),
        actions: [CupertinoDialogAction(onPressed: () => stop = true, child: const Text('Berhenti'))],
      ),
    ),
  ));
  for (final a in photos) {
    if (stop) break;
    try {
      await _apply(a, e);
    } catch (_) {
      failed++;
    }
    done.value++;
  }
  navigator.pop();
  reload.value++;
  if (navigator.mounted) {
    await choose(navigator.context, '${done.value - failed} foto tersimpan sebagai salinan${failed > 0 ? ', $failed gagal' : ''}',
        const <String, bool>{});
  }
}
