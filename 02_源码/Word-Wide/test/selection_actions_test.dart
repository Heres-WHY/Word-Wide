import 'dart:ui' show PointerDeviceKind;
import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/ui/article_word_card.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/article_reading_text.dart';

import 'articles_ui_test.dart' show settle;

void main() {
  late Directory data;
  const body = 'We stargaze at night.\n\nThe stars shine.';
  late String article;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    data = await Directory.systemTemp.createTemp('word-popover-');
    await AppServices.init(dataDirectory: data.path);
    await AppServices.dailyBackupStatus;
    await WordRepository.dictionaryEntries();
    final word = await AppServices.words.addPersonalWord('stargaze');
    await AppServices.words.addSense(
      Sense(id: 'star-meaning', wordId: word.id, pos: 'v.', gloss: '仰望星空'),
    );
    article = (await AppServices.articles.create('Popover reader', body)).id;
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await data.delete(recursive: true);
  });
  testWidgets(
    'capsules fit narrow widths and large type; local meanings never trigger AI automatically',
    (t) async {
      t.view.physicalSize = const Size(900, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      const selection = TextSelection(baseOffset: 3, extentOffset: 11);
      var calls = 0;
      final invoked = <String>[];
      for (final width in [180.0, 280.0, 440.0]) {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: MediaQuery(
                    data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
                    child: ArticleWordCard(
                      key: ValueKey(width),
                      text: 'stargaze',
                      sentence: body,
                      selection: selection,
                      clientFactory: () => MockClient((_) async {
                        calls++;
                        return http.Response('{}', 500);
                      }),
                      onAction: (id, range) {
                        expect(range, selection);
                        invoked.add(id);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await settle(t);
        expect(find.text('我的词库'), findsOneWidget);
        expect(find.text('v. 仰望星空'), findsOneWidget);
        expect(find.text('AI 情景释义'), findsOneWidget);
        for (final id in ['analyse', 'speak', 'new']) {
          final button = find.byKey(ValueKey('selection-action-$id'));
          await t.ensureVisible(button);
          await t.tap(button);
        }
        expect(t.takeException(), isNull);
      }
      expect(calls, 0);
      expect(invoked.length, 9);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'missing offline meaning offers AI search with separate general and contextual meanings',
    (t) async {
      await t.runAsync(() async {
        await AppServices.interfacePrefs.set('ai_provider', 'api');
        await AppServices.interfacePrefs.set(
          'ai_api_base_url',
          'https://api.deepseek.com',
        );
        await AppServices.interfacePrefs.set('ai_api_model', 'test');
        AppServices.interfacePrefs.aiApiKey = 'fake-test-key';
      });
      var calls = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArticleWordCard(
              text: 'zzzzmissingword',
              sentence: 'The heaven over my head.',
              selection: const TextSelection(baseOffset: 0, extentOffset: 6),
              onAction: (_, __) {},
              clientFactory: () => MockClient((r) async {
                calls++;
                if (r.url.path.endsWith('/tools/search'))
                  return http.Response(
                    jsonEncode({
                      'results': [
                        {
                          'title': 'Dictionary',
                          'url': 'https://example.org/heaven',
                          'content': 'zzzzmissingword means sky or paradise',
                        },
                      ],
                    }),
                    200,
                    headers: {
                      'content-type': 'application/json; charset=utf-8',
                    },
                  );
                return http.Response(
                  jsonEncode({
                    'choices': [
                      {
                        'message': {
                          'content': jsonEncode({
                            'meaning': 'n.n. 天空；天堂',
                            'context_meaning': 'n. n. 天空',
                            'explanation': '头顶提供语境',
                            'source_ids': [0],
                          }),
                        },
                      },
                    ],
                  }),
                  200,
                  headers: {'content-type': 'application/json; charset=utf-8'},
                );
              }),
            ),
          ),
        ),
      );
      await settle(t);
      expect(calls, 0);
      expect(find.text('AI 查词'), findsOneWidget);
      await t.tap(find.text('AI 查词'));
      await settle(t);
      expect(calls, 2);
      expect(find.text('本词意思 · AI 搜索'), findsOneWidget);
      expect(find.text('情景释义 · AI'), findsOneWidget);
      expect(find.text('n. 天空；天堂'), findsOneWidget);
      expect(find.textContaining('n.n.'), findsNothing);
      expect(find.textContaining('https://example.org/heaven'), findsNothing);
      expect(find.textContaining('检索来源'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'editor popover anchors near selection, preserves source and closes on scroll',
    (t) async {
      t.view.physicalSize = const Size(1600, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.runAsync(
        () => AppServices.interfacePrefs.set('ai_api_model', ''),
      );
      await t.pumpWidget(
        MaterialApp(home: ArticlesScreen(initialArticleId: article)),
      );
      await settle(t);
      await t.tap(find.text('编辑'));
      await settle(t);
      final editor = find.byKey(const ValueKey('article-body-editor'));
      final controller = t.widget<TextField>(editor).controller!;
      await t.tap(editor);
      controller.selection = const TextSelection(
        baseOffset: 3,
        extentOffset: 11,
      );
      await settle(t);
      final card = find.byKey(const ValueKey('article-word-card'));
      expect(card, findsOneWidget);
      expect(
        find.byKey(const ValueKey('article-selection-actions')),
        findsNothing,
      );
      final cardRect = t.getRect(card);
      expect(cardRect.left, greaterThanOrEqualTo(12));
      expect(cardRect.right, lessThanOrEqualTo(1600));
      expect(cardRect.bottom, lessThanOrEqualTo(1000));
      await t.tap(find.text('AI 情景释义'));
      await settle(t);
      // Fake cloud credentials fail safely; local definition and original selection survive.
      expect(
        controller.selection,
        const TextSelection(baseOffset: 3, extentOffset: 11),
      );
      expect(controller.text, body);
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData')
          copied = (call.arguments as Map)['text'] as String;
        if (call.method == 'Clipboard.hasStrings')
          return {'value': copied?.isNotEmpty ?? false};
        if (call.method == 'Clipboard.getData') return {'text': copied ?? ''};
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final region = find.descendant(
        of: card,
        matching: find.byType(SelectableRegion),
      );
      t.widget<SelectableRegion>(region).focusNode!.requestFocus();
      await t.pump();
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyA);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.keyC);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(t);
      expect(copied, contains('仰望星空'));
      expect(copied, contains('stargaze'));
      expect(copied, isNot(body));
      expect(
        controller.selection,
        const TextSelection(baseOffset: 3, extentOffset: 11),
      );
      await t.tap(find.byTooltip('关闭选词卡片'));
      await settle(t);
      expect(card, findsNothing);
      expect(
        controller.selection,
        const TextSelection(baseOffset: 3, extentOffset: 11),
      );
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );
  testWidgets(
    'preview drag finishes before showing card and never changes paragraph width',
    (t) async {
      t.view.physicalSize = const Size(1500, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(home: ArticlesScreen(initialArticleId: article)),
      );
      await settle(t);
      final reader = find.byType(ArticleReadingText).first;
      final selectable = find
          .descendant(of: reader, matching: find.byType(SelectableText))
          .first;
      final bounds = t.getRect(selectable);
      final gesture = await t.startGesture(
        bounds.topLeft + const Offset(30, 12),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(bounds.topLeft + const Offset(120, 12));
      await t.pump();
      expect(find.byKey(const ValueKey('article-word-card')), findsNothing);
      await gesture.up();
      await settle(t);
      expect(find.byKey(const ValueKey('article-word-card')), findsOneWidget);
      expect(t.getRect(selectable), bounds);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );
  testWidgets(
    'popover prefers below, flips above when needed and scrolls only if neither side fits',
    (t) async {
      t.view.physicalSize = const Size(500, 420);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      for (final top in [16.0, 285.0, 190.0]) {
        final controller = TextEditingController(text: 'We stargaze at night.');
        final selection = ValueNotifier(
          const TextSelection.collapsed(offset: -1),
        );
        final scroll = ScrollController();
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReaderSelectionPopover(
                selection: selection,
                scrollController: scroll,
                cardBuilder: (s, close) => ArticleWordCard(
                  text: 'stargaze',
                  sentence: body,
                  selection: s,
                  onClose: close,
                  onAction: (_, __) {},
                ),
                child: SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    children: [
                      SizedBox(height: top),
                      TextField(controller: controller),
                      const SizedBox(height: 800),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final field = find.byType(TextField);
        await t.tap(field);
        controller.selection = const TextSelection(
          baseOffset: 3,
          extentOffset: 11,
        );
        selection.value = controller.selection;
        await settle(t);
        final card = find.byKey(const ValueKey('article-word-card'));
        final rect = t.getRect(card);
        final editable = find.descendant(
          of: field,
          matching: find.byType(EditableText),
        );
        if (top == 16) {
          expect(rect.top, greaterThan(t.getBottomRight(editable).dy));
        } else {
          expect(rect.bottom, lessThan(t.getTopLeft(editable).dy));
        }
        expect(rect.top, greaterThanOrEqualTo(12));
        expect(rect.bottom, lessThanOrEqualTo(408));
        final inner = t
            .widget<SingleChildScrollView>(
              find.descendant(
                of: card,
                matching: find.byType(SingleChildScrollView),
              ),
            )
            .controller!;
        if (top == 190) {
          expect(inner.position.maxScrollExtent, greaterThan(0));
          inner.jumpTo(30);
          await settle(t);
          expect(t.getRect(card), rect);
        } else {
          expect(inner.position.maxScrollExtent, closeTo(0, .1));
        }
        expect(
          controller.selection,
          const TextSelection(baseOffset: 3, extentOffset: 11),
        );
        scroll.jumpTo(20);
        await settle(t);
        expect(card, findsNothing);
        await t.pumpWidget(const SizedBox());
        await settle(t);
        controller.dispose();
        selection.dispose();
        scroll.dispose();
      }
    },
  );
}
