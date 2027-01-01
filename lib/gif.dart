import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:photo_manager/photo_manager.dart';
import 'store.dart';

Uint8List _encode(List<Uint8List> frames) {
  final gif = img.GifEncoder(repeat: 0, samplingFactor: 20);
  for (final f in frames) {
    gif.addFrame(img.decodeJpg(f)!, duration: 12); // 1/100 s, about 8 fps
  }
  return gif.finish()!;
}

/// The first 6 seconds of a video as a small GIF.
Future<void> makeGif(String id) async {
  final frames = await files.invokeListMethod<Uint8List>('gifFrames', id);
  final bytes = await compute(_encode, frames!);
  await PhotoManager.editor.saveImage(bytes, filename: 'gif_${DateTime.now().millisecondsSinceEpoch}.gif');
  reload.value++;
}
