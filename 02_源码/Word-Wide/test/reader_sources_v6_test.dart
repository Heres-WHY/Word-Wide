import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/definition_parts.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/relation_repository.dart';
import 'package:english_vocab/src/data/repositories/article_repository.dart';
import 'package:english_vocab/src/data/repositories/article_links_repository.dart';
import 'package:english_vocab/src/import_export/backup.dart';
import 'test_db.dart';

void main() {
  test(
      'explicit source and default order affect the shared effective view without deleting manual meaning',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final w = WordRepository(db);
    final word = await w.addPersonalWord('source');
    await w.addSense(
        Sense(id: newId(), wordId: word.id, pos: 'n.', gloss: '我输入的'));
    await w.storeMeaningChoice([
      Sense(
          id: newId(),
          wordId: word.id,
          pos: 'n.',
          gloss: '词书定义',
          source: 'book6:test|Test')
    ]);
    expect((await w.sensesOf(word.id)).single.gloss, '我输入的');
    await db.update('meaning_source_priority', {'priority': 2000},
        where: 'source=?', whereArgs: ['book6']);
    expect((await w.sensesOf(word.id)).single.gloss, '词书定义');
    await w.selectMeaningSource(word.id, 'manual');
    expect((await w.sensesOf(word.id)).single.gloss, '我输入的');
    await w.selectMeaningSource(word.id, null);
    expect((await w.sensesOf(word.id)).single.gloss, '词书定义');
    await expectLater(
        w.selectMeaningSource(word.id, 'book:missing'), throwsStateError);
    expect(await w.allSensesOf(word.id), hasLength(2));
  });
  test(
      'explicitly selected book is retained during later higher-level supplement',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final w = WordRepository(db);
    final word = await w.addPersonalWord('retain');
    await w.addSense(Sense(
        id: newId(),
        wordId: word.id,
        pos: 'n',
        gloss: '四级',
        source: 'book:four|Four'));
    await w.selectMeaningSource(word.id, 'book:four|Four');
    await w.addSense(Sense(
        id: newId(),
        wordId: word.id,
        pos: 'n',
        gloss: '六级',
        source: 'book6:six|Six'));
    expect((await w.sensesOf(word.id)).single.gloss, '四级');
    expect(await w.allSensesOf(word.id), hasLength(2));
  });
  test(
      'typed usage appends Markdown, shares family storage and isolates source articles',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final w = WordRepository(db),
        a = ArticleRepository(db),
        l = ArticleLinksRepository(db),
        r = RelationRepository(db);
    final word = await w.addPersonalWord('share'),
        other = await w.addPersonalWord('shared');
    final family = await r.createFamily('share family');
    await r.addMember(family.id, word.id);
    await r.addMember(family.id, other.id);
    final first = await a.create('First', 'share'),
        second = await a.create('Second', 'shared');
    await w.saveNote(word.id, 'Old note');
    final usage =
        await l.appendTypedUsage(first.id, word.id, 'word', 'A word usage.');
    expect((await w.noteOf(word.id)).markdown, 'Old note\n- A word usage.');
    expect(await l.appendTypedUsage(first.id, word.id, 'word', 'A word usage.'),
        usage);
    expect(await l.articleUsages(second.id, word.id), isEmpty);
    final shared =
        await l.appendTypedUsage(first.id, word.id, 'family', 'Family usage.');
    await l.addSource(shared, second.id, other.id);
    expect(
        (await l.articleUsages(second.id, other.id)).single['scope'], 'family');
    expect((await l.sources(usage)).single['source_start'], isNull);
    expect(await l.anchors(first.id), isEmpty);
    final source = (await l.sources(usage)).single;
    await l.removeSource(source['id'] as String);
    expect((await w.noteOf(word.id)).markdown, contains('A word usage.'));
    expect(await l.articleUsages(first.id, word.id), hasLength(1));
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
  test(
      'dictionary part-of-speech prefixes render once and on separate lines without changing originals',
      () {
    const s = Sense(
        id: 'x', wordId: 'w', pos: 'v / n', gloss: 'v. 伸展; n. 一段; a. 可伸缩的');
    expect(definitionLines(s), 'v. 伸展\nn. 一段\nadj. 可伸缩的');
    expect(s.gloss, 'v. 伸展; n. 一段; a. 可伸缩的');
    expect(definitionParts('n', 'n 大群；大量').single.gloss, '大群；大量');
  });
}
