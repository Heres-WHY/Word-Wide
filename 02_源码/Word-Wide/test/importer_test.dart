import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/import_export/wordbook_importer.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/data/repositories/study_repository.dart';

import 'test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('字典支持英文释义和通用音标，并跳过已导入的字段', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final importer =
        WordbookImporter(words, WordbookRepository(db), StudyRepository(db));
    final word = await words.addPersonalWord('apple');
    final rows = importer
        .previewCsv('word,english_meaning,phonetic\napple,a fruit,/æpəl/');
    expect(await importer.previewDictionary(rows), hasLength(1));
    final result = await importer.importDictionary(rows);
    expect((result.sensesAdded, result.pronunciationsAdded), (1, 1));
    expect((await words.sensesOf(word.id)).single.glossEn, 'a fruit');
    expect((await words.pronunciationsOf(word.id)).single.ipa, 'æpəl');
    expect((await importer.importDictionary(rows)).skipped, 1);
  });

  test('导入保留 Unit、标签与同词的多 Unit 归属', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final books = WordbookRepository(db);
    final importer = WordbookImporter(words, books, StudyRepository(db));
    final book = await books.createWordbook('教材');
    final rows = importer.previewCsv(
      'word,unit,tags,part_of_speech\napple,Unit 1,常用；阅读,n.\napple,Unit 2,阅读,\n',
    );
    final result = await importer.import(rows, wordbookId: book.id);
    expect(result.errors, isEmpty);
    final apple = (await words.findByNormalized('apple'))!;
    expect((await books.unitsOfWord(apple.id)).map((unit) => unit.name),
        unorderedEquals(['Unit 1', 'Unit 2']));
    expect((await books.tagsOf(apple.id)).map((tag) => tag.name),
        unorderedEquals(['常用', '阅读']));
    expect((await words.sensesOf(apple.id)).single.pos, 'n.');
  });

  test('词书词条与我的词库分离，主动添加时复用词条', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final books = WordbookRepository(db);
    final importer = WordbookImporter(words, books, StudyRepository(db));
    final book = await books.createWordbook('测试词书');
    await importer.import(importer.previewCsv('word\nabandon\nability'),
        wordbookId: book.id);
    final imported = (await words.findByNormalized('abandon'))!;
    final legacy = await words.upsertByHeadword('legacy', source: 'import');
    await books.addEntry(book.id, legacy.id);
    await words.addExample(Example(
        id: 'legacy-reading',
        wordId: legacy.id,
        en: 'A legacy example.',
        source: 'reading',
        addedAt: 0));
    expect((await words.list(personalOnly: true)).map((word) => word.id),
        [legacy.id]);
    expect(await words.search('abandon', personalOnly: true), isEmpty);
    expect(await importer.supplementFromBuiltin(imported), isFalse);

    final personal =
        await words.addPersonalWord(' ABANDON ', source: 'reading');
    expect(personal.id, imported.id);
    expect(
        (await words.byWordbook(book.id, personalOnly: true))
            .map((word) => word.id),
        unorderedEquals([legacy.id, imported.id]));
    expect((await books.wordsOfWordbook(book.id)), hasLength(3));
  });

  test('四六级逐项补空白，保留用户词性、释义和音标', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final importer =
        WordbookImporter(words, WordbookRepository(db), StudyRepository(db));
    final abandon = await words.addPersonalWord('abandon');
    await words.addSense(
        Sense(id: 'own-gloss', wordId: abandon.id, pos: '', gloss: '我的释义'));
    final preview = (await importer.previewBuiltinSupplement(abandon))!;
    expect(preview.pos, isNotEmpty);
    expect(preview.meaning, isEmpty);
    expect(preview.ipa, isNotEmpty);
    expect(await importer.supplementFromBuiltin(abandon), isTrue);
    final sense = (await words.sensesOf(abandon.id)).single;
    expect(
        (sense.id, sense.gloss, sense.pos), ('own-gloss', '我的释义', preview.pos));
    expect((await words.pronunciationsOf(abandon.id)).single.accent,
        'unspecified');
    expect(await importer.supplementFromBuiltin(abandon), isFalse);

    final ability = await words.addPersonalWord('ability');
    await words.addSense(
        Sense(id: 'own-pos', wordId: ability.id, pos: '我的词性', gloss: ''));
    await words.addPronunciation(Pronunciation(
        id: 'own-ipa',
        wordId: ability.id,
        accent: 'us',
        ipa: 'my IPA',
        source: 'manual'));
    expect(await importer.supplementFromBuiltin(ability), isTrue);
    final filled = (await words.sensesOf(ability.id)).single;
    expect(filled.pos, '我的词性');
    expect(filled.gloss, contains('能力'));
    expect((await words.pronunciationsOf(ability.id)).single.ipa, 'my IPA');
  });

  test('内置释义可在未导入词书时查询，不写入词库', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final books = WordbookRepository(db);
    final importer = WordbookImporter(words, books, StudyRepository(db));
    expect(await importer.lookupBuiltinMeaning(' ABANDON '), contains('放弃'));
    expect(await importer.lookupBuiltinMeaning('zz-no-entry-zz'), isNull);
    expect(await books.wordbooks(), isEmpty);
    expect(await words.list(), isEmpty);
  });

  test('字典导入预览只匹配已有词条，补充释义和双语例句并去重', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final books = WordbookRepository(db);
    final importer = WordbookImporter(words, books, StudyRepository(db));
    final apple = await words.upsertByHeadword('apple');
    await words.addSense(Sense(
      id: 'manual-apple',
      wordId: apple.id,
      pos: 'n.',
      gloss: '苹果',
      source: 'manual',
    ));

    final rows = importer.previewCsv(
      '\uFEFFword,translation,example,example_zh\r\n'
      'APPLE,苹果,"She said, ""Try an apple.""\r\nThen she smiled.",她笑了。\r\n'
      'banana,香蕉,,\r\n'
      'apple,,,\r\n',
    );
    expect(rows, hasLength(3));
    final matched = await importer.previewDictionary(rows);
    expect(matched, hasLength(1));
    final first = await importer.importDictionary(matched);
    expect(first.sensesAdded, 0);
    expect(first.examplesAdded, 1);
    expect(first.errors, isEmpty);
    final example = (await words.examplesOf(apple.id)).single;
    expect(example.en, 'She said, "Try an apple."\r\nThen she smiled.');
    expect(example.zh, '她笑了。');
    expect(example.source, 'dictionary');

    final more = importer.previewJson(
      '[{"word":"apple","meaning":"苹果树","part_of_speech":"n.","example":null}]',
    );
    final second =
        await importer.importDictionary([...matched, ...more, rows[1]]);
    expect(second.sensesAdded, 1);
    expect(second.examplesAdded, 0);
    expect(second.skipped, 2);
    expect(second.errors, isEmpty);
    expect(await words.findByNormalized('banana'), isNull);
    expect(await books.wordbooks(), isEmpty);
    expect((await words.sensesOf(apple.id)).map((sense) => sense.source),
        unorderedEquals(['manual']));
    final repeat = await importer.importDictionary([...matched, ...more]);
    expect(repeat.sensesAdded + repeat.examplesAdded, 0);
  });

  test('打包词书完整导入，四六级共用词条且可重复导入', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final books = WordbookRepository(db);
    final importer = WordbookImporter(words, books, StudyRepository(db));

    final results = await Future.wait([
      importer.importBuiltin(BuiltinWordbook.cet4),
      importer.importBuiltin(BuiltinWordbook.cet6),
    ]);
    expect(results.first.added, 3815);
    expect(results.last.added + results.last.existed, 5371);
    expect(results.last.existed, greaterThan(0));
    expect(results.map((result) => result.errors), everyElement(isEmpty));

    final bySource = {
      for (final book in await books.wordbooks()) book.source: book
    };
    final cet4 =
        await books.wordsOfWordbook(bySource[BuiltinWordbook.cet4.source]!.id);
    final cet6 =
        await books.wordsOfWordbook(bySource[BuiltinWordbook.cet6.source]!.id);
    expect(cet4, hasLength(3815));
    expect(cet6, hasLength(5371));
    final abandon = cet4.singleWhere((word) => word.normalized == 'abandon');
    expect(cet6.any((word) => word.id == abandon.id), isTrue);
    expect((await words.sensesOf(abandon.id)).single.gloss, contains('放弃'));
    expect((await importer.importBuiltin(BuiltinWordbook.cet6)).skipped, 5371);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('四级示例导入复用已有单词，重复点击不产生副本', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final books = WordbookRepository(db);
    final importer = WordbookImporter(words, books, StudyRepository(db));
    final existing = await words.upsertByHeadword('ability');

    final imports = await Future.wait([
      importer.importBuiltin(BuiltinWordbook.cet4Sample),
      importer.importBuiltin(BuiltinWordbook.cet4Sample),
    ]);
    expect(imports.first.added, 39);
    expect(imports.first.existed, 1);
    expect(imports.first.failed, 0);
    expect(imports.last, same(imports.first));
    expect(
        (await importer.importBuiltin(BuiltinWordbook.cet4Sample)).skipped, 40);

    final book = (await books.wordbooks()).single;
    final members = await books.wordsOfWordbook(book.id);
    expect(members.length, 40);
    expect(members.singleWhere((word) => word.headword == 'ability').id,
        existing.id);
    expect((await words.sensesOf(existing.id)).single.gloss, '能力');

    final cet6 = await importer.importBuiltin(BuiltinWordbook.cet6Sample);
    expect(cet6.added, 40);
    expect(cet6.failed, 0);
    expect(
        (await importer.importBuiltin(BuiltinWordbook.cet6Sample)).skipped, 40);
    final allBooks = await books.wordbooks();
    expect(allBooks.map((book) => book.name),
        unorderedEquals(['四级示例词书', '六级示例词书']));
    final cet6Book = allBooks.singleWhere((book) => book.name == '六级示例词书');
    expect(await books.wordsOfWordbook(cet6Book.id), hasLength(40));
  });

  test('CSV 导入：去重、释义与例句', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final books = WordbookRepository(db);
    final importer =
        WordbookImporter(WordRepository(db), books, StudyRepository(db));
    final book = await books.createWordbook('导入测试');
    const csv = 'word,meaning,example,example_zh\n'
        'apple,苹果,An apple a day.,每天一个苹果。\n'
        'apple,苹果(重复),Another sentence.,\n'
        'banana,香蕉,,\n';
    final rows = importer.previewCsv(csv);
    final result = await importer.import(rows, wordbookId: book.id);
    expect(result.added, 2);
    expect(result.existed, 1);

    final words = WordRepository(db);
    final apple = await words.findByNormalized('apple');
    expect(apple, isNotNull);
    final examples = await words.examplesOf(apple!.id);
    expect(examples.length, 2);
    expect(examples.map((example) => example.zh), contains('每天一个苹果。'));
    expect(await db.query('wordbook_entry'), hasLength(2));
  });
}
