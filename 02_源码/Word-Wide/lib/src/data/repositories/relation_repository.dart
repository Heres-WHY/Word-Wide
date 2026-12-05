import '../text_ranges.dart';
import '../article_events.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/ids.dart';
import '../../sync/sync_engine.dart';
import '../models.dart';

/// 词汇关系、词族与用法笔记仓储。
class RelationRepository {
  final Database db;
  final SyncEngine? sync;
  RelationRepository(this.db, {this.sync});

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

  // ---- 双链 / 关系 ----

  Future<WordRelation?> addRelation(
      {required String fromWordId,
      required String toWordId,
      required String type,
      String source = 'manual',
      String? direction}) async {
    if (fromWordId == toWordId) return null; // 禁止自我链接
    final r = await _addSingleRelation(
        fromWordId: fromWordId,
        toWordId: toWordId,
        type: type,
        source: source,
        direction: direction);
    // 自动建立双向链接（不区分正链反链）
    await _addSingleRelation(
        fromWordId: toWordId,
        toWordId: fromWordId,
        type: type,
        source: source,
        direction: direction);
    return r;
  }

  Future<WordRelation?> _addSingleRelation(
      {required String fromWordId,
      required String toWordId,
      required String type,
      String source = 'manual',
      String? direction}) async {
    final existing = await db.query('word_relation',
        where: 'from_word_id = ? AND to_word_id = ? AND type = ?',
        whereArgs: [fromWordId, toWordId, type],
        limit: 1);
    if (existing.isNotEmpty) return WordRelation.fromMap(existing.first);
    final r = WordRelation(
      id: newId(),
      fromWordId: fromWordId,
      toWordId: toWordId,
      type: type,
      source: source,
      direction: direction,
    );
    await db.insert('word_relation', r.toMap());
    await _record('word_relation', r.id, 'upsert', r.toMap());
    return r;
  }

  Future<List<WordRelation>> outgoing(String wordId,
      {String? type, String? source}) async {
    final where = StringBuffer('from_word_id = ?');
    final args = <Object?>[wordId];
    if (type != null) {
      where.write(' AND type = ?');
      args.add(type);
    }
    if (source != null) {
      where.write(' AND source = ?');
      args.add(source);
    }
    final rows = await db.query('word_relation',
        where: where.toString(), whereArgs: args);
    return rows.map(WordRelation.fromMap).toList();
  }

  /// 所有派生关系（用于词族分组）。
  Future<List<WordRelation>> derivations() async {
    final rows = await db
        .query('word_relation', where: 'type = ?', whereArgs: ['derivation']);
    return rows.map(WordRelation.fromMap).toList();
  }

  /// 所有词族（用于选择加入）。
  Future<List<WordFamily>> allFamilies() async {
    final rows = await db.query('word_family',
        where: 'deleted = 0', orderBy: 'name ASC');
    return rows.map(WordFamily.fromMap).toList();
  }

  /// 修复历史数据：确保所有派生/近义关系都是双向的。返回补齐的条数。
  Future<int> repairBidirectionalRelations() async {
    final rows = await db.query('word_relation',
        where: "type IN ('derivation', 'synonym')");
    final relations = rows.map(WordRelation.fromMap).toList();
    var added = 0;
    for (final r in relations) {
      final rev = await db.query('word_relation',
          where: 'from_word_id = ? AND to_word_id = ? AND type = ?',
          whereArgs: [r.toWordId, r.fromWordId, r.type],
          limit: 1);
      if (rev.isEmpty) {
        final nr = WordRelation(
          id: newId(),
          fromWordId: r.toWordId,
          toWordId: r.fromWordId,
          type: r.type,
          source: r.source,
          direction: r.direction,
        );
        await db.insert('word_relation', nr.toMap());
        await _record('word_relation', nr.id, 'upsert', nr.toMap());
        added++;
      }
    }
    return added;
  }

  /// 判断一组词中的主词：最短的动词（词性含 v），否则最早添加的词。
  Future<String> mainWordOf(List<String> ids) async {
    final verbs = <String>[];
    final headwordLen = <String, int>{};
    final createdAt = <String, int>{};
    for (final id in ids) {
      final wRows =
          await db.query('word', where: 'id = ?', whereArgs: [id], limit: 1);
      if (wRows.isEmpty) continue;
      headwordLen[id] = (wRows.first['headword'] as String).length;
      createdAt[id] = wRows.first['created_at'] as int;
      final sRows = await db
          .query('effective_sense', where: 'word_id = ?', whereArgs: [id]);
      final isVerb = sRows
          .any((s) => (s['pos'] as String? ?? '').toLowerCase().contains('v'));
      if (isVerb) verbs.add(id);
    }
    if (verbs.isNotEmpty) {
      verbs.sort((a, b) => headwordLen[a]!.compareTo(headwordLen[b]!));
      return verbs.first;
    }
    final sorted = ids.where((id) => createdAt.containsKey(id)).toList()
      ..sort((a, b) => createdAt[a]!.compareTo(createdAt[b]!));
    return sorted.first;
  }

  /// 根据派生关系自动同步词族：互为派生词的归入同一词族，命名「主词词族」。
  Future<void> syncFamiliesFromDerivations() async {
    final ders = await derivations();
    final adj = <String, Set<String>>{};
    for (final d in ders) {
      adj.putIfAbsent(d.fromWordId, () => <String>{}).add(d.toWordId);
      adj.putIfAbsent(d.toWordId, () => <String>{}).add(d.fromWordId);
    }
    final visited = <String>{};
    for (final id in adj.keys) {
      if (visited.contains(id)) continue;
      final comp = <String>[];
      final queue = <String>[id];
      visited.add(id);
      while (queue.isNotEmpty) {
        final cur = queue.removeAt(0);
        comp.add(cur);
        for (final nb in adj[cur] ?? const <String>{}) {
          if (!visited.contains(nb)) {
            visited.add(nb);
            queue.add(nb);
          }
        }
      }
      if (comp.length <= 1) continue;
      final mainId = await mainWordOf(comp);
      final wRows = await db.query('word',
          where: 'id = ?', whereArgs: [mainId], limit: 1);
      if (wRows.isEmpty) continue;
      final mainHeadword = wRows.first['headword'] as String;
      var family = await familyOf(mainId);
      if (family == null) {
        family = await createFamily('$mainHeadword词族');
      }
      for (final memberId in comp) {
        await addMember(family.id, memberId);
      }
    }
  }

  /// 反向链接：指向当前词的其它词。
  Future<List<WordRelation>> incoming(String wordId) async {
    final rows = await db
        .query('word_relation', where: 'to_word_id = ?', whereArgs: [wordId]);
    return rows.map(WordRelation.fromMap).toList();
  }

  Future<void> deleteRelation(String id) async {
    await db.delete('word_relation', where: 'id = ?', whereArgs: [id]);
    await _record('word_relation', id, 'delete', {'id': id});
  }

  Future<void> unlink(WordRelation relation) async {
    final ids = await db.transaction((txn) async {
      final rows = await txn.query('word_relation',
          columns: ['id'],
          where: 'type = ? AND ((from_word_id = ? AND to_word_id = ?) OR '
              '(from_word_id = ? AND to_word_id = ?))',
          whereArgs: [
            relation.type,
            relation.fromWordId,
            relation.toWordId,
            relation.toWordId,
            relation.fromWordId,
          ]);
      final ids = rows.map((row) => row['id'] as String).toList();
      for (final id in ids) {
        await txn.delete('word_relation', where: 'id = ?', whereArgs: [id]);
      }
      return ids;
    });
    for (final id in ids) {
      await _record('word_relation', id, 'delete', {'id': id});
    }
  }

  Future<void> updateRelation(
      WordRelation relation, String type, String note) async {
    if (type != 'synonym' && type != 'derivation')
      throw ArgumentError('未知关系类型');
    const pair = '((from_word_id = ? AND to_word_id = ?) OR '
        '(from_word_id = ? AND to_word_id = ?))';
    final pairArgs = [
      relation.fromWordId,
      relation.toWordId,
      relation.toWordId,
      relation.fromWordId,
    ];
    await db.transaction((txn) async {
      if (type != relation.type) {
        final matches = await txn.query('word_relation',
            columns: ['id'],
            where: 'type = ? AND $pair',
            whereArgs: [type, ...pairArgs]);
        if (matches.isNotEmpty) throw StateError('这两个词已经有该类型的关系');
      }
      await txn.update('word_relation', {'type': type, 'note': note.trim()},
          where: 'type = ? AND $pair', whereArgs: [relation.type, ...pairArgs]);
    });
  }

  // ---- 词族 ----

  Future<WordFamily> createFamily(String name) async {
    final now = nowMs();
    final f =
        WordFamily(id: newId(), name: name, createdAt: now, updatedAt: now);
    await db.insert('word_family', f.toMap());
    await _record('word_family', f.id, 'upsert', f.toMap());
    return f;
  }

  /// 重命名词族。
  Future<void> renameFamily(String familyId, String newName) async {
    await db.update('word_family', {'name': newName, 'updated_at': nowMs()},
        where: 'id = ?', whereArgs: [familyId]);
    final rows = await db.query('word_family',
        where: 'id = ?', whereArgs: [familyId], limit: 1);
    if (rows.isNotEmpty) {
      await _record('word_family', familyId, 'upsert', rows.first);
    }
  }

  Future<WordFamily?> familyOf(String wordId) async {
    final rows = await db.rawQuery(
        'SELECT f.* FROM word_family f JOIN word_family_member m '
        'ON m.family_id = f.id WHERE m.word_id = ? AND f.deleted = 0',
        [wordId]);
    return rows.isEmpty ? null : WordFamily.fromMap(rows.first);
  }

  Future<List<String>> familyMemberIds(String familyId) async {
    final rows = await db.query('word_family_member',
        where: 'family_id = ?', whereArgs: [familyId]);
    return rows.map((r) => r['word_id'] as String).toList();
  }

  Future<int> moveFamilyMembers({
    required String sourceId,
    required String targetId,
    String? onlyWordId,
    required bool copySharedUsage,
  }) async {
    if (sourceId == targetId) return 0;
    final target = await familyUsage(targetId);
    final source = copySharedUsage ? await familyUsage(sourceId) : null;
    return db.transaction((txn) async {
      final families = await txn.query('word_family',
          columns: ['id'],
          where: 'id IN (?, ?)',
          whereArgs: [sourceId, targetId]);
      if (families.length != 2) throw StateError('词族已不存在');
      final count = await txn.update(
          'word_family_member', {'family_id': targetId},
          where: 'family_id = ?${onlyWordId == null ? '' : ' AND word_id = ?'}',
          whereArgs: [sourceId, if (onlyWordId != null) onlyWordId]);
      if (count > 0 && source != null) {
        final current = await txn.query('usage_note',
            columns: ['id', 'markdown'],
            where: 'id IN (?, ?)',
            whereArgs: [source.id, target.id]);
        final markdown = {
          for (final row in current) row['id']: row['markdown'] as String
        };
        final addition = markdown[source.id]?.trim() ?? '';
        final existing = markdown[target.id]?.trimRight() ?? '';
        if (addition.isNotEmpty && !existing.contains(addition)) {
          await txn.update(
              'usage_note',
              {
                'markdown': [existing, addition]
                    .where((part) => part.isNotEmpty)
                    .join('\n\n'),
                'updated_at': nowMs(),
              },
              where: 'id = ?',
              whereArgs: [target.id]);
        }
      }
      return count;
    });
  }

  Future<void> addMember(String familyId, String wordId) async {
    // 首版规则：一个词至多关联一个默认共享词族。
    final existing = await db.query('word_family_member',
        where: 'word_id = ?', whereArgs: [wordId], limit: 1);
    if (existing.isNotEmpty) return;
    final m = WordFamilyMember(
        id: newId(), familyId: familyId, wordId: wordId, createdAt: nowMs());
    await db.insert('word_family_member', m.toMap());
    await _record('word_family_member', m.id, 'upsert', m.toMap());
  }

  Future<void> removeMember(String familyId, String wordId) async {
    final rows = await db.query('word_family_member',
        where: 'family_id = ? AND word_id = ?',
        whereArgs: [familyId, wordId],
        limit: 1);
    await db.delete('word_family_member',
        where: 'family_id = ? AND word_id = ?', whereArgs: [familyId, wordId]);
    if (rows.isNotEmpty) {
      final id = rows.first['id'] as String;
      await _record('word_family_member', id, 'delete', {'id': id});
    }
  }

  Future<void> saveFamilyMarkdown(String familyId, String markdown) async {
    final before = await db.query('word_family',
        where: 'id = ?', whereArgs: [familyId], limit: 1);
    final baseVersion =
        before.isEmpty ? 0 : (before.first['updated_at'] as int? ?? 0);
    await db.update(
        'word_family', {'markdown': markdown, 'updated_at': nowMs()},
        where: 'id = ?', whereArgs: [familyId]);
    final after = await db.query('word_family',
        where: 'id = ?', whereArgs: [familyId], limit: 1);
    if (after.isNotEmpty) {
      await _record('word_family', familyId, 'upsert', after.first,
          baseVersion: baseVersion);
    }
  }

  // ---- 用法笔记（专属/共享）----

  Future<UsageNote> wordUsage(String wordId) async {
    final rows = await db.query('usage_note',
        where: 'scope = ? AND word_id = ?',
        whereArgs: ['word', wordId],
        limit: 1);
    if (rows.isNotEmpty) return UsageNote.fromMap(rows.first);
    final u = UsageNote(
        id: newId(), scope: 'word', wordId: wordId, updatedAt: nowMs());
    await db.insert('usage_note', u.toMap());
    await _record('usage_note', u.id, 'upsert', u.toMap());
    return u;
  }

  Future<UsageNote> familyUsage(String familyId) async {
    final rows = await db.query('usage_note',
        where: 'scope = ? AND family_id = ?',
        whereArgs: ['family', familyId],
        limit: 1);
    if (rows.isNotEmpty) return UsageNote.fromMap(rows.first);
    final u = UsageNote(
        id: newId(), scope: 'family', familyId: familyId, updatedAt: nowMs());
    await db.insert('usage_note', u.toMap());
    await _record('usage_note', u.id, 'upsert', u.toMap());
    return u;
  }

  Future<void> saveUsage(String id, String markdown) async {
    final before = await db.query('usage_note',
        where: 'id = ?', whereArgs: [id], limit: 1);
    final baseVersion =
        before.isEmpty ? 0 : (before.first['updated_at'] as int? ?? 0);
    await db.transaction((txn) async {
      if (before.isNotEmpty && before.first['scope'] == 'family')
        await rebaseUsageItems(
            txn,
            'family',
            before.first['family_id'] as String,
            before.first['markdown'] as String,
            markdown);
      await txn.update(
          'usage_note', {'markdown': markdown, 'updated_at': nowMs()},
          where: 'id = ?', whereArgs: [id]);
    });
    articlesChanged();
    final after = await db.query('usage_note',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (after.isNotEmpty) {
      await _record('usage_note', id, 'upsert', after.first,
          baseVersion: baseVersion);
    }
  }
}
