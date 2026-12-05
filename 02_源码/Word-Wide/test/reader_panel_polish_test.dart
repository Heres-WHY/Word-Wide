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
  testWidgets('compact gutter, uniform selection and right-panel toggle', (t) async {
    t.view.physicalSize = const Size(1450, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(MaterialApp(home: ArticlesScreen(initialArticleId: article)));
    await settle(t);
    final render = t.state<EditableTextState>(find.byType(EditableText).first).renderEditable;
    final number = find.descendant(of: find.byKey(const ValueKey('paragraph-number-0')), matching: find.text('1.'));
    expect(render.localToGlobal(Offset.zero).dx - t.getRect(number).right, closeTo(9, 1));
    final colors = Theme.of(t.element(find.byKey(const ValueKey('reader-paper'))));
    expect(colors.textSelectionTheme.selectionColor!.a, 1);
    await t.tap(find.byTooltip('阅读设置'));
    await settle(t);
    expect(find.byKey(const ValueKey('article-format-sidebar')), findsOneWidget);
    await t.tap(find.byTooltip('收起词汇栏'));
    await settle(t);
    expect(find.byKey(const ValueKey('article-format-sidebar')), findsNothing);
    expect(find.textContaining('文章词汇 ·'), findsNothing);
    await t.tap(find.byTooltip('展开词汇栏'));
    await settle(t);
    expect(find.byKey(const ValueKey('article-format-sidebar')), findsNothing);
    expect(find.textContaining('文章词汇 ·'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });

}
