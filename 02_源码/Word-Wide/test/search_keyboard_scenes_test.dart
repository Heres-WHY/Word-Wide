import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/app.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';
import 'package:english_vocab/src/ui/wordbooks_screen.dart';
import 'package:english_vocab/src/ui/word_table.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 70)));
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.pumpAndSettle();
}

void main() {
  late Directory profile;
  late Tag scene;
  late Word cat;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    profile = await Directory.systemTemp.createTemp('word-wide-search-scene-');
    await AppServices.init(dataDirectory: profile.path);
    await AppServices.dailyBackupStatus;
    await AppServices.db.rawInsert(
        "INSERT OR REPLACE INTO user_settings(key,value) VALUES ('home_setup_seen','1')");
    final book = await AppServices.wordbooks.createWordbook('四级词书');
    scene = await AppServices.wordbooks.ensureTag('校园');
    for (final name in ['dog', 'door']) {
      final word = await AppServices.words.addPersonalWord(name);
      await AppServices.wordbooks.addEntry(book.id, word.id);
      await AppServices.wordbooks.tagWord(word.id, scene.id);
    }
    cat = await AppServices.words.addPersonalWord('cat');
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await profile.delete(recursive: true);
  });
  testWidgets('scoped global search supports arrows Tab reverse Tab and Enter',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const VocabApp());
    await settle(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('workspace-search-input')), '#四级 #校园 d');
    await settle(tester);
    expect(
        tester
            .widget<ListTile>(find.byKey(const ValueKey('search-result-0')))
            .selected,
        isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ListTile>(find.byKey(const ValueKey('search-result-1')))
            .selected,
        isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ListTile>(find.byKey(const ValueKey('search-result-0')))
            .selected,
        isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ListTile>(find.byKey(const ValueKey('search-result-1')))
            .selected,
        isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ListTile>(find.byKey(const ValueKey('search-result-0')))
            .selected,
        isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(
        tester
            .widget<WordDetailScreen>(find.byType(WordDetailScreen))
            .word
            .headword,
        'door');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
      'books and scenes share one page and scene members can be added without duplicating words',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: WordbooksScreen()));
    await settle(tester);
    expect(find.text('词书与场景'), findsOneWidget);
    expect(find.text('词书 · 2 本'), findsOneWidget);
    expect(find.text('场景 · 1 个'), findsOneWidget);
    await tester.tap(find.text('校园'));
    await settle(tester);
    expect(find.byType(WordTableRow), findsNWidgets(2));
    expect(tester.getSize(find.byType(WordTableRow).first).height,
        lessThanOrEqualTo(44));
    await tester.tap(find.text('添加单词'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        'cat');
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'cat'));
    await settle(tester);
    expect(find.byType(WordTableRow), findsNWidgets(3));
    final row =
        find.byWidgetPredicate((w) => w is WordTableRow && w.word.id == cat.id);
    await tester
        .tap(find.descendant(of: row, matching: find.byTooltip('移出场景')));
    await settle(tester);
    expect(find.byType(WordTableRow), findsNWidgets(2));
    expect(
        (await tester.runAsync(() => AppServices.words.findById(cat.id)))!
            .deleted,
        isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
