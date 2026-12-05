import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:english_vocab/src/core/interface_preferences.dart';
import 'package:english_vocab/src/core/search_query.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/data/repositories/study_repository.dart';
import 'package:english_vocab/src/data/repositories/article_repository.dart';
import 'package:english_vocab/src/data/repositories/article_links_repository.dart';
import 'package:english_vocab/src/import_export/wordbook_importer.dart';
import 'test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'default CET6 display keeps other books for custom reader priority; repeat imports do not duplicate',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final w = WordRepository(db), b = WordbookRepository(db);
    final i = WordbookImporter(w, b, StudyRepository(db));
    final four = await b.createWordbook('四级', source: 'builtin: ecdict cet4'),
        six = await b.createWordbook('六级', source: 'builtin: ecdict cet6');
    List<ImportRow> row(String gloss) => [
          ImportRow(
              {'word': 'sample', 'meaning': gloss, 'part_of_speech': 'n.'})
        ];
    await i.import(row('四级释义'), wordbookId: four.id, deduplicateSenses: true);
    await i.import(row('六级释义'), wordbookId: six.id, deduplicateSenses: true);
    final word = (await w.findByNormalized('sample'))!;
    expect((await w.sensesOf(word.id)).single.gloss, '六级释义');
    expect(await w.senseSourceLabel((await w.sensesOf(word.id)).single.source),
        '词书：六级');
    await i.import(row('四级释义'), wordbookId: four.id, deduplicateSenses: true);
    await i.import(row('六级释义'), wordbookId: six.id, deduplicateSenses: true);
    expect(await w.allSensesOf(word.id), hasLength(2));
    await w
        .addSense(Sense(id: 'own', wordId: word.id, pos: 'n.', gloss: '我写的释义'));
    expect((await w.sensesOf(word.id)).single.gloss, '我写的释义');
    expect(await w.allSensesOf(word.id), hasLength(3));
    expect(await w.search('六级释义'), isEmpty);
    expect((await w.search('我写的')).single.id, word.id);
  });
  test('identical definitions retain both book provenances while defaulting to CET6', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final w = WordRepository(db), b = WordbookRepository(db);
    final i = WordbookImporter(w, b, StudyRepository(db));
    final four = await b.createWordbook('四级'),
        six = await b.createWordbook('六级');
    final rows = [
      ImportRow({'word': 'same', 'meaning': '一样', 'part_of_speech': 'adj.'})
    ];
    await i.import(rows, wordbookId: four.id, deduplicateSenses: true);
    await i.import(rows, wordbookId: six.id, deduplicateSenses: true);
    final word = (await w.findByNormalized('same'))!;
    expect((await w.sensesOf(word.id)).single.source, startsWith('book6:'));
    expect(await w.allSensesOf(word.id), hasLength(2));
  });
  test(
      'legacy dictionary provenance is inferred only by an exact builtin match',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final w = WordRepository(db), b = WordbookRepository(db);
    final i = WordbookImporter(w, b, StudyRepository(db));
    final book = await b.createWordbook('六级词书', source: 'builtin: ecdict cet6');
    final word = await w.addPersonalWord('abandon');
    await b.addEntry(book.id, word.id);
    final meaning = (await i.lookupBuiltinMeaning('abandon'))!;
    await w.addSense(Sense(
        id: 'old',
        wordId: word.id,
        pos: 'v.',
        gloss: meaning,
        source: 'dictionary'));
    await i.repairLegacySenseSources();
    expect((await w.sensesOf(word.id)).single.source, startsWith('book6:'));
    expect((await w.sensesOf(word.id)).single.gloss, meaning);
  });
  test(
      'article filters intersect book, scene and text without changing memberships',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final b = WordbookRepository(db),
        a = ArticleRepository(db),
        links = ArticleLinksRepository(db);
    final book = await b.createWordbook('Unit1'),
        scene = await b.ensureTag('阅读');
    final first = await a.create('A', 'Stars'),
        second = await a.create('B', 'Trees');
    await links.setCategories(first.id, {book.id}, {scene.id});
    await links.setCategories(second.id, {book.id}, {});
    expect((await a.list('', book.id, scene.id)).map((r) => r.id), [first.id]);
    expect(await a.list('Trees', book.id, scene.id), isEmpty);
    expect(await a.list('', book.id), hasLength(2));
  });
  test('custom search aliases support combined categories and persistence',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final prefs = InterfacePreferences(db), w = WordRepository(db);
    final own = await w.addPersonalWord('apple');
    await w.upsertByHeadword('apricot', source: 'wordbook');
    await prefs.set('search_aliases', {'我的': '#我的词库', '个人': '#我的'});
    expect((await w.search('#个人 a')).map((r) => r.id), [own.id]);
    expect(SearchQuery.parse('#个人 a', aliases: prefs.searchAliases).categories,
        ['我的词库']);
    final p = InterfacePreferences(db);
    await p.load();
    expect(p.searchAliases['我的'], '#我的词库');
  });
  test('font styles are independent and title defaults to bold', () async {
    final p = InterfacePreferences();
    expect(p.fontStyle('article_title', const TextStyle()).fontWeight,
        FontWeight.w700);
    await p.set('article_title_family', 'Georgia');
    await p.set('article_title_italic', true);
    await p.set('article_title_underline', true);
    final s = p.fontStyle('article_title', const TextStyle());
    expect(s.fontFamily, 'Georgia');
    expect(s.fontStyle, FontStyle.italic);
    expect(s.decoration, TextDecoration.underline);
    expect(p.readingFont, 'Georgia');
    expect(p.flag('global_italic'), false);
  });
}
