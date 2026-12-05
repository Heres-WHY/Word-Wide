import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/core/interface_preferences.dart';
import 'package:english_vocab/src/data/dictionary_index.dart';
import 'package:english_vocab/src/data/repositories/vocabulary_search.dart';
import 'package:english_vocab/src/learning/reading_recommender.dart';
import 'package:english_vocab/src/ui/add_word_dialog.dart';
import 'package:english_vocab/src/ui/interface_settings.dart';
import 'package:english_vocab/src/ui/vocabulary_search_dialog.dart';

import 'article_workflow_ui_test.dart' show settle;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory profile;
  setUpAll(() async {
    profile = await Directory.systemTemp.createTemp('word-wide-search-theme-');
    await AppServices.init(dataDirectory: profile.path);
    await AppServices.dailyBackupStatus;
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await profile.delete(recursive: true);
  });
  void desktop(WidgetTester t) {
    t.view.physicalSize = const Size(1280, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  test('dictionary worker matches Chinese and English, ranks exact and combined terms', () async {
    final index = await DictionaryIndex.create({
      'hydrogen': ['n. 氢'],
      'hydrogen bomb': ['n. 氢弹'],
      'helium': ['n. 氦'],
    });
    addTearDown(index.dispose);
    expect((await index.search(['氢'])).map((e) => e.word), [
      'hydrogen',
      'hydrogen bomb',
    ]);
    expect((await index.search(['hydrogen'])).first.word, 'hydrogen');
    expect(
      (await index.search(['hydrogen', '弹'])).single.word,
      'hydrogen bomb',
    );
    expect(await index.search(['none']), isEmpty);
  });
  test('dictionary search is read-only and unknown scoped filters stay restrictive', () async {
    final before = await AppServices.db.query('word');
    final lookup = VocabularySearch(AppServices.words);
    expect((await lookup.search('hydrogen')).first.headword, 'hydrogen');
    expect(
      (await lookup.search('朱利叶斯')).any((e) => e.headword == 'julius'),
      isTrue,
    );
    expect(await lookup.search('#不存在的词书 hydrogen'), isEmpty);
    expect(await AppServices.db.query('word'), before);
  });
  test(
    'AI assists query without network claims or automatic filter changes',
    () async {
      final client = MockClient((request) async {
        final payload = jsonDecode(request.body) as Map;
        expect(payload['messages'].last['content'], contains('#四记 氢'));
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': jsonEncode({
                    'explanation': '分类可能是四级，请确认',
                    'query': '#四级 氢',
                    'entries': [
                      {'word': 'hydrogen', 'definition': 'n. 氢'},
                      {'word': '', 'definition': 'bad'},
                    ],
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
      final result = await ReadingRecommender(client).assistVocabularySearch(
        'mock',
        '#四记 氢',
        ['四级'],
        api: const AiApiConfig(
          baseUrl: 'https://api.example/v1',
          model: 'mock',
          apiKey: 'test',
        ),
      );
      expect(result.query, '#四级 氢');
      expect(result.entries.single.word, 'hydrogen');
      expect(await AppServices.words.search('#四记 氢'), isEmpty);
    },
  );
  testWidgets('Julius dictionary meaning survives manual and book round trip', (
    t,
  ) async {
    desktop(t);
    final senses = (await t.runAsync(
      () => AppServices.words.dictionaryMeaningChoice('Julius'),
    ))!;
    expect(senses, isNotEmpty);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => showDialog<void>(
              context: c,
              builder: (_) => AddWordDialog(
                initialHeadword: 'Julius',
                initialMeanings: senses,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await settle(t);
    await t.tap(find.text('手动输入释义'));
    await settle(t);
    await t.tap(find.text('选择词书释义'));
    await settle(t);
    expect(find.text('此词暂无词书释义，请手动输入。'), findsNothing);
    expect(find.byType(Card), findsWidgets);
    await t.tap(find.byType(Card).last);
    await settle(t);
    expect(find.text('在词书释义基础上修改'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets(
    'theme colors support more than six, delete all, reload and cancel',
    (t) async {
      desktop(t);
      await t.runAsync(
        () => AppServices.interfacePrefs.set(
          'saved_theme_colors',
          List.generate(9, (i) => 0xff112200 + i),
        ),
      );
      Future<void> open() async {
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (c) => TextButton(
                onPressed: () => pickThemeColor(c, const Color(0xff334455)),
                child: const Text('colors'),
              ),
            ),
          ),
        );
        await t.tap(find.text('colors'));
        await settle(t);
      }

      await open();
      expect(find.byType(CircleAvatar), findsNWidgets(9));
      await t.tap(find.byKey(const ValueKey('add-theme-color')));
      await settle(t);
      expect(find.byType(CircleAvatar), findsNWidgets(10));
      await t.tap(find.text('取消'));
      await settle(t);
      expect(AppServices.interfacePrefs.savedThemeColors.length, 9);
      await open();
      await t.tap(find.byKey(const ValueKey('add-theme-color')));
      await settle(t);
      await t.tap(find.text('应用'));
      await settle(t);
      final withAdded = InterfacePreferences(AppServices.db);
      await t.runAsync(withAdded.load);
      expect(withAdded.savedThemeColors.length, 10);
      await open();
      await t.tap(find.text('管理'));
      await settle(t);
      for (final value in [...AppServices.interfacePrefs.savedThemeColors]) {
        await t.tap(find.byKey(ValueKey('saved-theme-$value')));
        await t.pump();
      }
      expect(find.byType(CircleAvatar), findsNothing);
      await t.tap(find.text('应用'));
      await settle(t);
      final loaded = InterfacePreferences(AppServices.db);
      await t.runAsync(loaded.load);
      expect(loaded.savedThemeColors, isEmpty);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );
  testWidgets(
    'Chinese dictionary results can be previewed without adding a word',
    (t) async {
      desktop(t);
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: VocabularySearchDialog())),
      );
      await t.enterText(
        find.byKey(const ValueKey('workspace-search-input')),
        '朱利叶斯',
      );
      await settle(t);
      expect(find.text('julius'), findsOneWidget);
      await t.tap(find.text('julius'));
      await settle(t);
      expect(find.text('添加到我的词库'), findsOneWidget);
      expect(
        await t.runAsync(() => AppServices.words.findByNormalized('julius')),
        isNull,
      );
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );
}
