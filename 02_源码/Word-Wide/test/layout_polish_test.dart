import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';
import 'article_workflow_ui_test.dart' show settle;
void main() {
  late Directory dir;
  late Word word;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('word-wide-layout-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
    word = await AppServices.words.addPersonalWord('layout');
    await AppServices.interfacePrefs.set('reading_family', 'Times New Roman');
    await AppServices.words.addExample(Example(id: 'layout-one', wordId: word.id, en: 'First layout example.', zh: '第一条例句。', addedAt: 0));
    await AppServices.words.addExample(Example(id: 'layout-two', wordId: word.id, en: 'Second layout example.', zh: '第二条例句。', addedAt: 1));
  });
  tearDownAll(() async { await AppServices.db.close(); await dir.delete(recursive: true); });
  testWidgets('detail modes keep both note cards equally high and examples follow reading typography', (t) async {
    t.view.physicalSize = const Size(1600, 1200); t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize); addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(MaterialApp(home: WordDetailScreen(word: word))); await settle(t);
    expect(find.byKey(const ValueKey('example-number-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('example-number-1')), findsOneWidget);
    final english = t.widget<Text>(find.byWidgetPredicate((w) => w is Text && w.textSpan?.toPlainText() == 'First layout example.'));
    expect(english.style!.fontFamily, 'Times New Roman');
    expect(t.getTopLeft(find.text('第一条例句。')).dy,
      greaterThan(t.getTopLeft(find.byWidget(english)).dy));
    for (final mode in ['编辑模式', '纯净模式', '链接模式']) {
      final chip = find.text(mode);
      await t.ensureVisible(chip); await t.pumpAndSettle(); await t.tap(chip); await settle(t);
      final left = t.getRect(find.byKey(const ValueKey('word-notes-panel')));
      final right = t.getRect(find.byKey(const ValueKey('family-notes-panel')));
      expect(left.top, right.top); expect(left.height, closeTo(right.height, .01));
      expect(t.takeException(), isNull);
    }
    t.view.physicalSize = const Size(480, 1000); await settle(t);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox()); await settle(t);

  });
}

