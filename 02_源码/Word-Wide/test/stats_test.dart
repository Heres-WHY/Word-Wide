import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/learning/stats.dart';
import 'package:english_vocab/src/data/models.dart';

ReviewEvent ev(String id, int at, {bool first = false}) => ReviewEvent(
      id: id,
      wordId: 'w',
      reviewedAt: at,
      mode: 'learn',
      rating: 'good',
      isFirstLearning: first,
    );

void main() {
  test('当日首次学习按不同单词计数', () {
    final day = DateTime(2026, 11, 3);
    final t = DateTime(day.year, day.month, day.day, 10).millisecondsSinceEpoch;
    final events = [
      ReviewEvent(
          id: '1', wordId: 'a', reviewedAt: t, mode: 'learn', rating: 'good', isFirstLearning: true),
      ReviewEvent(
          id: '2', wordId: 'b', reviewedAt: t + 1000, mode: 'learn', rating: 'good', isFirstLearning: true),
      ReviewEvent(
          id: '3', wordId: 'a', reviewedAt: t + 2000, mode: 'review', rating: 'good'),
    ];
    expect(StudyStats.firstLearningCount(events, day), 2);
    expect(StudyStats.reviewCount(events, day), 1);
  });

  test('连续学习天数计算', () {
    final today = DateTime(2026, 11, 3);
    final t1 = DateTime(2026, 11, 3, 9).millisecondsSinceEpoch;
    final t2 = DateTime(2026, 11, 2, 9).millisecondsSinceEpoch;
    final t3 = DateTime(2026, 11, 1, 9).millisecondsSinceEpoch;
    final events = [
      ev('1', t1),
      ev('2', t2),
      ev('3', t3),
    ];
    expect(StudyStats.streak(events, today), 3);
  });
}
