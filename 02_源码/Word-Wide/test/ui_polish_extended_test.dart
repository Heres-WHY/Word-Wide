import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/ui/vocabulary_screen.dart';
import 'package:english_vocab/src/ui/wordbooks_screen.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';
import 'package:english_vocab/src/ui/word_table.dart';
import 'package:english_vocab/src/ui/workspace_page.dart';
import 'package:english_vocab/src/ui/dialog_submit.dart';
import 'package:english_vocab/src/ui/review_plan_screen.dart';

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
  late Word word;
  late Wordbook book;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    profile = await Directory.systemTemp.createTemp('word-wide-polish-');
    await AppServices.init(dataDirectory: profile.path);
    await AppServices.dailyBackupStatus;
    word = await AppServices.words.addPersonalWord('polish');
    await AppServices.words
        .addSense(Sense(id: newId(), wordId: word.id, pos: 'v.', gloss: '打磨'));
    await AppServices.words.addSense(
        Sense(id: newId(), wordId: word.id, pos: 'n.', gloss: '光泽', rank: 1));
    book = await AppServices.wordbooks.createWordbook('测试词书');
    await AppServices.wordbooks.addEntry(book.id, word.id);
    final family = await AppServices.relations.createFamily('polish 词族');
    await AppServices.relations.addMember(family.id, word.id);
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await profile.delete(recursive: true);
  });

  testWidgets(
      'vocabulary and book share readable rows and toggle both meaning columns',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final width in [1280.0, 430.0, 320.0]) {
      tester.view.physicalSize = Size(width, 1000);
      for (final screen in <Widget>[
        const VocabularyScreen(),
        WordbookDetailScreen(wordbook: book)
      ]) {
        await tester.pumpWidget(MaterialApp(home: screen));
        await settle(tester);
        expect(find.byType(WordTableRow), findsOneWidget);
        expect(find.text('打磨；光泽'), findsOneWidget);
        await tester.ensureVisible(find.text('隐藏词性和释义'));
        await tester.tap(find.text('隐藏词性和释义'));
        await tester.pumpAndSettle();
        expect(find.text('打磨；光泽'), findsNothing);
        expect(find.text('polish'), findsOneWidget);
        await tester.tap(find.text('显示词性和释义'));
        await tester.pumpAndSettle();
        expect(find.text('打磨；光泽'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    }
  });

  testWidgets('page banner scrolls away with its content', (tester) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: WorkspacePage(
            area: WorkspaceArea.books,
            title: const Text('会滚动的标题'),
            subtitle: '页面内容',
            body: ListView.builder(
                itemCount: 80,
                itemBuilder: (_, i) =>
                    SizedBox(height: 60, child: Text('行 $i'))))));
    await tester.pumpAndSettle();
    expect(find.text('会滚动的标题').hitTestable(), findsOneWidget);
    await tester.drag(find.text('行 3'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('会滚动的标题').hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Enter submits once and multiline editors keep newline unless Ctrl is held',
      (tester) async {
    var saved = 0;
    Future<void> mount({bool multiline = false}) async {
      await tester.pumpWidget(DialogSubmitScope(
          child: MaterialApp(
              home: Builder(
                  builder: (context) => Scaffold(
                      body: TextButton(
                          onPressed: () => showDialog<void>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                      title: const Text('输入'),
                                      content: TextField(
                                          autofocus: true,
                                          maxLines: multiline ? 5 : 1,
                                          onSubmitted: (_) => saved++),
                                      actions: [
                                        FilledButton(
                                            onPressed: () {
                                              saved++;
                                              Navigator.pop(ctx);
                                            },
                                            child: const Text('保存'))
                                      ])),
                          child: const Text('打开')))))));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'hello');
    }

    await mount();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(saved, 1);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await mount(multiline: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(saved, 1);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(saved, 2);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('expanded word and family notes use the same autosaved documents',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: WordDetailScreen(word: word)));
    await settle(tester);
    for (final family in [false, true]) {
      final button = find.byTooltip(family ? '放大词族用法库' : '放大单词用法库');
      await tester.scrollUntilVisible(button, 300,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(
              ValueKey(family ? 'expanded-family-note' : 'expanded-word-note')),
          family ? '共享长笔记' : '本词长笔记');
      await tester.tap(find.byTooltip('关闭'));
      await settle(tester);
    }
    final note = await tester.runAsync(() => AppServices.words.noteOf(word.id));
    final family =
        await tester.runAsync(() => AppServices.relations.familyOf(word.id));
    final shared = await tester
        .runAsync(() => AppServices.relations.familyUsage(family!.id));
    expect(note!.markdown, '本词长笔记');
    expect(shared!.markdown, '共享长笔记');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
      'review charts render at narrow widths and day filtering uses real due dates',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 12);
    final rows = <Map<String, Object?>>[
      {
        'headword': '已到期的词',
        'due_at': now.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
        'srs_data': null
      },
      {
        'headword': '明天的词',
        'due_at': tomorrow.millisecondsSinceEpoch,
        'srs_data': null
      },
    ];
    for (final width in [1280.0, 320.0]) {
      tester.view.physicalSize = Size(width, 1100);
      await tester.pumpWidget(MaterialApp(home: ReviewPlanScreen(rows: rows)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('review-day-${tomorrow.day}')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
          find.text('${tomorrow.month}/${tomorrow.day} 的单词'), 350,
          scrollable: find
              .byWidgetPredicate((w) =>
                  w is Scrollable && w.axisDirection == AxisDirection.down)
              .last);
      expect(find.widgetWithText(ListTile, '明天的词'), findsOneWidget);
      expect(find.widgetWithText(ListTile, '已到期的词'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
}
