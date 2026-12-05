import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/app.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/article_typography.dart';
import 'package:english_vocab/src/ui/word_table.dart';
import 'articles_ui_test.dart' show settle;

void main() {
  late Directory data;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    data = await Directory.systemTemp.createTemp('activity-entries-');
    await AppServices.init(dataDirectory: data.path);
    await AppServices.dailyBackupStatus;
    await AppServices.db.rawInsert(
        "INSERT OR REPLACE INTO user_settings(key,value) VALUES ('home_setup_seen','1')");
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await data.delete(recursive: true);
  });
  test(
      'comment spacing maps selections and cross-paragraph formatting to original source',
      () {
    const body = 'First.\nSecond.\nThird.';
    final d = ArticleDisplay(body, breaks: {6, 14}, breakLines: 2);
    for (var i = 0; i <= body.length; i++) {
      expect(d.sourceOffset(d.displayOffset(i)), i);
    }
    final selection = d.selection(TextSelection(
        baseOffset: d.displayOffset(body.length), extentOffset: 0));
    expect(body.substring(selection.start, selection.end), body);
    final range =
        d.range({'start_pos': 0, 'end_pos': body.length, 'text': body});
    expect(range['text'], d.text);
    expect(d.sourceOffset(7), 6);
  });
  testWidgets(
      'statistics and vocabulary share existing activity and quiz screens',
      (t) async {
    t.view.physicalSize = const Size(1500, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const VocabApp());
    await settle(t);
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    nav.pushNamed('/stats');
    await settle(t);
    for (final entry in [
      ('stats-quiz-history', '检测历史'),
      ('stats-wrong-words', '错词本'),
      ('stats-recent-true', '最近学习 · 全部记录'),
      ('stats-recent-false', '最近添加 · 全部记录'),
    ]) {
      final button = find.byKey(ValueKey(entry.$1));
      await t.ensureVisible(button);
      await t.tap(button);
      await settle(t);
      expect(find.text(entry.$2), findsOneWidget);
      nav.pop();
      await settle(t);
    }
    await t.tap(find.text('阅读'));
    await settle(t);
    expect(find.byKey(const ValueKey('stats-quiz-history')), findsNothing);
    nav.pushNamed('/vocabulary');
    await settle(t);
    for (final studied in [true, false]) {
      final button = find.byKey(ValueKey('vocabulary-recent-$studied'));
      await t.ensureVisible(button);
      await t.tap(button);
      await settle(t);
      expect(
          find.text(studied ? '最近学习 · 全部记录' : '最近添加 · 全部记录'), findsOneWidget);
      nav.pop();
      await settle(t);
    }
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets(
      'part of speech column stays centered for short and compound labels',
      (t) async {
    final word = (await t
        .runAsync(() => AppServices.words.addPersonalWord('alignment')))!;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 1100,
                child: Column(children: [
                  const WordTableHeading(showMeanings: true),
                  for (final pos in ['n', 'adj / n', ''])
                    WordTableRow(
                        word: word,
                        index: 0,
                        info: WordListInfo(pos: pos),
                        showMeanings: true,
                        onTap: () {}),
                ])))));
    await settle(t);
    final heading = t.getCenter(find.text('词性')).dx;
    for (final label in ['n.', 'adj. & n.', '—']) {
      expect(t.getCenter(find.text(label)).dx, closeTo(heading, 1));
    }
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
}
