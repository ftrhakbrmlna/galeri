import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

const grey = Color(0x2A808080);

/// Pulsing skeleton block.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, this.child = const ColoredBox(color: grey, child: SizedBox.expand())});
  final Widget child;
  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700), lowerBound: .35)
    ..repeat(reverse: true);
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: c, child: widget.child);
}

class SkeletonPage extends StatelessWidget {
  const SkeletonPage({super.key});
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: CupertinoTheme.of(context).scaffoldBackgroundColor,
        child: SafeArea(
          child: Shimmer(
            child: GridView.count(
              crossAxisCount: 4,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              padding: const EdgeInsets.only(top: 96),
              physics: const NeverScrollableScrollPhysics(),
              children: List.filled(32, const ColoredBox(color: grey)),
            ),
          ),
        ),
      );
}

/// Skeleton while a pushed page slides in; the real page is built afterwards.
class Deferred extends StatefulWidget {
  const Deferred(this.builder, {super.key});
  final WidgetBuilder builder;
  @override
  State<Deferred> createState() => _DeferredState();
}

class _DeferredState extends State<Deferred> {
  Animation<double>? anim;
  bool ready = false;

  void status(AnimationStatus s) {
    if (s == AnimationStatus.completed && !ready) setState(() => ready = true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (anim != null) return;
    anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim!.isCompleted) {
      ready = true;
    } else {
      anim!.addStatusListener(status);
    }
  }

  @override
  void dispose() {
    anim?.removeStatusListener(status);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: ready ? widget.builder(context) : const SkeletonPage(),
      );
}

/// Each grid cell rises and fades in as it scrolls into view.
class FadeUp extends StatefulWidget {
  const FadeUp({super.key, required this.child});
  final Widget child;
  @override
  State<FadeUp> createState() => _FadeUpState();
}

class _FadeUpState extends State<FadeUp> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 280))..forward();
  late final curve = CurvedAnimation(parent: c, curve: Curves.easeOutCubic);
  @override
  void dispose() {
    curve.dispose();
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: curve,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, .22), end: Offset.zero).animate(curve),
          child: widget.child,
        ),
      );
}

class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.tab, required this.onSelect, required this.onSearch});
  final int tab;
  final ValueChanged<int> onSelect;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final w = min(119.0, (MediaQuery.sizeOf(context).width - 105) / 3);
    void at(double x) {
      final i = (x ~/ w).clamp(0, 2);
      if (i == tab) return;
      HapticFeedback.selectionClick();
      onSelect(i);
    }

    const items = [
      ('Library', CupertinoIcons.photo),
      ('Album', CupertinoIcons.rectangle_stack),
      ('Collections', CupertinoIcons.square_grid_2x2),
    ];
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(color: const Color(0xE61C1C1E), borderRadius: BorderRadius.circular(40)),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => at(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => at(d.localPosition.dx),
          child: SizedBox(
            width: w * 3,
            height: 69,
            child: Stack(children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutBack,
                left: w * tab,
                top: 0,
                bottom: 0,
                width: w,
                child: DecoratedBox(
                    decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(35))),
              ),
              Row(children: [
                for (final (i, (label, icon)) in items.indexed)
                  SizedBox(
                    width: w,
                    child: AnimatedScale(
                      scale: i == tab ? 1.07 : 1,
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutBack,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(icon, size: 31, color: i == tab ? CupertinoColors.activeBlue : CupertinoColors.white),
                        Text(label,
                            maxLines: 1,
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                color: i == tab ? CupertinoColors.activeBlue : CupertinoColors.white)),
                      ]),
                    ),
                  ),
              ]),
            ]),
          ),
        ),
      ),
      const SizedBox(width: 8),
      GestureDetector(
        onTap: onSearch,
        child: Container(
          width: 69,
          height: 69,
          decoration: const BoxDecoration(color: Color(0xE61C1C1E), shape: BoxShape.circle),
          child: const Icon(CupertinoIcons.search, size: 31, color: CupertinoColors.white),
        ),
      ),
    ]);
  }
}
