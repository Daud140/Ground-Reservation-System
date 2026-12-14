/// Slot labels in the legacy API are local to the booking day in Karachi.
class SlotAvailability {
  final Set<String> occupied;
  final Set<String> mine;
  final bool _exact;
  const SlotAvailability(this.occupied, this.mine) : _exact = false;
  const SlotAvailability.exact(this.occupied, this.mine) : _exact = true;

  static int? _minutes(String time) {
    final match = RegExp(
      r'^(\d{1,2}):([0-5]\d)\s*(AM|PM)?$',
      caseSensitive: false,
    ).firstMatch(time.trim());
    if (match == null) return null;
    var hour = int.parse(match[1]!);
    final period = match[3]?.toUpperCase();
    if (period != null) {
      if (hour < 1 || hour > 12) return null;
      hour = hour % 12 + (period == 'PM' ? 12 : 0);
    }
    if (hour > 23) return null;
    return hour * 60 + int.parse(match[2]!);
  }

  static (int, int)? range(String label) {
    final parts = label.split(RegExp('[-–]'));
    if (parts.length != 2) return null;
    final start = _minutes(parts.first);
    final end = _minutes(parts.last);
    if (start == null || end == null || start == end) return null;
    return (start, end < start ? end + 1440 : end);
  }

  static bool overlaps(String a, String b) {
    final first = range(a);
    final second = range(b);
    if (first == null || second == null) return a == b;
    return first.$1 < second.$2 && second.$1 < first.$2;
  }

  bool blocked(String label) =>
      (_exact
          ? occupied.contains(label)
          : occupied.any((other) => overlaps(label, other))) ||
      yours(label);
  bool yours(String label) => _exact
      ? mine.contains(label)
      : mine.any((other) => overlaps(label, other));

  List<String> alternatives(String taken, Iterable<String> choices) {
    final start = range(taken)?.$1;
    if (start == null) return [];
    final candidates = choices
        .where(
          (label) =>
              range(label) != null &&
              (_exact ? label != taken : !overlaps(label, taken)) &&
              !blocked(label),
        )
        .toList();
    int distance(String label) => (range(label)!.$1 - start).abs();
    candidates.sort((a, b) {
      final diff = distance(a).compareTo(distance(b));
      return diff != 0 ? diff : range(a)!.$1.compareTo(range(b)!.$1);
    });
    return candidates.take(2).toList();
  }
}
