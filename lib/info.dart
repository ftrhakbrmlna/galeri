import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'edit.dart';
import 'extras.dart';
import 'main.dart';
import 'motion.dart';
import 'store.dart';
import 'trim.dart';
import 'ui.dart';

Future<void> info(BuildContext context, AssetEntity a) =>
    Navigator.of(context).push(CupertinoPageRoute<void>(fullscreenDialog: true, builder: (_) => InfoPage(a)));

const _days = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
const _months = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober',
  'November', 'Desember'];
const _card = Color(0xFF1C1C1E), _grey = Color(0xFF8E8E93), _white = CupertinoColors.white;

String longDate(DateTime d) => '${_days[d.weekday - 1]}, ${'${d.day}'.padLeft(2, '0')} ${_months[d.month - 1]} ${d.year} '
    'pukul ${d.hour % 12 == 0 ? 12 : d.hour % 12}.${'${d.minute}'.padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';

/// EXIF numbers come as "1.6" or "-7/10".
double? _number(Object? v) {
  final p = '${v ?? ''}'.split('/');
  final top = double.tryParse(p[0]);
  if (p.length == 1 || top == null) return top;
  final bottom = double.tryParse(p[1]);
  return bottom == null || bottom == 0 ? null : top / bottom;
}

String _short(double v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1).replaceAll('.', ',');

class InfoPage extends StatefulWidget {
  const InfoPage(this.asset, {super.key});
  final AssetEntity asset;
  @override
  State<InfoPage> createState() => _InfoPageState();
}

class _InfoPageState extends State<InfoPage> {
  late AssetEntity a = widget.asset;
  Map<String, Object?> exif = {};
  late final text = TextEditingController(text: words(false));

  /// The caption holds the free text; words starting with # are keywords.
  String words(bool keys) =>
      (captions[widget.asset.id] ?? '').split(' ').where((w) => w.isNotEmpty && w.startsWith('#') == keys).join(' ');

  Future<void> store(String free, String keys) async {
    final all = '${free.trim()} $keys'.trim();
    all.isEmpty ? captions.remove(a.id) : captions[a.id] = all;
    await save();
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final next = await AssetEntity.fromId(widget.asset.id);
      final map = await files.invokeMapMethod<String, Object?>('exif', {'id': a.id, 'video': a.type == AssetType.video});
      if (mounted) {
        setState(() {
          a = next ?? a;
          exif = map ?? {};
        });
      }
    } catch (_) {
      // The page still shows what the library knows.
    }
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> addKey() async {
    final name = await askName(context, 'Kata kunci');
    final key = name?.replaceAll(RegExp(r'[\s#]+'), '') ?? '';
    if (key.isEmpty) return;
    await store(text.text, '${words(true)} #$key');
    if (mounted) setState(() {});
  }

  Widget card(List<Widget> rows) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) Container(height: 0.5, color: const Color(0xFF38383A)),
            Padding(padding: const EdgeInsets.all(14), child: row),
          ],
        ]),
      );

  Widget link(String label, VoidCallback onTap) =>
      GestureDetector(onTap: onTap, child: Text(label, style: const TextStyle(color: CupertinoColors.activeBlue)));

  Widget round(IconData icon, VoidCallback onTap) => CupertinoButton(
      padding: const EdgeInsets.all(12),
      color: _card,
      borderRadius: BorderRadius.circular(30),
      onPressed: onTap,
      child: Icon(icon, color: _white));

  @override
  Widget build(BuildContext context) {
    final image = a.type == AssetType.image;
    final name = a.title ?? '';
    final jpg = RegExp(r'\.jpe?g$', caseSensitive: false).hasMatch(name);
    final device = '${exif['Make'] ?? ''} ${exif['Model'] ?? ''}'.trim();
    final f = _number(exif['FNumber']), mm = _number(exif['FocalLengthIn35mmFilm']), ev = _number(exif['ExposureBiasValue']);
    final time = _number(exif['ExposureTime']), iso = exif['ISOSpeedRatings'];
    final size = (exif['size'] as int? ?? 0) / 1048576;
    final lat = exif['lat'] as double?, lng = exif['lng'] as double?;
    final camera = [
      if (iso != null) 'ISO $iso',
      if (mm != null && mm > 0) '${_short(mm)} mm',
      if (ev != null) '${_short(ev)} ev',
      if (f != null) 'ƒ${_short(f)}',
      if (time != null && time > 0) time < 1 ? '1/${(1 / time).round()} s' : '${_short(time)} s',
    ];
    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.black,
      child: SafeArea(
        child: DefaultTextStyle(
          style: const TextStyle(color: _white, fontSize: 15),
          child: Column(children: [
            Expanded(
              child: NotificationListener<ScrollUpdateNotification>(
                // Pulling down past the top closes the page.
                onNotification: (n) {
                  if (n.depth == 0 &&
                      n.dragDetails != null &&
                      n.metrics.pixels < -80 &&
                      ModalRoute.of(context)!.isCurrent) {
                    Navigator.pop(context);
                  }
                  return false;
                },
                child: ListView(physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()), children: [
                SizedBox(height: 220, child: thumb(a)),
                const SizedBox(height: 14),
                card([
                  CupertinoTextField.borderless(
                    controller: text,
                    placeholder: 'Tambah Teks',
                    style: const TextStyle(color: _white),
                    onChanged: (v) => store(v, words(true)),
                  ),
                ]),
                card([
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(longDate(a.createDateTime))),
                      if (jpg)
                        link('Sesuaikan', () async {
                          await report(context, () => changeDate(context, a));
                          await load();
                        }),
                    ]),
                    const SizedBox(height: 6),
                    Text(name, style: const TextStyle(color: _grey)),
                  ]),
                  Row(children: [
                    Expanded(child: Text(device.isEmpty ? 'Perangkat tidak diketahui' : device)),
                    Text(name.split('.').last.toUpperCase(), style: const TextStyle(color: _grey)),
                  ]),
                  Text(
                      '${mm != null && f != null ? '${_short(mm)} mm ƒ${_short(f)}\n' : ''}'
                      '${image ? '${(a.width * a.height / 1e6).round()} MP' : '${a.duration} dtk'} • ${a.width} × ${a.height} • ${_short(size)} MB',
                      style: const TextStyle(color: _grey)),
                  if (camera.isNotEmpty)
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      for (final c in camera) Text(c, style: const TextStyle(color: _grey, fontSize: 12)),
                    ]),
                  Text('${exif['path'] ?? ''}', style: const TextStyle(color: _grey, fontSize: 12)),
                ]),
                card([
                  lat == null || lng == null
                      ? const Text('Tidak ada lokasi', style: TextStyle(color: _grey))
                      : Row(children: [
                          Expanded(child: Text('${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}')),
                          link('Buka di Maps',
                              () => report(context, () => files.invokeMethod('maps', {'lat': lat, 'lng': lng}))),
                        ]),
                ]),
                card([
                  if (words(true).isNotEmpty) Text(words(true)),
                  link('Tambah Kata Kunci', addKey),
                ]),
              ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                round(CupertinoIcons.share, () => share([a])),
                Row(children: [
                  ValueListenableBuilder(
                    valueListenable: favorites,
                    builder: (_, fav, __) => round(
                        fav.contains(a.id) ? CupertinoIcons.heart_fill : CupertinoIcons.heart, () => toggleFav(a.id)),
                  ),
                  round(CupertinoIcons.info_circle_fill, () => Navigator.pop(context)),
                  round(CupertinoIcons.slider_horizontal_3,
                      () => Navigator.of(context).push(zoomRoute(image ? EditPage(a) : TrimPage(a)))),
                ]),
                round(CupertinoIcons.trash, () async {
                  await delete(context, [a]);
                  if (mounted && gone.contains(a.id)) Navigator.pop(context);
                }),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
