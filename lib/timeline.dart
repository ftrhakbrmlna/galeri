import 'package:flutter/cupertino.dart';
import 'package:photo_manager/photo_manager.dart';
import 'main.dart';
import 'motion.dart';

typedef Period = ({String label, List<AssetEntity> items});

const _months = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September',
  'Oktober', 'November', 'Desember'];

List<Period> periods(List<AssetEntity> items, {required bool byMonth}) {
  final map = <String, List<AssetEntity>>{};
  for (final a in items) {
    final d = a.createDateTime;
    (map[byMonth ? '${_months[d.month - 1]} ${d.year}' : '${d.year}'] ??= []).add(a);
  }
  return [for (final e in map.entries) (label: e.key, items: e.value)];
}

/// Photos taken on today's date in earlier years.
List<Period> memories(List<AssetEntity> items) {
  final now = DateTime.now();
  final map = <int, List<AssetEntity>>{};
  for (final a in items) {
    final d = a.createDateTime;
    if (d.month == now.month && d.day == now.day && d.year < now.year) (map[now.year - d.year] ??= []).add(a);
  }
  return [for (final e in map.entries) (label: '${e.key} tahun lalu hari ini', items: e.value)];
}

class PeriodCards extends StatelessWidget {
  const PeriodCards(this.groups, {super.key});
  final List<Period> groups;
  @override
  Widget build(BuildContext context) => SliverList.builder(
        itemCount: groups.length,
        itemBuilder: (context, i) {
          final g = groups[i];
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Press(
              onTap: () => Navigator.of(context).push(FastRoute<void>(
                  builder: (_) => CupertinoPageScaffold(child: Gallery(title: g.label, items: g.items)))),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(
                  height: 190,
                  child: Stack(fit: StackFit.expand, children: [
                    thumb(g.items.first),
                    Positioned(
                      left: 16,
                      bottom: 12,
                      child: Text('${g.label}  ·  ${g.items.length}',
                          style: const TextStyle(
                              color: CupertinoColors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              shadows: [Shadow(blurRadius: 8)])),
                    ),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}
