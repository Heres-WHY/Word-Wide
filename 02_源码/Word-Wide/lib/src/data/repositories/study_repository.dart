import 'package:sqflite/sqflite.dart';

import '../../core/ids.dart';
import '../../sync/sync_engine.dart';
import '../models.dart';

/// 学习状态仓储：StudyCard / DailyTask / ReviewEvent / Quiz。
class StudyRepository {
  final Database db;
  final SyncEngine? sync;
  StudyRepository(this.db, {this.sync});

  Future<void> _record(
      String entity, String entityId, String op, Map<String, Object?> payload,
      {int baseVersion = 0, DatabaseExecutor? executor}) async {
    final s = sync;
    if (s == null) return;
    await s.recordLocal(
        entity: entity,
        entityId: entityId,
        op: op,
        payload: payload,
        baseVersion: baseVersion,
        executor: executor);
  }

  Future<String?> selfMastery(String wordId) async {
    final rows = await db.query('user_settings',
        where: 'key=?', whereArgs: ['self_mastery:$wordId']);
    return rows.firstOrNull?['value'] as String?;
  }

  Future<void> setSelfMastery(String wordId, String? value) async {
    if (value != null && !['unknown', 'learning', 'mastered'].contains(value)) {
      throw ArgumentError('无效掌握度');
    }
    if (value == null) {
      await db.delete('user_settings',
          where: 'key=?', whereArgs: ['self_mastery:$wordId']);
    } else {
      await db.insert(
          'user_settings', {'key': 'self_mastery:$wordId', 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  /// Use the transaction executor for every read, write and optional sync log.
  Future<StudyCard> cardOf(String wordId, {DatabaseExecutor? executor}) async {
    final store = executor ?? db;
    final rows = await store.query('study_card',
        where: 'word_id = ?', whereArgs: [wordId], limit: 1);
    if (rows.isNotEmpty) return StudyCard.fromMap(rows.first);
    final card = StudyCard(id: newId(), wordId: wordId);
    await store.insert('study_card', card.toMap());
    await _record('study_card', card.id, 'upsert', card.toMap(), executor: executor);
    return card;
  }

  Future<void> saveCard(StudyCard card, {DatabaseExecutor? executor}) async {
    final changed = await (executor ?? db).update('study_card', card.toMap(),
        where: 'word_id = ?', whereArgs: [card.wordId]);
    if (executor != null && changed != 1) throw StateError('学习卡已不存在或更新失败');
    await _record('study_card', card.id, 'upsert', card.toMap(), executor: executor);
  }

  Future<void> setPaused(String wordId, bool paused) async {
    await cardOf(wordId);
    await db.transaction((txn) async {
      final rows = await txn
          .query('study_card', where: 'word_id = ?', whereArgs: [wordId]);
      final card = StudyCard.fromMap(rows.single);
      if ((card.state == 'paused') == paused) return;
      final key = 'paused_state:$wordId';
      String next;
      if (paused) {
        await txn.insert('user_settings', {'key': key, 'value': card.state},
            conflictAlgorithm: ConflictAlgorithm.replace);
        next = 'paused';
      } else {
        final settings = await txn
            .query('user_settings', where: 'key = ?', whereArgs: [key]);
        final prior = settings.firstOrNull?['value'];
        next = prior is String && prior != 'paused'
            ? prior
            : card.lastReviewedAt == null
                ? 'new'
                : 'reviewing';
        await txn.delete('user_settings', where: 'key = ?', whereArgs: [key]);
      }
      await txn.update('study_card', {'state': next},
          where: 'word_id = ?', whereArgs: [wordId]);
    });
  }

  Future<void> removePendingTask(String id, String date) async {
    await db.delete('daily_task',
        where: "id = ? AND date = ? AND state = 'pending'",
        whereArgs: [id, date]);
  }

  Future<List<StudyCard>> dueCards(int now, {int? limit}) async {
    final rows = await db.query('study_card',
        where: 'state != ? AND due_at <= ? AND state != ?',
        whereArgs: ['paused', now, 'new'],
        orderBy: 'due_at ASC',
        limit: limit);
    return rows.map(StudyCard.fromMap).toList();
  }

  Future<List<StudyCard>> newCards({int? limit}) async {
    final rows = await db.query('study_card',
        where: 'state = ?',
        whereArgs: ['new'],
        orderBy: 'last_reviewed_at ASC',
        limit: limit);
    return rows.map(StudyCard.fromMap).toList();
  }

  Future<void> addReviewEvent(ReviewEvent e, {DatabaseExecutor? executor}) async {
    await (executor ?? db).insert('review_event', e.toMap());
    await _record('review_event', e.id, 'upsert', e.toMap(), executor: executor);
  }

  // ---- DailyTask ----

  /// 返回是否真正写入（用于幂等计数）。
  Future<bool> addTask(DailyTask task) async {
    try {
      await db.insert('daily_task', task.toMap());
      await _record('daily_task', task.id, 'upsert', task.toMap());
      return true;
    } on DatabaseException {
      // 唯一约束 (date, word_id, kind)：重复生成时跳过，不重复写入。
      return false;
    }
  }

  Future<List<DailyTask>> tasksOf(String date) async {
    final rows = await db.query('daily_task',
        where: 'date = ?', whereArgs: [date], orderBy: 'sort ASC');
    return rows.map(DailyTask.fromMap).toList();
  }

  Future<void> completeTask(String id, {DatabaseExecutor? executor}) async {
    final store = executor ?? db;
    final changed = await store.update('daily_task', {'state': 'done'},
        where: 'id = ?', whereArgs: [id]);
    if (executor != null && changed != 1) throw StateError('学习任务已不存在');
    final rows = await store.query('daily_task',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isNotEmpty) {
      await _record('daily_task', id, 'upsert', rows.first, executor: executor);
    }
  }

  // ---- Quiz ----

  Future<String> createQuizSession(String scope) async {
    final id = newId();
    final s = QuizSession(id: id, startedAt: nowMs(), scope: scope);
    await db.insert('quiz_session', s.toMap());
    await _record('quiz_session', id, 'upsert', s.toMap());
    return id;
  }

  Future<void> addAttempt(QuizAttempt a) async {
    await db.insert('quiz_attempt', a.toMap());
    await _record('quiz_attempt', a.id, 'upsert', a.toMap());
  }

  Future<void> finishQuizSession(String id, int total, int correct) async {
    await db.update('quiz_session',
        {'finished_at': nowMs(), 'total': total, 'correct': correct},
        where: 'id = ?', whereArgs: [id]);
    final rows = await db.query('quiz_session',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isNotEmpty) {
      await _record('quiz_session', id, 'upsert', rows.first);
    }
  }
}
