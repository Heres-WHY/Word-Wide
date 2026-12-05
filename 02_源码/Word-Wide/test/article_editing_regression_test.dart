import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/app.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/article_reading_text.dart';
import 'package:english_vocab/src/ui/article_typography.dart';

import 'article_workflow_ui_test.dart' show settle;
import 'reader_controls_ui_test.dart' show chord;

void main() {
  late Directory dir;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('article-editing-regression-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
    await AppServices.db.rawInsert(
      "INSERT OR REPLACE INTO user_settings(key,value) VALUES('home_setup_seen','1')",
    );
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });

  test(
      'restoring text and formatting is atomic and validates ranges before saving',
      () async {
    final a = await AppServices.articles.create('Atomic history', 'original');
    await expectLater(
      AppServices.articles.save(
        a,
        a.title,
        'changed',
        restoredFormats: [
          {
            'start_pos': 0,
            'end_pos': 7,
            'text': 'wrong!!',
            'kind': 'bold',
            'value': '1',
            'status': 'active',
          },
        ],
      ),
      throwsStateError,
    );
    expect((await AppServices.articles.get(a.id))!.body, 'original');
    final saved = await AppServices.articles.save(
      a,
      a.title,
      'changed',
      restoredFormats: [
        {
          'start_pos': 0,
          'end_pos': 7,
          'text': 'changed',
          'kind': 'bold',
          'value': '1',
          'status': 'active',
        },
      ],
    );
    expect(saved.body, 'changed');
    expect(
      (await AppServices.articleFormatting.list(a.id)).single['text'],
      'changed',
    );
  });

  testWidgets(
    'compact pages keep navigation available and drawer can return home',
    (t) async {
      t.view.physicalSize = const Size(820, 650);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(const VocabApp());
      await settle(t);
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      nav.pushNamed('/wordbooks');
      await settle(t);
      await t.tap(find.byTooltip('展开导航'));
      await settle(t);
      expect(find.byType(Drawer), findsOneWidget);
      await t.tap(find.widgetWithText(ListTile, '我的词库'));
      await settle(t);
      expect(find.textContaining('个人词库'), findsWidgets);
      await t.tap(find.byTooltip('展开导航'));
      await settle(t);
      await t.tap(find.widgetWithText(ListTile, '工作台'));
      await settle(t);
      expect(find.text('今日概览'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );

  testWidgets(
    'format shortcuts toggle, undo and redo together with text, and sidebar keeps selection',
    (t) async {
      t.view.physicalSize = const Size(1500, 950);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final a = (await t.runAsync(
        () => AppServices.articles.create('Edit history', 'alpha beta gamma'),
      ))!;
      await t.pumpWidget(
        MaterialApp(home: ArticlesScreen(initialArticleId: a.id)),
      );
      await settle(t);
      await t.tap(find.text('编辑'));
      await settle(t);
      final body = find.byKey(const ValueKey('article-body-editor'));
      final c = t.widget<TextField>(body).controller!;
      await t.tap(body);
      c.selection = const TextSelection(baseOffset: 0, extentOffset: 10);
      await settle(t);
      expect(
        find.byKey(const ValueKey('article-format-sidebar')),
        findsNothing,
      );
      await t.tap(find.byTooltip('阅读设置'));
      await settle(t);
      expect(
        find.byKey(const ValueKey('article-format-sidebar')),
        findsOneWidget,
      );
      Future<List<Map<String, Object?>>> rows() async =>
          (await t.runAsync(() => AppServices.articleFormatting.list(a.id)))!;
      await chord(t, LogicalKeyboardKey.keyB);
      expect((await rows()).single['kind'], 'bold');
      // Do not reselect the text between commands.
      await chord(t, LogicalKeyboardKey.keyB);
      expect(await rows(), isEmpty);
      await chord(t, LogicalKeyboardKey.keyZ);
      expect((await rows()).single['kind'], 'bold');
      await chord(t, LogicalKeyboardKey.keyZ);
      expect(await rows(), isEmpty);
      await chord(t, LogicalKeyboardKey.keyZ, shift: true);
      expect((await rows()).single['kind'], 'bold');
      expect(c.selection, const TextSelection(baseOffset: 0, extentOffset: 10));
      await t.tap(find.byTooltip('阅读设置'));
      await settle(t); // close, then reopen without losing range
      await t.tap(find.byTooltip('阅读设置'));
      await settle(t);
      await t.tap(find.byTooltip('斜体（Ctrl+I）'));
      await settle(t);
      expect(
        (await rows()).map((r) => r['kind']),
        containsAll(['bold', 'italic']),
      );
      expect(c.selection, const TextSelection(baseOffset: 0, extentOffset: 10));
      final sizeSlider =
          t.widget<Slider>(find.byKey(const ValueKey('article-font-size')));
      sizeSlider.onChanged!(24);
      sizeSlider.onChangeEnd!(24);
      await settle(t);
      expect(
        (await rows()).where((r) => r['kind'] == 'size').single['value'],
        '24',
      );
      c.value = const TextEditingValue(
        text: 'alpha beta gamma!',
        selection: TextSelection.collapsed(offset: 17),
      );
      await settle(t);
      await chord(t, LogicalKeyboardKey.keyZ);
      expect(c.text, 'alpha beta gamma');
      expect(
        (await rows()).map((r) => r['kind']),
        containsAll(['bold', 'italic', 'size']),
      );
      await chord(t, LogicalKeyboardKey.keyZ);
      expect((await rows()).where((r) => r['kind'] == 'size'), isEmpty);
      expect(
        (await t.runAsync(() => AppServices.articles.get(a.id)))!.body,
        'alpha beta gamma',
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );

  testWidgets('local bold can override a globally bold reading style', (
    t,
  ) async {
    t.view.physicalSize = const Size(1400, 950);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await AppServices.interfacePrefs.set('reading_bold', true, persist: false);
    final a = (await t.runAsync(
      () => AppServices.articles.create('Bold base', 'alpha beta'),
    ))!;
    await t.pumpWidget(
      MaterialApp(home: ArticlesScreen(initialArticleId: a.id)),
    );
    await settle(t);
    await t.tap(find.text('编辑'));
    await settle(t);
    final body = find.byKey(const ValueKey('article-body-editor'));
    await t.tap(body);
    t.widget<TextField>(body).controller!.selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 5,
    );
    await settle(t);
    await chord(t, LogicalKeyboardKey.keyB);
    expect(
      (await t.runAsync(() => AppServices.articleFormatting.list(a.id)))!
          .single['value'],
      '0',
    );
    await chord(t, LogicalKeyboardKey.keyB);
    expect(
      (await t.runAsync(() => AppServices.articleFormatting.list(a.id)))!
          .single['value'],
      '1',
    );
    await AppServices.interfacePrefs.set('reading_bold', false, persist: false);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });

  testWidgets(
    'preview keeps literal source, outside paragraph numbers and no Markdown editor',
    (t) async {
      t.view.physicalSize = const Size(1400, 950);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      const source = '# Heading\n\nA **vocabulary** and reading.';
      final display = ArticleDisplay(source);
      expect(display.text, source);
      final start = source.indexOf('vocabulary');
      final a = (await t.runAsync(
        () => AppServices.articles.create('Plain reading', source),
      ))!;
      final w = (await t.runAsync(
        () => AppServices.words.addPersonalWord('vocabulary'),
      ))!;
      await t.runAsync(
        () => AppServices.articleLinks.link(
          a.id,
          w.id,
          start: start,
          end: start + 10,
          text: 'vocabulary',
          revision: a.revision,
        ),
      );
      await t.pumpWidget(
        MaterialApp(home: ArticlesScreen(initialArticleId: a.id)),
      );
      await settle(t);
      expect(find.byType(ParagraphNumberGutter), findsWidgets);
      expect(find.text('Markdown 编辑'), findsNothing);
      final reading = t.widget<ArticleReadingText>(
        find.byType(ArticleReadingText).first,
      );
      expect(reading.body, source);
      expect(reading.anchors.single['word_id'], w.id);
      await t.tap(find.text('编辑'));
      await settle(t);
      final body = find.byKey(const ValueKey('article-body-editor'));
      await t.tap(body);
      final c = t.widget<TextField>(body).controller!;
      c.selection = TextSelection(baseOffset: start, extentOffset: start + 10);
      await settle(t);
      expect(
        find.byKey(const ValueKey('article-format-sidebar')),
        findsNothing,
      );
      await t.tap(find.byTooltip('阅读设置'));
      await settle(t);
      expect(
        find.byKey(const ValueKey('article-format-sidebar')),
        findsOneWidget,
      );
      c.selection = TextSelection.collapsed(offset: start);
      await settle(t);
      expect(
        find.byKey(const ValueKey('article-format-sidebar')),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('阅读设置'));
      await settle(t);
      expect(
        find.byKey(const ValueKey('article-format-sidebar')),
        findsNothing,
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );

  testWidgets(
    'large system text scaling does not compound app scale or block sidebar navigation',
    (t) async {
      t.view.physicalSize = const Size(1280, 720);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(const VocabApp());
      await settle(t);
      await t.tap(find.text('我的词库').first);
      await settle(t);
      expect(find.textContaining('个人词库'), findsWidgets);
      await t.tap(find.text('文章精读').first);
      await settle(t);
      expect(find.byType(ArticlesScreen), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );
  testWidgets(
    'Ctrl Shift Z redoes formatting in full preview and matches the toolbar hint',
    (t) async {
      t.view.physicalSize = const Size(1400, 950);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final a = (await t.runAsync(
        () => AppServices.articles.create('Redo shortcut', 'alpha beta'),
      ))!;
      await t.pumpWidget(
        MaterialApp(home: ArticlesScreen(initialArticleId: a.id)),
      );
      await settle(t);
      await t.tap(find.text('编辑'));
      await settle(t);
      final body = find.byKey(const ValueKey('article-body-editor'));
      await t.tap(body);
      t.widget<TextField>(body).controller!.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 5,
      );
      await settle(t);
      await chord(t, LogicalKeyboardKey.keyB);
      await chord(t, LogicalKeyboardKey.keyZ);
      expect(
        await t.runAsync(() => AppServices.articleFormatting.list(a.id)),
        isEmpty,
      );
      await t.tap(find.text('全文预览'));
      await settle(t);
      await chord(t, LogicalKeyboardKey.keyZ, shift: true);
      expect(
        (await t.runAsync(() => AppServices.articleFormatting.list(a.id)))!
            .single['kind'],
        'bold',
      );
      expect(find.byTooltip('重做（Ctrl+Shift+Z）'), findsOneWidget);
      expect(find.byTooltip('重做（Ctrl+Y）'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );
}
