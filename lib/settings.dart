import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'states.dart';
import 'ui.dart';
import 'store.dart';
import 'v2.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final AppLifecycleListener life;
  bool? allFiles;

  @override
  void initState() {
    super.initState();
    life = AppLifecycleListener(onResume: check);
    check();
  }

  @override
  void dispose() {
    life.dispose();
    super.dispose();
  }

  Future<void> check() async {
    final v = await files.invokeMethod<bool>('allowed');
    if (mounted) setState(() => allFiles = v);
  }

  @override
  Widget build(BuildContext context) {
    final cols = prefs.getInt('cols') ?? 4;
    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.systemGroupedBackground,
      navigationBar: const CupertinoNavigationBar(middle: Text('Pengaturan')),
      child: SafeArea(
        child: ListView(children: [
          CupertinoListSection.insetGrouped(header: const Text('Tema'), children: [
            for (final (i, name) in ['Ikuti sistem', 'Terang', 'Gelap'].indexed)
              CupertinoListTile(
                title: Text(name),
                trailing: themeMode.value == i ? const Icon(CupertinoIcons.check_mark) : null,
                onTap: () {
                  setState(() => themeMode.value = i);
                  prefs.setInt('theme', i);
                },
              ),
          ]),
          CupertinoListSection.insetGrouped(
            header: const Text('Grid'),
            footer: const Text('Berlaku saat aplikasi dibuka lagi. Di grid tetap bisa dicubit.'),
            children: [
              CupertinoListTile(
                title: Text('Kolom: $cols'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final step in [-1, 1])
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      onPressed: () async {
                        await prefs.setInt('cols', (cols + step).clamp(2, 7));
                        if (mounted) setState(() {});
                      },
                      child: Icon(step < 0 ? CupertinoIcons.minus_circle : CupertinoIcons.add_circled),
                    ),
                ]),
              ),
            ],
          ),
          CupertinoListSection.insetGrouped(header: const Text('Pemutaran'), children: [
            CupertinoListTile(
              title: const Text('Video tanpa suara'),
              trailing: CupertinoSwitch(
                value: prefs.getBool('mute') ?? false,
                onChanged: (v) async {
                  await prefs.setBool('mute', v);
                  if (mounted) setState(() {});
                },
              ),
            ),
            CupertinoListTile(
              title: const Text('Durasi slideshow'),
              additionalInfo: Text('${prefs.getInt('slide') ?? 3} dtk'),
              onTap: () async {
                final v = await choose(context, 'Durasi slideshow', {for (final s in [2, 3, 5, 10]) '$s detik': s});
                if (v == null) return;
                await prefs.setInt('slide', v);
                if (mounted) setState(() {});
              },
            ),
          ]),
          CupertinoListSection.insetGrouped(
            header: const Text('Preferensi'),
            footer: const Text('Tampilan awal berlaku saat aplikasi dibuka lagi.'),
            children: [
              CupertinoListTile(
                title: const Text('Tampilan awal Library'),
                additionalInfo: Text(const ['Tahun', 'Bulan', 'Semua'][prefs.getInt('period') ?? 2]),
                onTap: () async {
                  final v = await choose(context, 'Tampilan awal', {'Tahun': 0, 'Bulan': 1, 'Semua': 2});
                  if (v == null) return;
                  await prefs.setInt('period', v);
                  if (mounted) setState(() {});
                },
              ),
              for (final (key, label, initial) in [
                ('autoplay', 'Putar video otomatis', true),
                ('clean', 'Hapus lokasi saat share', false),
              ])
                CupertinoListTile(
                  title: Text(label),
                  trailing: CupertinoSwitch(
                    value: prefs.getBool(key) ?? initial,
                    onChanged: (v) async {
                      await prefs.setBool(key, v);
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              CupertinoListTile(
                title: const Text('Bersihkan file sementara'),
                onTap: () async {
                  final freed = await files.invokeMethod<int>('clearCache') ?? 0;
                  if (!context.mounted) return;
                  await choose(context, '${(freed / 1048576).toStringAsFixed(1)} MB dibersihkan', const <String, bool>{});
                },
              ),
            ],
          ),
          CupertinoListSection.insetGrouped(header: const Text('Sampah'), children: [
            CupertinoListTile(
              title: const Text('Tanya sebelum menghapus'),
              trailing: CupertinoSwitch(
                value: prefs.getBool('confirm') ?? true,
                onChanged: (v) async {
                  await prefs.setBool('confirm', v);
                  if (mounted) setState(() {});
                },
              ),
            ),
          ]),
          CupertinoListSection.insetGrouped(header: const Text('Penyimpanan'), children: [
            CupertinoListTile(
                title: const Text('Foto'),
                additionalInfo: Text('${library.where((a) => a.type == AssetType.image).length}')),
            CupertinoListTile(
                title: const Text('Video'),
                additionalInfo: Text('${library.where((a) => a.type == AssetType.video).length}')),
            CupertinoListTile(
              title: const Text('Bersihkan cache gambar'),
              onTap: () async {
                PaintingBinding.instance.imageCache.clear();
                await PhotoManager.clearFileCache();
                if (context.mounted) await choose(context, 'Cache dibersihkan', const <String, bool>{});
              },
            ),
          ]),
          CupertinoListSection.insetGrouped(header: const Text('Keamanan'), children: [
            CupertinoListTile(
              title: const Text('Kunci sidik jari'),
              subtitle: const Text('Disembunyikan dan Sampah'),
              trailing: CupertinoSwitch(
                value: prefs.getBool('lock') ?? false,
                onChanged: (v) async {
                  // Turning it on or off both need the owner.
                  if (!(await files.invokeMethod<bool>('auth') ?? false)) return;
                  await prefs.setBool('lock', v);
                  if (mounted) setState(() {});
                },
              ),
            ),
          ]),
          CupertinoListSection.insetGrouped(header: const Text('Kala 2.0'), children: [
            CupertinoListTile(
              title: const Text('Kunci seluruh aplikasi'),
              trailing: CupertinoSwitch(
                value: prefs.getBool('applock') ?? false,
                onChanged: (v) async {
                  if (!(await files.invokeMethod<bool>('auth') ?? false)) return;
                  await prefs.setBool('applock', v);
                  await syncNative();
                  if (mounted) setState(() {});
                },
              ),
            ),
            CupertinoListTile(
              title: const Text('Notifikasi Kenangan'),
              subtitle: Text('Sekitar jam ${prefs.getInt('hour') ?? 8}.00'),
              trailing: CupertinoSwitch(
                value: prefs.getBool('notify') ?? false,
                onChanged: (v) async {
                  if (v) await files.invokeMethod('askNotify');
                  await prefs.setBool('notify', v);
                  await syncNative();
                  if (mounted) setState(() {});
                },
              ),
            ),
            CupertinoListTile(
              title: const Text('Jam notifikasi'),
              additionalInfo: Text('${prefs.getInt('hour') ?? 8}.00'),
              onTap: () async {
                final v = await choose(context, 'Jam notifikasi', {for (final h in [6, 8, 12, 18, 20]) '$h.00': h});
                if (v == null) return;
                await prefs.setInt('hour', v);
                await syncNative();
                if (mounted) setState(() {});
              },
            ),
            CupertinoListTile(title: const Text('Yang baru di 2.0'), onTap: () => whatsNew(context)),
          ]),
          CupertinoListSection.insetGrouped(header: const Text('Cadangan'), children: [
            CupertinoListTile(
              title: const Text('Cadangkan ke file'),
              onTap: () => report(context, () async {
                if (!await unlock()) return;
                final ok = await files.invokeMethod<String>('saveDoc', await backupJson());
                if (ok != null && context.mounted) await choose(context, 'Cadangan tersimpan', const <String, bool>{});
              }),
            ),
            CupertinoListTile(
              title: const Text('Pulihkan dari file'),
              onTap: () => report(context, () async {
                final text = await files.invokeMethod<String>('openDoc');
                if (text == null) return;
                await restoreBackup(text);
                if (context.mounted) await choose(context, 'Cadangan dipulihkan', const <String, bool>{});
              }),
            ),
          ]),
          CupertinoListSection.insetGrouped(header: const Text('Izin'), children: [
            CupertinoListTile(
              title: const Text('Akses semua file'),
              additionalInfo: Text(allFiles == null ? '…' : (allFiles! ? 'Aktif' : 'Belum')),
              trailing: const CupertinoListTileChevron(),
              onTap: () => files.invokeMethod('request'),
            ),
          ]),
          CupertinoListSection.insetGrouped(children: const [
            CupertinoListTile(title: Text('Kala ꦏꦭ'), additionalInfo: Text('Versi 0.1.0')),
          ]),
          const EmptyState(CupertinoIcons.lock_shield, 'Offline, tanpa akun dan iklan'),
        ]),
      ),
    );
  }
}
