import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/core/windows_speech.dart';
import 'package:english_vocab/src/data/repositories/article_repository.dart';
import 'package:english_vocab/src/data/repositories/article_links_repository.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/learning/reading_recommender.dart';
import 'package:english_vocab/src/learning/srs.dart';
import 'package:english_vocab/src/ui/ai_context_panel.dart';
import 'package:english_vocab/src/ui/sentence_speech_controls.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'package:english_vocab/src/ui/article_reading_text.dart';
import 'package:english_vocab/src/ui/learning_screen.dart';
import 'package:english_vocab/src/ui/study_components.dart';

import 'articles_ui_test.dart' show settle;
import 'test_db.dart';

const sentence = 'Although it was raining, we continued our walk.';
const analysis = {
  'backbone': 'we continued our walk',
  'parts': [
    {
      'text': 'Although it was raining',
      'role': '让步状语从句',
      'explanation': '说明让步关系',
    },
    {'text': 'we continued our walk', 'role': '主句', 'explanation': '主语、谓语及宾语'},
  ],
  'difficulties': ['Although 表示尽管'],
  'translation': '尽管在下雨，我们仍继续散步。',
};
http.Response response(Map payload) => http.Response(
  jsonEncode(payload),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
const api = AiApiConfig(
  baseUrl: 'https://api.deepseek.com',
  model: 'deepseek-flash',
  apiKey: 'test-token',
);

void main() {
  test('sentence analysis shares transports, preserves exact input and disables DeepSeek thinking', () async {
    for (final cloud in [false, true]) {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body);
        expect(jsonDecode(body['messages'][1]['content']), {
          'sentence': sentence,
        });
        expect(body['stream'], false);
        if (cloud) {
          expect(body['thinking'], {'type': 'disabled'});
          expect(body['max_tokens'], 1536);
          expect(request.headers['Authorization'], 'Bearer test-token');
          return response({
            'choices': [
              {
                'message': {'content': jsonEncode(analysis)},
              },
            ],
          });
        }
        expect(body['options']['num_predict'], 1536);
        expect(request.headers.containsKey('Authorization'), false);
        return response({
          'message': {'content': jsonEncode(analysis)},
        });
      });
      final result = await ReadingRecommender(client)
          .analyseSentence('local', sentence, api: cloud ? api : null);
      expect(result.backbone, 'we continued our walk');
      expect(result.parts.length, 2);
      expect(result.translation, analysis['translation']);
      client.close();
    }
  });
  test(
    'invalid or invented sentence structures cannot become an analysis',
    () async {
      for (final bad in [
        {},
        {...analysis, 'parts': []},
        {
          ...analysis,
          'parts': [
            {'text': 'Invented words', 'role': '主句', 'explanation': '错误'},
          ],
        },
        {...analysis, 'translation': ''},
        {
          ...analysis,
          'difficulties': [''],
        },
      ]) {
        final client = MockClient(
          (_) async => response({
            'message': {'content': jsonEncode(bad)},
          }),
        );
        await expectLater(
          ReadingRecommender(client).analyseSentence('local', sentence),
          throwsFormatException,
        );
        client.close();
      }
    },
  );
  test('empty or oversized analysis input never sends a request', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return response({});
    });
    for (final input in ['', List.filled(2001, 'a').join()]) {
      await expectLater(
        ReadingRecommender(client).analyseSentence('local', input),
        throwsA(isA<AiRequestException>()),
      );
    }
    expect(calls, 0);
    client.close();
  });
  test('truncated context responses produce an actionable error', () async {
    final client = MockClient(
      (_) async => response({
        'choices': [
          {
            'finish_reason': 'length',
            'message': {'content': '{"meaning":"河岸"}'},
          },
        ],
      }),
    );
    await expectLater(
      ReadingRecommender(client)
          .explainContext('ignored', 'bank', 'A bank.', api: api),
      throwsA(
        isA<AiRequestException>().having(
          (e) => e.message,
          'message',
          contains('不完整'),
        ),
      ),
    );
    client.close();
  });
  test('speech stop and restart affect only the owned playback', () async {
    final exits = <Completer<int>>[];
    var stops = 0;
    final speech = WindowsSpeechController(
      start: (text, british, slow) async {
        expect(text, contains('walk'));
        final exit = Completer<int>();
        exits.add(exit);
        return SpeechProcess(exit.future, () {
          stops++;
          if (!exit.isCompleted) exit.complete(-1);
        });
      },
    );
    final first = speech.speak(sentence, slow: true, british: true);
    await Future<void>.delayed(Duration.zero);
    expect(speech.playing, true);
    speech.stop();
    expect(await first, false);
    expect(stops, 1);
    final second = speech.speak(sentence);
    await Future<void>.delayed(Duration.zero);
    exits.last.complete(0);
    expect(await second, true);
    expect(speech.playing, false);
    speech.dispose();
    expect(stops, 1);
  });
  test(
    'closing speech while process startup is pending kills late playback',
    () async {
      final pending = Completer<SpeechProcess>();
      var stops = 0;
      final speech = WindowsSpeechController(
        start: (_, __, ___) => pending.future,
      );
      final playing = speech.speak(sentence);
      speech.dispose();
      pending.complete(
        SpeechProcess(Future.value(0), () {
          stops++;
        }),
      );
      expect(await playing, false);
      expect(stops, 1);
    },
  );
  test('missing voice and process failures restore idle state', () async {
    for (final code in [3, 1]) {
      final speech = WindowsSpeechController(
        start: (_, __, ___) async => SpeechProcess(Future.value(code), () {}),
      );
      if (code == 3) {
        expect(await speech.speak(sentence), false);
      } else {
        await expectLater(speech.speak(sentence), throwsStateError);
      }
      expect(speech.playing, false);
      speech.dispose();
    }
  });
  testWidgets(
    'speech controls pass accent and rate, stop on close and tolerate a missing voice',
    (t) async {
      var stopped = 0;
      final exit = Completer<int>();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SentenceSpeechControls(
              text: sentence,
              starter: (text, british, slow) async {
                expect(text, sentence);
                expect(slow, true);
                expect(british, false);
                return SpeechProcess(exit.future, () {
                  stopped++;
                  if (!exit.isCompleted) exit.complete(-1);
                });
              },
            ),
          ),
        ),
      );
      await t.tap(find.text('慢速'));
      await t.pump();
      await t.tap(find.text('朗读选句'));
      await t.pump();
      expect(
        t
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '停止朗读'))
            .onPressed,
        isNotNull,
      );
      await t.pumpWidget(const SizedBox());
      await t.pump();
      expect(stopped, 1);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SentenceSpeechControls(
              text: sentence,
              starter: (_, __, ___) async =>
                  SpeechProcess(Future.value(3), () {}),
            ),
          ),
        ),
      );
      await t.tap(find.text('朗读选句'));
      await t.pump();
      expect(find.textContaining('本机缺少'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'SRS interval preview uses scheduler without mutating original state',
    (t) async {
      final state = SrsState(intervalDays: 4, repetitions: 2);
      final before = state.toJson();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SrsRatingButton(
              rating: 'again',
              state: state,
              isNew: false,
              scheduler: SimpleSrsScheduler(),
              onPressed: () {},
            ),
          ),
        ),
      );
      expect(find.text('约 10分钟后'), findsOneWidget);
      expect(state.toJson(), before);
      await t.pumpWidget(const SizedBox());
    },
  );
  test('review contexts merge anchor and usage, deduplicate and exclude stale or deleted data', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db),
        articles = ArticleRepository(db),
        links = ArticleLinksRepository(db);
    final word = await words.addPersonalWord('walk');
    final article = await articles.create('Rain', sentence);
    final start = sentence.indexOf('walk');
    await links.link(
      article.id,
      word.id,
      start: start,
      end: start + 4,
      text: 'walk',
      revision: article.revision,
    );
    await links.appendUsage(
      article.id,
      word.id,
      'word',
      0,
      sentence.length,
      sentence,
      article.revision,
    );
    expect((await links.readingContexts(word.id)).single.sentence, sentence);
    await db.update(
      'article',
      {'body': 'Changed completely.'},
      where: 'id=?',
      whereArgs: [article.id],
    );
    expect(await links.readingContexts(word.id), isEmpty);
    await db.update(
      'article',
      {'body': sentence, 'deleted': 1},
      where: 'id=?',
      whereArgs: [article.id],
    );
    expect(await links.readingContexts(word.id), isEmpty);
    await db.update(
      'article',
      {'deleted': 0},
      where: 'id=?',
      whereArgs: [article.id],
    );
    await db.update(
      'word',
      {'deleted': 1},
      where: 'id=?',
      whereArgs: [word.id],
    );
    expect(await links.readingContexts(word.id), isEmpty);
  });

  group('reader and SRS flow', () {
    late Directory data;
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      data = await Directory.systemTemp.createTemp('reading-four-');
      await AppServices.init(dataDirectory: data.path);
      await AppServices.dailyBackupStatus;
    });
    tearDownAll(() async {
      await AppServices.db.close();
      await data.delete(recursive: true);
    });
    testWidgets(
      'sentence controls are reached from the source selection without editing text',
      (t) async {
        t.view.physicalSize = const Size(1400, 1000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final article = await t.runAsync(
          () => AppServices.articles.create('Sentence reader', sentence),
        );
        await t.pumpWidget(
          MaterialApp(home: ArticlesScreen(initialArticleId: article!.id)),
        );
        await settle(t);
        final reader = t.widget<ArticleReadingText>(
          find.byType(ArticleReadingText).first,
        );
        reader.onAction(
          'analyse',
          TextSelection(baseOffset: 0, extentOffset: sentence.length),
        );
        await settle(t);
        expect(find.text('长难句解析'), findsOneWidget);
        expect(find.byType(AiContextPanel), findsOneWidget);
        await t.tap(find.text('继续阅读'));
        await settle(t);
        reader.onAction(
          'speak',
          TextSelection(baseOffset: 0, extentOffset: sentence.length),
        );
        await settle(t);
        expect(find.text('选句朗读'), findsOneWidget);
        expect(find.byType(SentenceSpeechControls), findsOneWidget);
        await t.tap(find.text('继续阅读'));
        await settle(t);
        final saved = await t.runAsync(
          () => AppServices.articles.get(article.id),
        );
        expect(saved!.body, sentence);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await settle(t);
      },
    );
    testWidgets(
      'review reveals original context, returns to source and persists a due rating',
      (t) async {
        t.view.physicalSize = const Size(1200, 1000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final word = await t.runAsync(
          () => AppServices.words.addPersonalWord('walk'),
        );
        final article = await t.runAsync(
          () => AppServices.articles.create('Review source', sentence),
        );
        await t.runAsync(
          () => AppServices.articleLinks.link(
            article!.id,
            word!.id,
            start: sentence.indexOf('walk'),
            end: sentence.indexOf('walk') + 4,
            text: 'walk',
            revision: article.revision,
          ),
        );
        await t.pumpWidget(
          MaterialApp(home: StudySessionScreen(words: [word!])),
        );
        await settle(t);
        expect(find.text(sentence), findsNothing);
        await t.ensureVisible(find.text('显示答案'));
        await t.tap(find.text('显示答案'));
        await settle(t);
        expect(find.text(sentence), findsOneWidget);
        await t.ensureVisible(find.text('返回原文 · Review source'));
        await settle(t);
        await t.tap(find.text('返回原文 · Review source'));
        await settle(t);
        expect(find.byType(ArticlesScreen), findsOneWidget);
        final nav = t.state<NavigatorState>(find.byType(Navigator).first);
        await nav.maybePop();
        await settle(t);
        await t.ensureVisible(find.text('忘记了'));
        await settle(t);
        await t.tap(find.text('忘记了'));
        await settle(t);
        final card = await t.runAsync(() => AppServices.study.cardOf(word.id));
        final minutes = DateTime.fromMillisecondsSinceEpoch(card!.dueAt!)
            .difference(DateTime.now())
            .inMinutes;
        expect(minutes, inInclusiveRange(8, 10));
        expect(find.textContaining('已完成 1'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await settle(t);
      },
    );
  });
}
