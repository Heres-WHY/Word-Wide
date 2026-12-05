import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:english_vocab/src/ui/quiz_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/app.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/ui/learning_screen.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';

Future<void> settleData(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 70)));
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.pumpAndSettle();
}

void main() {
  late Directory profile;
  late List<Word> words;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    profile = await Directory.systemTemp.createTemp('word-wide-ui-test-');
    await AppServices.init(dataDirectory: profile.path);
    await AppServices.dailyBackupStatus;
    await AppServices.db.rawInsert(
        "INSERT OR REPLACE INTO user_settings(key,value) VALUES ('home_setup_seen','1')");
    await AppServices.db.rawInsert(
        "INSERT OR REPLACE INTO user_settings(key,value) VALUES ('text_scale','1.3')");
    words = [];
    for (final item in [
      ('apple', '苹果'),
      ('banana', '香蕉'),
      ('cat', '猫'),
      ('dog', '狗')
    ]) {
      final word = await AppServices.words.addPersonalWord(item.$1);
      words.add(word);
      await AppServices.words.addSense(
          Sense(id: newId(), wordId: word.id, pos: 'n.', gloss: item.$2));
    }
    final family = await AppServices.relations.createFamily('UI 测试词族');
    await AppServices.relations.addMember(family.id, words[0].id);
    await AppServices.relations.addMember(family.id, words[1].id);
    await AppServices.relations.addRelation(
        fromWordId: words[0].id, toWordId: words[1].id, type: 'derivation');
    await AppServices.relations.addRelation(
        fromWordId: words[0].id, toWordId: words[2].id, type: 'synonym');
    final book = await AppServices.wordbooks.createWordbook('UI 测试词书');
    for (final word in words) {
      await AppServices.wordbooks.addEntry(book.id, word.id);
    }
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await profile.delete(recursive: true);
  });

  testWidgets('all second-level pages render in desktop and narrow windows',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final size in [
      const Size(1280, 850),
      const Size(430, 850),
      const Size(320, 700)
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(const VocabApp());
      await settleData(tester);
      final navigator =
          tester.state<NavigatorState>(find.byType(Navigator).first);
      for (final route in [
        '/vocabulary',
        '/wordbooks',
        '/families',
        '/learning',
        '/reading',
        '/stats',
        '/data',
        '/recycle',
        '/settings'
      ]) {
        navigator.pushNamed(route);
        await settleData(tester);
        expect(tester.takeException(), isNull, reason: '$route at $size');
        if(route == '/settings') {
          final labels=['字体设置','文字大小','主题色','外观','释义来源默认顺序'];
          final tops=labels.map((label)=>tester.getTopLeft(find.text(label).first).dy).toList();
          for(var i=1;i<tops.length;i++) { expect(tops[i],greaterThan(tops[i-1]),reason:'Appearance settings must stay together'); }
        }

        navigator.pop();
        await settleData(tester);
        expect(tester.takeException(), isNull,
            reason: 'back from $route at $size');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
      'four-choice feedback stays visible until next and stores one answer',
      (tester) async {
    tester.view.physicalSize = const Size(430, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
        MaterialApp(home: QuizScreen(words: words, questionLimit: 1)));
    await settleData(tester);
    expect(find.byType(QuizOptionCard), findsNWidgets(4));
    await tester.tap(find.byKey(const ValueKey('quiz-option-0')));
    await settleData(tester);
    expect(find.text('确认答案'), findsNothing);
    expect(find.textContaining('正确释义：'), findsOneWidget);
    expect(find.text('查看结果'), findsOneWidget);
    await tester.ensureVisible(find.text('查看结果'));
    await tester.tap(find.text('查看结果'));
    await settleData(tester);
    expect(find.text('再练一次'), findsOneWidget);
    final attempts =
        await tester.runAsync(() => AppServices.db.query('quiz_attempt'));
    expect(attempts!.length, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('study card shows pronunciation controls and can reveal meanings',
      (tester) async {
    tester.view.physicalSize = const Size(430, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
        MaterialApp(home: StudySessionScreen(words: [words.first])));
    await settleData(tester);
    expect(find.text('英式'), findsOneWidget);
    expect(find.text('美式'), findsOneWidget);
    await tester.ensureVisible(find.text('显示答案'));
    await tester.tap(find.text('显示答案'));
    await settleData(tester);
    expect(find.textContaining('苹果'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets('back from a note flushes the latest text before leaving',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
        navigatorKey: key, home: const Scaffold(body: Text('return-home'))));
    key.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => WordDetailScreen(word: words.first)));
    await settleData(tester);
    final editor = find.byWidgetPredicate((w) =>
        w is TextField &&
        w.decoration?.hintText == '在这里整理这个单词的用法库，支持 Markdown 语法…');
    await tester.scrollUntilVisible(editor, 500,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(
        editor, 'Latest note including its final character Z');
    await key.currentState!.maybePop();
    await settleData(tester);
    expect(find.text('return-home'), findsOneWidget);
    final note =
        await tester.runAsync(() => AppServices.words.noteOf(words.first.id));
    expect(note!.markdown, 'Latest note including its final character Z');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
      '2x2 options submit once by numeric key and skip remains ungraded',
      (tester) async {
    tester.view.physicalSize = const Size(800, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final before =
        await tester.runAsync(() => AppServices.db.query('quiz_attempt'));
    await tester.pumpWidget(
        MaterialApp(home: QuizScreen(words: words, questionLimit: 2)));
    await settleData(tester);
    final a = tester.getRect(find.byKey(const ValueKey('quiz-option-0')));
    final b = tester.getRect(find.byKey(const ValueKey('quiz-option-1')));
    final c = tester.getRect(find.byKey(const ValueKey('quiz-option-2')));
    expect(a.top, b.top);
    expect(b.left, greaterThan(a.left));
    expect(c.top, greaterThan(a.top));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await settleData(tester);
    expect(find.textContaining('正确释义：'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await settleData(tester);
    final answered =
        await tester.runAsync(() => AppServices.db.query('quiz_attempt'));
    expect(answered!.length, before!.length + 1);
    await tester.ensureVisible(find.text('下一题'));
    await tester.tap(find.text('下一题'));
    await settleData(tester);
    await tester.ensureVisible(find.text('跳过'));
    await tester.tap(find.text('跳过'));
    await settleData(tester);
    expect(find.textContaining('跳过 1 题'), findsOneWidget);
    final after =
        await tester.runAsync(() => AppServices.db.query('quiz_attempt'));
    expect(after!.length, answered.length);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('ABCD keys submit once and skip remains ungraded',
      (tester) async {
    tester.view.physicalSize = const Size(800, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final before =
        await tester.runAsync(() => AppServices.db.query('quiz_attempt'));
    await tester.pumpWidget(
        MaterialApp(home: QuizScreen(words: words, questionLimit: 2)));
    await settleData(tester);
    final a = tester.getRect(find.byKey(const ValueKey('quiz-option-0')));
    final b = tester.getRect(find.byKey(const ValueKey('quiz-option-1')));
    final c = tester.getRect(find.byKey(const ValueKey('quiz-option-2')));
    expect(a.top, b.top);
    expect(b.left, greaterThan(a.left));
    expect(c.top, greaterThan(a.top));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await settleData(tester);
    expect(find.textContaining('正确释义：'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await settleData(tester);
    final answered =
        await tester.runAsync(() => AppServices.db.query('quiz_attempt'));
    expect(answered!.length, before!.length + 1);
    await tester.ensureVisible(find.text('下一题'));
    await tester.tap(find.text('下一题'));
    await settleData(tester);
    await tester.ensureVisible(find.text('跳过'));
    await tester.tap(find.text('跳过'));
    await settleData(tester);
    expect(find.textContaining('跳过 1 题'), findsOneWidget);
    final after =
        await tester.runAsync(() => AppServices.db.query('quiz_attempt'));
    expect(after!.length, answered.length);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
      'long Chinese options wrap with consistent YaHei font at narrow widths',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const longMeaning =
        '表示祝贺、道贺，以及对他人取得成就或遇到喜事时表达高兴和美好祝愿的用语；这是一段需要自然换行的较长中文释义。';
    for (final width in [320.0, 800.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(MaterialApp(
          home: MediaQuery(
              data: MediaQueryData(
                  size: Size(width, 800),
                  textScaler: const TextScaler.linear(1.3)),
              child: QuizStage(index: 1, total: 7, children: [
                const Text('congratulation', style: TextStyle(fontSize: 40)),
                QuizOptionCard(
                    letter: 'D',
                    text: longMeaning,
                    selected: true,
                    submitted: false,
                    correct: false,
                    onTap: () {}),
              ]))));
      await tester.pumpAndSettle();
      final text = tester.widget<Text>(find.text(longMeaning));
      expect(text.style!.fontFamily, isNull);
      expect(text.style!.height, 1.6);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('next question resets the answer-card scroll position',
      (tester) async {
    tester.view.physicalSize = const Size(430, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
        MaterialApp(home: QuizScreen(words: words, questionLimit: 2)));
    await settleData(tester);
    await tester.tap(find.byKey(const ValueKey('quiz-option-0')));
    await settleData(tester);
    await tester.ensureVisible(find.text('下一题'));
    await tester.tap(find.text('下一题'));
    await settleData(tester);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scroll.position.pixels, 0);
    expect(find.text('检测 2/2'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
      'detail has two information panels and independent family and word notes',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final width in [1280.0, 430.0]) {
      tester.view.physicalSize = Size(width, 1000);
      await tester
          .pumpWidget(MaterialApp(home: WordDetailScreen(word: words.first)));
      await settleData(tester);
      expect(find.text('个人笔记'), findsNothing);
      expect(find.text('最近学习'), findsNothing);
      expect(find.text('apple · 主词'), findsOneWidget);
      final statusButton = find.byKey(const ValueKey('word-status-button'));
      await tester.ensureVisible(statusButton);
      await tester.tap(statusButton);
      await settleData(tester);
      for (final label in ['最近学习', '下次复习', '答对次数', '答错次数']) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(find.text('关闭'));
      await settleData(tester);
      if (width > 900) {
        final collection = tester.getRect(find.byKey(const ValueKey('detail-collection')));
        final header = tester.getRect(find.byKey(const ValueKey('detail-header')));
        final examples = tester.getRect(find.byKey(const ValueKey('word-examples')));
        expect(collection.top, greaterThan(header.top));
        expect(collection.bottom, lessThanOrEqualTo(header.bottom));
        expect(examples.top, greaterThan(header.bottom));
      }
      final word = find.byKey(const ValueKey('word-note-editor'));
      final family = find.byKey(const ValueKey('family-note-editor'));
      await tester.scrollUntilVisible(word, 400,
          scrollable: find.byType(Scrollable).first);
      if (width > 900) {
        final left =
            tester.getRect(find.byKey(const ValueKey('word-notes-panel')));
        final right =
            tester.getRect(find.byKey(const ValueKey('family-notes-panel')));
        expect(left.top, right.top);
        expect(left.width, closeTo(right.width, 1));
        expect(right.left, greaterThan(left.left));
      }
      await tester.enterText(word, 'Independent word note at $width');
      await tester.ensureVisible(family);
      await tester.enterText(family, 'Shared family note at $width');
      await tester.pump(const Duration(seconds: 2));
      await settleData(tester);
      final note =
          await tester.runAsync(() => AppServices.words.noteOf(words.first.id));
      final f = await tester
          .runAsync(() => AppServices.relations.familyOf(words.first.id));
      final shared =
          await tester.runAsync(() => AppServices.relations.familyUsage(f!.id));
      expect(note!.markdown, 'Independent word note at $width');
      expect(shared!.markdown, 'Shared family note at $width');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
      'header derivation links work both ways and keep the main-word badge',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester
        .pumpWidget(MaterialApp(home: WordDetailScreen(word: words.first)));
    await settleData(tester);
    await tester.tap(find.widgetWithText(InputChip, 'banana'));
    await settleData(tester);
    expect(find.text('banana'), findsOneWidget);
    expect(find.text('apple · 主词'), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, 'apple · 主词'));
    await settleData(tester);
    expect(find.text('apple'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('relation dialog matches the detail theme and links both ways',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester
        .pumpWidget(MaterialApp(home: WordDetailScreen(word: words.first)));
    await settleData(tester);
    await tester.tap(find.byTooltip('添加近义词'));
    await tester.pumpAndSettle();
    final dialog = tester
        .widget<AlertDialog>(find.byKey(const ValueKey('relation-dialog')));
    expect(dialog.surfaceTintColor, Colors.transparent);
    final scheme =
        Theme.of(tester.element(find.byKey(const ValueKey('relation-dialog'))))
            .colorScheme;
    expect(
        dialog.backgroundColor,
        Color.alphaBlend(
            scheme.primary.withValues(alpha: .03), scheme.surface));
    expect(
        tester
            .widget<SegmentedButton<String>>(
                find.byType(SegmentedButton<String>))
            .selected,
        {'synonym'});
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '建立关联'))
            .onPressed,
        isNull);
    await tester.enterText(
        find.byKey(const ValueKey('relation-headword')), 'apple');
    await tester.pump();
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '建立关联'))
            .onPressed,
        isNull);
    await tester.tap(find.text('派生词').last);
    await tester.enterText(
        find.byKey(const ValueKey('relation-headword')), 'dog');
    await tester.pump();
    await tester.tap(find.text('建立关联'));
    await settleData(tester);
    final forward = await tester
        .runAsync(() => AppServices.relations.outgoing(words.first.id));
    final reverse = await tester
        .runAsync(() => AppServices.relations.outgoing(words.last.id));
    expect(
        forward!
            .any((r) => r.toWordId == words.last.id && r.type == 'derivation'),
        isTrue);
    expect(
        reverse!
            .any((r) => r.toWordId == words.first.id && r.type == 'derivation'),
        isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('three-dot menu follows the white rounded app theme',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const VocabApp());
    await settleData(tester);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(
        builder: (_) => WordDetailScreen(word: words.first)));
    await settleData(tester);
    await tester.tap(find.byTooltip('释义和音标管理'));
    await tester.pumpAndSettle();
    final material = tester.widget<Material>(find
        .ancestor(of: find.text('添加音标'), matching: find.byType(Material))
        .first);
    final theme = Theme.of(tester.element(find.text('添加音标')));
    expect(material.color, theme.colorScheme.surface);
    expect(material.surfaceTintColor, Colors.transparent);
    expect(material.shape, isA<RoundedRectangleBorder>());
    expect(tester.takeException(), isNull);
    nav.pop();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
      'unified word notes retain both old stores and respect later edits',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final legacy = await tester.runAsync(() async {
      final word = await AppServices.words.addPersonalWord('legacy-note-word');
      await AppServices.words.saveNote(word.id, 'Old personal content');
      final usage = await AppServices.relations.wordUsage(word.id);
      await AppServices.relations.saveUsage(usage.id, 'Old independent usage');
      return word;
    });
    await tester.pumpWidget(MaterialApp(home: WordDetailScreen(word: legacy!)));
    await settleData(tester);
    final editor = find.byKey(const ValueKey('word-note-editor'));
    await tester.scrollUntilVisible(editor, 400,
        scrollable: find.byType(Scrollable).first);
    final value = tester.widget<TextField>(editor).controller!.text;
    expect(value, contains('Old personal content'));
    expect(value, contains('Old independent usage'));
    final stored =
        await tester.runAsync(() => AppServices.words.noteOf(legacy.id));
    expect(stored!.markdown, 'Old personal content');
    await tester.enterText(editor, 'User chosen combined note');
    await tester.pump(const Duration(seconds: 2));
    await settleData(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(MaterialApp(home: WordDetailScreen(word: legacy)));
    await settleData(tester);
    await tester.scrollUntilVisible(editor, 400,
        scrollable: find.byType(Scrollable).first);
    expect(tester.widget<TextField>(editor).controller!.text,
        'User chosen combined note');
    final original =
        await tester.runAsync(() => AppServices.relations.wordUsage(legacy.id));
    expect(original!.markdown, 'Old independent usage');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
