import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/study_repository.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/learning/stats_service.dart';

import 'test_db.dart';

void main() {
  test('统计：新词去重、复习、测试正确率、按天记录', () async {
    final db = await newTestDb();
    final study = StudyRepository(db);
    final words = WordRepository(db);
    final stats = StatsService(db);

    final w = await words.upsertByHeadword('apple');
    final now = DateTime.now();
    final ms = now.millisecondsSinceEpoch;

    // 首次学习（新词）+ 一次复习 + 一次测试答对 + 一次测试答错
    await study.addReviewEvent(ReviewEvent(
        id: newId(), wordId: w.id, reviewedAt: ms, mode: 'learn', rating: 'good', isFirstLearning: true));
    await study.addReviewEvent(ReviewEvent(
        id: newId(), wordId: w.id, reviewedAt: ms, mode: 'learn', rating: 'good'));
    await study.addReviewEvent(ReviewEvent(
        id: newId(), wordId: w.id, reviewedAt: ms, mode: 'quiz', rating: 'good'));
    await study.addReviewEvent(ReviewEvent(
        id: newId(), wordId: w.id, reviewedAt: ms, mode: 'quiz', rating: 'again'));

    final daily = await stats.dailyStats(7);
    final today = daily.last;
    expect(today.newWords, 1); // 同一个词只算一个新词
    expect(today.reviews, 1);
    expect(today.quizCorrect, 1);
    expect(today.quizTotal, 2);

    final (correct, total) = await stats.quizAccuracy();
    expect(correct, 1);
    expect(total, 2);

    final records =
        await stats.dayRecords(DateTime(now.year, now.month, now.day));
    expect(records.length, 4);
    expect(records.first.headword, 'apple');
  });
}
