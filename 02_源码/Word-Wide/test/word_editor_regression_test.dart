import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/app.dart';
import 'package:english_vocab/src/core/control_theme.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/core/ai_credentials.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/ui/add_word_dialog.dart';
import 'package:english_vocab/src/ui/dialog_submit.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';
import 'test_db.dart';
import 'package:english_vocab/src/data/repositories/study_repository.dart';
import 'article_workflow_ui_test.dart' show settle;

void main() {
  test('editing is atomic, preserves imported definitions, IDs, notes, SRS and unchanged entries', () async {
    final db = await newTestDb(); addTearDown(db.close);
    final words = WordRepository(db), books = WordbookRepository(db);
    final word = await words.addPersonalWord('dynamic');
    await StudyRepository(db).cardOf(word.id);
    final studyBefore = await db.query('study_card');
    final book = await books.createWordbook('old');
    final unit = await books.createUnit(book.id, 'unit');
    await books.addEntry(book.id, word.id, unitId: unit.id);
    await words.addSense(Sense(id: 'manual', wordId: word.id, pos: 'adj.', gloss: '旧义'));
    await words.addSense(Sense(id: 'imported', wordId: word.id, pos: 'adj.', gloss: '词书原义', source: 'book:${book.id}'));
    await words.saveNote(word.id, 'keep this note');
    await words.addExample(Example(id: 'example', wordId: word.id, en: 'A dynamic world.', addedAt: 0));
    final entryBefore = await db.query('wordbook_entry');
    final tag = await books.ensureTag('new');
    final edited = Sense(id: 'manual', wordId: word.id, pos: 'adj.', gloss: '新义');
    await db.execute("CREATE TRIGGER fail_editor BEFORE INSERT ON word_tag BEGIN SELECT RAISE(ABORT,'test failure'); END");
    await expectLater(words.saveEditedWord(word.id, 'dynamics', [edited], imported: false,
        books: {book.id}, scenes: {tag.id}), throwsA(anything));
    expect((await words.findById(word.id))!.headword, 'dynamic');
    expect((await words.allSensesOf(word.id)).singleWhere((s) => s.id == 'manual').gloss, '旧义');
    expect(await db.query('wordbook_entry'), entryBefore);
    await db.execute('DROP TRIGGER fail_editor');
    final result = await words.saveEditedWord(word.id, 'dynamics', [edited], imported: false,
        books: {book.id}, scenes: {tag.id});
    expect(result.id, word.id);
    expect((await words.sensesOf(word.id)).single.gloss, '新义');
    expect((await words.allSensesOf(word.id)).singleWhere((s) => s.id == 'imported').gloss, '词书原义');
    expect(await db.query('wordbook_entry'), entryBefore);
    expect((await words.noteOf(word.id)).markdown, 'keep this note');
    expect((await words.examplesOf(word.id)).single.id, 'example');
    expect(await db.query('study_card'), studyBefore);
    await words.addPersonalWord('duplicate');
    await expectLater(words.saveEditedWord(word.id, 'duplicate', [], imported: false,
        books: {}, scenes: {}), throwsStateError);
    expect((await words.sensesOf(word.id)).single.gloss, '新义');
    expect((await words.wordCollections(word.id)).books, {book.id});
  });

  test('every standard command uses regular YaHei capsule controls without recoloring surfaces', () {
    final base = ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.purple));
    final theme = capsuleControlTheme(base);
    expect(theme.colorScheme, base.colorScheme);
    for (final style in [theme.textButtonTheme.style!, theme.outlinedButtonTheme.style!,
      theme.filledButtonTheme.style!, theme.elevatedButtonTheme.style!]) {
      expect(style.shape!.resolve({}), isA<StadiumBorder>());
      expect(style.textStyle!.resolve({})!.fontFamily, 'Microsoft YaHei');
      expect(style.textStyle!.resolve({})!.fontWeight, FontWeight.w400);
    }
    expect(theme.iconButtonTheme.style!.shape!.resolve({}), isA<CircleBorder>());
    expect(theme.iconButtonTheme.style!.side!.resolve({}), BorderSide.none);
  });

  late Directory data;
  late Wordbook book;
  late Tag scene;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    data = await Directory.systemTemp.createTemp('word-editor-regression-');
    await AppServices.init(dataDirectory: data.path, aiKeyStore: MemoryAiKeyStore());
    await AppServices.dailyBackupStatus;
    book = await AppServices.wordbooks.createWordbook('键盘词书');
    scene = await AppServices.wordbooks.ensureTag('键盘场景');
  });
  tearDownAll(() async { await AppServices.db.close(); await data.delete(recursive: true); });
  void desktop(WidgetTester t) {
    t.view.physicalSize = const Size(1500, 1100); t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize); addTearDown(t.view.resetDevicePixelRatio);
  }
  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(DialogSubmitScope(child: MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(onPressed: () => showDialog<Word>(context: context,
        builder: (_) => const AddWordDialog(requireMeaning: true)), child: const Text('打开')))))));
    await t.tap(find.text('打开')); await settle(t);
  }

  testWidgets('actual app Enter handler respects word POS meaning book scene flow and saves once', (t) async {
    desktop(t); await open(t);
    final headword = t.widget<TextField>(find.byKey(const ValueKey('add-headword')));
    headword.controller!.value = const TextEditingValue(text: '拼',
        selection: TextSelection.collapsed(offset: 1), composing: TextRange(start: 0, end: 1));
    await t.sendKeyEvent(LogicalKeyboardKey.enter); await t.pump();
    expect(headword.focusNode!.hasFocus, isTrue);
    await t.enterText(find.byKey(const ValueKey('add-headword')), 'keyboard-flow');
    await t.sendKeyEvent(LogicalKeyboardKey.enter); await settle(t);
    expect(find.byType(AddWordDialog), findsOneWidget);
    expect(find.text('请输入释义，或选择一个词书释义来源'), findsNothing);
    final fields = find.byType(TextField);
    expect(t.widget<TextField>(fields.at(1)).focusNode!.hasFocus, isTrue);
    await t.enterText(fields.at(1), 'n.'); await t.sendKeyEvent(LogicalKeyboardKey.enter); await settle(t);
    expect(t.widget<TextField>(fields.at(2)).focusNode!.hasFocus, isTrue);
    await t.enterText(fields.at(2), '完整键盘流程');
    await t.sendKeyEvent(LogicalKeyboardKey.enter); await settle(t);
    expect(find.text('完成，选择场景'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.enter); await settle(t);
    expect(find.text('完成并保存'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.numpadEnter); await settle(t);
    expect(find.byType(AddWordDialog), findsNothing);
    final word = (await t.runAsync(() => AppServices.words.findByNormalized('keyboard-flow')))!;
    final selected = (await t.runAsync(() => AppServices.words.wordCollections(word.id)))!;
    expect(selected.books, {book.id}); expect(selected.scenes, {scene.id});
    expect((await t.runAsync(() => AppServices.words.sensesOf(word.id)))!.single.gloss, '完整键盘流程');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox()); await settle(t);
  });

  testWidgets('one mouse click opens menu, Escape closes without reopening and Tab stays usable', (t) async {
    desktop(t); await open(t);
    final selector = find.byKey(const ValueKey('select-词书'));
    for (var i = 0; i < 3; i++) {
      await t.tap(selector); await settle(t);
      expect(find.text('完成，选择场景'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape); await settle(t);
      expect(find.text('完成，选择场景'), findsNothing);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.tab); await settle(t);
    expect(find.text('完成，选择场景'), findsNothing);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox()); await settle(t);
  });

  testWidgets('detail edit reuses add form with all meanings and saves by stable word id', (t) async {
    desktop(t);
    final word = (await t.runAsync(() => AppServices.words.addPersonalWord('editable')))!;
    await t.runAsync(() => AppServices.words.addSense(Sense(id: 'edit-ui-sense', wordId: word.id,
        pos: 'adj.', gloss: '旧释义')));
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    await t.pumpWidget(MaterialApp(home: WordDetailScreen(word: word))); await settle(t);
    await t.tap(find.widgetWithText(OutlinedButton, '编辑')); await settle(t);
    expect(find.byType(AddWordDialog), findsOneWidget); expect(find.text('编辑单词'), findsOneWidget);
    final fields = find.byType(TextField);
    final dialogFields = find.descendant(of: find.byType(AddWordDialog), matching: fields);
    expect(t.widget<TextField>(dialogFields.at(2)).controller!.text, '旧释义');
    await t.enterText(dialogFields.at(0), 'edited-word');
    await t.enterText(dialogFields.at(2), '新的个人释义');
    await t.tap(find.widgetWithText(FilledButton, '保存')); await settle(t);
    expect(find.byType(AddWordDialog), findsNothing);
    expect((await t.runAsync(() => AppServices.words.findById(word.id)))!.headword, 'edited-word');
    final saved = (await t.runAsync(() => AppServices.words.sensesOf(word.id)))!;
    expect(saved.single.id, 'edit-ui-sense'); expect(saved.single.gloss, '新的个人释义');
    expect(find.text('添加释义'), findsNothing);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox()); await settle(t);
  });

  testWidgets('switching from a book source to manual retains previous personal meanings', (t) async {
    desktop(t);
    final word = (await t.runAsync(() => AppServices.words.addPersonalWord('two-sources')))!;
    await t.runAsync(() async {
      await AppServices.words.addSense(Sense(id: 'personal-draft', wordId: word.id,
          pos: 'n.', gloss: '我的原释义'));
      await AppServices.words.addSense(Sense(id: 'book-draft', wordId: word.id,
          pos: 'n.', gloss: '词书原释义', source: 'book:${book.id}'));
      await AppServices.words.selectMeaningSource(word.id, 'book:${book.id}');
    });
    await t.pumpWidget(MaterialApp(home: WordDetailScreen(word: word))); await settle(t);
    await t.tap(find.widgetWithText(OutlinedButton, '编辑')); await settle(t);
    expect(find.textContaining('词书原释义'), findsWidgets);
    await t.tap(find.text('手动输入释义')); await settle(t);
    final input = find.descendant(of: find.byType(AddWordDialog), matching: find.byType(TextField));
    expect(t.widget<TextField>(input.at(2)).controller!.text, '我的原释义');
    await t.tap(find.widgetWithText(FilledButton, '保存')); await settle(t);
    final all = (await t.runAsync(() => AppServices.words.allSensesOf(word.id)))!;
    expect(all.singleWhere((s) => s.id == 'personal-draft').gloss, '我的原释义');
    expect(all.singleWhere((s) => s.id == 'book-draft').gloss, '词书原释义');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox()); await settle(t);
  });

  testWidgets('actual app button typography stays YaHei regular when global content font changes', (t) async {
    desktop(t);
    await t.runAsync(() => AppServices.interfacePrefs.set('global_family', 'Georgia'));
    await t.pumpWidget(const VocabApp()); await settle(t);
    final theme = Theme.of(t.element(find.text('添加单词').first));
    final style = theme.textButtonTheme.style!;
    expect(style.textStyle!.resolve({})!.fontFamily, 'Microsoft YaHei');
    expect(style.textStyle!.resolve({})!.fontWeight, FontWeight.w400);
    expect(style.shape!.resolve({}), isA<StadiumBorder>());
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox()); await settle(t);
    await t.runAsync(() => AppServices.interfacePrefs.set('global_family', 'Microsoft YaHei'));
  });
}
