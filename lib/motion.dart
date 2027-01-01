import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'loading.dart';
import 'states.dart';

/// The UI is drawn for a screen this wide (dp); narrower ones shrink all of it to match.
double uiScale(Size screen) => (screen.shortestSide / 411).clamp(.75, 1.0);

class FitScreen extends StatelessWidget {
  const FitScreen({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final m = MediaQuery.of(context);
    if (m.size.isEmpty) return child;
    final k = uiScale(m.size);
    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox(
        width: m.size.width / k,
        height: m.size.height / k,
        child: MediaQuery(
          data: m.copyWith(
            size: m.size / k,
            devicePixelRatio: m.devicePixelRatio * k,
            padding: m.padding / k,
            viewPadding: m.viewPadding / k,
            viewInsets: m.viewInsets / k,
            systemGestureInsets: m.systemGestureInsets / k,
            // A very large system font would undo the fit.
            textScaler: m.textScaler.clamp(maxScaleFactor: 1.2),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// The real screen size, in the same units as global pointer positions.
Size realSize(BuildContext context) => View.of(context).physicalSize / View.of(context).devicePixelRatio;

double ratio(AssetEntity a) {
  if (a.width == 0 || a.height == 0) return 1;
  return a.orientation % 180 != 0 ? a.height / a.width : a.width / a.height;
}

/// Grid thumbnail that fades in once decoded.
Widget thumb(AssetEntity a) => Image(
      image: AssetEntityImageProvider(a, isOriginal: false, thumbnailSize: const ThumbnailSize.square(200)),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: broken,
      frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : const ColoredBox(color: grey),
    );

/// The flying image is the cached thumbnail, so nothing pops in mid-flight.
Widget hero(AssetEntity a, Widget child) => Hero(
      tag: a.id,
      flightShuttleBuilder: (a1, a2, a3, a4, a5) => Image(
        image: AssetEntityImageProvider(a, isOriginal: false, thumbnailSize: const ThumbnailSize.square(200)),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: broken,
      ),
      child: child,
    );

Route<void> zoomRoute(Widget page) => PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 290),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, anim, __, child) =>
          FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn), child: child),
    );

class Press extends StatefulWidget {
  const Press({super.key, required this.onTap, this.onLongPress, required this.child});
  final VoidCallback onTap;
  final void Function(Alignment origin)? onLongPress;
  final Widget child;
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool down = false;
  void set(bool v) => setState(() => down = v);

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTapDown: (_) => set(true),
        onTapUp: (_) => set(false),
        onTapCancel: () => set(false),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                final box = context.findRenderObject()! as RenderBox;
                final p = box.localToGlobal(box.size.center(Offset.zero));
                final s = realSize(context);
                widget.onLongPress!(Alignment(p.dx / s.width * 2 - 1, p.dy / s.height * 2 - 1));
              },
        child: AnimatedScale(
          scale: down ? .93 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

class FastRoute<T> extends CupertinoPageRoute<T> {
  FastRoute({required WidgetBuilder builder}) : super(builder: (_) => Deferred(builder));
  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);
}
