import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:english_vocab/src/core/interface_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:english_vocab/src/learning/reading_recommender.dart';

void main() {
  test('Ollama receives the selected word and exact context and parses meaning',
      () async {
    final client = MockClient((request) async {
      expect(request.url.host, '127.0.0.1');
      final body = jsonDecode(request.body) as Map;
      expect(body['stream'], false);
      expect(body['model'], 'local-model');
      final input = jsonDecode(body['messages'][1]['content']);
      expect(input['word'], 'bank');
      expect(input['sentence'], 'He sat on the river bank.');
      return http.Response(
          jsonEncode({
            'message': {
              'content': jsonEncode({
                'meaning': '河岸',
                'part_of_speech': 'n.',
                'reason': 'river提供语境',
                'sentence_zh': '他坐在河岸上。'
              })
            }
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final result = await ReadingRecommender(client)
        .explainContext('local-model', 'bank', 'He sat on the river bank.');
    expect(result.meaning, '河岸');
    client.close();
  });
  test('invalid local-model responses and cloud models fail clearly', () async {
    final client = MockClient(
        (_) async => http.Response('{"message":{"content":"{}"}}', 200));
    final service = ReadingRecommender(client);
    await expectLater(service.explainContext('remote-cloud', 'word', 'A word.'),
        throwsArgumentError);
    await expectLater(service.explainContext('local', 'word', 'A word.'),
        throwsFormatException);
    client.close();
  });
  test(
      'theme-dependent paper styles preserve neutral paper and vary accent styles',
      () async {
    final prefs = InterfacePreferences();
    final first = prefs.paperStyles;
    await prefs.set('theme_seed', Colors.purple.toARGB32(), persist: false);
    final second = prefs.paperStyles;
    expect(first[0].light, second[0].light);
    expect(first[1].light, second[1].light);
    expect(first[2].light, isNot(second[2].light));
    expect(first[3].light, isNot(second[3].light));
  });
}
