import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';

/// Empty, error and permission screens.
class EmptyState extends StatelessWidget {
  const EmptyState(this.icon, this.title, {super.key, this.detail, this.actions = const []});
  final IconData icon;
  final String title;
  final String? detail;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: CupertinoColors.systemGrey),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (detail != null) Text(detail!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            ...actions,
          ]),
        ),
      );
}

Widget broken(BuildContext context, Object error, StackTrace? stack) => const ColoredBox(
    color: Color(0x2A808080), child: Icon(CupertinoIcons.exclamationmark_triangle, color: CupertinoColors.systemGrey));

class Denied extends StatelessWidget {
  const Denied(this.retry, {super.key});
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        child: EmptyState(
          CupertinoIcons.lock,
          'Kala belum boleh membuka foto',
          detail: 'Izin foto dan video dipakai untuk menampilkan galerimu. Semuanya tetap di HP ini.',
          actions: [
            CupertinoButton.filled(onPressed: retry, child: const Text('Minta izin lagi')),
            const CupertinoButton(onPressed: PhotoManager.openSetting, child: Text('Buka pengaturan')),
          ],
        ),
      );
}

class Splash extends StatefulWidget {
  const Splash(this.next, {super.key});
  final Widget next;
  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> {
  bool done = false;
  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => done = true);
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: done
            ? widget.next
            : const CupertinoPageScaffold(
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('Kala', style: TextStyle(fontSize: 44, fontWeight: FontWeight.w700)),
                    Text('ꦏꦭ', style: TextStyle(fontFamily: 'NotoJava', fontSize: 30)),
                  ]),
                ),
              ),
      );
}
