import 'package:sqflite/sqflite.dart';

import '../../core/ids.dart';
import '../../sync/sync_engine.dart';
import '../models.dart';
import 'word_repository.dart';

/// 词书 / Unit / 标签仓储。
class WordbookRepository {
  final Database db;
  final SyncEngine? sync;
  final void Function()? onMarksChanged;
  WordbookRepository(this.db, {this.sync, this.onMarksChanged});

  Future<void> _record(
      String entity, String entityId, String op, Map<String, Object?> payload,
      {int baseVersion = 0}) async {
    final s = sync;
    if (s == null) return;
    await s.recordLocal(
        entity: entity,
        entityId: entityId,
        op: op,
        payload: payload,
        baseVersion: baseVersion);
  }

  Future<Wordbook> createWordbook(String name,
      {String source = 'custom'}) async {
    final b = Wordbook(id: newId(), name: name, source: source);
    await db.insert('wordbook', b.toMap());
    await db.rawInsert(
        'INSERT OR REPLACE INTO user_settings(key,value) VALUES (?,?)',
        ['catalog_created:book:${b.id}', '${nowMs()}']);
    await _record('wordbook', b.id, 'upsert', b.toMap());
    return b;
  }

  Future<List<Wordbook>> wordbooks() async {
    final rows = await db.query('wordbook');
    return rows.map(Wordbook.fromMap).toList();
  }

  /// Remove the container and membership only, preserving words and history.
  Future<void> deleteWordbook(String id) async {
    await db.transaction((txn) async {
      // Legacy book imports must not turn into personal words when their last
      // book membership disappears.
      await txn.rawUpdate(
          "UPDATE word AS w SET source = 'wordbook' WHERE w.source = 'import' AND EXISTS (SELECT 1 FROM wordbook_entry e WHERE e.word_id = w.id AND e.wordbook_id = ?) AND NOT ${WordRepository.personalWordPredicate}",
          [id]);
      await txn.rawDelete(
          "DELETE FROM user_settings WHERE (key = 'daily_unit_id' AND value IN (SELECT id FROM unit WHERE wordbook_id = ?)) OR (key = 'daily_wordbook_id' AND value = ?)",
          [id, id]);
      await txn
          .delete('wordbook_entry', where: 'wordbook_id = ?', whereArgs: [id]);
      await txn.delete('unit', where: 'wordbook_id = ?', whereArgs: [id]);
      await txn.delete('wordbook', where: 'id = ?', whereArgs: [id]);
    });
    await _record('wordbook', id, 'delete', {'id': id});
  }

  Future<void> deleteScene(String id) async {
    await db.transaction((txn) async {
      await txn.delete('word_tag', where: 'tag_id = ?', whereArgs: [id]);
      await txn.delete('tag', where: 'id = ?', whereArgs: [id]);
    });
    await _record('tag', id, 'delete', {'id': id});
  }

  Future<Unit> createUnit(String wordbookId, String name, {int? sort}) async {
    final u =
        Unit(id: newId(), wordbookId: wordbookId, name: name, sort: sort ?? 0);
    await db.insert('unit', u.toMap());
    await _record('unit', u.id, 'upsert', u.toMap());
    return u;
  }

  Future<List<Unit>> unitsOf(String wordbookId) async {
    final rows = await db.query('unit',
        where: 'wordbook_id = ?', whereArgs: [wordbookId], orderBy: 'sort ASC');
    return rows.map(Unit.fromMap).toList();
  }

  Future<void> renameUnit(String id, String name) async {
    await db.update('unit', {'name': name}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteUnitKeepingWords(Unit unit) async {
    await db.transaction((txn) async {
      await txn.rawDelete('''
        DELETE FROM wordbook_entry WHERE unit_id = ? AND word_id IN (
          SELECT word_id FROM wordbook_entry WHERE wordbook_id = ? AND unit_id IS NULL
        )
      ''', [unit.id, unit.wordbookId]);
      await txn.update('wordbook_entry', {'unit_id': null},
          where: 'unit_id = ?', whereArgs: [unit.id]);
      await txn.delete('unit', where: 'id = ?', whereArgs: [unit.id]);
      await txn.delete('user_settings',
          where: 'value = ? AND key = ?',
          whereArgs: [unit.id, 'daily_unit_id']);
    });
  }

  /// 将单词加入词书/Unit，保留教材自定义顺序（sort）。
  Future<void> addEntry(String wordbookId, String wordId,
      {String? unitId, int? originalOrder}) async {
    final entry = await db.transaction<WordbookEntry?>((txn) async {
      final existing = await txn.query('wordbook_entry',
          columns: ['id'],
          where: 'wordbook_id = ? AND word_id = ? AND '
              '${unitId == null ? 'unit_id IS NULL' : 'unit_id = ?'}',
          whereArgs: [wordbookId, wordId, if (unitId != null) unitId],
          limit: 1);
      if (existing.isNotEmpty) return null;
      final maxSort = Sqflite.firstIntValue(await txn.rawQuery(
          'SELECT MAX(sort) FROM wordbook_entry WHERE wordbook_id = ?',
          [wordbookId]));
      final entry = WordbookEntry(
        id: newId(),
        wordbookId: wordbookId,
        unitId: unitId,
        wordId: wordId,
        sort: (maxSort ?? -1) + 1,
        originalOrder: originalOrder,
      );
      await txn.insert('wordbook_entry', entry.toMap());
      return entry;
    });
    if (entry != null) {
      await _record('wordbook_entry', entry.id, 'upsert', entry.toMap());
    }
  }

  Future<Tag> ensureTag(String name) async {
    final rows =
        await db.query('tag', where: 'name = ?', whereArgs: [name], limit: 1);
    if (rows.isNotEmpty) return Tag.fromMap(rows.first);
    final t = Tag(id: newId(), name: name);
    await db.insert('tag', t.toMap());
    await db.rawInsert(
        'INSERT OR REPLACE INTO user_settings(key,value) VALUES (?,?)',
        ['catalog_created:scene:${t.id}', '${nowMs()}']);
    await _record('tag', t.id, 'upsert', t.toMap());
    return t;
  }

  Future<void> tagWord(String wordId, String tagId) async {
    await db.insert('word_tag', {'word_id': wordId, 'tag_id': tagId},
        conflictAlgorithm: ConflictAlgorithm.ignore);
    // word_tag 为复合主键（无 id 列），用合成 entityId 记录。
    await _record('word_tag', '$wordId:$tagId', 'upsert',
        {'word_id': wordId, 'tag_id': tagId});
    onMarksChanged?.call();
  }

  Future<void> untagWord(String wordId, String tagId) async {
    await db.delete('word_tag',
        where: 'word_id = ? AND tag_id = ?', whereArgs: [wordId, tagId]);
    await _record('word_tag', '$wordId:$tagId', 'delete',
        {'word_id': wordId, 'tag_id': tagId});
    onMarksChanged?.call();
  }

  Future<List<Tag>> allTags() async {
    final rows = await db.query('tag', orderBy: 'name ASC');
    return rows.map(Tag.fromMap).toList();
  }

  Future<List<Tag>> tagsOf(String wordId) async {
    final rows = await db.rawQuery(
        'SELECT t.* FROM tag t JOIN word_tag wt ON wt.tag_id = t.id '
        'WHERE wt.word_id = ? ORDER BY t.name ASC',
        [wordId]);
    return rows.map(Tag.fromMap).toList();
  }

  /// 按原始顺序（original_order）或自定义顺序（sort）返回 Unit 内的单词。
  Future<List<Word>> wordsOfUnit(String unitId,
      {bool byOriginal = false}) async {
    final order = byOriginal
        ? 'e.original_order ASC, e.sort ASC'
        : 'e.sort ASC, e.original_order ASC';
    final rows = await db.rawQuery(
        'SELECT w.* FROM word w JOIN wordbook_entry e ON e.word_id = w.id '
        'WHERE e.unit_id = ? AND w.deleted = 0 ORDER BY $order',
        [unitId]);
    return rows.map(Word.fromMap).toList();
  }

  /// 按词书筛选单词。
  Future<List<Word>> wordsOfWordbook(String wordbookId) async {
    final rows = await db.rawQuery(
        'SELECT DISTINCT w.* FROM word w '
        'JOIN wordbook_entry e ON e.word_id = w.id '
        'WHERE e.wordbook_id = ? AND w.deleted = 0 ORDER BY w.normalized ASC',
        [wordbookId]);
    return rows.map(Word.fromMap).toList();
  }

  /// 返回某单词所属的全部 Unit（一个词可属多个 Unit）。
  Future<List<Unit>> unitsOfWord(String wordId) async {
    final rows = await db.rawQuery(
        'SELECT u.* FROM unit u JOIN wordbook_entry e ON e.unit_id = u.id '
        'WHERE e.word_id = ? ORDER BY u.name ASC',
        [wordId]);
    return rows.map(Unit.fromMap).toList();
  }

  /// 从某个 Unit 中移除单词。
  Future<void> removeEntryByWord(String unitId, String wordId) async {
    final rows = await db.query('wordbook_entry',
        where: 'unit_id = ? AND word_id = ?',
        whereArgs: [unitId, wordId],
        limit: 1);
    await db.delete('wordbook_entry',
        where: 'unit_id = ? AND word_id = ?', whereArgs: [unitId, wordId]);
    if (rows.isNotEmpty) {
      final id = rows.first['id'] as String;
      await _record('wordbook_entry', id, 'delete', {'id': id});
    }
  }
}
