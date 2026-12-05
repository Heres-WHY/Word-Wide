import 'package:sqflite/sqflite.dart';
import 'word_repository.dart';
import '../article_events.dart';

class UsageWordLinksRepository {
  UsageWordLinksRepository(this.db);
  final Database db;
  Future<void> add(String word, String usage, String ownerWord) async {
    await db.transaction((t) async {
      final personal = await t.rawQuery(
          'SELECT 1 FROM word w WHERE w.id=? AND w.deleted=0 AND ${WordRepository.personalWordPredicate}',
          [word]);
      if (personal.isEmpty) throw StateError('请选择我的词库中的词条');
      final rows = await t.query('usage_item',
          where: 'id=? AND status=?', whereArgs: [usage, 'active']);
      if (rows.isEmpty) throw StateError('用法已变更，请重新选择');
      final u = rows.single;
      final owner = await t
          .query('word', where: 'id=? AND deleted=0', whereArgs: [ownerWord]);
      if (owner.isEmpty) throw StateError('来源词条不存在');
      if (u['scope'] == 'word'
          ? u['owner_id'] != ownerWord
          : (await t.query('word_family_member',
                  where: 'family_id=? AND word_id=?',
                  whereArgs: [u['owner_id'], ownerWord]))
              .isEmpty) {
        throw StateError('用法归属不匹配');
      }
      if (word == ownerWord) throw ArgumentError('请选择另一个词条');
      await t.insert(
          'usage_word_link',
          {
            'usage_id': usage,
            'word_id': word,
            'owner_word_id': ownerWord,
            'created_at': DateTime.now().millisecondsSinceEpoch
          },
          conflictAlgorithm: ConflictAlgorithm.ignore);
    });
    articlesChanged();
  }

  Future<void> remove(String usage, String word) async {
    await db.delete('usage_word_link',
        where: 'usage_id=? AND word_id=?', whereArgs: [usage, word]);
    articlesChanged();
  }

  Future<List<Map<String, Object?>>> targets(String usage) => db.rawQuery(
      'SELECT l.*,w.headword FROM usage_word_link l JOIN word w ON w.id=l.word_id WHERE l.usage_id=? AND w.deleted=0 ORDER BY l.created_at,w.normalized',
      [usage]);
  Future<List<Map<String, Object?>>> incoming(String word) => db.rawQuery(
      'SELECT l.*,u.scope,u.owner_id,u.text,u.status,u.start_pos,u.end_pos,w.headword AS owner_headword FROM usage_word_link l JOIN usage_item u ON u.id=l.usage_id JOIN word w ON w.id=l.owner_word_id WHERE l.word_id=? AND w.deleted=0 ORDER BY l.created_at DESC',
      [word]);
  Future<
      List<
          Map<String,
              Object?>>> outgoing(String scope, String owner) => db.rawQuery(
      'SELECT l.*,u.text,u.status,w.headword FROM usage_word_link l JOIN usage_item u ON u.id=l.usage_id JOIN word w ON w.id=l.word_id WHERE u.scope=? AND u.owner_id=? AND w.deleted=0 ORDER BY u.start_pos,l.created_at',
      [scope, owner]);
}
