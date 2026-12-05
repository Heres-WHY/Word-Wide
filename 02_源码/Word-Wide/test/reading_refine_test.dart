import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:english_vocab/src/ui/usage_markdown_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:english_vocab/src/core/ai_credentials.dart';
import 'package:english_vocab/src/core/bilingual_span.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/learning/reading_recommender.dart';
import 'package:english_vocab/src/ui/article_typography.dart';
import 'package:english_vocab/src/ui/example_translation_text.dart';
import 'test_db.dart';
import 'article_workflow_ui_test.dart' show settle;
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('translation writes once and preserves user edits, changed English and deleted examples', () async {
    final db = await newTestDb(); addTearDown(db.close);
    final words = WordRepository(db); final word = await words.addPersonalWord('safe');
    await words.addExample(Example(id:'ex', wordId:word.id, en:'A safe sentence.',addedAt:0));
    expect(await words.fillExampleTranslation('ex', 'A safe sentence.', '安全的句子。'), isTrue);
    expect(await words.fillExampleTranslation('ex', 'A safe sentence.', '错误译文'), isFalse);
    await db.update('example', {'zh':'', 'en':'Changed.'}, where:'id=?',whereArgs:['ex']);
    expect(await words.fillExampleTranslation('ex', 'A safe sentence.', '旧翻译'), isFalse);
    await words.deleteExample('ex');
    expect(await words.fillExampleTranslation('ex', 'Changed.', '已删除'), isFalse);
  });
  test('bilingual fonts preserve text, accents, emoji and UTF16 length', () {
    const source = 'English 中文，😀 café';
    final span = bilingualSpan(const TextSpan(text:source), 'Georgia', 'SimSun');
    expect(span.toPlainText(),source); expect(span.toPlainText().length,source.length);
    final runs = span.children!.cast<TextSpan>();
    expect(runs.first.style!.fontFamily,'Georgia');
    expect(runs.singleWhere((s)=>s.text!.contains('中文')).style!.fontFamily,'SimSun');
  });
  testWidgets('word links underline normal text and persisted highlighting colors text', (t) async {
    late List<InlineSpan> spans;
    await t.pumpWidget(MaterialApp(home: Builder(builder:(c) {
      spans=articleSpans(c,'word mark',[
        {'start_pos':5,'end_pos':9,'text':'mark','kind':'highlight','status':'active'}],
        anchors:[{'start_pos':0,'end_pos':4,'text':'word','status':'active'}]);
      return const SizedBox();
    })));
    final link=spans.cast<TextSpan>().first;
    expect(link.style!.color,isNull); expect(link.style!.decoration,TextDecoration.underline);
    final marked=spans.cast<TextSpan>().last;
    expect(marked.style!.color,isNotNull); expect(marked.style!.backgroundColor,isNull);
  });
  testWidgets('missing example automatically translates, persists, reopens without another request', (t) async {
    final profile = await t.runAsync(()=>Directory.systemTemp.createTemp('example-auto-'));
    await t.runAsync(() async { await AppServices.init(dataDirectory:profile!.path,aiKeyStore:MemoryAiKeyStore()); await AppServices.dailyBackupStatus; });
    final prefs=AppServices.interfacePrefs;
    await t.runAsync(() async {
      await prefs.set('ai_provider','api'); await prefs.set('ai_api_model','mock');
      await prefs.set('ai_api_base_url','https://api.example/v1'); await prefs.saveAiKey('test');
      await prefs.set('example_zh_family','SimSun');
    });
    final word=(await t.runAsync(()=>AppServices.words.addPersonalWord('example')))!;
    final example=Example(id:'auto',wordId:word.id,en:'An example sentence.',addedAt:0);
    await t.runAsync(()=>AppServices.words.addExample(example));
    var calls=0;
    http.Client client()=>MockClient((r) async { calls++;
      expect(jsonDecode(r.body)['messages'].last['content'],example.en);
      return http.Response(jsonEncode({'choices':[{'message':{'content':jsonEncode({'translation':'这是一个例句。'})}}]}),200,
        headers:{'content-type':'application/json; charset=utf-8'}); });
    await t.pumpWidget(MaterialApp(home:Scaffold(body:ExampleTranslationText(example:example,clientFactory:client))));
    await settle(t); expect(calls,1); expect(find.text('这是一个例句。'),findsOneWidget);
    final stored=(await t.runAsync(()=>AppServices.words.examplesOf(word.id)))!.single;
    expect(stored.zh,'这是一个例句。');
    await t.pumpWidget(const SizedBox()); await settle(t);
    await t.pumpWidget(MaterialApp(home:Scaffold(body:ExampleTranslationText(example:stored,clientFactory:client))));
    await settle(t); expect(calls,1);
    expect(t.widget<SelectableText>(find.byType(SelectableText)).style!.fontFamily,'SimSun');
    await t.pumpWidget(const SizedBox()); await settle(t);
    await t.runAsync(AppServices.db.close); await t.runAsync(()=>profile!.delete(recursive:true));
  });
  testWidgets('Markdown uses separate CJK font while preserving emphasis and link handlers', (t) async {
    await AppServices.interfacePrefs.set('usage_en_family','Microsoft YaHei',persist:false);
    await AppServices.interfacePrefs.set('usage_zh_family','SimSun',persist:false);
    String? href;
    await t.pumpWidget(MaterialApp(home:Scaffold(body:UsageMarkdown(
      data:'**English 中文** [链接](https://example.invalid)', onTapLink:(label,url,title)=>href=url))));
    await t.pumpAndSettle();
    final leaves=<TextSpan>[];
    void collect(InlineSpan span) {
      if(span is! TextSpan) return;
      if((span.text ?? '').isNotEmpty) leaves.add(span);
      for(final child in span.children ?? <InlineSpan>[]) { collect(child); }
    }
    for(final widget in t.widgetList<RichText>(find.byType(RichText))) { collect(widget.text); }
    final english=leaves.firstWhere((s)=>s.text!.contains('English'));
    final chinese=leaves.firstWhere((s)=>s.text!.contains('中文'));
    expect(english.style!.fontFamily,'Microsoft YaHei');
    expect(chinese.style!.fontFamily,'SimSun');
    expect(chinese.style!.fontWeight,FontWeight.bold);
    final link=leaves.firstWhere((s)=>s.text=='链接');
    (link.recognizer! as TapGestureRecognizer).onTap!();
    expect(href,'https://example.invalid');
    await t.pumpWidget(const SizedBox()); await t.pumpAndSettle();
  });

}
