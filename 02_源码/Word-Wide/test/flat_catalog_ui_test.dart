import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/ui/home_screen.dart';
import 'package:english_vocab/src/ui/wordbooks_screen.dart';
import 'package:english_vocab/src/ui/families_screen.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 70)));
    await tester.pump(const Duration(milliseconds: 120));
  }
  // Let real SQLite I/O finish before advancing only the fake animation clock.
  for (var i = 0;
      i < 40 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
      i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 70)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

void main() {
  late Directory profile;
  late Word recent, stray;
  late Wordbook book;
  late WordFamily family;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    profile = await Directory.systemTemp.createTemp('word-wide-flat-');
    await AppServices.init(dataDirectory: profile.path);
    await AppServices.dailyBackupStatus;
    await AppServices.db.rawInsert(
        "INSERT OR REPLACE INTO user_settings(key,value) VALUES ('home_setup_seen','1')");
    recent = await AppServices.words.addPersonalWord('recent');
    stray = await AppServices.words.addPersonalWord('stray');
    book = await AppServices.wordbooks.createWordbook('彩色词书');
    final unit = await AppServices.wordbooks.createUnit(book.id, '历史单元');
    await AppServices.wordbooks.addEntry(book.id, recent.id, unitId: unit.id);
    final scene = await AppServices.wordbooks.ensureTag('彩色场景');
    await AppServices.wordbooks.tagWord(recent.id, scene.id);
    family = await AppServices.relations.createFamily('家庭词族');
    await AppServices.relations.addMember(family.id, recent.id);
    await AppServices.study.addReviewEvent(ReviewEvent(
        id: newId(),
        wordId: recent.id,
        reviewedAt: nowMs(),
        mode: 'learn',
        rating: 'good'));
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await profile.delete(recursive: true);
  });
  setUp(() {});
  testWidgets(
      'recently added and recently studied words both open details by stable id',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await settle(tester);
    for (final label in ['最近添加', '最近学习']) {
      final item = find.byKey(ValueKey('recent-$label-${recent.id}'));
      await tester.scrollUntilVisible(item, 300,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(item);
      await settle(tester);
      expect(
          tester
              .widget<WordDetailScreen>(find.byType(WordDetailScreen))
              .word
              .id,
          recent.id);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settle(tester);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
      'unclassified capsule opens stray words and updates after joining a family',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: FamiliesScreen()));
    await settle(tester);
    final capsule = find.byKey(const ValueKey('unclassified-capsule'));
    await tester.ensureVisible(capsule);
    await tester.tap(capsule);
    await settle(tester);
    expect(find.byKey(ValueKey('unclassified-${stray.id}')), findsOneWidget);
    expect(find.byKey(ValueKey('unclassified-${recent.id}')), findsNothing);
    await tester.tap(find.byKey(ValueKey('unclassified-${stray.id}')));
    await settle(tester);
    final join = find.text('加入词族');
    await tester.scrollUntilVisible(join, 350,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(join);
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, '家庭词族'));
    await settle(tester);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await settle(tester);
    expect(find.byKey(ValueKey('unclassified-${stray.id}')), findsNothing);
    expect(
        (await tester.runAsync(() => AppServices.relations.familyOf(stray.id)))!
            .id,
        family.id);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
      'flat books show legacy members and deletion confirms without deleting their words',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester
        .pumpWidget(MaterialApp(home: WordbookDetailScreen(wordbook: book)));
    await settle(tester);
    expect(find.text('管理 Unit'), findsNothing);
    expect(find.text('recent'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: WordbooksScreen()));
    await settle(tester);
    await tester.tap(find.byTooltip('彩色词书 · 操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除词书'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(find.text('彩色词书'), findsOneWidget);
    await tester.tap(find.byTooltip('彩色词书 · 操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除词书'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await settle(tester);
    expect(find.text('彩色词书'), findsNothing);
    expect(find.text('彩色场景'), findsOneWidget);
    expect(
        (await tester.runAsync(() => AppServices.words.findById(recent.id)))!
            .deleted,
        isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
