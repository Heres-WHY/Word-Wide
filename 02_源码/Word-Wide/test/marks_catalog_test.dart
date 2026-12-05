import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/word_marks.dart';
import 'package:english_vocab/src/data/catalog_preferences.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'test_db.dart';

void main() {
  test(
      'manual attention and threshold use tested correct/total, stars reuse favorite tag',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final marks = WordMarks(db);
    addTearDown(marks.dispose);
    final words = WordRepository(db);
    final books = WordbookRepository(db);
    final word = await words.upsertByHeadword('test');
    await marks.refresh();
    expect(marks.attention(word.id), isFalse);
    await marks.toggle(word.id);
    expect(marks.attention(word.id), isTrue);
    await marks.toggle(word.id);
    expect(marks.attention(word.id), isFalse);
    for (var i = 0; i < 10; i++)
      await db.insert('review_event', {
        'id': newId(),
        'word_id': word.id,
        'reviewed_at': DateTime.now().millisecondsSinceEpoch,
        'mode': 'quiz',
        'rating': i < 7 ? 'good' : 'again'
      });
    await marks.refresh();
    expect(marks.low.contains(word.id), isFalse);
    await db.insert('review_event', {
      'id': newId(),
      'word_id': word.id,
      'reviewed_at': DateTime.now().millisecondsSinceEpoch,
      'mode': 'quiz',
      'rating': 'again'
    });
    await marks.refresh();
    expect(marks.low.contains(word.id), isTrue);
    final tag = await books.ensureTag('收藏');
    await books.tagWord(word.id, tag.id);
    await marks.refresh();
    expect(marks.stars.contains(word.id), isTrue);
    await books.untagWord(word.id, tag.id);
    await marks.refresh();
    expect(marks.stars, isEmpty);
  });
  test(
      'catalog order, counts, pins, stars and creation times persist independently',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final repo = WordbookRepository(db);
    final a = await repo.createWordbook('A');
    await Future<void>.delayed(const Duration(milliseconds: 2));
    final b = await repo.createWordbook('B');
    final c = CatalogPreferences(db, 'book');
    await c.load();
    expect(c.created[a.id], isNotNull);
    c.sort = 'newest';
    expect(c.arrange([a, b], (x) => x.id, {}).first.id, b.id);
    c.sort = 'most';
    expect(c.arrange([a, b], (x) => x.id, {a.id: 2, b.id: 5}).first.id, b.id);
    c.pins.add(a.id);
    c.stars.add(b.id);
    c.order = [b.id, a.id];
    c.sort = 'custom';
    await c.save();
    final restored = CatalogPreferences(db, 'book');
    await restored.load();
    expect(restored.stars.contains(b.id), isTrue);
    expect(restored.arrange([a, b], (x) => x.id, {}).first.id, a.id);
    restored.pins.clear();
    expect(restored.arrange([a, b], (x) => x.id, {}).first.id, b.id);
  });
}
