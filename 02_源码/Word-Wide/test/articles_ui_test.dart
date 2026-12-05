import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/article_focus.dart';
import 'package:english_vocab/src/ui/article_typography.dart';

Future<void> settle(WidgetTester t) async {
  await t.runAsync(WordRepository.dictionaryEntries);
  for (var i = 0; i < 6; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await t.pump(const Duration(milliseconds: 150));
  }
  await t.pumpAndSettle();
}

void main() {
  late Directory dir;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('article-ui-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  testWidgets(
    'full text persists through preview, focus and article switching',
    (t) async {
      t.view.physicalSize = const Size(1500, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final first = await t.runAsync(
        () => AppServices.articles.create('First article', 'Original'),
      );
      await t.pumpWidget(const MaterialApp(home: ArticlesScreen()));
      await settle(t);
      await t.tap(find.text('First article'));
      await settle(t);
      await t.enterText(find.byType(TextField).at(1), 'Edited title');
      final body = List.generate(
        120,
        (i) => 'Paragraph $i with real text.',
      ).join('\n\n');
      await t.enterText(find.byType(TextField).at(2), body);
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      final mainScroll = t.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      mainScroll.controller!.jumpTo(0);
      await t.pumpAndSettle();
      await t.tap(find.text('保存文章'));
      await settle(t);
      final saved = await t.runAsync(() => AppServices.articles.get(first!.id));
      expect(saved!.body, body);
      expect(saved.draft, isFalse);
      await t.tap(find.text('全文预览'));
      await settle(t);
      final texts = t
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((w) => w.textSpan?.toPlainText() ?? w.data ?? '')
          .toList();
      expect(texts, [
        body,
      ]); // A single continuous selection region preserves all paragraphs.
      await t.tap(find.byTooltip('专注模式'));
      await settle(t);
      expect(articleFocus.value, isTrue);
      expect(find.text('阅读设置'), findsNothing);
      await t.tap(find.text('退出专注模式（Esc）'));
      await settle(t);
      expect(articleFocus.value, isFalse);
      await t.tap(find.text('编辑'));
      await settle(t);
      expect(
        t.widget<TextField>(find.byType(TextField).at(2)).controller!.text,
        body,
      );
      await t.tap(find.byTooltip('新建文章').last);
      await settle(t);
      expect((await t.runAsync(() => AppServices.articles.list()))!.length, 2);
      await t.tap(find.text('Edited title'));
      await settle(t);
      expect(
        t.widget<TextField>(find.byType(TextField).at(2)).controller!.text,
        body,
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );
}
