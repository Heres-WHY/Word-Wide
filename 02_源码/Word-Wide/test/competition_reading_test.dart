import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/reading_position.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/study_repository.dart';
import 'test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('lookup uses inflections and bundled glosses without collecting words',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final found = await words.lookup('abandoned');
    expect(
        found.any((r) =>
            r.word == 'abandon' && r.gloss.isNotEmpty && r.gloss != 'null'),
        isTrue);
    expect(await db.query('word'), isEmpty);
    expect(await words.lookup('zzzzzzzzzz'), isEmpty);
  });
  test(
      'reading check-ins deduplicate, retain dates and tolerate concurrent articles',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final positions = ReadingPositions(db);
    final day = DateTime(2026, 11, 19);
    await Future.wait(
        [positions.checkIn('a', date: day), positions.checkIn('b', date: day)]);
    await positions.checkIn('a', date: day);
    await positions.checkIn('a', date: DateTime(2026, 11, 20));
    expect(await positions.readingDays(), {'2026-11-19': 2, '2026-11-20': 1});
    await positions.saveProgress('a', .4);
    expect((await positions.read('article_progress:a'))['progress'], .4);
    await positions.saveProgress('a', 1, completed: true);
    await positions.saveProgress('a', .2);
    expect(await positions.read('article_progress:a'),
        {'progress': 1.0, 'completed': true});
  });
  test('manual mastery persists without changing schedule or quiz events',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final word = await WordRepository(db).addPersonalWord('study');
    final study = StudyRepository(db);
    await study.cardOf(word.id);
    final original = await db.query('study_card');
    await study.setSelfMastery(word.id, 'mastered');
    expect(await StudyRepository(db).selfMastery(word.id), 'mastered');
    expect(await db.query('study_card'), original);
    expect(await db.query('review_event'), isEmpty);
    await study.setSelfMastery(word.id, null);
    expect(await study.selfMastery(word.id), isNull);
  });
  test('difficulty handles absent English and explains estimate', () {
    expect(ReadingPositions.difficulty('中文').label, '待评估');
    expect(ReadingPositions.difficulty('We read.').label, '入门');
    expect(ReadingPositions.difficulty(List.filled(30, 'word').join(' ')).label,
        '较难');
  });
}
