import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/app.dart';
import 'package:english_vocab/src/ui/app_select.dart';
import 'package:english_vocab/src/ui/home_screen.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/ui/families_screen.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 70)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

void main() {
  late Directory profile;
  late Word main;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    profile = await Directory.systemTemp.createTemp('word-wide-families-');
    await AppServices.init(dataDirectory: profile.path);
    await AppServices.dailyBackupStatus;
    await AppServices.db.rawInsert(
        "INSERT OR REPLACE INTO user_settings(key, value) VALUES ('home_setup_seen', '1')");
    main = await AppServices.words.addPersonalWord('alpha');
    final member = await AppServices.words.addPersonalWord('alphabet');
    final beta = await AppServices.words.addPersonalWord('beta');
    final first = await AppServices.relations.createFamily('Alpha 词族');
    await AppServices.relations.addMember(first.id, main.id);
    await AppServices.relations.addMember(first.id, member.id);
    await AppServices.db.rawInsert(
        'INSERT OR REPLACE INTO user_settings(key, value) VALUES (?, ?)',
        ['family_main:${first.id}', main.id]);
    final second = await AppServices.relations.createFamily('Beta 词族');
    await AppServices.relations.addMember(second.id, beta.id);
    for (final correct in [true, true, false]) {
      await AppServices.learning.recordQuizAnswer(main.id, correct);
    }
    await AppServices.learning.recordQuizAnswer(beta.id, false);
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await profile.delete(recursive: true);
  });
  testWidgets('Ctrl F from home immediately focuses one search dialog',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const VocabApp());
    await settle(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('搜索词汇'), findsOneWidget);
    expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'alpha');
    await settle(tester);
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(ListTile, 'alpha')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
      'home owns its Ctrl F binding without a surrounding workspace focus',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await settle(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('搜索词汇'), findsOneWidget);
    expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('home Ctrl F works when focus is outside the page subtree',
      (tester) async {
    await tester.pumpWidget(const VocabApp());
    await settle(tester);
    FocusManager.instance.rootScope.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('搜索词汇'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
      'family capsules search and filter by main mastery at desktop and narrow sizes',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final width in [1280.0, 430.0, 320.0]) {
      tester.view.physicalSize = Size(width, 1100);
      await tester.pumpWidget(const MaterialApp(home: FamiliesScreen()));
      await settle(tester);
      expect(find.text('Alpha 词族'), findsOneWidget);
      expect(find.text('Beta 词族'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('family-search')), 'alphabet');
      await tester.pumpAndSettle();
      expect(find.text('Alpha 词族'), findsOneWidget);
      expect(find.text('Beta 词族'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('family-search')), '');
      await tester.pumpAndSettle();
      final dropdown = find.byWidgetPredicate((w) =>
          w is AppSelect<String> &&
          w.key == const ValueKey('family-mastery-all'));
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('重点 · <50%').last);
      await tester.pumpAndSettle();
      expect(find.text('Alpha 词族'), findsNothing);
      expect(find.text('Beta 词族'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
  testWidgets('word detail prominently shows the historical correct share',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: WordDetailScreen(word: main)));
    await settle(tester);
    expect(find.text('熟练度 66.7%'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('word-status-button')));
    await settle(tester);
    expect(find.text('熟练度 66.7%'), findsOneWidget);
    expect(find.byTooltip('答对 2 / 已答 3 · 越高越熟练\n熟练度 = 1 − 答错次数 ÷ 总答题次数，仅统计检测'),
        findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('word-mastery'))).height,
        lessThan(30));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('关闭'));
    await settle(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
      'overview opens stats and stats opens review plan with YaHei task buttons',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const VocabApp());
    await settle(tester);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.pushNamed('/learning');
    await settle(tester);
    expect(tester.widget<Text>(find.text('从词库挑选单词')).style!.fontFamily,
        'Microsoft YaHei');
    expect(tester.widget<Text>(find.text('重新学习')).style!.fontFamily,
        'Microsoft YaHei');
    final start = tester
        .widgetList<FilledButton>(find.byType(FilledButton))
        .firstWhere(
            (b) => b.style?.minimumSize?.resolve({}) == const Size(180, 48));
    final startLabel = tester.widget<Text>(find
        .descendant(of: find.byWidget(start), matching: find.byType(Text))
        .first);
    expect(startLabel.style!.fontFamily, 'Microsoft YaHei');
    final stats = find.widgetWithText(TextButton, '学习统计');
    await tester.ensureVisible(stats);
    await tester.tap(stats);
    await settle(tester);
    final plan = find.widgetWithText(TextButton, '未来复习计划');
    expect(plan, findsOneWidget);
    await tester.tap(plan);
    await settle(tester);
    expect(find.text('还没有复习计划'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
