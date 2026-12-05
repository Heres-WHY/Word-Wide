import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';

import 'test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('reading meanings prefer personal base forms to ranked imported books and persist book order', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    for (final id in ['a', 'b']) {
      await db.insert('wordbook', {'id': id, 'name': 'Book $id'});
    }
    final word = await words.upsertByHeadword('heaven', source: 'wordbook');
    await words.addSense(
      Sense(
        id: 'a',
        wordId: word.id,
        pos: 'n.',
        gloss: '甲释义',
        source: 'book:a|Book%20a',
      ),
    );
    await words.addSense(
      Sense(
        id: 'b',
        wordId: word.id,
        pos: 'n.',
        gloss: '乙释义',
        source: 'book6:b|Book%20b',
      ),
    );
    await words.setReadingMeaningBooks(['a', 'b']);
    expect((await words.readingMeaning('heavens'))!.gloss, 'n. 甲释义');
    await words.setReadingMeaningBooks(['b', 'a']);
    expect(
      (await WordRepository(db).readingMeaning('heavens'))!.source,
      '词书：Book b',
    );
    await words.addPersonalWord('heaven');
    await words.addSense(
      Sense(id: 'mine', wordId: word.id, pos: 'n.', gloss: '我自己的天空'),
    );
    expect(await words.readingMeaning('heavens'), (
      word: 'heaven',
      gloss: 'n. 我自己的天空',
      source: '我的词库',
    ));
  });
  test('blank and removed book meanings fall through to the registered reference dictionary', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final word = await words.addPersonalWord('hope');
    await words.addSense(
      Sense(id: 'empty', wordId: word.id, pos: 'v.', gloss: ''),
    );
    expect((await words.readingMeaning('hope'))!.source,contains('ECDICT'));
    await db.insert('wordbook', {'id': 'book', 'name': 'Imported'});
    await words.addSense(
      Sense(
        id: 'book-sense',
        wordId: word.id,
        pos: 'v.',
        gloss: '希望',
        source: 'book:book',
      ),
    );
    expect((await words.readingMeaning('hope'))!.gloss, contains('希望'));
    final other = await words.upsertByHeadword('galaxy', source: 'wordbook');
    await words.addSense(
      Sense(
        id: 'orphan',
        wordId: other.id,
        pos: 'n.',
        gloss: '历史词书',
        source: 'book:removed',
      ),
    );
    expect((await words.readingMeaning('galaxy'))!.source,contains('ECDICT'));
    expect((await words.readingMeaning('stargaze'))!.source,contains('ECDICT'));
  });
  test('historical builtin membership can read its own lost sense without using unimported books', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final word = await words.upsertByHeadword('abandon', source: 'wordbook');
    expect((await words.readingMeaning('abandon'))!.source,contains('ECDICT 完整'));
    await db.insert('wordbook', {
      'id': 'four',
      'name': 'Imported CET4',
      'source': 'builtin: ecdict cet4',
    });
    expect((await words.readingMeaning('abandon'))!.source,contains('ECDICT 完整'));
    await db.insert('wordbook_entry', {
      'id': 'member',
      'wordbook_id': 'four',
      'word_id': word.id,
    });
    expect((await words.readingMeaning('abandon'))!.source, '词书：Imported CET4');
    expect(await words.allSensesOf(word.id), isEmpty);
  });
}
