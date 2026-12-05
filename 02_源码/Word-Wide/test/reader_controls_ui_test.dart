import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/article_reading_text.dart';
import 'package:english_vocab/src/ui/interface_settings.dart';
import 'article_workflow_ui_test.dart' show settle;

Future<void> chord(WidgetTester t, LogicalKeyboardKey key,
    {bool shift = false}) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(key);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await settle(t);
}

void main() {
  late Directory dir;
  late String article, word;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('reader-controls-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
    word = (await AppServices.words.addPersonalWord('stargaze')).id;
    article = (await AppServices.articles
            .create('Stars', 'We stargaze at night.\n\nThe stars shine.'))
        .id;
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  testWidgets(
      'editor selection adds an existing word with CtrlD, formats persist without changing source, panels resize and collapse',
      (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
        MaterialApp(home: ArticlesScreen(initialArticleId: article)));
    await settle(t);
    await t.tap(find.text('编辑'));
    await settle(t);
    final body = find.byKey(const ValueKey('article-body-editor'));
    final controller = t.widget<TextField>(body).controller!;
    await t.tap(body);
    controller.selection = const TextSelection(baseOffset: 3, extentOffset: 11);
    await t.pump();
    await chord(t, LogicalKeyboardKey.keyD);
    expect(
        (await t.runAsync(() => AppServices.articleLinks.words(article)))!
            .map((r) => r['id']),
        [word]);
    controller.selection = const TextSelection(baseOffset: 3, extentOffset: 11);
    await t.pump();
    await chord(t, LogicalKeyboardKey.keyB);
    expect(
        (await t.runAsync(() => AppServices.articleFormatting.list(article)))!
            .single['kind'],
        'bold');
    expect(controller.text, 'We stargaze at night.\n\nThe stars shine.');
    final before =
        AppServices.interfacePrefs.number('article_list_width', 210, 160, 420);
    await t.drag(
        find.byKey(const ValueKey('resize-list')), const Offset(32, 0));
    await settle(t);
    expect(
        AppServices.interfacePrefs.number('article_list_width', 210, 160, 420),
        greaterThan(before));
    await t.drag(
        find.byKey(const ValueKey('resize-vocab')), const Offset(-400, 0));
    await settle(t);
    expect(
        AppServices.interfacePrefs
            .number('article_vocab_width', 280, 180, double.infinity),
        greaterThan(520));
    await t.tap(find.byTooltip('收起文章列表'));
    await settle(t);
    expect(find.byKey(const ValueKey('resize-list')), findsNothing);
    await t.tap(find.byTooltip('展开文章列表'));
    await settle(t);
    expect(find.byKey(const ValueKey('resize-list')), findsOneWidget);
    await t.tap(find.byTooltip('展开文章选项'));
    await settle(t);
    expect(
        find.byKey(const ValueKey('article-pinned-controls')), findsOneWidget);
    await t.tap(find.byTooltip('收起文章选项'));
    await settle(t);
    expect(find.text('保存文章'), findsOneWidget);
    expect(find.byKey(const ValueKey('article-pinned-controls')), findsNothing);
    FocusManager.instance.primaryFocus?.unfocus();
    await chord(t, LogicalKeyboardKey.keyE);
    expect(find.byType(ArticleReadingText).first, findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets(
      'inflected article text links to the base word ID and ambiguous forms ask first',
      (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final go = await t.runAsync(() => AppServices.words.addPersonalWord('go'));
    final see =
        await t.runAsync(() => AppServices.words.addPersonalWord('see'));
    final a = await t.runAsync(() =>
        AppServices.articles.create('Forms', 'We went home and saw stars.'));
    await t
        .pumpWidget(MaterialApp(home: ArticlesScreen(initialArticleId: a!.id)));
    await settle(t);
    t
        .widget<ArticleReadingText>(find.byType(ArticleReadingText).first)
        .onAction('new', const TextSelection(baseOffset: 3, extentOffset: 7));
    await settle(t);
    final anchors =
        await t.runAsync(() => AppServices.articleLinks.anchors(a.id));
    expect(anchors, hasLength(1),
        reason: t
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data ?? '')
            .join(' | '));
    expect(anchors!.single['word_id'], go!.id);
    expect(anchors.single['text'], 'went');
    t
        .widget<ArticleReadingText>(find.byType(ArticleReadingText).first)
        .onAction('new', const TextSelection(baseOffset: 17, extentOffset: 20));
    await settle(t);
    expect(find.text('选择要添加的词形'), findsOneWidget);
    await t.tap(find.text('see'));
    await settle(t);
    final links =
        await t.runAsync(() => AppServices.articleLinks.anchors(a.id));
    expect(links!.map((r) => r['word_id']), contains(see!.id));
    expect((await t.runAsync(() => AppServices.articles.get(a.id)))!.body,
        'We went home and saw stars.');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets(
      'options pin while reading and return to normal scrolling when unpinned',
      (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await AppServices.interfacePrefs.set('article_controls_pinned',false,persist:false);
    final a = await t.runAsync(() => AppServices.articles.create('Long article',
        List.filled(100, 'A paragraph for scrolling.').join('\n\n')));
    await t
        .pumpWidget(MaterialApp(home: ArticlesScreen(initialArticleId: a!.id)));
    await settle(t);
    final scroll =
        t.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
    scroll.jumpTo(900);
    await t.pumpAndSettle();
    if (find.text('保存文章').evaluate().isNotEmpty)
      expect(t.getTopLeft(find.text('保存文章')).dy, lessThan(38));
    await t.tap(find.byTooltip('展开文章选项'));
    await settle(t);
    final y = t.getTopLeft(find.text('保存文章')).dy;
    expect(y, greaterThan(38));
    expect(y, lessThan(400));
    scroll.jumpTo(1600);
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('保存文章')).dy, y);
    await t.tap(find.byTooltip('收起文章选项'));
    await settle(t);
    if (find.text('保存文章').evaluate().isNotEmpty)
      expect(t.getTopLeft(find.text('保存文章')).dy, lessThan(38));
    scroll.jumpTo(0);
    await t.pumpAndSettle();
    expect(find.text('保存文章'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets('theme color wheel and shortcut recorder are functional',
      (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(child: InterfaceSettingsPanel()))));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('theme-color-picker')));
    await settle(t);
    expect(find.byType(CustomPaint), findsWidgets);
    await t.tap(find.text('取消'));
    await settle(t);
    await t.tap(find.text('快捷键'));
    await settle(t);
    await t.ensureVisible(find.text('Ctrl+F'));
    await t.tap(find.text('Ctrl+F'));
    await settle(t);
    await chord(t, LogicalKeyboardKey.keyJ);
    await t.tap(find.text('保存'));
    await settle(t);
    expect(AppServices.interfacePrefs.keyLabel('search'), 'Ctrl+J');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets('Escape exits focus mode without changing article or links', (t) async {
    t.view.physicalSize = const Size(1400, 900); t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize); addTearDown(t.view.resetDevicePixelRatio);
    final before = await t.runAsync(() => AppServices.articles.get(article));
    final links = await t.runAsync(() => AppServices.articleLinks.anchors(article));
    await t.pumpWidget(MaterialApp(home: ArticlesScreen(initialArticleId: article)));
    await settle(t);
    await t.sendKeyEvent(LogicalKeyboardKey.f11); await settle(t);
    expect(t.widget<ArticleReadingText>(find.byType(ArticleReadingText).first).plain, isTrue);
    expect(find.text('退出专注模式（Esc）'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape); await settle(t);
    expect(t.widget<ArticleReadingText>(find.byType(ArticleReadingText).first).plain, isFalse);
    expect(find.text('退出专注模式（Esc）'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.escape); await settle(t);
    expect(find.byType(ArticlesScreen), findsOneWidget);
    expect((await t.runAsync(() => AppServices.articles.get(article)))!.body, before!.body);
    expect(await t.runAsync(() => AppServices.articleLinks.anchors(article)), links);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox()); await settle(t);
  });

}
