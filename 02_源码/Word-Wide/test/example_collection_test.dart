import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:english_vocab/src/core/ai_credentials.dart';
import 'package:english_vocab/src/core/interface_preferences.dart';
import 'package:english_vocab/src/core/reading_sentence.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/data/repositories/article_links_repository.dart';
import 'package:english_vocab/src/data/repositories/article_repository.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/learning/reading_recommender.dart';
import 'package:english_vocab/src/ui/example_search_screen.dart';
import 'package:english_vocab/src/ui/word_detail_screen.dart';

import 'test_db.dart';
import 'articles_ui_test.dart' show settle;

const quote = 'Hope keeps our story moving.';
const api = AiApiConfig(
  baseUrl: 'https://api.deepseek.com',
  model: 'deepseek-flash',
  apiKey: 'fake-test-key',
);
http.Response jsonResponse(Map value) => http.Response(
  jsonEncode(value),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
MockClient searchClient({
  void Function(http.Request)? observe,
  bool invented = false,
}) => MockClient((request) async {
  observe?.call(request);
  if (request.url.path == '/v1/tools/search')
    return jsonResponse({
      'results': [
        {
          'title': 'Original sample source',
          'url': 'https://example.org/play',
          'content': 'A sample passage. $quote The end.',
        },
      ],
    });
  return jsonResponse({
    'choices': [
      {
        'message': {
          'content': jsonEncode({
            'examples': [
              {
                'source_id': '0',
                'quote': invented
                    ? 'Hope creates an invented sentence.'
                    : quote,
                'translation': '希望让我们的故事继续。',
                'reason': 'hope作为主语',
                'title': 'Invented attribution',
              },
            ],
          }),
        },
      },
    ],
  });
});

void main() {
  test('sentence extraction handles punctuation, decimals, abbreviations and original offsets', () {
    for (final item in [
      (
        'First sentence. We hope for rain. Last one.',
        'hope',
        'We hope for rain.',
      ),
      (
        'Dr. Smith paid 3.14 dollars. We hope for rain.',
        'Smith',
        'Dr. Smith paid 3.14 dollars.',
      ),
      (
        'He said, "We hope for rain!" Next.',
        'hope',
        'He said, "We hope for rain!"',
      ),
      ('One. We hope for rain? Yes.', 'hope', 'We hope for rain?'),
    ]) {
      final start = item.$1.indexOf(item.$2);
      final result = readingSentence(item.$1, start, start + item.$2.length);
      expect(result.text, item.$3);
      expect(item.$1.substring(result.start, result.end), result.text);
    }
  });
  test('long irregular sentences use a bounded source fragment and reject invented or wrong-occurrence quotes', () {
    final body =
        '${List.filled(100, 'Earlier words ').join()}hope ${List.filled(100, 'later words ').join()}';
    final start = body.indexOf('hope');
    final result = readingSentence(body, start, start + 4);
    expect(result.needsAi, true);
    expect(result.text.length, lessThanOrEqualTo(800));
    expect(validReadingExample(body, start, start + 4, result.text), true);
    expect(
      validReadingExample(body, start, start + 4, 'Invented hope sentence.'),
      false,
    );
    expect(
      validReadingExample('hope first. hope second.', 12, 16, 'hope first.'),
      false,
    );
  });
  test('link atomically saves one original example, preserves it on duplicate links and handles target changes', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db),
        articles = ArticleRepository(db),
        links = ArticleLinksRepository(db);
    final word = await words.addPersonalWord('hope'),
        other = await words.addPersonalWord('hoping');
    final article = await articles.create(
      'A reading source',
      'Before. We hope for rain. After.',
    );
    final start = article.body.indexOf('hope');
    final anchor = await links.link(
      article.id,
      word.id,
      start: start,
      end: start + 4,
      text: 'hope',
      revision: article.revision,
    );
    expect((await words.examplesOf(word.id)).single.en, 'We hope for rain.');
    expect(
      (await words.examplesOf(word.id)).single.remark,
      contains('A reading source'),
    );
    await links.link(
      article.id,
      word.id,
      start: start,
      end: start + 4,
      text: 'hope',
      revision: article.revision,
    );
    expect(await words.examplesOf(word.id), hasLength(1));
    await links.changeAnchor(anchor!, other.id);
    expect((await words.examplesOf(other.id)).single.en, 'We hope for rain.');
  });
  test('example insertion failure rolls back the article link and rejects an AI paraphrase', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db),
        articles = ArticleRepository(db),
        links = ArticleLinksRepository(db);
    final word = await words.addPersonalWord('hope');
    final article = await articles.create('Fail safe', 'We hope for rain.');
    await expectLater(
      links.link(
        article.id,
        word.id,
        start: 3,
        end: 7,
        text: 'hope',
        revision: article.revision,
        exampleText: 'We invent hope.',
      ),
      throwsStateError,
    );
    expect(await links.words(article.id), isEmpty);
    await db.execute(
      "CREATE TRIGGER reject_example BEFORE INSERT ON example BEGIN SELECT RAISE(ABORT,'reject example'); END",
    );
    await expectLater(
      links.link(
        article.id,
        word.id,
        start: 3,
        end: 7,
        text: 'hope',
        revision: article.revision,
      ),
      throwsA(anything),
    );
    expect(await links.words(article.id), isEmpty);
    expect(await links.anchors(article.id), isEmpty);
    expect(await words.examplesOf(word.id), isEmpty);
  });
  test(
    'AI-assisted example selection accepts only verbatim source text',
    () async {
      for (final value in ['We hope for rain.', 'Invented example.']) {
        final client = MockClient(
          (_) async => jsonResponse({
            'message': {
              'content': jsonEncode({'example': value}),
            },
          }),
        );
        final future = ReadingRecommender(client)
            .selectReadingExample('local', 'We hope for rain.', 'hope');
        if (value.startsWith('We')) {
          expect(await future, value);
        } else {
          await expectLater(future, throwsFormatException);
        }
        client.close();
      }
    },
  );
  test('real search precedes AI extraction and source attribution cannot be invented', () async {
    final paths = <String>[];
    final client = searchClient(
      observe: (request) {
        paths.add(request.url.path);
        expect(request.headers['Authorization'], 'Bearer fake-test-key');
        expect(request.followRedirects, false);
        if (paths.length == 1) {
          final body = jsonDecode(request.body);
          expect(body['need_content'], true);
          expect(body['query'], contains('hope'));
        }
      },
    );
    final result = await ReadingRecommender(client)
        .searchFamousExamples('hope', '电影', api);
    expect(paths, ['/v1/tools/search', '/chat/completions']);
    expect(result.examples.single.quote, quote);
    expect(result.examples.single.title, 'Original sample source');
    expect(result.examples.single.url, 'https://example.org/play');
    client.close();
  });
  test('invented quotations are discarded and search without page evidence cannot invent examples', () async {
    final client = searchClient(invented: true);
    expect(
      (await ReadingRecommender(
        client,
      ).searchFamousExamples('hope', '综合', api)).examples,
      isEmpty,
    );
    client.close();
    var calls = 0;
    final empty = MockClient((_) async {
      calls++;
      return jsonResponse({
        'results': [
          {
            'title': 'Only a search snippet',
            'url': 'https://example.org',
            'snippet': quote,
            'content': '',
          },
        ],
      });
    });
    final result = await ReadingRecommender(empty)
        .searchFamousExamples('hope', '综合', api);
    expect(calls, 1);
    expect(result.examples, isEmpty);
    expect(result.sources, hasLength(1));
    empty.close();
  });
  test('unsupported search provider fails before any network call', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return jsonResponse({});
    });
    await expectLater(
      ReadingRecommender(client).searchFamousExamples(
        'hope',
        '综合',
        const AiApiConfig(
          baseUrl: 'https://example.org',
          model: 'local',
          apiKey: 'fake',
        ),
      ),
      throwsA(isA<AiRequestException>()),
    );
    expect(calls, 0);
    client.close();
  });
  test('saved credentials reload for the same address and cannot follow a restored provider address', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final store = MemoryAiKeyStore();
    final prefs = InterfacePreferences(db, store);
    await prefs.set('ai_api_base_url', api.baseUrl);
    await prefs.saveAiKey(api.apiKey);
    final restored = InterfacePreferences(db, store);
    await restored.load();
    expect(restored.aiApiKey, api.apiKey);
    expect(
      jsonEncode(await db.query('user_settings')),
      isNot(contains(api.apiKey)),
    );
    await restored.set('ai_api_base_url', 'https://another.example');
    await restored.load();
    expect(restored.aiApiKey, isEmpty);
    expect(restored.aiKeyError, contains('地址已变化'));
    await restored.clearAiKey();
    expect(await store.read(), isEmpty);
  });
  test('Windows DPAPI persists encrypted credentials across instances, overwrites and clears safely', () async {
    if (!Platform.isWindows) return;
    final dir = await Directory.systemTemp.createTemp('dpapi-example-test-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/ai-key.dpapi');
    final store = WindowsAiKeyStore(file);
    await store.write('fake-test-key');
    expect(await file.readAsString(), isNot(contains('fake-test-key')));
    expect(await WindowsAiKeyStore(file).read(), 'fake-test-key');
    await store.write('second-fake-key');
    expect(await store.read(), 'second-fake-key');
    await store.clear();
    expect(await store.read(), isEmpty);
  });
  group('detail example search', () {
    late Directory dir;
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      dir = await Directory.systemTemp.createTemp('example-search-ui-');
      await AppServices.init(
        dataDirectory: dir.path,
        aiKeyStore: MemoryAiKeyStore(),
      );
      await AppServices.dailyBackupStatus;
      await AppServices.interfacePrefs.set('ai_api_base_url', api.baseUrl);
      await AppServices.interfacePrefs.set('ai_api_model', api.model);
      await AppServices.interfacePrefs.saveAiKey(api.apiKey);
    });
    tearDownAll(() async {
      await AppServices.db.close();
      await dir.delete(recursive: true);
    });
    testWidgets(
      'search is explicit, result can be viewed and added once with provenance',
      (t) async {
        var calls = 0;
        final word = await t.runAsync(
          () => AppServices.words.addPersonalWord('hope'),
        );
        await t.pumpWidget(
          MaterialApp(
            home: ExampleSearchScreen(
              word: word!,
              clientFactory: () => searchClient(
                observe: (_) {
                  calls++;
                },
              ),
            ),
          ),
        );
        await settle(t);
        expect(calls, 0);
        await t.tap(find.text('联网搜索'));
        await settle(t);
        expect(calls, 2);
        expect(find.text(quote), findsOneWidget);
        await t.ensureVisible(find.text('添加为例句'));
        await settle(t);
        await t.tap(find.text('添加为例句'));
        await settle(t);
        final examples = await t.runAsync(
          () => AppServices.words.examplesOf(word.id),
        );
        expect(examples, hasLength(1));
        expect(examples!.single.remark, contains('https://example.org/play'));
        expect(find.text('已添加'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await settle(t);
      },
    );
    testWidgets('word detail exposes the search page in its example section', (
      t,
    ) async {
      t.view.physicalSize = const Size(1500, 1300);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final word = await t.runAsync(
        () => AppServices.words.addPersonalWord('story'),
      );
      await t.pumpWidget(MaterialApp(home: WordDetailScreen(word: word!)));
      await settle(t);
      final button = find.widgetWithText(TextButton, '名句例句搜索');
      await t.ensureVisible(button);
      await settle(t);
      await t.tap(button);
      await settle(t);
      expect(find.byType(ExampleSearchScreen), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    });
  });
}
