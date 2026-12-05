import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../core/ids.dart';
import '../data/models.dart';
import '../data/repositories/study_repository.dart';
import '../data/repositories/word_repository.dart';
import 'daily_task.dart';
import 'quiz.dart';
import 'srs.dart';

/// 待学习条目：任务 + 对应单词。重复学习时 task 为 null。
class TodayStudyItem {
  final DailyTask? task;
  final Word word;
  TodayStudyItem(this.task, this.word);
}

/// 今日任务概览：按类型统计（新词 / 复习 / 手动）。
class TodaySummary {
  final int newTotal;
  final int newDone;
  final int reviewTotal;
  final int reviewDone;
  final int manualTotal;
  final int manualDone;

  const TodaySummary({
    this.newTotal = 0,
    this.newDone = 0,
    this.reviewTotal = 0,
    this.reviewDone = 0,
    this.manualTotal = 0,
    this.manualDone = 0,
  });

  int get total => newTotal + reviewTotal + manualTotal;
  int get done => newDone + reviewDone + manualDone;
}

/// 学习服务：串联每日任务生成、SRS 调度、四选一出题与学习记录。
class LearningService {
  final Database db;
  final StudyRepository study;
  final WordRepository words;
  final SrsScheduler scheduler;
  final void Function()? onQuizRecorded;

  LearningService({
    required this.db,
    required this.study,
    required this.words,
    SrsScheduler? scheduler,
    this.onQuizRecorded,
  }) : scheduler = scheduler ?? SimpleSrsScheduler();

  Future<String> todayDate() async {
    final minutes = (int.tryParse(await _get('daily_reset_minute') ?? '') ?? 0)
        .clamp(0, 1439);
    return DailyTaskGenerator.dateKey(
        DateTime.now().subtract(Duration(minutes: minutes)));
  }

  // ---- 学习设置 ----

  Future<int> dailyNewCount() async =>
      int.tryParse(await _get('daily_new_count') ?? '') ?? 10;

  Future<void> setDailyNewCount(int n) => _set('daily_new_count', '$n');

  Future<int> dailyReviewLimit() async =>
      (int.tryParse(await _get('daily_review_limit') ?? '') ?? 100)
          .clamp(1, 500);

  Future<void> setDailyReviewLimit(int n) =>
      _set('daily_review_limit', '${n.clamp(1, 500)}');

  Future<bool> newestFirst() async => await _get('daily_new_order') == 'recent';

  Future<void> setNewestFirst(bool value) =>
      _set('daily_new_order', value ? 'recent' : 'alphabetical');

  Future<String?> dailyWordbookId() => _get('daily_wordbook_id');

  Future<void> setDailyWordbookId(String? id) =>
      _setOrDelete('daily_wordbook_id', id);

  Future<String?> dailyUnitId() => _get('daily_unit_id');

  Future<void> setDailyUnitId(String? id) => _setOrDelete('daily_unit_id', id);

  Future<String?> _get(String key) async {
    final rows = await db.query('user_settings',
        where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> _set(String key, String value) =>
      db.insert('user_settings', {'key': key, 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> _setOrDelete(String key, String? value) async {
    if (value == null) {
      await db.delete('user_settings', where: 'key = ?', whereArgs: [key]);
    } else {
      await _set(key, value);
    }
  }

  // ---- 每日任务 ----

  /// 生成新词/到期复习；已有非手动任务时只补排复习，不重复生成新词。
  Future<(int, int)> generateTodayTasks() async {
    final date = await todayDate();
    final existing = await study.tasksOf(date);
    if (existing.any((task) => task.kind != 'manual')) {
      return (
        0,
        await DailyTaskGenerator(db, study).generateReview(
            date: date, reviewLimit: await dailyReviewLimit(), now: nowMs())
      );
    }
    final generator = DailyTaskGenerator(db, study);
    final newAdded = await generator.generateNew(
        date: date,
        newCount: await dailyNewCount(),
        wordbookId: await dailyWordbookId(),
        unitId: await dailyUnitId(),
        newestFirst: await newestFirst());
    final reviewAdded = await generator.generateReview(
        date: date, reviewLimit: await dailyReviewLimit(), now: nowMs());
    return (newAdded, reviewAdded);
  }

  /// 手动添加一个单词到今日任务（若已在今日任务中则跳过，返回是否真正添加）。
  Future<bool> addManualTask(String wordId) async {
    if (await _isPaused(wordId)) return false;
    final date = await todayDate();
    final tasks = await study.tasksOf(date);
    if (tasks.any((t) => t.wordId == wordId)) return false;
    final generator = DailyTaskGenerator(db, study);
    await generator.addManual(date, wordId);
    return true;
  }

  Future<bool> _isPaused(String wordId) async {
    final rows = await db.query('study_card',
        columns: ['id'],
        where: "word_id = ? AND state = 'paused'",
        whereArgs: [wordId],
        limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> removePendingToday(String taskId) async =>
      study.removePendingTask(
        taskId,
        await todayDate(),
      );

  Future<List<DailyTask>> _visibleTasks(String date) async {
    final rows = await db.rawQuery('''
      SELECT t.* FROM daily_task t JOIN word w ON w.id = t.word_id
      LEFT JOIN study_card c ON c.word_id = w.id
      WHERE t.date = ? AND w.deleted = 0
        AND (t.state = 'done' OR COALESCE(c.state, 'new') != 'paused')
      ORDER BY t.sort ASC
    ''', [date]);
    return rows.map(DailyTask.fromMap).toList();
  }

  /// 今日任务中已包含的单词 ID 集合（用于界面标记"已加入"）。
  Future<Set<String>> todayTaskWordIds() async {
    final date = await todayDate();
    final tasks = await study.tasksOf(date);
    return tasks.map((t) => t.wordId).toSet();
  }

  Future<int> totalWords() async => (await newWordScope()).total;
  Future<int> availableNewWords() async => (await newWordScope()).available;

  Future<({String label, int total, int available})> newWordScope() async {
    final book = await dailyWordbookId();
    final unit = await dailyUnitId();
    final condition = [
      if (book != null) 'e.wordbook_id = ?',
      if (unit != null) 'e.unit_id = ?',
    ];
    final scope = condition.isEmpty
        ? WordRepository.personalWordPredicate
        : 'EXISTS (SELECT 1 FROM wordbook_entry e WHERE e.word_id = w.id AND ${condition.join(' AND ')})';
    final rows = await db.rawQuery('''
      SELECT COUNT(*) AS total,
             COUNT(CASE WHEN c.state IS NULL OR c.state = 'new' THEN 1 END) AS available
      FROM word w LEFT JOIN study_card c ON c.word_id = w.id
      WHERE w.deleted = 0 AND $scope
    ''', [if (book != null) book, if (unit != null) unit]);
    return (
      label: unit != null
          ? '所选 Unit'
          : book != null
              ? '所选词书'
              : '我的词库',
      total: rows.single['total'] as int,
      available: rows.single['available'] as int,
    );
  }

  /// 今日待学习条目（仅 pending 状态，且单词未删除）。
  Future<List<TodayStudyItem>> pendingToday({String? kind}) async {
    final date = await todayDate();
    final tasks = await _visibleTasks(date);
    final pending = tasks
        .where((t) => t.state == 'pending' && (kind == null || t.kind == kind))
        .toList();
    final items = <TodayStudyItem>[];
    for (final t in pending) {
      final w = await words.findById(t.wordId);
      if (w != null && !w.deleted) items.add(TodayStudyItem(t, w));
    }
    return items;
  }

  /// 今日任务概览：按类型统计（新词 / 复习 / 手动）。
  Future<TodaySummary> todaySummary() async {
    final date = await todayDate();
    final tasks = await _visibleTasks(date);
    int newTotal = 0, newDone = 0, reviewTotal = 0, reviewDone = 0;
    int manualTotal = 0, manualDone = 0;
    for (final t in tasks) {
      final done = t.state == 'done';
      if (t.kind == 'new') {
        newTotal++;
        if (done) newDone++;
      } else if (t.kind == 'review') {
        reviewTotal++;
        if (done) reviewDone++;
      } else if (t.kind == 'manual') {
        manualTotal++;
        if (done) manualDone++;
      }
    }
    return TodaySummary(
      newTotal: newTotal,
      newDone: newDone,
      reviewTotal: reviewTotal,
      reviewDone: reviewDone,
      manualTotal: manualTotal,
      manualDone: manualDone,
    );
  }

  /// 今日任务涉及的全部单词（含已完成，去重，未删除），用于四选一测试。
  Future<List<Word>> todayWords() async {
    final date = await todayDate();
    final tasks = await study.tasksOf(date);
    final result = <Word>[];
    final seen = <String>{};
    for (final t in tasks) {
      if (seen.contains(t.wordId)) continue;
      seen.add(t.wordId);
      final w = await words.findById(t.wordId);
      if (w != null && !w.deleted) result.add(w);
    }
    return result;
  }

  /// 重复学习用条目：今日全部单词（含已完成），无任务绑定。
  Future<List<TodayStudyItem>> repeatStudyItems() async {
    final ws = await todayWords();
    return [
      for (final w in ws)
        if (!await _isPaused(w.id)) TodayStudyItem(null, w)
    ];
  }

  // ---- 学习一个词（SRS 调度 + 记录 + 完成任务）----

  Future<void> studyWord(String wordId, String rating, {String? taskId}) =>
      db.transaction((txn) async {
        if (taskId != null) {
          final tasks = await txn.query('daily_task',
              columns: ['id'], where: 'id = ? AND word_id = ?',
              whereArgs: [taskId, wordId], limit: 1);
          if (tasks.isEmpty) throw StateError('学习任务与单词不匹配或已不存在');
        }
        // Creating the first card, grading, history and task completion form one
        // atomic action. No repository call may escape this transaction executor.
        final card = await study.cardOf(wordId, executor: txn);
        if (card.state == 'paused') throw StateError('这个单词已暂停学习');
        final state = SrsState.decode(card.srsData);
        final isNew = card.state == 'new';
        final result = scheduler.review(state, rating, isNew: isNew);
        final now = nowMs();
        await study.saveCard(StudyCard(
          id: card.id,
          wordId: card.wordId,
          state: result.cardState,
          srsData: result.state.encode(),
          dueAt: result.dueAt,
          lastReviewedAt: now,
          lapses: result.state.lapses,
        ), executor: txn);
        await study.addReviewEvent(ReviewEvent(
          id: newId(),
          wordId: wordId,
          reviewedAt: now,
          mode: 'learn',
          rating: rating,
          isFirstLearning: isNew,
          prevState: card.state,
          nextState: result.cardState,
          nextDueAt: result.dueAt,
        ), executor: txn);
        if (taskId != null) await study.completeTask(taskId, executor: txn);
      });

  // ---- 四选一 ----

  Future<List<({Word word, int wrong, int correct})>> wrongWords(
      {bool byFrequency = false}) async {
    final rows = await db.rawQuery('''
      SELECT w.*, SUM(CASE WHEN r.rating = 'again' THEN 1 ELSE 0 END) AS wrong,
             SUM(CASE WHEN r.rating = 'good' THEN 1 ELSE 0 END) AS correct
      FROM word w JOIN review_event r ON r.word_id = w.id
      WHERE w.deleted = 0 AND r.mode = 'quiz'
      GROUP BY w.id HAVING wrong > 0
      ORDER BY ${byFrequency ? 'wrong DESC,' : ''} MAX(CASE WHEN r.rating = 'again' THEN r.reviewed_at END) DESC,
               w.normalized ASC
    ''');
    return [
      for (final row in rows)
        (
          word: Word.fromMap(row),
          wrong: row['wrong'] as int,
          correct: row['correct'] as int
        ),
    ];
  }

  /// 为给定单词列表构建四选一题目，干扰项来自全库其它释义。
  Future<List<QuizQuestion>> buildQuiz(List<Word> wordList) async {
    final entries = <QuizEntry>[];
    final parts = <String, String>{};
    for (final w in wordList) {
      final senses = await words.sensesOf(w.id);
      final gloss = senses
          .map((sense) =>
              sense.gloss.trim().isNotEmpty ? sense.gloss : sense.glossEn ?? '')
          .firstWhere(
            (meaning) => meaning.trim().isNotEmpty,
            orElse: () => '',
          );
      parts[w.id] = senses
              .where((sense) => sense.gloss.trim() == gloss.trim())
              .firstOrNull
              ?.pos
              .trim()
              .toLowerCase() ??
          '';
      entries.add(QuizEntry(wordId: w.id, headword: w.headword, gloss: gloss));
    }
    final rows = await db.rawQuery('''
      SELECT DISTINCT s.gloss, s.pos FROM effective_sense s JOIN word w ON w.id = s.word_id
      WHERE w.deleted = 0 AND TRIM(s.gloss) != ''
    ''');
    final distractors = rows.map((row) => row['gloss'] as String).toList();
    return QuizBuilder().build(entries, distractors, preferredByWord: {
      for (final entry in entries)
        entry.wordId: [
          for (final row in rows)
            if ((parts[entry.wordId] ?? '').isNotEmpty &&
                (row['pos'] as String).trim().toLowerCase() ==
                    parts[entry.wordId])
              row['gloss'] as String,
        ],
    });
  }

  /// 记录一次答题结果（正确 / 错误），供统计答对答错次数。
  Future<void> recordQuizAnswer(String wordId, bool correct) async {
    await study.addReviewEvent(ReviewEvent(
      id: newId(),
      wordId: wordId,
      reviewedAt: nowMs(),
      mode: 'quiz',
      rating: correct ? 'good' : 'again',
    ));
    onQuizRecorded?.call();
  }

  Future<void> recordQuizChoice(
      String sessionId, QuizQuestion question, String selectedId,
      {required bool finished}) async {
    final correct = question.correct.id == selectedId;
    final now = nowMs();
    final attempt = QuizAttempt(
      id: newId(),
      sessionId: sessionId,
      wordId: question.wordId,
      optionsJson: jsonEncode([
        for (final option in question.options)
          {'id': option.id, 'text': option.text},
      ]),
      selectedId: selectedId,
      correctId: question.correct.id,
      isCorrect: correct,
      answeredAt: now,
    );
    final event = ReviewEvent(
      id: newId(),
      wordId: question.wordId,
      reviewedAt: now,
      mode: 'quiz',
      rating: correct ? 'good' : 'again',
    );
    await db.transaction((txn) async {
      await txn.insert('quiz_attempt', attempt.toMap());
      await txn.insert('review_event', event.toMap());
      await txn.rawUpdate(
        'UPDATE quiz_session SET total = total + 1, correct = correct + ?, finished_at = ? WHERE id = ?',
        [correct ? 1 : 0, finished ? now : null, sessionId],
      );
    });
    onQuizRecorded?.call();
  }
}
