import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/data/repositories/study_repository.dart';
import 'package:english_vocab/src/import_export/markdown_importer.dart';
import 'package:english_vocab/src/learning/quiz.dart';
import 'package:english_vocab/src/learning/stats_service.dart';
import 'package:english_vocab/src/domain/sorting/saved_views.dart';
import 'test_db.dart';

void main() {
  test(
      'Markdown folder import retains text, YAML, tags, personal ownership and is repeatable',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db), books = WordbookRepository(db);
    final word = await words.upsertByHeadword('action', source: 'wordbook');
    await words.saveNote(word.id, 'Existing personal note');
    const source =
        '---\nword: action\npos: n.\nmeaning: 行动\ntags:\n  - 重点复习\n  - 阅读\n---\n# action\nRelated to [[act]].';
    final document = MarkdownDocument.parse('notes/action.md', source);
    expect(document.tags, ['重点复习', '阅读']);
    final importer = MarkdownImporter(words, books);
    final first = await importer.import([document]);
    expect(first.existing, 1);
    expect(await words.isPersonal(word.id), isTrue);
    final note = (await words.noteOf(word.id)).markdown;
    expect(note, contains('Existing personal note'));
    expect(note, contains('[[act]]'));
    final second = await importer.import([document]);
    expect(second.skipped, 1);
    expect((await words.noteOf(word.id)).markdown, note);
    expect((await words.sensesOf(word.id)).length, 1);
    expect((await books.tagsOf(word.id)).length, 2);
  });

  test(
      'four-choice questions skip empty answers and insufficient or repeated distractors',
      () {
    const entry = QuizEntry(wordId: '1', headword: 'apple', gloss: '苹果');
    expect(QuizBuilder(1).build([entry], ['苹果', '香蕉', '香蕉']), isEmpty);
    expect(
        QuizBuilder(1).build(
            [const QuizEntry(wordId: '2', headword: 'blank', gloss: '')],
            ['a', 'b', 'c', 'd']),
        isEmpty);
    final questions =
        QuizBuilder(2).build([entry], ['苹果', '香蕉', '猫', '狗', '猫']);
    expect(questions.single.options.length, 4);
    expect(questions.single.options.where((o) => o.isCorrect).length, 1);
    expect(questions.single.options.map((o) => o.text).toSet().length, 4);
  });

  test('natural-week totals and task ratios exclude last week on a Monday',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final word = await WordRepository(db).addPersonalWord('apple');
    final study = StudyRepository(db);
    final monday = DateTime(2026, 11, 2, 14);
    for (final day in [monday.subtract(const Duration(days: 1)), monday]) {
      await study.addReviewEvent(ReviewEvent(
          id: newId(),
          wordId: word.id,
          reviewedAt: day.millisecondsSinceEpoch,
          mode: 'learn',
          rating: 'good',
          isFirstLearning: true));
    }
    await study.addTask(DailyTask(
        id: newId(),
        date: '2026-11-02',
        wordId: word.id,
        kind: 'new',
        state: 'done'));
    await study.addTask(DailyTask(
        id: newId(), date: '2026-11-01', wordId: word.id, kind: 'new'));
    final stats = StatsService(db, now: () => monday);
    expect(await stats.weeklyNew(), 1);
    final comparison = await stats.weeklyComparison();
    expect(comparison.current, 1);
    expect(comparison.previous, 1);
    expect(await stats.weeklyTasks(), (done: 1, total: 1));
  });

  test('named vocabulary views retain independent order snapshots', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final store = SavedVocabularyViews(db);
    await store.save('字母排序', {'sort': 'normalized', 'order': '["a","b"]'});
    await store.save(
        '我的教材', {'sort': 'custom', 'order': '["b","a"]', 'unit': 'unit-1'});
    final views = await SavedVocabularyViews(db).load();
    expect(views['字母排序']!['order'], '["a","b"]');
    expect(views['我的教材']!['order'], '["b","a"]');
    await store.remove('字母排序');
    expect((await store.load()).keys, ['我的教材']);
  });
}
