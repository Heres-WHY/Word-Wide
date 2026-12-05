import '../data/models.dart';

/// 学习统计：根据 ReviewEvent 行为记录重算，不依赖冗余计数器。
class StudyStats {
  /// 当日首次学习的不同单词数。
  static int firstLearningCount(List<ReviewEvent> events, DateTime day) {
    final start = DateTime(day.year, day.month, day.day).millisecondsSinceEpoch;
    final end = start + const Duration(days: 1).inMilliseconds;
    final ids = <String>{};
    for (final e in events) {
      if (e.isFirstLearning &&
          e.reviewedAt >= start &&
          e.reviewedAt < end) {
        ids.add(e.wordId);
      }
    }
    return ids.length;
  }

  /// 复习行为按真实执行次数统计（不去重）。
  static int reviewCount(List<ReviewEvent> events, DateTime day) {
    final start = DateTime(day.year, day.month, day.day).millisecondsSinceEpoch;
    final end = start + const Duration(days: 1).inMilliseconds;
    return events
        .where((e) =>
            !e.isFirstLearning && e.reviewedAt >= start && e.reviewedAt < end)
        .length;
  }

  /// 本周累计学习的新词数（不同单词）。
  static int weeklyNewWords(List<ReviewEvent> events, DateTime day) {
    final monday = day.subtract(Duration(days: day.weekday - 1));
    final start = DateTime(monday.year, monday.month, monday.day)
        .millisecondsSinceEpoch;
    final end = start + const Duration(days: 7).inMilliseconds;
    final ids = <String>{};
    for (final e in events) {
      if (e.isFirstLearning &&
          e.reviewedAt >= start &&
          e.reviewedAt < end) {
        ids.add(e.wordId);
      }
    }
    return ids.length;
  }

  /// 连续学习天数（截至 [day]，含当天）。
  static int streak(List<ReviewEvent> events, DateTime day) {
    final activeDays = events
        .map((e) => DateTime.fromMillisecondsSinceEpoch(e.reviewedAt))
        .map((d) => DateTime(d.year, d.month, d.day))
        .toSet();
    var streak = 0;
    var cursor = DateTime(day.year, day.month, day.day);
    while (activeDays.contains(cursor)) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }
}
