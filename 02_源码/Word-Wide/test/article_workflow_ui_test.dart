import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/app.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/core/navigation_order.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/article_reading_text.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';
import 'package:english_vocab/src/ui/navigation_editor.dart';
import 'package:english_vocab/src/ui/article_focus.dart';

Future<void> settle(WidgetTester t) async {
  await t.runAsync(WordRepository.dictionaryEntries);
  for (var i = 0; i < 7; i++) {
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.pumpAndSettle();
}

void main() {
  late Directory dir;
  late Word word;
  late String articleId;
  late Wordbook book;
  late Tag scene;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('article-next-ui-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
    word = await AppServices.words.addPersonalWord('vocabulary');
    book = await AppServices.wordbooks.createWordbook('Reader book');
    scene = await AppServices.wordbooks.ensureTag('Reader scene');
    articleId = (await AppServices.articles.create(
            'Read carefully', 'A rich vocabulary helps.\n\nBuild vocabulary.'))
        .id;
    await AppServices.db
        .insert('user_settings', {'key': 'home_setup_seen', 'value': '1'});
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  setUp(() {});
  testWidgets(
      'article selection links existing words, appends usage, syncs categories and keeps focus clean',
      (t) async {
    t.view.physicalSize = const Size(1600, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
        MaterialApp(home: ArticlesScreen(initialArticleId: articleId)));
    await settle(t);
    final reading =
        t.widget<ArticleReadingText>(find.byType(ArticleReadingText).first);
    reading.onAction(
        'link', const TextSelection(baseOffset: 7, extentOffset: 17));
    await settle(t);
    await t.tap(find
        .descendant(
            of: find.byType(AlertDialog), matching: find.text('vocabulary'))
        .last);
    await settle(t);
    expect(
        (await t.runAsync(() => AppServices.articleLinks.anchors(articleId)))!,
        hasLength(1));
    await t.tap(find.text('所属词书与场景'));
    await settle(t);
    await t.tap(find.text('Reader book'));
    await t.tap(find.text('Reader scene'));
    await t.tap(find.text('保存'));
    await settle(t);
    expect(
        (await t
            .runAsync(() => AppServices.wordbooks.wordsOfWordbook(book.id)))!,
        hasLength(1));
    expect(
        (await t.runAsync(() => AppServices.wordbooks.tagsOf(word.id)))!
            .map((tag) => tag.id),
        contains(scene.id));
    t
        .widget<ArticleReadingText>(find.byType(ArticleReadingText).first)
        .onAction('word', const TextSelection(baseOffset: 0, extentOffset: 24));
    await settle(t);
    await t.tap(find
        .descendant(
            of: find.byType(AlertDialog), matching: find.text('vocabulary'))
        .last);
    await settle(t);
    expect(
        (await t.runAsync(() => AppServices.words.noteOf(word.id)))!.markdown,
        startsWith('- A rich vocabulary helps.'));
    await t.tap(find.byTooltip('专注模式'));
    await settle(t);
    expect(articleFocus.value, isTrue);
    expect(t.widget<ArticleReadingText>(find.byType(ArticleReadingText).first).plain,
        isTrue);
    expect(find.text('文章词汇 · 1'), findsNothing);
    expect(
        t
            .widget<SelectableText>(find.byType(SelectableText).first)
            .textSpan!
            .toPlainText(),
        contains('Build vocabulary.'));
    await t.tap(find.text('退出专注模式（Esc）'));
    await settle(t);
    expect(find.byType(ArticleReadingText).first, findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'word note selection adds a source and source opens the correct article',
      (t) async {
    t.view.physicalSize = const Size(1500, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.runAsync(() async {
      await AppServices.words.saveNote(word.id, '- Distinct usage');
      await AppServices.articles
          .create('Provenance source', 'vocabulary appears once.');
    });
    await t.pumpWidget(MaterialApp(home: WordDetailScreen(word: word)));
    await settle(t);
    final field = find.byKey(const ValueKey('word-note-editor'));
    await t.ensureVisible(field);
    final controller = t.widget<TextField>(field).controller!;
    controller.selection =
        TextSelection(baseOffset: 2, extentOffset: controller.text.length);
    final add = find.text('添加到文章').first;
    await t.ensureVisible(add);
    await t.tap(add);
    await settle(t);
    expect(find.text('Provenance source'), findsOneWidget);
    await t.tap(find.text('Provenance source'));
    await t.pumpAndSettle();
    await t.tap(find.text('保存关联'));
    await settle(t);
    expect(find.text('来源：Provenance source'), findsOneWidget);
    await t.ensureVisible(find.text('来源：Provenance source'));
    await settle(t);
    await t.ensureVisible(find.text('来源：Provenance source'));
    await t.pumpAndSettle();
    await t.tap(find.text('来源：Provenance source'));
    await settle(t);
    expect(find.byType(ArticlesScreen), findsOneWidget);
    expect(find.text('Provenance source'), findsWidgets);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'navigation drag order persists and reset restores default, including narrow dialog',
      (t) async {
    t.view.physicalSize = const Size(1500, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const VocabApp());
    await settle(t);
    await t.tap(find.byTooltip('自定义导航顺序'));
    await settle(t);
    final list =
        t.widget<ReorderableListView>(find.byType(ReorderableListView).first);
    list.onReorder!(0, 2);
    await t.pumpAndSettle();
    await t.tap(find.text('保存'));
    await settle(t);
    final prefs = NavigationOrder(AppServices.db);
    await t.runAsync(prefs.load);
    expect(
        prefs.sorted(workspaceSections.take(8).toList(), (s) => s.$1).first.$1,
        '/vocabulary');
    await t.tap(find.byTooltip('自定义导航顺序'));
    await settle(t);
    await t.tap(find.text('恢复默认'));
    await t.tap(find.text('保存'));
    await settle(t);
    expect(
        AppServices.navigationOrder
            .sorted(workspaceSections.take(8).toList(), (s) => s.$1)
            .first
            .$1,
        '/');
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => Scaffold(
                body: TextButton(
                    onPressed: () => editNavigationOrder(c),
                    child: const Text('Order'))))));
    t.view.physicalSize = const Size(320, 700);
    await settle(t);
    await t.tap(find.text('Order'));
    await settle(t);
    expect(t.takeException(), isNull);
    await t.tap(find.text('取消'));
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
  });
}
