import 'package:english_vocab/src/core/ai_credentials.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:english_vocab/src/core/interface_preferences.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/learning/reading_recommender.dart';
import 'package:english_vocab/src/ui/ai_context_panel.dart';
import 'package:english_vocab/src/ui/reading_screen.dart';

import 'articles_ui_test.dart' show settle;

const config = AiApiConfig(
  baseUrl: 'https://example.invalid/v1/',
  model: 'chat-model',
  apiKey: 'test-session-token',
);
http.Response answer() => http.Response(
  jsonEncode({
    'choices': [
      {
        'message': {
          'content': jsonEncode({
            'meaning': '河岸',
            'part_of_speech': 'n.',
            'reason': 'river提供语境',
            'sentence_zh': '他坐在河岸上。',
          }),
        },
      },
    ],
  }),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test(
    'API reuses exact context and JSON schema with bearer authentication',
    () async {
      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://example.invalid/v1/chat/completions',
        );
        expect(request.headers['Authorization'], 'Bearer test-session-token');
        expect(request.followRedirects, isFalse);
        final body = jsonDecode(request.body);
        expect(body['model'], 'chat-model');
        expect(body['response_format'], {'type': 'json_object'});
        expect(body['max_tokens'], 512);
        expect(body.containsKey('options'), isFalse);
        expect(jsonDecode(body['messages'][1]['content']), {
          'word': 'bank',
          'sentence': 'He sat on the river bank.',
        });
        return answer();
      });
      final result = await ReadingRecommender(client).explainContext(
        'ignored',
        'bank',
        'He sat on the river bank.',
        api: config,
      );
      expect(result.meaning, '河岸');
      expect(result.sentenceZh, '他坐在河岸上。');
      client.close();
    },
  );
  test(
    'API endpoints retain provider prefixes and accept complete endpoints',
    () {
      for (final base in [
        'https://example.invalid/v1',
        'https://example.invalid/v1/',
        'https://example.invalid/v1/chat/completions',
      ]) {
        expect(
          AiApiConfig(
            baseUrl: base,
            model: 'x',
            apiKey: 'x',
          ).endpoint.toString(),
          'https://example.invalid/v1/chat/completions',
        );
      }
      expect(
        const AiApiConfig(
          baseUrl: 'https://example.invalid',
          model: 'x',
          apiKey: 'x',
        ).endpoint.path,
        '/chat/completions',
      );
    },
  );
  test(
    'invalid addresses and missing credentials fail before any network call',
    () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return answer();
      });
      for (final base in [
        'http://example.invalid',
        'file:///tmp/x',
        'https://user:pass@example.invalid',
        'https://example.invalid?key=secret',
        '',
      ]) {
        await expectLater(
          ReadingRecommender(client).explainContext(
            'x',
            'a',
            'A.',
            api: AiApiConfig(baseUrl: base, model: 'x', apiKey: 'x'),
          ),
          throwsA(isA<AiRequestException>()),
        );
      }
      await expectLater(
        ReadingRecommender(client).explainContext(
          'x',
          'a',
          'A.',
          api: const AiApiConfig(
            baseUrl: 'https://example.invalid',
            model: 'x',
            apiKey: '',
          ),
        ),
        throwsA(isA<AiRequestException>()),
      );
      expect(calls, 0);
      client.close();
    },
  );
  test(
    'provider errors stay useful without exposing response bodies or secrets',
    () async {
      for (final status in [401, 403, 429, 400, 404, 500, 302]) {
        final client = MockClient(
          (_) async => http.Response('test-session-token secret-body', status),
        );
        try {
          await ReadingRecommender(client)
              .explainContext('x', 'a', 'A.', api: config);
          fail('Expected failure');
        } on AiRequestException catch (e) {
          expect(e.message, contains('$status'));
          expect(e.message, isNot(contains('test-session-token')));
          expect(e.message, isNot(contains('secret-body')));
        }
        client.close();
      }
    },
  );
  test(
    'malformed, blank and missing API meanings do not become suggestions',
    () async {
      for (final body in [
        '{}',
        '{"choices":[]}',
        'not-json',
        '{"choices":[{"message":{"content":"{}"}}]}',
        '{"choices":[{"message":{"content":" "}}]}',
      ]) {
        final client = MockClient((_) async => http.Response(body, 200));
        await expectLater(
          ReadingRecommender(client)
              .explainContext('x', 'a', 'A.', api: config),
          throwsFormatException,
        );
        client.close();
      }
    },
  );

  test('local calls never receive the session API key', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), 'http://127.0.0.1:11434/api/chat');
      expect(request.headers.containsKey('Authorization'), isFalse);
      final body = jsonDecode(request.body);
      expect(body['format'], 'json');
      expect(body.containsKey('response_format'), isFalse);
      return http.Response(
        jsonEncode({
          'message': {
            'content': jsonEncode({'meaning': 'n.n. 河岸','part_of_speech':'n.n.'}),
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    expect(
      (await ReadingRecommender(
        client,
      ).explainContext('local-model', 'bank', 'A river bank.')).meaning,
      '河岸',
    );
    client.close();
  });

  group('AI management and lookup', () {
    late Directory data;
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      data = await Directory.systemTemp.createTemp('ai-api-test-');
      await AppServices.init(
        dataDirectory: data.path,
        aiKeyStore: MemoryAiKeyStore(),
      );
      await AppServices.dailyBackupStatus;
    });
    tearDownAll(() async {
      await AppServices.db.close();
      await data.delete(recursive: true);
    });
    testWidgets(
      'saved API configuration drives lookup without putting the plaintext key in the database',
      (t) async {
        t.view.physicalSize = const Size(1500, 1300);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        var calls = 0;
        final client = MockClient((request) async {
          calls++;
          return answer();
        });
        await t.pumpWidget(
          MaterialApp(home: AiManagementScreen(client: client)),
        );
        await settle(t);
        await t.tap(find.text('云端 API'));
        await settle(t);
        await t.enterText(
          find.byKey(const ValueKey('ai-api-url')),
          config.baseUrl,
        );
        await t.enterText(
          find.byKey(const ValueKey('ai-api-model')),
          config.model,
        );
        await t.enterText(
          find.byKey(const ValueKey('ai-api-key')),
          config.apiKey,
        );
        expect(
          t
              .widget<TextField>(find.byKey(const ValueKey('ai-api-key')))
              .obscureText,
          isTrue,
        );
        await t.ensureVisible(find.text('保存配置'));
        await t.tap(find.text('保存配置'));
        await settle(t);
        expect(calls, 0);
        final rows = await t.runAsync(
          () => AppServices.db.query('user_settings'),
        );
        expect(jsonEncode(rows), isNot(contains(config.apiKey)));
        expect(AppServices.interfacePrefs.aiApiKey, config.apiKey);
        expect(InterfacePreferences().aiApiKey, isEmpty);
        await t.tap(find.text('保存并测试调用'));
        await settle(t);
        expect(calls, 1);
        expect(find.text('调用成功：河岸'), findsOneWidget);
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AiContextPanel(
                word: 'bank',
                sentence: 'He sat on the river bank.',
                clientFactory: () => client,
              ),
            ),
          ),
        );
        await settle(t);
        expect(calls, 1);
        await t.tap(find.text('AI语境释义'));
        await settle(t);
        expect(calls, 2);
        expect(find.textContaining('n. 河岸'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await settle(t);
      },
    );
    testWidgets(
      'closing a lookup ignores late responses and does not save words',
      (t) async {
        await t.runAsync(() async {
          final prefs = AppServices.interfacePrefs;
          prefs.aiApiKey = config.apiKey;
          await prefs.set('ai_api_base_url', config.baseUrl, persist: false);
          await prefs.set('ai_api_model', config.model, persist: false);
        });
        await AppServices.interfacePrefs.set(
          'ai_provider',
          'api',
          persist: false,
        );
        final before = await t.runAsync(
          () => AppServices.db.rawQuery('SELECT count(*) n FROM word'),
        );
        final pending = Completer<http.Response>();
        final client = MockClient((_) => pending.future);
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AiContextPanel(
                word: 'bank',
                sentence: 'He sat on the river bank.',
                clientFactory: () => client,
              ),
            ),
          ),
        );
        await settle(t);
        await t.tap(find.text('AI语境释义'));
        await t.pump();
        await t.pumpWidget(const SizedBox());
        pending.complete(answer());
        await settle(t);
        expect(t.takeException(), isNull);
        final after = await t.runAsync(
          () => AppServices.db.rawQuery('SELECT count(*) n FROM word'),
        );
        expect(after, before);
      },
    );
    testWidgets('cancel ignores late output and a new request can succeed', (
      t,
    ) async {
      await t.runAsync(() async {
        final prefs = AppServices.interfacePrefs;
        prefs.aiApiKey = config.apiKey;
        await prefs.set('ai_api_base_url', config.baseUrl, persist: false);
        await prefs.set('ai_api_model', config.model, persist: false);
      });
      await AppServices.interfacePrefs.set(
        'ai_provider',
        'api',
        persist: false,
      );
      final pending = Completer<http.Response>();
      var calls = 0;
      http.Client createClient() => MockClient((_) {
        calls++;
        return calls == 1 ? pending.future : Future.value(answer());
      });
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AiContextPanel(
              word: 'bank',
              sentence: 'A river bank.',
              clientFactory: createClient,
            ),
          ),
        ),
      );
      await settle(t);
      await t.tap(find.text('AI语境释义'));
      await t.pump();
      await t.tap(find.text('取消生成'));
      pending.complete(answer());
      await settle(t);
      expect(find.textContaining('n. 河岸'), findsNothing);
      await t.tap(find.text('AI语境释义'));
      await settle(t);
      expect(calls, 2);
      expect(find.textContaining('n. 河岸'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    });
  });
}
