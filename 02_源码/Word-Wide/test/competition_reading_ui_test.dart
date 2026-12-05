import 'dart:io';

import 'package:english_vocab/src/data/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/core/reading_position.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/article_reading_text.dart';
import 'package:english_vocab/src/ui/stats_screen.dart';

import 'articles_ui_test.dart' show settle;

void main() {
  late Directory dir;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('competition-ui-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  testWidgets(
    'reader lookup, completion and statistics form a persisted loop',
    (t) async {
      t.view.physicalSize = const Size(1500, 1100);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final article = await t.runAsync(
        () => AppServices.articles.create('Reading loop', 'We abandon plans.'),
      );
      await t.pumpWidget(
        MaterialApp(home: ArticlesScreen(initialArticleId: article!.id)),
      );
      await settle(t);
      expect(find.textContaining('难度：入门'), findsOneWidget);
      final text = t
          .widgetList<ArticleReadingText>(find.byType(ArticleReadingText))
          .last;
      await t.runAsync(() async {
        final word = await AppServices.words.addPersonalWord('abandon');
        await AppServices.words.addSense(
          Sense(id: 'abandon-test', wordId: word.id, pos: 'v.', gloss: '放弃'),
        );
      });
      text.onAction(
        'lookup',
        const TextSelection(baseOffset: 3, extentOffset: 10),
      );
      await settle(t);
      expect(find.text('我的词库'), findsOneWidget);
      expect(find.text('v. 放弃'), findsOneWidget);
      await t.tap(find.byTooltip('关闭选词卡片'));
      await settle(t);
      await t.tap(find.text('标记读完'));
      await settle(t);
      final progress = await t.runAsync(
        () =>
            ReadingPositions(AppServices.db)
                .read('article_progress:${article.id}'),
      );
      expect(progress!['completed'], isTrue);
      await t.tap(find.byTooltip('阅读设置'));
      await settle(t);
      final slider = find.byKey(const ValueKey('article-line-height'));
      expect(slider, findsOneWidget);
      t.widget<Slider>(slider).onChanged!(2.2);
      await settle(t);
      expect(
        (await t.runAsync(
          () => ReadingPositions(AppServices.db).read('article_line_height'),
        ))!['value'],
        2.2,
      );
      await t.pumpWidget(const MaterialApp(home: StatsScreen()));
      await settle(t);
      await t.tap(find.text('阅读'));
      await settle(t);
      expect(find.textContaining('同篇每天计一次'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );
}
