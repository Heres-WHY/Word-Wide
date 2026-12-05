import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/data/repositories/article_repository.dart';
import 'package:english_vocab/src/data/repositories/article_links_repository.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/import_export/backup.dart';
import 'package:english_vocab/src/data/text_ranges.dart';
import 'test_db.dart';

void main() {
  test(
      'source anchors rebase independently, ambiguity is visible, deleted usage does not leak',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    await db.execute('PRAGMA foreign_keys=ON');
    final words = WordRepository(db),
        ar = ArticleRepository(db),
        links = ArticleLinksRepository(db);
    final w = await words.addPersonalWord('word');
    var a = await ar.create('A', 'A word helps.');
    final u = await links.appendUsage(
        a.id, w.id, 'word', 0, a.body.length, a.body, 1);
    final source = (await links.sources(u)).single;
    a = await ar.save(a, a.title, 'Intro\n${a.body}');
    expect((await links.sources(u)).single['source_start'], 6);
    a = await ar.save(a, a.title, 'Intro\nOther text.');
    expect((await links.sources(u)).single['source_status'], 'unresolved');
    expect((await links.anchors(a.id)).single['status'], 'unresolved');
    await links.unlink((await links.anchors(a.id)).single['id'] as String);
    expect((await links.sources(u)).single['id'], source['id']);
    await words.saveNote(w.id, '');
    expect(await links.articleUsages(a.id, w.id), isEmpty);
    expect((await links.sources(u)).single['id'], source['id']);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    await words.permanentlyDeleteWord(w.id);
    expect(await db.query('usage_item', where: 'owner_id=?', whereArgs: [w.id]),
        isEmpty);
    expect(await db.query('usage_article_source'), isEmpty);
    expect((await ar.get(a.id))!.body, 'Intro\nOther text.');
  });
  test(
      'foreign-key-safe restore preserves real relations and old v2 backups remain usable',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    await db.execute('PRAGMA foreign_keys=ON');
    final words = WordRepository(db),
        books = WordbookRepository(db),
        ar = ArticleRepository(db),
        links = ArticleLinksRepository(db);
    final w = await words.upsertByHeadword('bookword', source: 'wordbook'),
        b = await books.createWordbook('Book');
    final a = await ar.create('A', 'bookword');
    await links.setCategories(a.id, {b.id}, {});
    final u = await links.appendUsage(a.id, w.id, 'word', 0, 8, 'bookword', 1);
    expect(await words.isPersonal(w.id), isTrue);
    final backup = BackupService(db), json = await backup.exportJson();
    await backup.restore(json);
    expect(await links.articleUsages(a.id, w.id), hasLength(1));
    expect(await links.sources(u), hasLength(1));
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    await books.deleteWordbook(b.id);
    expect((await links.categories(a.id)).books, isEmpty);
    expect(await words.findById(w.id), isNotNull);
    final old = jsonDecode(json) as Map<String, dynamic>,
        tables = (jsonDecode(json) as Map)['tables'] as Map;
    for (final key in tables.keys.toList()) {
      if (key.toString().startsWith('article_') ||
          key == 'usage_item' ||
          key == 'usage_article_source') tables.remove(key);
    }
    old['tables'] = tables;
    await backup.restore(jsonEncode(old));
    expect((await ar.get(a.id))!.body, 'bookword');
    expect(await links.words(a.id), isEmpty);
  });
  test(
      'overlap and stale selections roll back every category and word-relation side effect',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db),
        books = WordbookRepository(db),
        ar = ArticleRepository(db),
        links = ArticleLinksRepository(db);
    final w = await words.addPersonalWord('word'),
        other = await words.addPersonalWord('other'),
        b = await books.createWordbook('B');
    final a = await ar.create('A', 'word');
    await links.setCategories(a.id, {b.id}, {});
    await links.link(a.id, w.id, start: 0, end: 4, text: 'word', revision: 1);
    await expectLater(
        links.link(a.id, other.id, start: 1, end: 4, text: 'ord', revision: 1),
        throwsStateError);
    expect((await links.words(a.id)).single['id'], w.id);
    expect((await books.wordsOfWordbook(b.id)).map((w) => w.id), [w.id]);
    await ar.delete(a.id);
    await expectLater(links.link(a.id, other.id), throwsStateError);
    expect(await links.words(a.id), isEmpty);
  });
  test(
      'UTF16 offsets and usage identity survive precise edits without choosing equal distant text',
      () {
    final a = moveTextRange('😃 word word', 'Prefix 😃 word word', 3, 7);
    expect(a.start, 10);
    expect(a.end, 14);
    final b = moveTextRange('word / word', 'gone / word', 0, 4);
    expect(b.status, 'unresolved');
    final c = moveTextRange('- usage\nother', 'other', 2, 7, editable: true);
    expect(c.status, 'deleted');
  });
}
