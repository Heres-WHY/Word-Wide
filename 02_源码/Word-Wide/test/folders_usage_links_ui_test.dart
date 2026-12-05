import 'package:flutter/services.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/usage_markdown_view.dart';
import 'package:english_vocab/src/ui/usage_linked_text.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/ui/wordbooks_screen.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';
import 'article_workflow_ui_test.dart' show settle;

void main() {
  late Directory dir;
  late Word phrase, owner;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('folders-links-ui-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
    phrase = await AppServices.words.addPersonalWord('take off');
    owner = await AppServices.words.addPersonalWord('launch');
    await AppServices.words.saveNote(owner.id, '- take off into the sky');
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  Future<void> tap(WidgetTester t, Finder f) async {
    if (f.evaluate().isEmpty)
      await t.scrollUntilVisible(f, 260,
          scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(t.element(f), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(f);
    await settle(t);
  }

  void size(WidgetTester t) {
    t.view.physicalSize = const Size(1500, 1050);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  testWidgets('books and scenes move into real folders, rename and move back',
      (t) async {
    size(t);
    final b = (await t
            .runAsync(() => AppServices.wordbooks.createWordbook('UI Book')))!,
        scene = (await t
            .runAsync(() => AppServices.wordbooks.ensureTag('UI Scene')))!;
    await t.pumpWidget(const MaterialApp(home: WordbooksScreen()));
    await settle(t);
    await tap(t, find.byKey(const ValueKey('new-folder-book')));
    await t.enterText(find.byType(TextField), 'Learning');
    await tap(t, find.text('保存'));
    await tap(t, find.byTooltip('UI Book · 操作'));
    await tap(t, find.text('移入文件夹'));
    await tap(
        t,
        find.descendant(
            of: find.byType(SimpleDialog), matching: find.text('Learning')));
    expect(
        (await t.runAsync(
            () => AppServices.catalogFolders.assignments('book')))![b.id],
        isNotNull);
    expect(find.text('UI Book'), findsOneWidget);
    await tap(
        t,
        find.descendant(
            of: find.byKey(const ValueKey('catalog-sidebar-book')),
            matching: find.text('Learning')));
    expect(find.text('UI Book'), findsOneWidget);
    await tap(t, find.byTooltip('UI Book · 操作'));
    await tap(t, find.text('移入文件夹'));
    await tap(t, find.text('外层（不放入文件夹）'));
    await tap(t, find.byKey(const ValueKey('catalog-all-book')));
    expect(find.text('UI Book'), findsOneWidget);
    await tap(t, find.byTooltip('管理文件夹 Learning'));
    await tap(t, find.text('重命名'));
    await t.enterText(find.byType(TextField), 'Renamed');
    await tap(t, find.text('保存'));
    expect(
        (await t.runAsync(() => AppServices.catalogFolders.list('book')))!
            .single['name'],
        'Renamed');
    await tap(t, find.byKey(const ValueKey('new-folder-scene')));
    await t.enterText(find.byType(TextField), 'Topics');
    await tap(t, find.text('保存'));
    await tap(t, find.byTooltip('UI Scene · 操作'));
    await tap(t, find.text('移入文件夹'));
    await tap(
        t,
        find.descendant(
            of: find.byType(SimpleDialog), matching: find.text('Topics')));
    expect(
        (await t.runAsync(
            () => AppServices.catalogFolders.assignments('scene')))![scene.id],
        isNotNull);
    await tap(
        t,
        find.descendant(
            of: find.byKey(const ValueKey('catalog-sidebar-scene')),
            matching: find.text('Topics')));
    expect(find.text('UI Scene'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets(
      'a phrase links to selected usage and both directions navigate to the actual word and range',
      (t) async {
    size(t);
    await t.pumpWidget(MaterialApp(home: WordDetailScreen(word: phrase)));
    await settle(t);
    await tap(t, find.byKey(const ValueKey('word-usage-links')));
    await tap(t, find.byKey(const ValueKey('link-to-other-usage')));
    await tap(t, find.widgetWithText(ListTile, 'launch'));
    final target = find.byKey(const ValueKey('usage-target-range'));
    t.widget<TextField>(target).controller!.selection =
        const TextSelection(baseOffset: 2, extentOffset: 10);
    await t.pump();
    await tap(t, find.text('链接选中用法'));
    final refs = (await t
        .runAsync(() => AppServices.usageWordLinks.incoming(phrase.id)))!;
    expect(refs, hasLength(1));
    await tap(
        t, find.byKey(ValueKey('usage-incoming-${refs.single['usage_id']}')));
    expect(t.widget<WordDetailScreen>(find.byType(WordDetailScreen)).word.id,
        owner.id);
    final editor = find.byKey(const ValueKey('word-note-editor'));
    expect(t.widget<TextField>(editor).controller!.selection,
        const TextSelection(baseOffset: 2, extentOffset: 10));
    await tap(t, find.widgetWithText(TextButton, 'take off'));
    expect(t.widget<WordDetailScreen>(find.byType(WordDetailScreen)).word.id,
        phrase.id);
    await tap(t, find.byKey(const ValueKey('word-usage-links')));
    await tap(t, find.byTooltip('取消用法链接'));
    expect(
        await t.runAsync(() => AppServices.usageWordLinks.incoming(phrase.id)),
        isEmpty);
    expect(
        (await t.runAsync(() => AppServices.words.noteOf(owner.id)))!.markdown,
        '- take off into the sky');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets(
      'selecting a usage in its library creates the same bidirectional link without replacing text',
      (t) async {
    size(t);
    await t.pumpWidget(MaterialApp(home: WordDetailScreen(word: owner)));
    await settle(t);
    final editor = find.byKey(const ValueKey('word-note-editor'));
    await t.ensureVisible(editor);
    await t.tap(editor);
    t.widget<TextField>(editor).controller!.selection =
        const TextSelection(baseOffset: 2, extentOffset: 10);
    await t.pump();
    await tap(t, find.widgetWithText(TextButton, '链接用法').first);
    await tap(t, find.widgetWithText(ListTile, 'take off'));
    final rows = (await t
        .runAsync(() => AppServices.usageWordLinks.incoming(phrase.id)))!;
    expect(rows, hasLength(1));
    expect(
        (await t.runAsync(() => AppServices.words.noteOf(owner.id)))!.markdown,
        '- take off into the sky');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets('linked usage text opens its word by a normal click without Ctrl',
      (t) async {
    size(t);
    final links = (await t
        .runAsync(() => AppServices.usageWordLinks.incoming(phrase.id)))!;
    expect(links, hasLength(1));
    await t.pumpWidget(MaterialApp(home: WordDetailScreen(word: owner)));
    await settle(t);
    await tap(t, find.text('链接模式'));
    final linked = find.descendant(
        of: find.byType(UsageLinkedText).first,
        matching: find.byType(UsageMarkdown));
    final markdown = t.widget<UsageMarkdown>(linked);
    expect(markdown.data, contains('wordwide-usage:'));
    markdown.onTapLink!(
        'take off', 'wordwide-usage:${links.single['usage_id']}', '');
    await settle(t);
    expect(t.widget<WordDetailScreen>(find.byType(WordDetailScreen)).word.id,
        phrase.id);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets('word links and article sources coexist on the same usage',
      (t) async {
    size(t);
    final rows = (await t
        .runAsync(() => AppServices.usageWordLinks.incoming(phrase.id)))!;
    final usage = rows.single['usage_id'] as String;
    final article = (await t.runAsync(() => AppServices.articles
        .create('Usage origin', 'A launch into the sky.')))!;
    await t.runAsync(
        () => AppServices.articleLinks.addSource(usage, article.id, owner.id));
    String? openedWord;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: UsageLinkedText(
                text: '- take off into the sky',
                scope: 'word',
                owner: owner.id,
                word: owner,
                editLinks: false,
                beforeOpen: () async => true,
                onWordLink: (id) async {
                  openedWord = id;
                }))));
    await settle(t);
    var markdown = t.widget<UsageMarkdown>(find.byType(UsageMarkdown));
    markdown.onTapLink!('take off', 'wordwide-usage:$usage', '');
    await settle(t);
    expect(openedWord, phrase.id);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    markdown = t.widget<UsageMarkdown>(find.byType(UsageMarkdown));
    markdown.onTapLink!('take off', 'wordwide-usage:$usage', '');
    await settle(t);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(find.byType(ArticlesScreen), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
}
