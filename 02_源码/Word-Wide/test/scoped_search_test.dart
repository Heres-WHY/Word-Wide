import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/core/search_query.dart';
import 'test_db.dart';

void main() {
  test(
      'search parser separates category scopes from text and preserves quoted names',
      () {
    final parsed = SearchQuery.parse('#四级 #"Daily life" d blue');
    expect(parsed.categories, ['四级', 'daily life']);
    expect(parsed.terms, ['d', 'blue']);
  });
  test(
      'category scopes combine books, units, scenes and personal ownership without treating hash as text',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db), books = WordbookRepository(db);
    final dog = await words.addPersonalWord('dog');
    final door = await words.addPersonalWord('door');
    final cat = await words.addPersonalWord('cat');
    final book = await books.createWordbook('四级词书（ECDICT）');
    final unit = await books.createUnit(book.id, 'Unit1');
    await books.addEntry(book.id, dog.id, unitId: unit.id);
    await books.addEntry(book.id, cat.id);
    final scene = await books.ensureTag('校园生活');
    await books.tagWord(dog.id, scene.id);
    await books.tagWord(door.id, scene.id);
    expect((await words.search('#词书 d')).map((w) => w.id), [dog.id]);
    expect((await words.search('#四级 #校园 d')).single.id, dog.id);
    expect((await words.search('#unit1 d')).single.id, dog.id);
    expect(
        (await words.search('#场景 d')).map((w) => w.headword), ['dog', 'door']);
    expect((await words.search('#场景:校园 #词书:四级 d')).single.id, dog.id);
    expect((await words.search('#我的词库 d')).map((w) => w.headword),
        ['dog', 'door']);
    expect(await words.search('#不存在 d'), isEmpty);
    expect(await words.search('#四级 #不存在 d'), isEmpty);
    expect(await words.search("#' OR 1=1 -- d"), isEmpty);
    expect(await words.search('#四级 dog door'), isEmpty);
    // Dictionary-only entries are never included in the personal scope.
    await db.update('word', {'source': 'wordbook'},
        where: 'id = ?', whereArgs: [cat.id]);
    expect(await words.search('#我的词库 cat'), isEmpty);
    expect((await words.search('#四级 cat')).single.id, cat.id);
  });
}
