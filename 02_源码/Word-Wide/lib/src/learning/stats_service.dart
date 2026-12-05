import 'package:sqflite/sqflite.dart';

/// 某天的学习统计。
class DailyStat {
  final DateTime day;
  final int newWords; // 首次学习的新词数（去重）
  final int reviews; // 复习次数
  final int quizCorrect; // 测试答对
  final int quizTotal; // 测试总题数
  const DailyStat({
    required this.day,
    required this.newWords,
    required this.reviews,
    required this.quizCorrect,
    required this.quizTotal,
  });

  int get totalActivity => newWords + reviews + quizTotal;
}

/// 某天的学习记录条目。
class DayRecord {
  final String headword;
  final String wordId;
  final String mode; // learn | review | quiz
  final String rating;
  final int reviewedAt;
  const DayRecord({
    required this.headword,
    this.wordId = '',
    required this.mode,
    required this.rating,
    required this.reviewedAt,
  });
}

/// 学习统计服务：从 review_event 表聚合统计。
class StatsService {
  Future<Map<String, int>> masteryDistribution(
      {String? wordbookId, String? unitId}) async {
    final scope = [
      if (wordbookId != null) 'e.wordbook_id = ?',
      if (unitId != null) 'e.unit_id = ?',
    ];
    final rows = await db.rawQuery('''
      SELECT COALESCE(c.state, 'new') AS state, COUNT(*) AS count
      FROM word w LEFT JOIN study_card c ON c.word_id = w.id
      WHERE w.deleted = 0
      ${scope.isEmpty ? '' : 'AND EXISTS (SELECT 1 FROM wordbook_entry e WHERE e.word_id = w.id AND ${scope.join(' AND ')})'}
      GROUP BY COALESCE(c.state, 'new')
    ''', [if (wordbookId != null) wordbookId, if (unitId != null) unitId]);
    return {
      for (final row in rows) row['state'] as String: row['count'] as int
    };
  }

  final Database db;
  final String? wordbookId;
  final String? unitId;
  final DateTime Function() _now;
  StatsService(this.db,
      {this.wordbookId, this.unitId, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  String _eventScope(String wordId) {
    final clauses = [
      if (wordbookId != null) 's.wordbook_id = ?',
      if (unitId != null) 's.unit_id = ?',
    ];
    return clauses.isEmpty
        ? ''
        : ' AND EXISTS (SELECT 1 FROM wordbook_entry s '
            'WHERE s.word_id = $wordId AND ${clauses.join(' AND ')}) ';
  }

  List<Object?> get _scopeArgs => [
        if (wordbookId != null) wordbookId,
        if (unitId != null) unitId,
      ];

  /// 最近 [days] 天的每日统计（含今天，按时间升序）。
  Future<List<DailyStat>> dailyStats(int days) async {
    final today = _now();
    final startDay = DateTime(today.year, today.month, today.day)
        .subtract(Duration(days: days - 1));
    final startMs = startDay.millisecondsSinceEpoch;
    final rows = await db.rawQuery(
        'SELECT reviewed_at, mode, rating, is_first_learning, word_id '
        'FROM review_event WHERE reviewed_at >= ?${_eventScope('review_event.word_id')} ORDER BY reviewed_at ASC',
        [startMs, ..._scopeArgs]);

    final agg = <DateTime, _DayAgg>{};
    for (final r in rows) {
      final t = DateTime.fromMillisecondsSinceEpoch(r['reviewed_at'] as int);
      final day = DateTime(t.year, t.month, t.day);
      final a = agg.putIfAbsent(day, _DayAgg.new);
      final mode = r['mode'] as String;
      final isFirst = (r['is_first_learning'] as int? ?? 0) == 1;
      final rating = r['rating'] as String;
      if (mode == 'quiz') {
        a.quizTotal++;
        if (rating == 'good') a.quizCorrect++;
      } else if (isFirst) {
        a.newSet.add(r['word_id'] as String);
      } else {
        a.reviews++;
      }
    }

    final out = <DailyStat>[];
    for (var i = 0; i < days; i++) {
      final day = DateTime(startDay.year, startDay.month, startDay.day + i);
      final a = agg[day];
      out.add(DailyStat(
        day: day,
        newWords: a?.newSet.length ?? 0,
        reviews: a?.reviews ?? 0,
        quizCorrect: a?.quizCorrect ?? 0,
        quizTotal: a?.quizTotal ?? 0,
      ));
    }
    return out;
  }

  /// 连续学习天数（截至今天）。
  Future<int> streak() async {
    final stats = await dailyStats(365);
    var s = 0;
    for (var i = stats.length - 1; i >= 0; i--) {
      if (stats[i].totalActivity > 0) {
        s++;
      } else {
        break;
      }
    }
    return s;
  }

  /// 本周累计新词数。
  Future<int> weeklyNew() async {
    final stats = await dailyStats(_now().weekday);
    return stats.fold<int>(0, (sum, day) => sum + day.newWords);
  }

  Future<
      ({
        int current,
        int previous,
        int reviews,
        int quizCorrect,
        int quizTotal
      })> weeklyComparison() async {
    final now = _now();
    final monday = DateTime(now.year, now.month, now.day - now.weekday + 1);
    final days = await dailyStats(now.weekday + 7);
    var current = 0, previous = 0, reviews = 0, correct = 0, total = 0;
    for (final day in days) {
      if (day.day.isBefore(monday)) {
        previous += day.newWords;
      } else {
        current += day.newWords;
        reviews += day.reviews;
        correct += day.quizCorrect;
        total += day.quizTotal;
      }
    }
    return (
      current: current,
      previous: previous,
      reviews: reviews,
      quizCorrect: correct,
      quizTotal: total
    );
  }

  Future<({int done, int total})> weeklyTasks() async {
    final now = _now();
    final monday = DateTime(now.year, now.month, now.day - now.weekday + 1);
    String date(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final rows = await db.rawQuery("""
      SELECT COUNT(*) total, COALESCE(SUM(CASE WHEN state = 'done' THEN 1 ELSE 0 END), 0) done
      FROM daily_task t WHERE date >= ? AND date <= ? ${_eventScope('t.word_id')}
    """, [date(monday), date(now), ..._scopeArgs]);
    return (done: rows.first['done'] as int, total: rows.first['total'] as int);
  }

  /// 测试正确率（累计）。返回 (正确数, 总题数)。
  Future<(int, int)> quizAccuracy() async {
    final rows = await db.rawQuery(
        'SELECT rating, COUNT(*) c FROM review_event WHERE mode = ?${_eventScope('review_event.word_id')} '
        'GROUP BY rating',
        ['quiz', ..._scopeArgs]);
    var correct = 0;
    var total = 0;
    for (final r in rows) {
      final c = (r['c'] as int?) ?? 0;
      total += c;
      if (r['rating'] == 'good') correct = c;
    }
    return (correct, total);
  }

  /// 某天的学习记录（含单词）。
  Future<List<DayRecord>> dayRecords(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day).millisecondsSinceEpoch;
    final end =
        DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch;
    final rows = await db.rawQuery(
        'SELECT e.word_id, e.reviewed_at, e.mode, e.rating, w.headword '
        'FROM review_event e LEFT JOIN word w ON w.id = e.word_id '
        'WHERE e.reviewed_at >= ? AND e.reviewed_at < ?${_eventScope('e.word_id')} '
        'ORDER BY e.reviewed_at ASC',
        [start, end, ..._scopeArgs]);
    return rows
        .map((r) => DayRecord(
              headword: (r['headword'] as String?) ?? '?',
              wordId: r['word_id'] as String,
              mode: r['mode'] as String,
              rating: r['rating'] as String,
              reviewedAt: r['reviewed_at'] as int,
            ))
        .toList();
  }
}

class _DayAgg {
  final Set<String> newSet = {};
  int reviews = 0;
  int quizCorrect = 0;
  int quizTotal = 0;
}
