import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/data/repositories/article_repository.dart';
import 'package:english_vocab/src/data/repositories/article_links_repository.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/data/repositories/relation_repository.dart';
import 'package:english_vocab/src/import_export/backup.dart';
import 'test_db.dart';

void main() {
  test(
      'link positions determine unique vocabulary order; edits rebase or flag and focus cannot mutate',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db),
        articles = ArticleRepository(db),
        links = ArticleLinksRepository(db);
    final a = await words.addPersonalWord('attention'),
        b = await words.addPersonalWord('productivity');
    var article =
        await articles.create('A', 'attention productivity attention');
    await links.link(article.id, b.id,
        start: 10, end: 22, text: 'productivity', revision: 1);
    final first = await links.link(article.id, a.id,
        start: 0, end: 9, text: 'attention', revision: 1);
    await links.link(article.id, a.id,
        start: 23, end: 32, text: 'attention', revision: 1);
    await links.link(article.id, a.id,
        start: 0, end: 9, text: 'attention', revision: 1);
    expect((await links.words(article.id)).map((r) => r['id']), [a.id, b.id]);
    expect(await links.anchors(article.id), hasLength(3));
    article =
        await articles.save(article, article.title, 'New: ${article.body}');
    expect((await links.anchors(article.id)).first['start_pos'], 5);
    article = await articles.save(article, article.title,
        article.body.replaceFirst('productivity', 'focus'));
    expect(
        (await links.anchors(article.id))
            .where((r) => r['status'] == 'unresolved'),
        hasLength(1));
    await expectLater(
        links.link(article.id, a.id,
            start: 0, end: 9, text: 'attention', revision: 1),
        throwsStateError);
    await links.unlink(first!);
    expect(await words.findById(a.id), isNotNull);
  });
  test(
      'multi-category membership propagates both ways in time without duplicate or manual loss',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db),
        books = WordbookRepository(db),
        ar = ArticleRepository(db),
        links = ArticleLinksRepository(db);
    final w = await words.addPersonalWord('word'),
        b1 = await books.createWordbook('B1'),
        b2 = await books.createWordbook('B2'),
        s = await books.ensureTag('S');
    final a = await ar.create('A', 'word');
    await books.addEntry(b1.id, w.id);
    await links.setCategories(a.id, {b1.id, b2.id}, {s.id});
    await links.link(a.id, w.id, start: 0, end: 4, text: 'word', revision: 1);
    await links.setCategories(a.id, {b1.id, b2.id}, {s.id});
    expect(await books.wordsOfWordbook(b1.id), hasLength(1));
    expect(await books.wordsOfWordbook(b2.id), hasLength(1));
    expect(await books.tagsOf(w.id), hasLength(1));
    await links.setCategories(a.id, {}, {});
    await ar.delete(a.id);
    expect(await books.wordsOfWordbook(b1.id), hasLength(1));
    expect(await books.tagsOf(w.id), hasLength(1));
  });
  test(
      'article usages append Markdown, deduplicate and stay scoped to article and family owner',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db),
        ar = ArticleRepository(db),
        links = ArticleLinksRepository(db),
        rel = RelationRepository(db);
    final w = await words.addPersonalWord('vocabulary');
    final a = await ar.create('A', 'A rich vocabulary helps.'),
        b = await ar.create('B', 'Build vocabulary.');
    await words.saveNote(w.id, 'Old note');
    final usage = await links.appendUsage(
        a.id, w.id, 'word', 0, a.body.length, a.body, 1);
    await links.appendUsage(a.id, w.id, 'word', 0, a.body.length, a.body, 1);
    expect((await words.noteOf(w.id)).markdown, 'Old note\n- ${a.body}');
    expect(await links.articleUsages(a.id, w.id), hasLength(1));
    expect(await links.articleUsages(b.id, w.id), isEmpty);
    await links.addSource(usage, b.id, w.id);
    await links.addSource(usage, b.id, w.id);
    expect(await links.sources(usage), hasLength(2));
    final family = await rel.createFamily('F');
    await rel.addMember(family.id, w.id);
    final f = await links.appendUsage(
        a.id, w.id, 'family', 0, a.body.length, a.body, 1);
    expect(await links.articleUsages(a.id, w.id), hasLength(2));
    expect((await rel.familyUsage(family.id)).markdown, '- ${a.body}');
    final note = (await words.noteOf(w.id)).markdown;
    await words.saveNote(w.id, 'Prefix\n$note');
    expect((await links.ownerUsages('word', w.id)).single['id'], usage);
    expect((await links.ownerUsages('word', w.id)).single['start_pos'], 18);
    await words.saveNote(
        w.id, 'Prefix\nOld note\n- An improved vocabulary helps.');
    expect((await links.ownerUsages('word', w.id)).single['id'], usage);
    expect((await links.ownerUsages('word', w.id)).single['text'],
        'An improved vocabulary helps.');
    final source = (await links.sources(usage)).first;
    await links.removeSource(source['id'] as String);
    expect((await words.noteOf(w.id)).markdown, contains('improved'));
    expect(await links.sources(f), hasLength(1));
    final backup = BackupService(db);
    final json = await backup.exportJson();
    await backup.restore(json);
    expect(await links.sources(f), hasLength(1));
  });
  test(
      'unlinked body anchor retains independently persisted usage provenance and repairs keep ids',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db),
        ar = ArticleRepository(db),
        links = ArticleLinksRepository(db);
    final w = await words.addPersonalWord('word');
    var a = await ar.create('A', 'word word');
    final anchor = await links.link(a.id, w.id,
        start: 0, end: 4, text: 'word', revision: 1);
    await words.saveNote(w.id, '- use');
    final u = await links.registerUsage(w.id, 'word', 2, 5, '- use');
    await links.addSource(u, a.id, w.id, anchor: anchor);
    await links.unlink(anchor!);
    expect(await links.sources(u), hasLength(1));
    expect((await links.sources(u)).single['anchor_id'], isNull);
    expect(await links.words(a.id), hasLength(1));
    final x = await links.link(a.id, w.id,
        start: 5, end: 9, text: 'word', revision: 1);
    a = await ar.save(a, a.title, 'word WORD');
    expect((await links.anchors(a.id)).single['status'], 'unresolved');
    await links.repairAnchor(x!, 5, 9, 'WORD', 2);
    expect((await links.anchors(a.id)).single['id'], x);
    expect((await links.anchors(a.id)).single['status'], 'active');
  });
}
