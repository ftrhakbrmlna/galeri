/// Groups an already date-sorted list into consecutive days.
List<({DateTime day, List<T> items})> groupByDay<T>(List<T> list, DateTime Function(T) date) {
  final out = <({DateTime day, List<T> items})>[];
  for (final item in list) {
    final d = date(item);
    final day = DateTime(d.year, d.month, d.day);
    if (out.isEmpty || out.last.day != day) out.add((day: day, items: <T>[]));
    out.last.items.add(item);
  }
  return out;
}
