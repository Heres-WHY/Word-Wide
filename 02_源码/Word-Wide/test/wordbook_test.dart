import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';

import 'test_db.dart';

void main() {
  test('删除 Unit 保留词书成员并重置已删除的学习范围', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final books = WordbookRepository(db);
    final words = WordRepository(db);
    final book = await books.createWordbook('教材');
    final unit = await books.createUnit(book.id, 'Unit 1');
    final apple = await words.addPersonalWord('apple');
    final pear = await words.addPersonalWord('pear');
    await books.addEntry(book.id, apple.id);
    await books.addEntry(book.id, apple.id, unitId: unit.id);
    await books.addEntry(book.id, pear.id, unitId: unit.id);
    await db
        .insert('user_settings', {'key': 'daily_unit_id', 'value': unit.id});
    await books.renameUnit(unit.id, '第一单元');
    expect((await books.unitsOf(book.id)).single.name, '第一单元');
    await books.deleteUnitKeepingWords(unit);
    expect(await books.unitsOf(book.id), isEmpty);
    expect(await books.wordsOfWordbook(book.id), hasLength(2));
    expect(await db.query('wordbook_entry'), hasLength(2));
    expect(
        await db.query('user_settings', where: "key LIKE 'daily_%'"), isEmpty);
  });

  test('直接加入词书并发去重，仍可单独加入该词书的 Unit', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final books = WordbookRepository(db);
    final book = await books.createWordbook('阅读词书');
    final unit = await books.createUnit(book.id, 'Unit 1');
    final word = await words.upsertByHeadword('apple');

    await Future.wait([
      books.addEntry(book.id, word.id),
      books.addEntry(book.id, word.id),
      books.addEntry(book.id, word.id, unitId: unit.id),
    ]);
    final entries = await db.query('wordbook_entry', orderBy: 'sort ASC');
    expect(entries.map((entry) => entry['unit_id']),
        unorderedEquals([null, unit.id]));
    expect(entries.map((entry) => entry['sort']), [0, 1]);
    expect(await books.wordsOfWordbook(book.id), hasLength(1));
  });

  test('词书/Unit：加入、多 Unit 归属、原始/自定义顺序、防重复、移除', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final books = WordbookRepository(db);

    final book = await books.createWordbook('四级词汇');
    final unit1 = await books.createUnit(book.id, 'Unit 1', sort: 0);
    final unit2 = await books.createUnit(book.id, 'Unit 2', sort: 1);

    final apple = await words.upsertByHeadword('apple');
    final banana = await words.upsertByHeadword('banana');

    // 加入顺序与原始顺序故意相反，以区分两种排序
    await books.addEntry(book.id, banana.id,
        unitId: unit1.id, originalOrder: 2);
    await books.addEntry(book.id, apple.id, unitId: unit1.id, originalOrder: 1);

    // 自定义顺序（sort = 加入顺序）：banana 在前
    final byCustom = await books.wordsOfUnit(unit1.id);
    expect(byCustom.map((w) => w.headword).toList(), ['banana', 'apple']);

    // 原始顺序（original_order）：apple(1) 在前
    final byOriginal = await books.wordsOfUnit(unit1.id, byOriginal: true);
    expect(byOriginal.map((w) => w.headword).toList(), ['apple', 'banana']);

    // 一个单词属于多个 Unit
    await books.addEntry(book.id, apple.id, unitId: unit2.id, originalOrder: 1);
    final unitsOfApple = await books.unitsOfWord(apple.id);
    expect(unitsOfApple.map((u) => u.name).toSet(), {'Unit 1', 'Unit 2'});

    // 防重复：再次加入 unit1 不产生重复
    await books.addEntry(book.id, apple.id, unitId: unit1.id, originalOrder: 9);
    expect((await books.wordsOfUnit(unit1.id)).length, 2);

    // 移除
    await books.removeEntryByWord(unit1.id, apple.id);
    expect((await books.wordsOfUnit(unit1.id)).map((w) => w.headword).toList(),
        ['banana']);
  });
}
