import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/data/repositories/relation_repository.dart';
import 'package:english_vocab/src/data/models.dart';
import 'test_db.dart';

void main() {
  test(
      'delete book preserves words notes history personal status and other memberships',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db), books = WordbookRepository(db);
    final book = await books.createWordbook('删除的词书'),
        other = await books.createWordbook('保留的词书');
    final unit = await books.createUnit(book.id, '旧单元');
    final personal = await words.addPersonalWord('own');
    final legacy = await words.upsertByHeadword('legacy', source: 'import');
    final dictionary =
        await words.upsertByHeadword('dictionary', source: 'wordbook');
    for (final word in [personal, legacy, dictionary]) {
      await books.addEntry(book.id, word.id, unitId: unit.id);
    }
    await books.addEntry(other.id, personal.id);
    await words.saveNote(personal.id, '重要笔记');
    await db.insert(
        'review_event',
        const ReviewEvent(
                id: 'history',
                wordId: 'unused',
                reviewedAt: 123,
                mode: 'quiz',
                rating: 'good')
            .toMap());
    await db.insert(
        'user_settings', {'key': 'daily_wordbook_id', 'value': book.id});
    await db
        .insert('user_settings', {'key': 'daily_unit_id', 'value': unit.id});
    expect(await words.isPersonal(legacy.id), isFalse);
    await books.deleteWordbook(book.id);
    expect((await books.wordbooks()).map((b) => b.id), [other.id]);
    expect(await books.unitsOf(book.id), isEmpty);
    expect((await books.wordsOfWordbook(other.id)).single.id, personal.id);
    expect((await words.findById(dictionary.id))!.deleted, isFalse);
    expect((await words.noteOf(personal.id)).markdown, '重要笔记');
    expect(await words.isPersonal(personal.id), isTrue);
    expect(await words.isPersonal(legacy.id), isFalse);
    expect(await db.query('review_event'), hasLength(1));
    expect(
        await db.query('user_settings', where: "key LIKE 'daily_%'"), isEmpty);
  });
  test(
      'delete scene removes only its tag and leaves other categories and words',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db), books = WordbookRepository(db);
    final word = await words.addPersonalWord('safe');
    final scene = await books.ensureTag('删除的场景'),
        other = await books.ensureTag('保留的场景');
    await books.tagWord(word.id, scene.id);
    await books.tagWord(word.id, other.id);
    await words.saveNote(word.id, '保留笔记');
    await books.deleteScene(scene.id);
    expect((await books.tagsOf(word.id)).single.id, other.id);
    expect((await words.findById(word.id))!.deleted, isFalse);
    expect((await words.noteOf(word.id)).markdown, '保留笔记');
  });
  test(
      'unclassified SQL includes books and personal words but excludes live family members before search limit',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db), families = RelationRepository(db);
    final own = await words.addPersonalWord('own');
    final imported =
        await words.upsertByHeadword('bookword', source: 'wordbook');
    final classified = await words.addPersonalWord('classified');
    final family = await families.createFamily('词族');
    await families.addMember(family.id, classified.id);
    expect(
        (await words.search('', unclassifiedOnly: true))
            .map((w) => w.id)
            .toSet(),
        {own.id, imported.id});
    expect(
        (await words.search('', unclassifiedOnly: true, personalOnly: true))
            .single
            .id,
        own.id);
    await db.update('word_family', {'deleted': 1},
        where: 'id = ?', whereArgs: [family.id]);
    expect(await words.search('', unclassifiedOnly: true), hasLength(3));
  });
}
