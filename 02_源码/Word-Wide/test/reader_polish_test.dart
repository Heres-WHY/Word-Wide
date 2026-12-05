import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/word_forms.dart';
import 'package:english_vocab/src/core/concise_gloss.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/ui/article_typography.dart';
import 'test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'offline inflections restore singular/base forms and preserve ambiguous headwords',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final r = WordFormResolver(db);
    for (final pair in [
      ('went', 'go'),
      ('is', 'be'),
      ('was', 'be'),
      ('children', 'child'),
      ('mice', 'mouse'),
      ('studied', 'study'),
      ('stretches', 'stretch'),
      ('stopped', 'stop'),
      ('writing', 'write')
    ]) {
      expect(await r.resolve(pair.$1), contains(pair.$2), reason: pair.$1);
    }
    expect(await r.resolve('went'), ['go']);
    expect(await r.resolve('saw'), containsAll(['saw', 'see']));
    expect(await r.resolve('news'), ['news']);
    expect(await r.resolve('a rich vocabulary'), ['a rich vocabulary']);
    await WordRepository(db).addPersonalWord('stargaze');
    expect(await r.resolve('stargazed'), ['stargaze']);
    expect(await r.resolve('quuxed'), ['quuxed']);
  });
  test(
      'gloss digest merges repeated meanings and noun/verb labels without mutating senses',
      () {
    const senses = [
      Sense(id: 'a', wordId: 'w', pos: 'v.', gloss: '庆祝，祝贺；举办'),
      Sense(id: 'b', wordId: 'w', pos: 'n.', gloss: '庆祝'),
      Sense(id: 'c', wordId: 'w', pos: 'v.', gloss: 'v. 庆祝, 祝贺；[计] 冗长专业注释')
    ];
    final digest = conciseGloss(senses);
    expect(digest, contains('v.&n. 庆祝'));
    expect(RegExp('庆祝').allMatches(digest), hasLength(1));
    expect(digest, contains('祝贺'));
    expect(digest, isNot(contains('专业注释')));
    expect(senses.first.gloss, '庆祝，祝贺；举办');
    expect(
        conciseGloss(
            [const Sense(id: 'x', wordId: 'w', pos: '', gloss: 'v.&n. 庆祝')]),
        'v.&n. 庆祝');
  });
  test('outside paragraph labels leave selected source offsets unchanged', () {
    const body = 'One 😀 word.\n\nSecond word.';
    final d = ArticleDisplay(body);
    final start = body.indexOf('Second'), stop = start + 6;
    final selection = d.selection(TextSelection(
        baseOffset: d.displayOffset(start),
        extentOffset: d.displayOffset(stop)));
    expect(body.substring(selection.start, selection.end), 'Second');
    expect(d.text, body);
    final row = d.range(
        {'start_pos': 0, 'end_pos': start, 'text': body.substring(0, start)});
    expect(row['text'], isNot(contains('2.')));
    final all =
        d.selection(TextSelection(baseOffset: 0, extentOffset: d.text.length));
    expect(body.substring(all.start, all.end), body);
    for (var i = 0; i <= body.length; i++)
      expect(d.sourceOffset(d.displayOffset(i)), i);
  });
}
