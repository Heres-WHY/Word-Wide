import 'srs.dart';

/// First date is persisted; later dates assume a 'good' rating each time.
List<DateTime> projectReviewDates(DateTime due, SrsState current,
    {int count = 5}) {
  final dates = <DateTime>[];
  var next = due;
  var state = current;
  for (var i = 0; i < count; i++) {
    dates.add(next);
    state = SimpleSrsScheduler().review(state, 'good', isNew: false).state;
    next = next.add(Duration(minutes: (state.intervalDays * 1440).round()));
  }
  return dates;
}

DateTime reviewDay(DateTime date) => DateTime(date.year, date.month, date.day);

/// Calendar dates are compared directly, including across DST boundaries.
Map<DateTime, int> reviewWorkload(Iterable<int> dueTimes) {
  final counts = <DateTime, int>{};
  for (final timestamp in dueTimes) {
    final day = reviewDay(DateTime.fromMillisecondsSinceEpoch(timestamp));
    counts.update(day, (n) => n + 1, ifAbsent: () => 1);
  }
  return counts;
}
