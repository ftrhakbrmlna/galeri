import 'dart:io';
import 'package:crypto/crypto.dart';

typedef MediaFile = ({String id, String path, int size});

/// Groups identical files. Only files that share a size are hashed.
Future<List<List<String>>> findDuplicates(List<MediaFile> media, void Function(int, int) progress) async {
  final bySize = <int, List<MediaFile>>{};
  for (final f in media) {
    if (f.size > 0) (bySize[f.size] ??= []).add(f);
  }
  final candidates = bySize.values.where((g) => g.length > 1).toList();
  final total = candidates.fold(0, (sum, g) => sum + g.length);
  final result = <List<String>>[];
  var done = 0;
  for (final group in candidates) {
    final byHash = <String, List<String>>{};
    for (final f in group) {
      try {
        final digest = await sha256.bind(File(f.path).openRead()).first;
        (byHash['$digest'] ??= []).add(f.id);
      } on FileSystemException {
        // Removed or unreadable while scanning: not a duplicate we can vouch for.
      }
      progress(++done, total);
    }
    result.addAll(byHash.values.where((g) => g.length > 1));
  }
  return result;
}
