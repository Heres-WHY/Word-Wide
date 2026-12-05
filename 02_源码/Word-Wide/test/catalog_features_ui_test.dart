import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/font_settings.dart';
import 'package:english_vocab/src/ui/search_alias_settings.dart';
import 'package:english_vocab/src/ui/stats_screen.dart';
import 'package:english_vocab/src/ui/app_select.dart';
import 'article_workflow_ui_test.dart' show settle;

void main() {
  late Directory dir;
  late String book, scene;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('catalog-features-ui');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
    final b = await AppServices.wordbooks.createWordbook('Filter Book'),
        s = await AppServices.wordbooks.ensureTag('Filter Scene');
    book = b.id;
    scene = s.id;
    final a = await AppServices.articles.create('Matched Article', 'Body'),
        other = await AppServices.articles.create('Other Article', 'Body');
    await AppServices.articleLinks.setCategories(a.id, {book}, {scene});
    await AppServices.interfacePrefs.set('theme_seed', 0xFF39894C);
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  testWidgets(
      'article sidebar filters through real category selectors and title is bold',
      (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const MaterialApp(home: ArticlesScreen()));
    await settle(t);
    expect(find.text('Other Article'), findsOneWidget);
    expect(t.widget<Text>(find.text('Matched Article')).style!.fontWeight,
        FontWeight.w700);
    final selector = find
        .byWidgetPredicate((w) => w is AppSelect<String> && w.label == '所属词书');
    await t.tap(selector);
    await settle(t);
    await t.tap(find.text('Filter Book').last);
    await settle(t);
    expect(find.text('Matched Article'), findsOneWidget);
    expect(find.text('Other Article'), findsNothing);
    await t.tap(find.text('重置筛选'));
    await settle(t);
    expect(find.text('Other Article'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets(
      'title font styles toggle and search aliases can be added in settings',
      (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: Column(
                    children: [FontSettingsPanel(), SearchAliasSettings()])))));
    await settle(t);
    await t.tap(find.text('字体设置'));
    await settle(t);
    await t.ensureVisible(find.byTooltip('文章名字字体 · 斜体'));
    await t.tap(find.byTooltip('文章名字字体 · 斜体'));
    await settle(t);
    expect(AppServices.interfacePrefs.flag('article_title_italic'), true);
    expect(
        t
            .widget<IconButton>(
                find.widgetWithIcon(IconButton, Icons.format_italic).last)
            .isSelected,
        true);
    await t.ensureVisible(find.text('搜索标签别名'));
    await t.tap(find.text('搜索标签别名'));
    await settle(t);
    await t.ensureVisible(find.text('新增别名'));
    await t.tap(find.text('新增别名'));
    await settle(t);
    await t.enterText(find.byType(TextField).first, '我的');
    await t.tap(find.text('保存'));
    await settle(t);
    expect(AppServices.interfacePrefs.searchAliases['我的'], '#我的词库');
    expect(find.text('#我的 → #我的词库'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets('statistics titles stand out and use rounded scope selection',
      (t) async {
    t.view.physicalSize = const Size(1400, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(
            colorScheme:
                ColorScheme.fromSeed(seedColor: const Color(0xFF39894C))
                    .copyWith(primary: const Color(0xFF39894C))),
        home: const StatsScreen()));
    await settle(t);
    expect(find.byType(DropdownButton<String>), findsNothing);
    expect(
        find.byWidgetPredicate(
            (w) => w is AppSelect<String> && w.label == '统计范围'),
        findsOneWidget);
    for (final title in ['学习趋势（新词 + 复习）', '测试正确率趋势', '掌握分布', '背单词热力图']) {
      final text = t.widget<Text>(find.text(title));
      expect(text.style!.fontWeight, FontWeight.w800);
      expect(text.style!.color, const Color(0xFF39894C));
    }
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
}
