import 'package:english_vocab/src/ui/article_typography.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/app.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';
import 'package:english_vocab/src/ui/word_label.dart';
import 'package:english_vocab/src/ui/font_settings.dart';
import 'package:english_vocab/src/ui/article_reading_text.dart';
import 'article_workflow_ui_test.dart' show settle;

void main() {
  late Directory dir;
  late String article;
  late dynamic word;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('font-theme-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
    await AppServices.db
        .insert('user_settings', {'key': 'home_setup_seen', 'value': '1'});
    word = await AppServices.words.addPersonalWord('activate');
    final a = await AppServices.articles
        .create('Theme', 'Please activate the feature.');
    article = a.id;
    await AppServices.articleLinks.link(article, word.id,
        start: 7, end: 15, text: 'activate', revision: a.revision);
    final p = AppServices.interfacePrefs;
    await p.set('theme_seed', 0xFF39894C);
    await p.set('global_family', 'Segoe UI');
    await p.set('reading_family', 'Times New Roman');
    await p.set('word_family', 'Georgia');
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  testWidgets(
      'independent fonts, light selection, clean numbered cards and detail tints follow theme',
      (t) async {
    t.view.physicalSize = const Size(1600, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const VocabApp());
    await settle(t);
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(
        builder: (_) => ArticlesScreen(initialArticleId: article)));
    await settle(t);
    final c = t.element(find.byType(ArticlesScreen));
    final theme = Theme.of(c);
    expect(theme.textTheme.bodyMedium!.fontFamily, 'Segoe UI');
    expect(
        theme.textSelectionTheme.selectionColor,
        Color.alphaBlend(theme.colorScheme.primary.withValues(alpha: .18),
            theme.colorScheme.surface));
    expect(
        t
            .widget<ArticleReadingText>(find.byType(ArticleReadingText).first)
            .family,
        'Times New Roman');
    final label = t.widget<WordLabel>(find.byType(WordLabel).last);
    expect(label.style!.fontWeight, FontWeight.w800);
    expect(t.widget<Text>(find.text('activate').last).style!.fontFamily,
        'Georgia');
    expect(label.style!.color, theme.colorScheme.primary);
    expect(find.byType(ParagraphNumberGutter), findsOneWidget);
    final tile = t.widget<ExpansionTile>(find.byType(ExpansionTile).last);
    expect(tile.shape, const Border());
    expect(tile.collapsedShape, const Border());
    expect(find.text('阅读设置'), findsNothing);
    await t.tap(find.byTooltip('阅读设置'));
    await settle(t);
    expect(find.text('正文字号 18'), findsOneWidget);
    await t.tap(find.byTooltip('收起格式设置'));
    await settle(t);
    nav.push(
        MaterialPageRoute<void>(builder: (_) => WordDetailScreen(word: word)));
    await settle(t);
    final header =
        t.widget<Container>(find.byKey(const ValueKey('detail-header')));
    final colors =
        ((header.decoration as BoxDecoration).gradient as LinearGradient)
            .colors;
    expect(colors.every((color) => color.g > color.b), isTrue);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets(
      'custom global font can be specified without changing article or word fonts',
      (t) async {
    await t.pumpWidget(const MaterialApp(
        home:
            Scaffold(body: SingleChildScrollView(child: FontSettingsPanel()))));
    await settle(t);
    await t.tap(find.text('字体设置'));
    await settle(t);
    await t.tap(find.text('全局字体'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'Custom Sans');
    await t.tap(find.text('应用'));
    await settle(t);
    expect(AppServices.interfacePrefs.globalFont, 'Custom Sans');
    expect(AppServices.interfacePrefs.readingFont, 'Times New Roman');
    expect(AppServices.interfacePrefs.wordFont, 'Georgia');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
}
