import 'package:flutter/gestures.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/article_reading_text.dart';

import 'article_workflow_ui_test.dart' show settle;

void main() {
  late Directory dir;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('comments-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  testWidgets(
    'paragraph comments persist, expand, underline and safely rebase',
    (t) async {
      var a = (await t.runAsync(
        () => AppServices.articles.create(
          'Comment test',
          'First paragraph.\nSecond paragraph.',
        ),
      ))!;
      Widget view() => MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ArticleReadingText(
                  articleId: a.id,
                  body: a.body,
                  font: 18,
                  anchors: const [],
                  onWord: (_, __) {},
                  onAction: (_, __) {},
                  onSelection: (_) {},
                ),
              ),
            ),
          );
      await t.pumpWidget(view());
      await settle(t);
      await t.tap(find.text('1.'), buttons: kSecondaryMouseButton);
      await settle(t);
      final number = t.getRect(find.text('1.'));
      expect(
        (t.getRect(find.text('添加批注')).left - number.left).abs(),
        lessThan(70),
      );
      await t.tap(find.text('添加批注'));
      await settle(t);
      await t.enterText(find.byType(TextField), 'My comment');
      await t.tap(find.text('保存'));
      await settle(t);
      expect(find.text('My comment'), findsOneWidget);
      expect(
        (await t.runAsync(() => AppServices.db.query('article_comment')))!
            .single['content'],
        'My comment',
      );
      await t.tap(find.text('添加批注'));
      await settle(t);
      await t.enterText(find.byType(TextField), 'Second comment');
      await t.tap(find.text('保存'));
      await settle(t);
      final cards = find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('comment-card-'),
      );
      expect(cards, findsNWidgets(2));
      expect(
        t
                .getTopLeft(
                  find
                      .descendant(
                        of: cards.at(1),
                        matching: find.byType(DecoratedBox),
                      )
                      .first,
                )
                .dy -
            t
                .getBottomLeft(
                  find
                      .descendant(
                        of: cards.at(0),
                        matching: find.byType(DecoratedBox),
                      )
                      .first,
                )
                .dy,
        greaterThanOrEqualTo(12),
      );
      await t.tap(find.text('收起批注'));
      await settle(t);
      expect(find.text('My comment'), findsNothing);
      expect(find.text('Second comment'), findsNothing);
      await t.tap(find.byKey(const ValueKey('paragraph-comments-0')));
      await settle(t);
      expect(find.text('My comment'), findsOneWidget);
      expect(find.text('Second comment'), findsOneWidget);
      final readers = t
          .widgetList<ArticleReadingText>(find.byType(ArticleReadingText))
          .toList();
      expect(readers.single.underline, isFalse);
      final bubble = t.getRect(
        find.byKey(const ValueKey('paragraph-comments-0')),
      );
      final paragraph = t.getRect(find.byType(SelectableText).first);
      expect(bubble.top, lessThan(paragraph.bottom));
      expect(bubble.right, closeTo(paragraph.right, 1));
      await t.tap(find.text("关闭"));
      await settle(t);
      expect(find.byKey(const ValueKey('paragraph-comments-1')), findsNothing);
      await t.tap(find.byKey(const ValueKey('paragraph-comments-0')));
      await settle(t);
      final menu = find.descendant(
          of: cards.first, matching: find.byType(PopupMenuButton<String>));
      await t.tap(menu);
      await settle(t);
      await t.tap(find.text('编辑'));
      await settle(t);
      await t.enterText(find.byType(TextField), 'Edited comment');
      await t.tap(find.text('保存'));
      await settle(t);
      expect(find.text('Edited comment'), findsOneWidget);
      await t.tap(menu);
      await settle(t);
      await t.tap(find.text('删除'));
      await settle(t);
      expect(find.text('My comment'), findsNothing);
      expect(find.text('Second comment'), findsOneWidget);
      expect(
          (await t.runAsync(() => AppServices.db.query('article_comment')))!
              .length,
          1);
      await t.tap(find.text('关闭'));
      await settle(t);
      a = (await t.runAsync(
        () => AppServices.articles.save(a, a.title, 'Inserted.\n' + a.body),
      ))!;
      final r = (await t.runAsync(
        () => AppServices.db.query('article_comment'),
      ))!
          .first;
      expect(r['start_pos'], 10);
      expect(r['status'], 'active');
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );
  testWidgets('paragraph end badges reserve space before following paragraphs',
      (t) async {
    const body =
        'Alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron.\nNext paragraph remains selectable.';
    final a = (await t
        .runAsync(() => AppServices.articles.create('Tail layout', body)))!;
    final end = body.indexOf('\n');
    await t.runAsync(() => AppServices.db.insert('article_comment', {
          'id': 'tail-layout-comment',
          'article_id': a.id,
          'start_pos': 0,
          'end_pos': end,
          'text': body.substring(0, end),
          'content': 'Tail note',
          'status': 'active',
          'created_at': 1,
        }));
    t.view.physicalSize = const Size(1200, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    var wrapped = false, inline = false;
    for (final width in [260.0, 345.0, 900.0]) {
      for (final font in [10.0, 14.0, 32.0]) {
        await t.pumpWidget(MaterialApp(
            home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(1.3)),
                child: Scaffold(
                    body: Align(
                        alignment: Alignment.topLeft,
                        child: SizedBox(
                            width: width,
                            child: ArticleReadingText(
                              key: ValueKey('$width-$font'),
                              formats: font == 10
                                  ? [
                                      {
                                        'status': 'active',
                                        'kind': 'size',
                                        'value': '8',
                                        'start_pos': 0,
                                        'end_pos': body.length,
                                        'text': body
                                      }
                                    ]
                                  : const [],
                              articleId: a.id,
                              body: body,
                              font: font,
                              lineHeight: 1.4,
                              anchors: const [],
                              onWord: (_, __) {},
                              onAction: (_, __) {},
                              onSelection: (_) {},
                            )))))));
        await settle(t);
        final badge =
            t.getRect(find.byKey(const ValueKey('paragraph-comments-0')));
        final editor =
            t.state<EditableTextState>(find.byType(EditableText).first);
        final render = editor.renderEditable;
        final shown = editor.widget.controller.text;
        wrapped |= shown.length > body.length;
        inline |= shown.length == body.length;
        expect(badge.right,
            closeTo(render.localToGlobal(Offset(render.size.width, 0)).dx, 1));
        for (var i = 0; i < shown.length; i++) {
          if (shown[i].trim().isEmpty) continue;
          for (final box in render.getBoxesForSelection(
              TextSelection(baseOffset: i, extentOffset: i + 1))) {
            final glyph = box.toRect().shift(render.localToGlobal(Offset.zero));
            expect(badge.overlaps(glyph), isFalse,
                reason:
                    'badge overlaps character $i at width $width font $font');
          }
        }
        await t.tap(find.byKey(const ValueKey('paragraph-comments-0')));
        await settle(t);
        expect(find.text('Tail note'), findsOneWidget);
        await t.tap(find.text('关闭'));
        await settle(t);
        expect(t.takeException(), isNull);
      }
    }
    expect(wrapped, isTrue);
    expect(inline, isTrue);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets(
    'badge follows actual rendered caret with fallback fonts and wrapping',
    (t) async {
      const body =
          'That is also why our modern classification system lists stars from hottest to coolest via letters O, B, A, F, G, K and M.';
      for (final width in [300.0, 700.0]) {
        for (final font in ['Georgia', 'Microsoft YaHei']) {
          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    child: ArticleReadingText(
                      body: body,
                      font: 24,
                      family: font,
                      numberParagraphs: false,
                      anchors: const [],
                      formats: const [],
                      trailingComment: const SizedBox(
                        key: ValueKey('test-tail'),
                        width: 48,
                        height: 26,
                      ),
                      onWord: (_, __) {},
                      onAction: (_, __) {},
                      onSelection: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await settle(t);
          final editor = t.state<EditableTextState>(
            find.byType(EditableText).first,
          );
          final render = editor.renderEditable;
          final caret = render.getLocalRectForCaret(
            const TextPosition(offset: body.length),
          );
          final end = render.localToGlobal(caret.bottomRight);
          final bubble = t.getRect(find.byKey(const ValueKey('test-tail')));
          expect(bubble.left >= end.dx + 5 || bubble.top >= end.dy, isTrue);
          expect(t.takeException(), isNull);
        }
      }
    },
  );
}
