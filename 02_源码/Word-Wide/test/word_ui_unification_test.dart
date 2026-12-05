import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/ui/add_word_dialog.dart';
import 'package:english_vocab/src/ui/word_detail_controls.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';
import 'article_workflow_ui_test.dart' show settle;

void main() {
  test('mastery colors adapt across accents and paper colors with readable text', () {
    for (final seed in [Colors.green, Colors.blue, Colors.purple, Colors.red,
      Colors.orange, Colors.teal, Colors.grey, Colors.yellow]) {
      for (final brightness in Brightness.values) {
        for (final paper in [const Color(0xFFFAF4E6), Colors.white,
          const Color(0xFFE8EFE7), const Color(0xFF252827)]) {
          final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness)
              .copyWith(surface: paper);
          final fills = <Color>{};
          for (final status in [null, 'unknown', 'mastered', 'learning']) {
            final result = masteryColors(scheme, status);
            fills.add(result.fill);
            final a = result.foreground.computeLuminance(), b = result.fill.computeLuminance();
            final ratio = (a > b ? a + .05 : b + .05) / (a > b ? b + .05 : a + .05);
            expect(ratio, greaterThanOrEqualTo(4.5));
          }
          expect(fills.length, 4);
        }
      }
    }
  });

  late Directory data;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    data = await Directory.systemTemp.createTemp('word-ui-unified-');
    await AppServices.init(dataDirectory: data.path);
    await AppServices.dailyBackupStatus;
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await data.delete(recursive: true);
  });
  void desktop(WidgetTester t) {
    t.view.physicalSize = const Size(1500, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  testWidgets('dictionary meanings edit into personal senses without changing original', (t) async {
    desktop(t);
    final word = (await t.runAsync(() => AppServices.words.upsertByHeadword('behave', source: 'wordbook')))!;
    final sense = Sense(id: 'original-behave', wordId: word.id, pos: 'v.',
        gloss: '举止端正', source: 'book:original');
    await t.runAsync(() => AppServices.words.addSense(sense));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => showDialog<Word>(context: context,
        builder: (_) => AddWordDialog(initialHeadword: 'behave', initialMeanings: [sense])),
        child: const Text('打开'))))));
    await t.tap(find.text('打开'));
    await settle(t);
    expect(find.byType(TextField), findsOneWidget);
    await t.tap(find.text('在词书释义基础上修改'));
    await settle(t);
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
    expect(t.widget<TextField>(fields.at(1)).controller!.text, 'v.');
    expect(t.widget<TextField>(fields.at(2)).controller!.text, '举止端正');
    await t.enterText(fields.at(2), '表现得体');
    await t.tap(find.widgetWithText(FilledButton, '保存'));
    await settle(t);
    final all = (await t.runAsync(() => AppServices.words.allSensesOf(word.id)))!;
    expect(all.singleWhere((s) => s.id == sense.id).gloss, '举止端正');
    final selected = (await t.runAsync(() => AppServices.words.sensesOf(word.id)))!;
    expect(selected.single.source, 'manual');
    expect(selected.single.gloss, '表现得体');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });

  testWidgets('collection menus open on keyboard focus, keep multiple choices and create items', (t) async {
    desktop(t);
    final a = (await t.runAsync(() => AppServices.wordbooks.createWordbook('词书甲')))!;
    final b = (await t.runAsync(() => AppServices.wordbooks.createWordbook('词书乙')))!;
    await t.pumpWidget(const MaterialApp(home: AddWordDialog(initialHeadword: 'selection-word')));
    await settle(t);
    final book = find.byKey(const ValueKey('select-词书'));
    t.widget<OutlinedButton>(book).focusNode!.requestFocus();
    await settle(t);
    expect(find.text('词书甲'), findsOneWidget);
    await t.tap(find.text('词书甲'));
    await settle(t);
    await t.tap(find.text('词书乙'));
    await settle(t);
    await t.tap(find.text('完成，选择场景'));
    await settle(t);
    expect(find.text('完成并保存'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    await t.tap(find.byTooltip('新建词书'));
    await settle(t);
    await t.enterText(find.byType(TextField).last, '新建词书丙');
    await t.tap(find.text('创建'));
    await settle(t);
    expect(find.textContaining('新建词书丙'), findsOneWidget);
    await t.tap(find.byTooltip('新建场景'));
    await settle(t);
    await t.enterText(find.byType(TextField).last, '测试场景');
    await t.tap(find.text('创建'));
    await settle(t);
    await t.tap(find.widgetWithText(FilledButton, '保存'));
    await settle(t);
    final word = (await t.runAsync(() => AppServices.words.findByNormalized('selection-word')))!;
    final entries = await t.runAsync(() => AppServices.wordbooks.wordsOfWordbook(a.id));
    final other = await t.runAsync(() => AppServices.wordbooks.wordsOfWordbook(b.id));
    expect(entries!.map((w) => w.id), contains(word.id));
    expect(other!.map((w) => w.id), contains(word.id));
    expect((await t.runAsync(() => AppServices.wordbooks.tagsOf(word.id)))!.single.name, '测试场景');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });

  testWidgets('compact mastery saves and relation libraries open fullscreen windows', (t) async {
    desktop(t);
    final word = (await t.runAsync(() => AppServices.words.addPersonalWord('status-word')))!;
    await t.pumpWidget(MaterialApp(home: WordDetailScreen(word: word)));
    await settle(t);
    expect(find.text('最近学习'), findsNothing);
    await t.tap(find.byKey(const ValueKey('word-status-button')));
    await settle(t);
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('已掌握').last);
    await settle(t);
    await t.tap(find.text('关闭'));
    await settle(t);
    expect(find.text('学习状态 · 掌握较好 ›'), findsOneWidget);
    expect(await t.runAsync(() => AppServices.study.selfMastery(word.id)), 'mastered');
    final derivation = find.byKey(const ValueKey('header-derivations'));
    await t.tap(find.descendant(of: derivation, matching: find.widgetWithText(OutlinedButton, '放大')));
    await settle(t);
    expect(t.widget<Dialog>(find.byType(Dialog)).insetPadding, EdgeInsets.zero);
    await t.tap(find.text('关闭'));
    await settle(t);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
}
