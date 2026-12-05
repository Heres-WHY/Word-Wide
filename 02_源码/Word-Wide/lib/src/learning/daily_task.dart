import 'package:sqflite/sqflite.dart';

import '../core/ids.dart';
import '../data/models.dart';
import '../data/repositories/study_repository.dart';
import '../data/repositories/word_repository.dart';

/// 每日任务生成：新词 + 复习 + 手动加入。生成幂等（唯一约束防重复）。
class DailyTaskGenerator {
  final Database db;
  final StudyRepository study;
  DailyTaskGenerator(this.db, this.study);

  static String dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// 从指定词书/Unit 抽取 [newCount] 个未学习新词；未指定来源时从整个词库抽取。
  Future<int> generateNew({
    required String date,
    required int newCount,
    String? wordbookId,
    String? unitId,
    bool newestFirst = false,
  }) async {
    final where = StringBuffer('w.deleted = 0');
    final args = <Object?>[];
    if (wordbookId == null && unitId == null) {
      where.write(' AND ${WordRepository.personalWordPredicate}');
    }
    if (wordbookId != null) {
      where.write(' AND e.wordbook_id = ?');
      args.add(wordbookId);
    }
    if (unitId != null) {
      where.write(' AND e.unit_id = ?');
      args.add(unitId);
    }
    final join = (wordbookId != null || unitId != null)
        ? ' JOIN wordbook_entry e ON e.word_id = w.id'
        : '';
    where.write(
        ' AND w.id NOT IN (SELECT sc.word_id FROM study_card sc WHERE sc.state != ?)');
    args.add('new');
    where.write(
        " AND NOT EXISTS (SELECT 1 FROM daily_task t WHERE t.date = ? AND t.word_id = w.id AND t.kind = 'manual')");
    args.add(date);

    final rows = await db.rawQuery(
        'SELECT DISTINCT w.id FROM word w$join WHERE $where ORDER BY '
        '${newestFirst ? 'w.created_at DESC, ' : ''}w.normalized ASC LIMIT ?',
        [...args, newCount]);
    var added = 0;
    for (var i = 0; i < rows.length; i++) {
      final inserted = await study.addTask(DailyTask(
        id: newId(),
        date: date,
        wordId: rows[i]['id'] as String,
        kind: 'new',
        sort: i,
      ));
      if (inserted) added++;
    }
    return added;
  }

  /// 生成本日到期复习任务（不丢失超上限单词：后续日期仍会被补排）。
  Future<int> generateReview({
    required String date,
    required int reviewLimit,
    required int now,
  }) async {
    final due = await study.dueCards(now);
    final tasks = await study.tasksOf(date);
    var slots = reviewLimit - tasks.where((t) => t.kind == 'review').length;
    var added = 0;
    for (var i = 0; i < due.length; i++) {
      final card = due[i];
      if (await db.query('word',
          where: 'id=? AND deleted=0',
          whereArgs: [card.wordId]).then((r) => r.isEmpty)) continue;
      final today = tasks.where((t) => t.wordId == card.wordId).toList();
      if (today.any((t) => t.state == 'pending')) continue;
      final previous = today.where((t) => t.kind == 'review').firstOrNull;
      if (previous != null) {
        if (previous.state == 'done') {
          await db.update('daily_task', {'state': 'pending'},
              where: 'id=?', whereArgs: [previous.id]);
          added++;
        }
        continue;
      }
      if (slots <= 0) continue;
      final inserted = await study.addTask(DailyTask(
          id: newId(),
          date: date,
          wordId: card.wordId,
          kind: 'review',
          sort: i));
      if (inserted) {
        added++;
        slots--;
      }
    }
    return added;
  }

  Future<void> addManual(String date, String wordId) => study.addTask(
      DailyTask(id: newId(), date: date, wordId: wordId, kind: 'manual'));
}
