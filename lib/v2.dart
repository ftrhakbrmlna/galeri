import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'store.dart';
import 'ui.dart';

/// Locks the whole app after it has been left.
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  bool locked = prefs.getBool('applock') ?? false, asking = false, away = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    syncNative();
    if (locked) WidgetsBinding.instance.addPostFrameCallback((_) => open());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The system prompt can pause the app by itself; that must not lock again.
    if (asking) return;
    if (state == AppLifecycleState.paused && (prefs.getBool('applock') ?? false)) {
      away = true;
      setState(() => locked = true);
    } else if (state == AppLifecycleState.resumed && away) {
      away = false;
      open();
    }
  }

  Future<void> open() async {
    if (asking) return;
    asking = true;
    try {
      final ok = await files.invokeMethod<bool>('auth') ?? false;
      if (ok && mounted) setState(() => locked = false);
    } finally {
      asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        widget.child,
        if (locked)
          Positioned.fill(
            child: ColoredBox(
              color: CupertinoColors.systemBackground.resolveFrom(context),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(CupertinoIcons.lock_fill, size: 48),
                CupertinoButton(onPressed: open, child: const Text('Buka kunci')),
              ]),
            ),
          ),
      ]);
}

/// Two photos above each other; zooming or panning one moves the other.
class ComparePage extends StatefulWidget {
  const ComparePage(this.items, {super.key});
  final List<AssetEntity> items;
  @override
  State<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<ComparePage> {
  final view = TransformationController();
  late final Future<List<File?>> photos = Future.wait([for (final a in widget.items) a.file]);

  @override
  void dispose() {
    view.dispose();
    super.dispose();
  }

  Widget half(AssetEntity a, File? file) => Expanded(
        child: Stack(children: [
          Positioned.fill(
            child: ClipRect(
              child: InteractiveViewer(
                transformationController: view,
                maxScale: 8,
                child: file == null ? const SizedBox() : Image.file(file, cacheWidth: 2000),
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: CupertinoButton(
              onPressed: () async {
                await delete(context, [a]);
                if (mounted && gone.contains(a.id)) Navigator.pop(context);
              },
              child: const Icon(CupertinoIcons.trash, semanticLabel: 'Hapus foto ini'),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: const CupertinoNavigationBar(middle: Text('Bandingkan')),
        child: SafeArea(
          child: FutureBuilder(
            future: photos,
            builder: (_, snap) => !snap.hasData
                ? const Center(child: CupertinoActivityIndicator())
                : Column(children: [
                    half(widget.items[0], snap.data![0]),
                    const SizedBox(height: 2),
                    half(widget.items[1], snap.data![1]),
                  ]),
          ),
        ),
      );
}

Future<void> whatsNew(BuildContext context) => showCupertinoDialog<void>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: const Text('Yang baru di Kala 2.0'),
        content: const Text('Widget Kenangan (tambahkan dari layar utama HP)\n'
            'Notifikasi Kenangan harian\n'
            'Kunci seluruh aplikasi\n'
            'Bandingkan 2 foto (Select, lalu ⋯)\n'
            'Cadangan lebih lengkap'),
        actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(c), child: const Text('Oke'))],
      ),
    );
