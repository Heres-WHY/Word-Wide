import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:english_vocab/src/learning/reading_recommender.dart';

void main() {
  const api = AiApiConfig(
    baseUrl: 'https://api.deepseek.com',
    model: 'test',
    apiKey: 'fake-unit-key',
  );
  test('AI definition actually searches before chat, returns both meanings and cited sources', () async {
    final calls = <String>[];
    final client = MockClient((r) async {
      calls.add(r.url.path);
      if (r.url.path.endsWith('/tools/search'))
        return http.Response(
          jsonEncode({
            'results': [
              {
                'url': 'https://dictionary.example/heaven',
                'title': 'Dictionary',
                'content': 'heaven: the sky or a paradise.',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      final payload = jsonDecode(r.body);
      expect(payload['messages'][1]['content'], contains('heaven: the sky'));
      expect(payload['messages'][0]['content'],contains('每次输出前自行检查'));
      return http.Response(
        jsonEncode({
          'choices': [
            {
              'message': {
                'content': jsonEncode({
                  'meaning': 'n.n. 天空；天堂',
                  'context_meaning': 'n. n. 头顶的天空',
                  'explanation': 'over my head 提供语境',
                  'source_ids': [0],
                }),
              },
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    addTearDown(client.close);
    final result = await ReadingRecommender(client)
        .searchDefinition('heaven', 'The heaven over my head.', api);
    expect(calls, ['/v1/tools/search', '/chat/completions']);
    expect(result.meaning, 'n. 天空；天堂');
    expect(result.contextMeaning, 'n. 头顶的天空');
    expect(result.sources.single.url, 'https://dictionary.example/heaven');
  });
  test('empty evidence and unsupported providers fail honestly before model guesses', () async {
    var calls = 0;
    final client = MockClient((r) async {
      calls++;
      return http.Response(
        '{"results":[]}',
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    addTearDown(client.close);
    final service = ReadingRecommender(client);
    await expectLater(
      service.searchDefinition('hope', 'We hope.', api),
      throwsA(isA<AiRequestException>()),
    );
    expect(calls, 1);
    await expectLater(
      service.searchDefinition(
        'hope',
        'We hope.',
        const AiApiConfig(
          baseUrl: 'https://other.example/v1',
          model: 'x',
          apiKey: 'fake',
        ),
      ),
      throwsA(isA<AiRequestException>()),
    );
    expect(calls, 1);
  });
  test(
    'missing context or unsupported source citations are rejected',
    () async {
      final client = MockClient((r) async {
        if (r.url.path.endsWith('/tools/search'))
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'url': 'https://example.org/hope',
                  'title': 'Hope',
                  'content': 'hope means wishing for something.',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': jsonEncode({
                    'meaning': '希望',
                    'context_meaning': '希望',
                    'source_ids': [99],
                  }),
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      addTearDown(client.close);
      await expectLater(
        ReadingRecommender(client).searchDefinition('hope', 'We hope.', api),
        throwsFormatException,
      );
    },
  );
}
