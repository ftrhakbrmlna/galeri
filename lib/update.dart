import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'store.dart';

/// "owner/name" of the GitHub repo, set by CI. Empty in local builds: no update check.
const repo = String.fromEnvironment('REPO');

/// Whether dotted version `a` is higher than `b` (3.10.0 > 3.9.0).
bool newer(String a, String b) {
  List<int> parts(String v) => v.replaceFirst('v', '').split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d > 0;
  }
  return false;
}

Future<HttpClientResponse> _get(HttpClient client, String url) async {
  final response = await (await client.getUrl(Uri.parse(url))).close();
  if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}');
  return response;
}

Future<void> checkUpdate(BuildContext context) async {
  if (repo.isEmpty) return;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final String tag, notes, url;
    try {
      final response = await _get(client, 'https://api.github.com/repos/$repo/releases/latest');
      final release = jsonDecode(await response.transform(utf8.decoder).join()) as Map<String, dynamic>;
      final app = (await files.invokeMapMethod<String, String>('app'))!;
      tag = release['tag_name'] as String;
      if (!newer(tag, app['version']!)) return;
      notes = release['body'] as String? ?? '';
      url = (release['assets'] as List)
          .firstWhere((a) => a['name'] == 'app-${app['abi']}-release.apk')['browser_download_url'] as String;
    } catch (_) {
      return; // Offline or no release yet: try again on the next start.
    }
    if (!context.mounted) return;

    final now = await showCupertinoDialog<bool>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: Text('Update tersedia ($tag)'),
        content: notes.isEmpty ? null : Text(notes),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(c, false), child: const Text('Update nanti')),
          CupertinoDialogAction(
              isDefaultAction: true, onPressed: () => Navigator.pop(c, true), child: const Text('Update sekarang')),
        ],
      ),
    );
    if (now != true || !context.mounted) return;
    await _install(context, client, url);
  } finally {
    client.close();
  }
}

Future<void> _install(BuildContext context, HttpClient client, String url) async {
  final progress = ValueNotifier<double?>(null);
  final navigator = Navigator.of(context, rootNavigator: true);
  final dialog = CupertinoDialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: CupertinoAlertDialog(
        title: const Text('Mengunduh update'),
        content: ValueListenableBuilder(
          valueListenable: progress,
          builder: (_, v, __) => Padding(
            padding: const EdgeInsets.only(top: 12),
            child: v == null ? const CupertinoActivityIndicator() : Text('${(v * 100).round()}%'),
          ),
        ),
      ),
    ),
  );
  navigator.push(dialog);
  String message;
  try {
    final response = await _get(client, url);
    final apk = File('${Directory.systemTemp.path}/update.apk');
    var received = 0;
    await response.timeout(const Duration(seconds: 30)).map((chunk) {
      received += chunk.length;
      if (response.contentLength > 0) progress.value = received / response.contentLength;
      return chunk;
    }).pipe(apk.openWrite());
    await files.invokeMethod('install', apk.path);
    message = 'Update sedang dipasang. Kalau Android minta izin, setujui. '
        'Aplikasi akan tertutup sendiri, lalu buka lagi.';
  } catch (e) {
    message = 'Update gagal: $e';
  }
  navigator.removeRoute(dialog);
  if (!context.mounted) return;
  await showCupertinoDialog<void>(
    context: context,
    builder: (c) => CupertinoAlertDialog(
      content: Text(message),
      actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(c), child: const Text('Oke'))],
    ),
  );
}
