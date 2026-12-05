import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/learning/review_projection.dart';
import 'package:english_vocab/src/learning/srs.dart';

void main() {
  test('future reviews start at actual due date and grow after good feedback',
      () {
    final state = SrsState(intervalDays: 2, repetitions: 2, ease: 2.5);
    final due = DateTime(2026, 11, 14, 15);
    final dates = projectReviewDates(due, state);
    expect(dates.first, due);
    expect(dates[1].difference(dates[0]).inDays, 5);
    expect(dates[2].difference(dates[1]).inHours, 300);
    expect(state.intervalDays, 2);
    expect(state.repetitions, 2);
    expect(projectReviewDates(due, state, count: 0), isEmpty);
  });
  test('daily workload groups all reviews by local calendar date', () {
    final times = [
      DateTime(2026, 11, 8, 1),
      DateTime(2026, 11, 8, 23),
      DateTime(2026, 11, 9)
    ];
    final counts = reviewWorkload(times.map((d) => d.millisecondsSinceEpoch));
    expect(counts[DateTime(2026, 11, 8)], 2);
    expect(counts[DateTime(2026, 11, 9)], 1);
    expect(reviewWorkload([]), isEmpty);
  });
}
