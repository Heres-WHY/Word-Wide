import 'dart:convert';

import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/learning/reading_recommender.dart';
import 'package:english_vocab/src/learning/reading_vocabulary.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'test_db.dart';

void main() {
  test('检测本机模型时兼容名称字段并跳过重复项和云模型', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url, Uri.http('127.0.0.1:11434', '/api/tags'));
      return http.Response(
          jsonEncode({
            'models': [
              {'name': 'second:latest'},
              {'model': 'first:latest'},
              {'name': 'first:latest'},
              {'name': 'third-cloud'},
              {'name': 'fourth:CLOUD'},
              {'name': 'remote-alias', 'remote_host': 'example.invalid'},
              {'name': ' '},
            ],
          }),
          200);
    });
    addTearDown(client.close);
    expect(await ReadingRecommender(client).listLocalModels(),
        ['first:latest', 'second:latest']);
  });

  test('阅读提词归并大小写，保留原句并识别已收录词', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    await words.upsertByHeadword('read');
    final reading = ReadingVocabulary(words);
    final candidates =
        await reading.analyze('Read the re-entry note. RE-ENTRY isn’t new.');
    final candidate = candidates.first;
    expect(candidate.word, 're-entry');
    expect(candidate.occurrences, 2);
    expect(candidate.sentence, 'Read the re-entry note.');
    expect(candidates.last.word, 'read');
    expect(candidates.last.inLibrary, isTrue);
    expect(candidates.any((candidate) => candidate.word == "isn't"), isTrue);

    await reading.save(candidate, keepSentence: true, builtinMeaning: '重新进入');
    await reading.save(candidate, keepSentence: true, builtinMeaning: '重复释义');
    final saved = (await words.findByNormalized('re-entry'))!;
    final example = (await words.examplesOf(saved.id)).single;
    expect(example.en, candidate.sentence);
    expect(example.source, 'reading');
    expect((await words.sensesOf(saved.id)).single.gloss, '重新进入');
  });

  test('AI 释义可选保存并标记来源，已有释义保留', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final reading = ReadingVocabulary(words);
    const candidate =
        ReadingCandidate('assess', 1, 'Assess the evidence.', false);
    final saved = await reading.save(candidate,
        keepSentence: false,
        builtinMeaning: '评价',
        aiMeaning: '评估',
        aiPartOfSpeech: 'v.');
    await reading.save(candidate, keepSentence: false, aiMeaning: '改变释义');
    final sense = (await words.sensesOf(saved.id)).single;
    expect((sense.gloss, sense.pos, sense.source), ('评估', 'v.', 'ai'));
    expect(await words.examplesOf(saved.id), isEmpty);
  });

  test('AI 译文随原句保存，重复导入保留先前的双语例句', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final reading = ReadingVocabulary(words);
    const candidate =
        ReadingCandidate('assess', 1, 'Assess the evidence.', false);
    final word = await reading.save(candidate,
        keepSentence: true, aiSentenceZh: '评估证据。');
    await reading.save(candidate, keepSentence: true, aiSentenceZh: '这是另一版译文。');
    final example = (await words.examplesOf(word.id)).single;
    expect((example.en, example.zh, example.source),
        ('Assess the evidence.', '评估证据。', 'reading_ai'));
  });

  test('Ollama 只收到未收录候选词，只接受列表内的推荐', () async {
    final client = MockClient((request) async {
      expect(request.url, Uri.http('127.0.0.1:11434', '/api/chat'));
      final body = jsonDecode(request.body) as Map;
      expect(body['stream'], isFalse);
      expect(body['model'], 'local-model');
      final messages = body['messages'] as List;
      expect(jsonDecode(messages.last['content'] as String),
          {'assess': 'Assess the evidence.'});
      return http.Response(
        jsonEncode({
          'message': {
            'content': jsonEncode({
              'recommendations': [
                {
                  'word': 'Assess',
                  'reason': '评估证据',
                  'meaning': '评估',
                  'part_of_speech': 'v.',
                  'sentence_zh': '评估证据。',
                },
                {'word': 'assess', 'reason': '重复项'},
                {'word': 'evidence', 'reason': '已经在词库'},
                {'word': 'unrelated', 'reason': '候选列表以外'},
              ],
            }),
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    addTearDown(client.close);
    final suggestions =
        await ReadingRecommender(client).recommend('local-model', [
      const ReadingCandidate('assess', 1, 'Assess the evidence.', false),
      const ReadingCandidate('evidence', 1, 'Assess the evidence.', true),
    ]);
    expect(suggestions, {
      'assess': (
        reason: '评估证据',
        meaning: '评估',
        pos: 'v.',
        sentenceZh: '评估证据。',
      ),
    });
  });

  test('模型只收到截断原句时丢弃译文', () async {
    final sentence = 'Assess ${List.filled(400, 'x').join()}.';
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map;
      final messages = body['messages'] as List;
      expect(jsonDecode(messages.last['content'] as String),
          {'assess': sentence.substring(0, 300)});
      return http.Response(
          jsonEncode({
            'message': {
              'content': jsonEncode({
                'recommendations': [
                  {'word': 'assess', 'reason': '评估', 'sentence_zh': '半句译文'},
                ],
              }),
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });
    addTearDown(client.close);
    final result = await ReadingRecommender(client).recommend('local-model', [
      ReadingCandidate('assess', 1, sentence, false),
    ]);
    expect(result['assess']!.sentenceZh, isEmpty);
  });
}
