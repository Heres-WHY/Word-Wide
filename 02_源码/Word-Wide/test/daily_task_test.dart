import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/learning/daily_task.dart';
import 'package:english_vocab/src/data/repositories/study_repository.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';

import 'test_db.dart';

void main() {
  test('每日任务生成幂等，不重复写入', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final study = StudyRepository(db);
    final gen = DailyTaskGenerator(db, study);

    for (final w in ['zebra', 'apple', 'book']) {
      final word = await words.upsertByHeadword(w);
      await study.cardOf(word.id);
    }
    final date = DailyTaskGenerator.dateKey(DateTime.now());
    final added = await gen.generateNew(date: date, newCount: 2);
    expect(added, 2);
    final again = await gen.generateNew(date: date, newCount: 2);
    expect(again, 0); // 已学习过的词不会再被抽取，且不重复写入任务
    final tasks = await study.tasksOf(date);
    expect(tasks.where((t) => t.kind == 'new').length, 2);
  });
}
