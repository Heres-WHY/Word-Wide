import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/study_repository.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/learning/learning_service.dart';
import 'package:english_vocab/src/learning/quiz.dart';

import 'test_db.dart';

void main() {
  test('检测选择、正确答案和统计事件一起写入历史', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final study = StudyRepository(db);
    final service = LearningService(db: db, study: study, words: words);
    final word = await words.addPersonalWord('apple');
    final session = await study.createQuizSession('today');
    final question =
        QuizQuestion(wordId: word.id, headword: word.headword, options: const [
      QuizOption(id: 'a', text: '苹果', isCorrect: true),
      QuizOption(id: 'b', text: '梨', isCorrect: false),
    ]);
    await service.recordQuizChoice(session, question, 'b', finished: true);
    final attempt = (await db.query('quiz_attempt')).single;
    expect((attempt['selected_id'], attempt['correct_id']), ('b', 'a'));
    expect((await db.query('review_event')).single['rating'], 'again');
    final summary = (await db.query('quiz_session')).single;
    expect((summary['total'], summary['correct']), (1, 0));
    expect(summary['finished_at'], isNotNull);
  });
  test('暂停可隐藏待学任务，恢复后保留原任务和卡片状态', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final study = StudyRepository(db);
    final service = LearningService(db: db, study: study, words: words);
    final word = await words.addPersonalWord('apple');
    expect(await service.generateTodayTasks(), (1, 0));
    final id = (await service.pendingToday()).single.task!.id;
    await study.setPaused(word.id, true);
    expect(await service.pendingToday(), isEmpty);
    expect((await service.todaySummary()).total, 0);
    expect(await service.addManualTask(word.id), isFalse);
    await study.setPaused(word.id, false);
    expect((await study.cardOf(word.id)).state, 'new');
    expect((await service.pendingToday()).single.task!.id, id);
  });
  test('空 Unit 返回正确范围，先手动选词仍可生成其余任务', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final books = WordbookRepository(db);
    final service =
        LearningService(db: db, study: StudyRepository(db), words: words);
    final book = await books.createWordbook('教材');
    final unit = await books.createUnit(book.id, '空单元');
    final apple = await words.addPersonalWord('apple');
    final pear = await words.addPersonalWord('pear');
    await service.setDailyWordbookId(book.id);
    await service.setDailyUnitId(unit.id);
    expect(await service.newWordScope(),
        (label: '所选 Unit', total: 0, available: 0));
    expect(await service.generateTodayTasks(), (0, 0));
    await service.setDailyUnitId(null);
    await service.setDailyWordbookId(null);
    await service.setDailyNewCount(1);
    expect(await service.addManualTask(apple.id), isTrue);
    expect(await service.generateTodayTasks(), (1, 0));
    expect(await service.generateTodayTasks(), (0, 0));
    expect((await service.pendingToday(kind: 'new')).single.word.id, pear.id);
    expect(
        (await service.pendingToday(kind: 'manual')).single.word.id, apple.id);
  });
  test('关闭并重开独立磁盘数据库后保留今日任务和评分', () async {
    final folder = await Directory.systemTemp.createTemp('vocab-reopen-');
    final path = '${folder.path}${Platform.pathSeparator}test.db';
    var db = await newTestDb(path: path);
    addTearDown(() async {
      if (db.isOpen) await db.close();
      for (final file in await folder.list().toList()) {
        if (file is File) await file.delete();
      }
      await folder.delete();
    });
    var words = WordRepository(db);
    var study = StudyRepository(db);
    var service = LearningService(db: db, study: study, words: words);
    for (var i = 0; i < 10; i++) {
      await words.addPersonalWord('test$i');
    }
    await service.setDailyNewCount(5);
    expect(await service.generateTodayTasks(), (5, 0));
    final first = (await service.pendingToday()).first;
    await service.studyWord(first.word.id, 'good', taskId: first.task!.id);
    await db.close();
    db = await newTestDb(path: path);
    words = WordRepository(db);
    study = StudyRepository(db);
    service = LearningService(db: db, study: study, words: words);
    expect(await service.generateTodayTasks(), (0, 0));
    expect(await service.pendingToday(), hasLength(4));
    expect((await study.cardOf(first.word.id)).dueAt, greaterThan(0));
    expect(await db.query('review_event'), hasLength(1));
  });

  test('默认今日新词只取个人词，错词本汇总实际答题', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final study = StudyRepository(db);
    final service = LearningService(db: db, study: study, words: words);
    final personal = await words.addPersonalWord('banana');
    await words.upsertByHeadword('apple', source: 'wordbook');
    expect(await service.totalWords(), 1);
    expect(await service.generateTodayTasks(), (1, 0));
    expect((await service.pendingToday()).single.word.id, personal.id);
    await service.recordQuizAnswer(personal.id, false);
    await service.recordQuizAnswer(personal.id, true);
    final result = (await service.wrongWords()).single;
    expect((result.word.id, result.wrong, result.correct), (personal.id, 1, 1));
  });

  test('学习一个词：SRS 调度 + 记录复习事件 + 完成任务', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final study = StudyRepository(db);
    final learning = LearningService(db: db, study: study, words: words);

    final w = await words.upsertByHeadword('apple');
    await words
        .addSense(Sense(id: newId(), wordId: w.id, pos: 'n', gloss: '苹果'));
    await learning.setDailyNewCount(5);
    await learning.generateTodayTasks();

    final pending = await learning.pendingToday();
    expect(pending.length, 1);

    final card0 = await study.cardOf(w.id);
    expect(card0.state, 'new');

    await learning.studyWord(w.id, 'good', taskId: pending.first.task!.id);

    final card1 = await study.cardOf(w.id);
    expect(card1.state, 'reviewing'); // good → reviewing
    expect(card1.dueAt, greaterThan(0));

    // 任务已完成
    expect(await learning.pendingToday(), isEmpty);

    // 复习事件已记录（答对答错/学习进度来源）
    final events = await db.query('review_event');
    expect(events.length, 1);
    expect(events.first['mode'], 'learn');
    expect(events.first['rating'], 'good');
  });

  test('每日任务生成幂等：重复调用不重复', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final study = StudyRepository(db);
    final learning = LearningService(db: db, study: study, words: words);

    await words.upsertByHeadword('apple');
    await words.upsertByHeadword('banana');
    await learning.setDailyNewCount(5);
    await learning.generateTodayTasks();
    await learning.generateTodayTasks(); // 再次调用（模拟重新打开软件）

    final summary = await learning.todaySummary();
    expect(summary.newTotal, 2); // 仍只有 2 个新词，不重复
    expect(summary.reviewTotal, 0);
  });

  test('四选一出题：每个词恰好一个正确项', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final study = StudyRepository(db);
    final learning = LearningService(db: db, study: study, words: words);

    final apple = await words.upsertByHeadword('apple');
    final banana = await words.upsertByHeadword('banana');
    final cat = await words.upsertByHeadword('cat');
    final dog = await words.upsertByHeadword('dog');
    await words
        .addSense(Sense(id: newId(), wordId: apple.id, pos: '', gloss: '苹果'));
    await words
        .addSense(Sense(id: newId(), wordId: banana.id, pos: '', gloss: '香蕉'));
    await words
        .addSense(Sense(id: newId(), wordId: cat.id, pos: '', gloss: '猫'));
    await words
        .addSense(Sense(id: newId(), wordId: dog.id, pos: '', gloss: '狗'));

    final questions = await learning.buildQuiz([apple, banana, cat, dog]);
    expect(questions.length, 4);
    for (final q in questions) {
      expect(q.options.where((o) => o.isCorrect).length, 1);
      expect(q.options.length, 4);
      // 四个选项的释义不重复
      final texts = q.options.map((o) => o.text).toSet();
      expect(texts.length, 4, reason: '选项不应有重复释义');
    }
  });

  test('记录答题对错写入复习事件', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final study = StudyRepository(db);
    final learning = LearningService(db: db, study: study, words: words);

    final w = await words.upsertByHeadword('apple');
    await learning.recordQuizAnswer(w.id, true);
    await learning.recordQuizAnswer(w.id, false);

    final events =
        await db.query('review_event', where: 'mode = ?', whereArgs: ['quiz']);
    expect(events.length, 2);
    expect(events.map((e) => e['rating']).toSet(), {'good', 'again'});
  });

  test('手动挑词加入今日任务（不重复）', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final study = StudyRepository(db);
    final learning = LearningService(db: db, study: study, words: words);

    final apple = await words.upsertByHeadword('apple');
    final banana = await words.upsertByHeadword('banana');

    expect(await learning.addManualTask(apple.id), true);
    expect(await learning.addManualTask(apple.id), false); // 重复添加返回 false
    expect(await learning.addManualTask(banana.id), true);

    final pending = await learning.pendingToday();
    expect(pending.length, 2);

    final summary = await learning.todaySummary();
    expect(summary.manualTotal, 2); // 手动任务计入统计
  });

  test('可学新词统计：已学单词不再计入新词', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final study = StudyRepository(db);
    final learning = LearningService(db: db, study: study, words: words);

    final apple = await words.upsertByHeadword('apple');
    await words.upsertByHeadword('banana');

    expect(await learning.totalWords(), 2);
    expect(await learning.availableNewWords(), 2);

    await learning.studyWord(apple.id, 'good'); // 学掉 apple

    expect(await learning.availableNewWords(), 1); // 只剩 banana 是新词
  });
}
