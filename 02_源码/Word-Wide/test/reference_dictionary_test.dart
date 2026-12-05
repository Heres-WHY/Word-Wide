import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/core/definition_parts.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/ui/wordbooks_screen.dart';
import 'package:english_vocab/src/ui/add_word_dialog.dart';

import 'test_db.dart';
import 'articles_ui_test.dart' show settle;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('POS formatting removes repeated metadata and inline prefixes without altering source', () {
    for (final raw in ['n.n. 天空', 'n. n. 天空', 'n.天空']) {
      expect(definitionTextLines('n.n.', raw), 'n. 天空');
    }
    expect(definitionTextLines('a.a.', '热核的'), 'adj. 热核的');
    expect(
      definitionTextLines('', 'n. 伸展\na. 可伸缩的\nvt. 伸展'),
      'n. 伸展\nadj. 可伸缩的\nv. 伸展',
    );
    expect(definitionTextLines('', '未提供词性', markUnknown: true), '— 未提供词性');
    final sense = Sense(id: 's', wordId: 'w', pos: 'n.n.', gloss: 'n.n. 天空');
    expect(definitionLines(sense), 'n. 天空');
    expect(sense.gloss, 'n.n. 天空');
  });
  test('full resource dictionary covers advanced words, supports priority and paging without filling SQLite', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final meaning = (await words.readingMeaning('thermonuclear'))!;
    expect(meaning.source, contains('ECDICT 完整'));
    expect(meaning.gloss, startsWith('adj. '));
    expect((await words.readingMeaning('stargaze'))!.gloss, isNotEmpty);
    final all = await words.dictionaryPage('');
    expect(all.total, 399980);
    expect(all.entries.length, 50);
    final second = await words.dictionaryPage('', offset: 50);
    expect(second.entries.first.word.compareTo(all.entries.last.word), greaterThan(0));
    final page = await words.dictionaryPage('thermonucl');
    expect(page.entries.any((e) => e.word == 'thermonuclear'), true);
    expect(page.entries.every((e) => e.word.startsWith('thermonucl')), true);
    expect(await words.list(), isEmpty);
    expect(await db.query('study_card'), isEmpty);
    await db.insert('wordbook', {'id': 'a', 'name': 'My book'});
    final word = await words.upsertByHeadword(
      'thermonuclear',
      source: 'wordbook',
    );
    await words.addSense(
      Sense(
        id: 'book',
        wordId: word.id,
        pos: 'adj.',
        gloss: '我的词书释义',
        source: 'book:a',
      ),
    );
    expect((await words.readingMeaning('thermonuclear'))!.source, '词书：My book');
    await words.setReadingMeaningBooks([
      WordRepository.referenceDictionaryId,
      'a',
    ]);
    expect(
      (await words.readingMeaning('thermonuclear'))!.source,
      contains('ECDICT 完整'),
    );
  });
  testWidgets(
    'reference book searches and adds a confirmed entry with prefilled dictionary meanings',
    (t) async {
      final data = (await t.runAsync(
        () => Directory.systemTemp.createTemp('reference-dictionary-'),
      ))!;
      await t.runAsync(() async {
        await AppServices.init(dataDirectory: data.path);
        await AppServices.dailyBackupStatus;
        await WordRepository.dictionaryEntries();
      });
      t.view.physicalSize = const Size(1200, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        const MaterialApp(
          home: WordbookDetailScreen(
            wordbook: WordRepository.referenceDictionary,
          ),
        ),
      );
      await settle(t);
      await t.enterText(
        find.byKey(const ValueKey('reference-dictionary-search')),
        'thermonuclear',
      );
      await settle(t);
      expect(find.text('thermonuclear'), findsWidgets);
      expect(await t.runAsync(() => AppServices.words.list()), isEmpty);
      await t.tap(find.text('添加到词库').first);
      await settle(t);
      expect(find.byType(AddWordDialog), findsOneWidget);
      expect(find.textContaining('热核'), findsWidgets);
      await t.tap(find.text('保存'));
      await settle(t);
      final word = await t.runAsync(
        () => AppServices.words.findByNormalized('thermonuclear'),
      );
      expect(word, isNotNull);
      final senses = await t.runAsync(
        () => AppServices.words.sensesOf(word!.id),
      );
      expect(senses, isNotEmpty);
      expect(senses!.first.source, 'dictionary');
      await t.pumpWidget(const SizedBox());
      await settle(t);
      await t.runAsync(() async {
        await AppServices.db.close();
        await data.delete(recursive: true);
      });
    },
  );
}
