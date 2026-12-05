import 'package:english_vocab/src/core/interface_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/reading_position.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/study_repository.dart';
import 'package:english_vocab/src/learning/learning_service.dart';
import 'package:english_vocab/src/learning/srs.dart';
import 'test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('legacy bundled font preferences resolve to installed system family',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final prefs = InterfacePreferences(db);
    await prefs.load();
    expect(prefs.globalFont, 'Microsoft YaHei');
    for (final scope in ['global', 'reading', 'word', 'article_title']) {
      await prefs.set('${scope}_family', 'MicrosoftYaHei');
    }
    expect([
      prefs.globalFont,
      prefs.readingFont,
      prefs.wordFont,
      prefs.articleTitleFont
    ], everyElement('Microsoft YaHei'));
    expect(systemFontFamily('Georgia'), 'Georgia');
    expect(systemFontFamily(null), isNull);
  });
  test('general dictionary covers stellar without collecting its entry',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final results = await WordRepository(db).lookup('stellar');
    expect(results.any((r) => r.word == 'stellar' && r.gloss.contains('星')),
        isTrue);
    expect(await db.query('word'), isEmpty);
    expect(results.any((r) => r.source.contains('ECDICT')), isTrue);
  });
  test(
      'lexical difficulty distinguishes short rare text and handles inflections',
      () async {
    await ReadingPositions.prepareDifficulty();
    final easy = ReadingPositions.difficulty('We read books in the morning.');
    final hard = ReadingPositions.difficulty('Stellar nebulae scintillate.');
    expect(easy.label, '入门');
    expect(hard.label, '较难');
    expect(hard.reason, contains('词表外'));
    expect(hard.reason, contains('四级'));
    expect(ReadingPositions.difficulty('We studied books.').reason,
        contains('综合分'));
  });
  test(
      'SRS again has a real delay, does not mutate input and rejects invalid ratings',
      () {
    final now = DateTime(2026, 11, 19, 10);
    final scheduler = SimpleSrsScheduler(now: () => now);
    final original = SrsState(intervalDays: 10, repetitions: 3);
    final result = scheduler.review(original, 'again', isNew: false);
    expect(result.dueAt,
        now.add(const Duration(minutes: 10)).millisecondsSinceEpoch);
    expect(original.intervalDays, 10);
    expect(() => scheduler.review(original, 'invalid', isNew: false),
        throwsArgumentError);
  });
  test(
      'tasks can add newly due cards and reopen a same-day relearning task without duplication',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db), study = StudyRepository(db);
    final learning = LearningService(db: db, study: study, words: words);
    final word = await words.addPersonalWord('stellar');
    await learning.generateTodayTasks();
    final initial = (await learning.pendingToday()).single;
    await learning.studyWord(word.id, 'again', taskId: initial.task!.id);
    expect(await learning.generateTodayTasks(), (0, 0));
    await db.update('study_card', {'due_at': 0},
        where: 'word_id=?', whereArgs: [word.id]);
    expect(await learning.generateTodayTasks(), (0, 1));
    final review = (await learning.pendingToday()).single;
    await learning.studyWord(word.id, 'again', taskId: review.task!.id);
    await db.update('study_card', {'due_at': 0},
        where: 'word_id=?', whereArgs: [word.id]);
    expect(await learning.generateTodayTasks(), (0, 1));
    expect(await learning.generateTodayTasks(), (0, 0));
    expect(
        (await study.tasksOf(await learning.todayDate()))
            .where((t) => t.kind == 'review'),
        hasLength(1));
  });
}
