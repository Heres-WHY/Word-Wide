import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/data/repositories/relation_repository.dart';
import 'package:english_vocab/src/data/family_catalog.dart';
import 'package:english_vocab/src/learning/word_mastery.dart';
import 'test_db.dart';

void main() {
  test('mastery follows correct share and distinguishes unseen from perfect',
      () {
    expect(const WordMastery().errorRate, isNull);
    expect(const WordMastery().band, 'unseen');
    expect(const WordMastery(correct: 5).percentage, '100.0%');
    expect(const WordMastery(correct: 4, wrong: 1).band, 'familiar');
    expect(const WordMastery(correct: 1, wrong: 1).band, 'practice');
    expect(const WordMastery(wrong: 2).band, 'focus');
    expect(const WordMastery(correct: 2, wrong: 1).percentage, '66.7%');
  });
  test(
      'historical quiz events count once, excluding practice and attempt duplicates',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final word = await WordRepository(db).addPersonalWord('test');
    for (final rating in ['good', 'good', 'again']) {
      await db.insert(
          'review_event',
          ReviewEvent(
                  id: newId(),
                  wordId: word.id,
                  reviewedAt: nowMs(),
                  mode: 'quiz',
                  rating: rating)
              .toMap());
    }
    await db.insert(
        'review_event',
        ReviewEvent(
                id: newId(),
                wordId: word.id,
                reviewedAt: nowMs(),
                mode: 'review',
                rating: 'again')
            .toMap());
    await db.insert('quiz_attempt', {
      'id': newId(),
      'session_id': 'session',
      'word_id': word.id,
      'options_json': '[]',
      'correct_id': 'answer',
      'is_correct': 0,
      'answered_at': nowMs()
    });
    final result = (await loadWordMastery(db, wordId: word.id))[word.id]!;
    expect(result.correct, 2);
    expect(result.wrong, 1);
    expect(result.total, 3);
    expect(result.percentage, '66.7%');
  });
  test(
      'family filters use only the live selected main word, with consistent fallback',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db),
        relations = RelationRepository(db),
        books = WordbookRepository(db);
    final main = await words.addPersonalWord('create');
    final member = await words.addPersonalWord('creation');
    await words
        .addSense(Sense(id: newId(), wordId: main.id, pos: 'v.', gloss: '创造'));
    final family = await relations.createFamily('create 词族');
    await relations.addMember(family.id, main.id);
    await relations.addMember(family.id, member.id);
    await relations.createFamily('空词族');
    final mainTag = await books.ensureTag('主词场景'),
        memberTag = await books.ensureTag('成员场景');
    final mainBook = await books.createWordbook('主词词书'),
        memberBook = await books.createWordbook('成员词书');
    await books.tagWord(main.id, mainTag.id);
    await books.tagWord(member.id, memberTag.id);
    await books.addEntry(mainBook.id, main.id);
    await books.addEntry(memberBook.id, member.id);
    await db.insert(
        'review_event',
        ReviewEvent(
                id: newId(),
                wordId: main.id,
                reviewedAt: nowMs(),
                mode: 'quiz',
                rating: 'again')
            .toMap());
    var catalog = await FamilyCatalogRepository(db).load();
    var group = catalog.firstWhere((g) => g.family.id == family.id);
    expect(group.main!.id, main.id);
    expect(group.matches(scene: mainTag.id, book: mainBook.id, band: 'focus'),
        isTrue);
    expect(group.matches(scene: memberTag.id), isFalse);
    expect(group.matches(book: memberBook.id), isFalse);
    expect(group.matches(query: 'creation'), isTrue);
    expect(group.mastery.percentage, '0.0%');
    await db.insert('user_settings',
        {'key': 'family_main:${family.id}', 'value': member.id});
    catalog = await FamilyCatalogRepository(db).load();
    group = catalog.firstWhere((g) => g.family.id == family.id);
    expect(group.main!.id, member.id);
    expect(
        group.matches(scene: memberTag.id, book: memberBook.id, band: 'unseen'),
        isTrue);
    expect((await FamilyCatalogRepository(db).mainWordFor(family.id))!.id,
        member.id);
    await db.update('word', {'deleted': 1},
        where: 'id = ?', whereArgs: [member.id]);
    group = (await FamilyCatalogRepository(db).load())
        .firstWhere((g) => g.family.id == family.id);
    expect(group.main!.id, main.id);
    expect(group.members.length, 1);
    expect((await FamilyCatalogRepository(db).mainWordFor(family.id))!.id,
        main.id);
    expect(catalog.firstWhere((g) => g.family.name == '空词族').main, isNull);
  });
}
