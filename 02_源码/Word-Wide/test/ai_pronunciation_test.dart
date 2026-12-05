import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:english_vocab/src/core/ai_credentials.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/learning/reading_recommender.dart';
import 'package:english_vocab/src/ui/ai_pronunciation_button.dart';
import 'test_db.dart';
import 'article_workflow_ui_test.dart' show settle;

const api = AiApiConfig(baseUrl: 'https://api.deepseek.com/v1', model: 'test-model', apiKey: 'test-token');
http.Response jsonResponse(Object body) => http.Response(jsonEncode(body), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});
http.Client mockSearch({bool fabricated = false}) => MockClient((r) async {
  expect(r.headers['Authorization'], 'Bearer test-token');
  expect(r.followRedirects, isFalse);
  if (r.url.path.endsWith('/tools/search')) {
    return jsonResponse({'results': [{'url': 'https://dictionary.example/dynamic',
      'title': 'dynamic pronunciation', 'content': 'dynamic UK /daɪˈnæmɪk/ US /daɪˈnæmɪk/'}]});
  }
  return jsonResponse({'choices': [{'message': {'content': jsonEncode({
    'word': 'dynamic', 'pronunciations': [
      {'accent': 'uk', 'ipa': fabricated ? 'WRONG' : 'daɪˈnæmɪk', 'source': 0},
      if (!fabricated) {'accent': 'us', 'ipa': 'daɪˈnæmɪk', 'source': 0},
    ],
  })}}]});
});

void main() {
  test('AI IPA must be present in actual retrieved sources and match the requested spelling', () async {
    final client = mockSearch(); addTearDown(client.close);
    final values = await ReadingRecommender(client).searchPronunciations('dynamic', api);
    expect(values, [(accent: 'uk', ipa: 'daɪˈnæmɪk'), (accent: 'us', ipa: 'daɪˈnæmɪk')]);
    final fake = mockSearch(fabricated: true); addTearDown(fake.close);
    await expectLater(ReadingRecommender(fake).searchPronunciations('dynamic', api),
        throwsA(isA<AiRequestException>()));
    await expectLater(ReadingRecommender(client).searchPronunciations('dynamics', api),
        throwsA(isA<AiRequestException>()));
  });

  test('IPA save only fills missing accents, preserves audio and rejects responses after rename', () async {
    final db = await newTestDb(); addTearDown(db.close);
    final words = WordRepository(db), word = await words.addPersonalWord('dynamic');
    await words.addPronunciation(Pronunciation(id: 'uk', wordId: word.id,
        accent: 'uk', ipa: 'existing', audioUrl: 'https://audio.example/uk'));
    await words.addPronunciation(Pronunciation(id: 'us', wordId: word.id,
        accent: 'us', audioUrl: 'https://audio.example/us'));
    final values = [(accent: 'uk', ipa: 'daɪˈnæmɪk'), (accent: 'us', ipa: 'daɪˈnæmɪk')];
    expect(await words.storeMissingPronunciations(word.id, 'dynamic', values), 1);
    final saved = await words.pronunciationsOf(word.id);
    expect(saved.singleWhere((p) => p.accent == 'uk').ipa, 'existing');
    expect(saved.singleWhere((p) => p.accent == 'us').audioUrl, 'https://audio.example/us');
    expect(await words.storeMissingPronunciations(word.id, 'dynamic', values), 0);
    await words.renameWord(word.id, 'dynamics');
    expect(await words.storeMissingPronunciations(word.id, 'dynamic', values), 0);
    expect((await words.pronunciationsOf(word.id)).length, 2);
  });

  test('unsupported search endpoints fail before sending any request or exposing credentials', () async {
    var calls = 0;
    final client = MockClient((r) async { calls++; return jsonResponse({}); });
    addTearDown(client.close);
    await expectLater(ReadingRecommender(client).searchPronunciations('dynamic',
      const AiApiConfig(baseUrl: 'https://other.invalid/v1', model: 'x', apiKey: 'secret')),
      throwsA(isA<AiRequestException>()));
    expect(calls, 0);
  });

  testWidgets('missing-IPA button searches, stores and refreshes once without overwriting on repeat', (t) async {
    final data = (await t.runAsync(() => Directory.systemTemp.createTemp('ipa-ui-')))!;
    await t.runAsync(() async {
      await AppServices.init(dataDirectory: data.path, aiKeyStore: MemoryAiKeyStore());
      await AppServices.dailyBackupStatus;
      await AppServices.interfacePrefs.set('ai_api_base_url', api.baseUrl);
      await AppServices.interfacePrefs.set('ai_api_model', api.model);
      await AppServices.interfacePrefs.saveAiKey(api.apiKey);
    });
    final word = (await t.runAsync(() => AppServices.words.addPersonalWord('dynamic')))!;
    var refresh = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: AiPronunciationButton(
      wordId: word.id, headword: word.headword, clientFactory: mockSearch,
      onSaved: () async { refresh++; }))));
    for (var i = 0; i < 2; i++) {
      await t.tap(find.text('AI 补全音标')); await settle(t);
    }
    expect(refresh, 2);
    expect((await t.runAsync(() => AppServices.words.pronunciationsOf(word.id)))!.length, 2);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox()); await settle(t);
    await t.runAsync(() async { await AppServices.db.close(); await data.delete(recursive: true); });
  });
}
