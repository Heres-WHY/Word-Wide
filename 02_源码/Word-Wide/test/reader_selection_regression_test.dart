import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/workspace_frame.dart';
Future<void> settle(WidgetTester t) async {
  await t.runAsync(WordRepository.dictionaryEntries);
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 150));
  }
  await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
}

void main() {
  late Directory data;
  late String article;
  const body =
      'alpha beta gamma.\n\nSecond paragraph delta.\n\nThird sentence.';
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    data = await Directory.systemTemp.createTemp('continuous-selection-');
    await AppServices.init(dataDirectory: data.path);
    await AppServices.dailyBackupStatus;
    article =
        (await AppServices.articles.create('Continuous reading', body)).id;
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await data.delete(recursive: true);
  });
  setUp(() async {
    await AppServices.interfacePrefs.set('article_vocab_collapsed', true);
    await AppServices.interfacePrefs.set('article_list_collapsed', true);
    await AppServices.interfacePrefs.set('reader_mode', 'light');
    await AppServices.interfacePrefs.set('reader_paper', 'cream');
    await AppServices.db
        .delete('article_format', where: 'article_id=?', whereArgs: [article]);
  });
  for (final preview in [true, false]) {
    testWidgets(
        'cross paragraph drag and repeated formatting retain ${preview ? 'preview' : 'editor'} selection',
        (t) async {
      t.view.physicalSize = const Size(1450, 1100);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
          MaterialApp(home: ArticlesScreen(initialArticleId: article)));
      await settle(t);
      if (!preview) {
        await t.tap(find.text('编辑'));
        await settle(t);
      }
      final editable = preview
          ? find.descendant(
              of: find.byType(SelectableText).first,
              matching: find.byType(EditableText))
          : find.descendant(
              of: find.byKey(const ValueKey('article-body-editor')),
              matching: find.byType(EditableText));
      await t.ensureVisible(editable);
      await settle(t);
      final render = t.state<EditableTextState>(editable).renderEditable;
      Offset caret(int index) => render.localToGlobal(
          render.getLocalRectForCaret(TextPosition(offset: index)).center);
      const start = 6;
      final end = body.indexOf('delta') + 5;
      final pointer = await t.startGesture(caret(start),
          kind: PointerDeviceKind.mouse, buttons: kPrimaryMouseButton);
      await pointer.moveTo(caret(end));
      await pointer.up();
      await settle(t);
      final selected = TextSelection(baseOffset: start, extentOffset: end);
      void expectSelection() {
        expect(t.widget<EditableText>(editable).controller.selection, selected);
        expect(t.widget<EditableText>(editable).controller.text, body);
      }

      expectSelection();
      String? copied;
      t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData')
          copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyC);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(t);
      expect(copied, body.substring(start, end));
      t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
      // Opening settings must retain the visual selection, not just a cached range.
      t
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .jumpTo(0);
      await settle(t);
      await t.tap(find.byTooltip('阅读设置'));
      await settle(t);
      expectSelection();
      final sizeSlider =
          t.widget<Slider>(find.byKey(const ValueKey('article-font-size')));
      sizeSlider.onChanged!(24);
      sizeSlider.onChangeEnd!(24);
      await settle(t);
      expectSelection();
      await t.tap(find.byTooltip('加粗（Ctrl+B）'));
      await settle(t);
      expectSelection();
      await t.tap(find.byTooltip('斜体（Ctrl+I）'));
      await settle(t);
      expectSelection();
      final rows = (await t
          .runAsync(() => AppServices.articleFormatting.list(article)))!;
      expect(
          rows.map((r) => r['kind']), containsAll(['size', 'bold', 'italic']));
      for (final row in rows) {
        expect(row['start_pos'], start);
        expect(row['end_pos'], end);
        expect(row['text'], body.substring(start, end));
      }
      expect((await t.runAsync(() => AppServices.articles.get(article)))!.body,
          body);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    });
  }

  testWidgets(
      'reading palette covers workspace navigation and restores outside reader',
      (t) async {
    t.view.physicalSize = const Size(1600, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final navigation = WorkspaceNavigation();
    final navigator = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(
        navigatorKey: navigator,
        navigatorObservers: [navigation],
        builder: (_, child) => WorkspaceFrame(
            navigation: navigation, navigatorKey: navigator, child: child!),
        initialRoute: '/articles',
        routes: {
          '/': (_) => const Scaffold(body: Text('Home')),
          '/articles': (_) => ArticlesScreen(initialArticleId: article),
          '/vocabulary': (_) => const Scaffold(body: Text('Vocabulary')),
        }));
    await settle(t);
    ThemeData navTheme() => Theme.of(t.element(find.text('Word Wide').first));
    ThemeData paperTheme() =>
        Theme.of(t.element(find.byKey(const ValueKey('reader-paper'))));
    expect(navTheme().scaffoldBackgroundColor,
        paperTheme().scaffoldBackgroundColor);
    await t.tap(find.byKey(const ValueKey('reader-paper-sage')));
    await settle(t);
    expect(navTheme().colorScheme.surface, paperTheme().colorScheme.surface);
    await t.tap(find.byKey(const ValueKey('reader-brightness')));
    await settle(t);
    expect(navTheme().brightness, Brightness.dark);
    expect(navTheme().scaffoldBackgroundColor,
        paperTheme().scaffoldBackgroundColor);
    navigator.currentState!.pushNamed('/vocabulary');
    await settle(t);
    expect(navTheme().brightness, Brightness.light);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });

}
