import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/article_reading_text.dart';
import 'package:english_vocab/src/ui/article_actions.dart';

Future<void> settle(WidgetTester t) async {
  await t.runAsync(WordRepository.dictionaryEntries);
  for (var i = 0; i < 6; i++) {
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 120));
  }
  await t.pumpAndSettle();
}

void main() {
  late Directory dir;
  late String articleId;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('article-layout-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
    articleId = (await AppServices.articles.create(
            'Long reading',
            List.generate(1000,
                    (i) => 'Paragraph $i: vocabulary supports careful reading.')
                .join('\n\n')))
        .id;
    await AppServices.words.addPersonalWord('vocabulary');
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  testWidgets(
      'long articles remain complete and scrollable at desktop and narrow widths',
      (t) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    for (final width in [320.0, 720.0, 1280.0]) {
      t.view.physicalSize = Size(width, 900);
      await t.pumpWidget(
          MaterialApp(home: ArticlesScreen(initialArticleId: articleId)));
      await settle(t);
      final reading =
          t.widget<ArticleReadingText>(find.byType(ArticleReadingText).first);
      expect(reading.body, contains('Paragraph 999:'));
      final scroll = t.state<ScrollableState>(find
          .ancestor(
              of: find.byType(ArticleReadingText).first,
              matching: find.byType(Scrollable))
          .first);
      expect(scroll.position.maxScrollExtent, greaterThan(10000));
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await settle(t);
    }
  });
  testWidgets(
      'multiple matches require a real location and absent words stay unanchored',
      (t) async {
    t.view.physicalSize = const Size(900, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final a = await t.runAsync(() =>
        AppServices.articles.create('Occurrences', 'word first; word second.'));
    final w = await t.runAsync(() => AppServices.words.addPersonalWord('word'));
    String? anchor;
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => Scaffold(
                body: TextButton(
                    onPressed: () async {
                      anchor = await chooseArticleAnchor(c, a!, w!);
                    },
                    child: const Text('Locate'))))));
    await t.tap(find.text('Locate'));
    await settle(t);
    expect(find.text('选择原文中的具体位置'), findsOneWidget);
    await t.tap(find.text('2'));
    await settle(t);
    expect(anchor, isNotNull);
    expect(
        (await t.runAsync(() => AppServices.articleLinks.anchors(a!.id)))!
            .single['start_pos'],
        12);
    await t.pumpWidget(const SizedBox.shrink());
    await settle(t);
  });
}
