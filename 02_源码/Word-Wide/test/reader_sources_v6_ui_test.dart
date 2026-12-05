import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/ui/article_reading_text.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:english_vocab/src/ui/usage_editing_controller.dart';
import 'package:english_vocab/src/ui/vocabulary_screen.dart';
import 'package:english_vocab/src/ui/word_table.dart';
import 'package:english_vocab/src/ui/part_of_speech.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/add_word_dialog.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';
import 'package:english_vocab/src/ui/usage_linked_text.dart';

Future<void> settle(WidgetTester t) async {
  await t.runAsync(WordRepository.dictionaryEntries);
  for (var i = 0; i < 8; i++) {
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.pumpAndSettle();
}

void main() {
  late Directory dir;
  late Word word;
  late String article;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('reader-v6-ui-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
    word = await AppServices.words.addPersonalWord('vocabulary');
    await AppServices.words
        .addSense(Sense(id: newId(), wordId: word.id, pos: 'n.', gloss: '词汇'));
    article = (await AppServices.articles
            .create('Sources', 'A rich vocabulary helps.'))
        .id;
    await AppServices.articleLinks.link(article, word.id,
        start: 7, end: 17, text: 'vocabulary', revision: 1);
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  setUp(() {
    AppServices.interfacePrefs
        .set('article_list_collapsed', false, persist: false);
    AppServices.interfacePrefs
        .set('article_vocab_collapsed', false, persist: false);
  });
  testWidgets('dark article surfaces and empty toolbar stay inside panels',
      (t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
        MaterialApp(theme: ThemeData.dark(), home: const ArticlesScreen()));
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.text('新建文章'), findsOneWidget);
    final button = t.getRect(find.text('新建文章'));
    expect(button.top, greaterThan(10));
    final scaffold = t.widget<Scaffold>(find.byType(Scaffold).last);
    // Reader paper colors may differ from the surrounding workspace theme.
    expect(scaffold.backgroundColor!.computeLuminance(), lessThan(.08));
    expect(
        find.byWidgetPredicate((w) => w is Material && w.color == Colors.white),
        findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
  });
  testWidgets(
      'vocabulary header manages all links and typed usage writes into the original note',
      (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
        MaterialApp(home: ArticlesScreen(initialArticleId: article)));
    await settle(t);
    await t.tap(find.text('vocabulary').last);
    await settle(t);
    expect(find.text('详情'), findsOneWidget);
    expect(find.text('管理链接'), findsOneWidget);
    await t.tap(find.text('添加用法').first);
    await settle(t);
    await t.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        'A new usage from article.');
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    final input = t.widget<TextField>(find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(TextField)));
    expect(
        input.controller?.text ??
            t
                .widget<EditableText>(find.descendant(
                    of: find.byType(AlertDialog),
                    matching: find.byType(EditableText)))
                .controller
                .text,
        endsWith('\n'));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    expect(find.byType(AlertDialog), findsNothing);
    expect(
        (await t.runAsync(() => AppServices.words.noteOf(word.id)))!.markdown,
        contains('- A new usage from article.'));
    expect(
        await t.runAsync(
            () => AppServices.articleLinks.articleUsages(article, word.id)),
        hasLength(1));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
  });
  testWidgets(
      'new article word requires meaning and book-only entry is not silently promoted',
      (t) async {
    final bookOnly = await t.runAsync(() =>
        AppServices.words.upsertByHeadword('bookonly', source: 'dictionary'));
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => TextButton(
                onPressed: () => showDialog<Word>(
                    context: c,
                    builder: (_) => const AddWordDialog(
                        initialHeadword: 'bookonly', requireMeaning: true)),
                child: const Text('打开')))));
    await t.tap(find.text('打开'));
    await settle(t);
    await t.tap(find.widgetWithText(FilledButton, '保存'));
    await settle(t);
    expect(find.text('请输入释义，或选择一个词书释义来源'), findsOneWidget);
    expect(await t.runAsync(() => AppServices.words.isPersonal(bookOnly!.id)),
        isFalse);
    // The field label is shared with the standard AddWordDialog.
    final fields = find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(TextField));
    await t.enterText(fields.at(2), '我的释义');
    await t.tap(find.widgetWithText(FilledButton, '保存'));
    await settle(t);
    expect(await t.runAsync(() => AppServices.words.isPersonal(bookOnly!.id)),
        isTrue);
    expect(
        (await t.runAsync(() => AppServices.words.sensesOf(bookOnly!.id)))!
            .single
            .gloss,
        '我的释义');
    expect(find.byType(AlertDialog), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
  });
  testWidgets('pure link edit modes preserve the same persisted notes',
      (t) async {
    t.view.physicalSize = const Size(1500, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final before =
        (await t.runAsync(() => AppServices.words.noteOf(word.id)))!.markdown;
    await t.pumpWidget(MaterialApp(home: WordDetailScreen(word: word)));
    await settle(t);
    await t.ensureVisible(find.text('纯净模式'));
    await t.tap(find.text('纯净模式'));
    await settle(t);
    expect(find.byKey(const ValueKey('word-note-editor')), findsNothing);
    expect(find.byType(UsageLinkedText), findsNothing);
    await t.tap(find.text('链接模式'));
    await settle(t);
    expect(find.byType(UsageLinkedText), findsOneWidget);
    await t.tap(find.text('编辑模式'));
    await settle(t);
    expect(find.byKey(const ValueKey('word-note-editor')), findsOneWidget);
    final editor =
        t.widget<TextField>(find.byKey(const ValueKey('word-note-editor')));
    final controller = editor.controller! as UsageEditingController;
    expect(controller.markers, isNotEmpty);
    controller.selection = TextSelection.collapsed(
        offset: controller.markers.first['start_pos'] as int);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    editor.onTap!();
    await settle(t);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(find.text('用法来源'), findsOneWidget);
    await t.tap(find.text('关闭'));
    await settle(t);
    expect(
        (await t.runAsync(() => AppServices.words.noteOf(word.id)))!.markdown,
        before);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
  });
  testWidgets('linked notes render Markdown headings, emphasis and lists',
      (t) async {
    const text = '### Heading\n\n- **Bold usage**\n\nNormal text';
    final markdownWord = await t
        .runAsync(() => AppServices.words.addPersonalWord('markdownlinked'));
    await t.runAsync(() => AppServices.words.saveNote(markdownWord!.id, text));
    final usage = await t.runAsync(() => AppServices.articleLinks
        .registerUsage(markdownWord!.id, 'word', 0, 11, text));
    await t.runAsync(() =>
        AppServices.articleLinks.addSource(usage!, article, markdownWord!.id));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: UsageLinkedText(
                text: text,
                scope: 'word',
                owner: markdownWord!.id,
                word: markdownWord!,
                editLinks: false,
                beforeOpen: () async => true))));
    await settle(t);
    expect(find.text('Heading'), findsOneWidget);
    expect(find.textContaining('###'), findsNothing);
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('Bold usage'), findsOneWidget);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.tap(find.text('Heading'));
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(t);
    expect(find.byType(ArticlesScreen), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
  });
  testWidgets('re-entry restores article and vocabulary scroll positions',
      (t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final long = await t.runAsync(() => AppServices.articles.create(
        'Resume article',
        List.filled(
                100, 'A vocabulary paragraph with enough text for scrolling.')
            .join('\n\n')));
    await t.pumpWidget(
        MaterialApp(home: ArticlesScreen(initialArticleId: long!.id)));
    await settle(t);
    t
        .widget<CustomScrollView>(find.byType(CustomScrollView).first)
        .controller!
        .jumpTo(500);
    await settle(t);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
    await t.pumpWidget(const MaterialApp(home: ArticlesScreen()));
    await settle(t);
    expect(find.text('Resume article'), findsWidgets);
    expect(
        t
            .widget<CustomScrollView>(find.byType(CustomScrollView).first)
            .controller!
            .offset,
        closeTo(500, 5));
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
    await t.runAsync(() async {
      for (var i = 0; i < 70; i++) {
        await AppServices.words
            .addPersonalWord('resume${i.toString().padLeft(3, '0')}');
      }
    });
    await t.pumpWidget(const MaterialApp(home: VocabularyScreen()));
    await settle(t);
    t
        .widget<CustomScrollView>(find.byType(CustomScrollView).first)
        .controller!
        .jumpTo(650);
    await settle(t);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
    await t.pumpWidget(const MaterialApp(home: VocabularyScreen()));
    await settle(t);
    expect(
        t
            .widget<CustomScrollView>(find.byType(CustomScrollView).first)
            .controller!
            .offset,
        closeTo(650, 5));
    await t.tap(find.byType(WordTableRow).hitTestable().first);
    await settle(t);
    expect(find.byType(WordDetailScreen), findsOneWidget);
    t.state<NavigatorState>(find.byType(Navigator).first).maybePop();
    await settle(t);
    expect(
        t
            .widget<CustomScrollView>(find.byType(CustomScrollView).first)
            .controller!
            .offset,
        closeTo(650, 5));

    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
  });
  testWidgets('part-of-speech spans have Georgia Italic and spaced ampersands',
      (t) async {
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(colorSchemeSeed: Colors.green),
        home: const Scaffold(body: DefinitionText('v.&n. 伸展；张开\nadj. 可伸缩的'))));
    final text = t.widget<Text>(find.byType(Text).first);
    expect(text.textSpan!.toPlainText(), contains('v. & n.'));
    final styled = (text.textSpan! as TextSpan)
        .children!
        .whereType<TextSpan>()
        .where((s) => s.style?.fontFamily == 'Georgia')
        .toList();
    expect(styled, hasLength(2));
    for (final span in styled) {
      expect(span.style!.fontStyle, FontStyle.italic);
      expect(span.style!.fontWeight, FontWeight.normal);
      expect(span.style!.fontSize, 14.5);
    }
  });
  testWidgets(
      'merged add-link entry reuses personal words and permits choosing another word',
      (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
        MaterialApp(home: ArticlesScreen(initialArticleId: article)));
    await settle(t);
    var reading =
        t.widget<ArticleReadingText>(find.byType(ArticleReadingText).first);
    reading.onAction(
        'new', const TextSelection(baseOffset: 7, extentOffset: 17));
    await settle(t);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('关联词条'), findsNothing);
    expect(find.text('添加／关联单词'), findsWidgets);
    reading =
        t.widget<ArticleReadingText>(find.byType(ArticleReadingText).first);
    reading.onAction(
        'new', const TextSelection(baseOffset: 2, extentOffset: 6));
    await settle(t);
    expect(find.text('选择已有词条'), findsOneWidget);
    await t.tap(find.text('选择已有词条'));
    await settle(t);
    await t.enterText(
        find
            .descendant(
                of: find.byType(AlertDialog).last,
                matching: find.byType(TextField))
            .first,
        'vocabulary');
    await settle(t);
    await t.tap(find
        .descendant(
            of: find.byType(AlertDialog).last,
            matching: find.widgetWithText(ListTile, 'vocabulary'))
        .first);
    await settle(t);
    expect(find.byType(AlertDialog), findsNothing);
    final anchors =
        await t.runAsync(() => AppServices.articleLinks.anchors(article));
    expect(anchors!.any((a) => a['text'] == 'rich' && a['word_id'] == word.id),
        isTrue);
    expect(
        await t.runAsync(() => AppServices.db
            .query('word', where: 'normalized=?', whereArgs: ['vocabulary'])),
        hasLength(1));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
  });
}
