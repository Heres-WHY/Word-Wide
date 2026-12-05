import '../../core/reading_sentence.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/ids.dart';
import '../../core/word_detail_notes.dart';
import '../article_events.dart';
import '../text_ranges.dart';

typedef ReadingReviewContext = ({String articleId, String title, String sentence, String sourceId});

class ArticleLinksRepository {
  ArticleLinksRepository(this.db);
  final Database db;
  Future<Map<String, Object?>> _article(DatabaseExecutor t, String id) async {
    final rows =
        await t.query('article', where: 'id=? AND deleted=0', whereArgs: [id]);
    if (rows.isEmpty) throw StateError('文章已删除');
    return rows.single;
  }

  Future<void> _word(DatabaseExecutor t, String id) async {
    if ((await t.query('word',
            columns: ['id'], where: 'id=? AND deleted=0', whereArgs: [id]))
        .isEmpty) throw StateError('词条已删除');
  }

  Future<void> _sync(DatabaseExecutor t, String article, String word) async {
    final books = await t.rawQuery(
        'SELECT b.id FROM wordbook b JOIN article_wordbook a ON a.wordbook_id=b.id WHERE a.article_id=?',
        [article]);
    for (final b in books) {
      if ((await t.query('wordbook_entry',
              columns: ['id'],
              where: 'wordbook_id=? AND word_id=?',
              whereArgs: [b['id'], word],
              limit: 1))
          .isEmpty) {
        final max = Sqflite.firstIntValue(await t.rawQuery(
                'SELECT MAX(sort) FROM wordbook_entry WHERE wordbook_id=?',
                [b['id']])) ??
            -1;
        await t.insert('wordbook_entry', {
          'id': newId(),
          'wordbook_id': b['id'],
          'word_id': word,
          'sort': max + 1
        });
      }
    }
    final tags = await t.rawQuery(
        'SELECT t.id FROM tag t JOIN article_scene a ON a.tag_id=t.id WHERE a.article_id=?',
        [article]);
    for (final tag in tags) {
      await t.insert('word_tag', {'word_id': word, 'tag_id': tag['id']},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  Future<void> _ensure(DatabaseExecutor t, String article, String word) async {
    await _article(t, article);
    await _word(t, word);
    await t.rawUpdate(
        "UPDATE word SET source='reading',updated_at=? WHERE id=? AND source NOT IN ('manual','reading')",
        [DateTime.now().millisecondsSinceEpoch, word]);
    await t.insert(
        'article_word', {'id': newId(), 'article_id': article, 'word_id': word},
        conflictAlgorithm: ConflictAlgorithm.ignore);
    await _sync(t, article, word);
  }

  Future<void> setCategories(
      String article, Set<String> books, Set<String> scenes) async {
    await db.transaction((t) async {
      await _article(t, article);
      for (final id in books) {
        if ((await t.query('wordbook', where: 'id=?', whereArgs: [id])).isEmpty)
          throw StateError('所选词书已删除');
      }
      for (final id in scenes) {
        if ((await t
                .query('tag', where: 'id=? AND name!=?', whereArgs: [id, '收藏']))
            .isEmpty) throw StateError('所选场景已删除');
      }
      await t.delete('article_wordbook',
          where: 'article_id=?', whereArgs: [article]);
      await t
          .delete('article_scene', where: 'article_id=?', whereArgs: [article]);
      for (final id in books) {
        await t.insert(
            'article_wordbook', {'article_id': article, 'wordbook_id': id});
      }
      for (final id in scenes) {
        await t.insert('article_scene', {'article_id': article, 'tag_id': id});
      }
      final words = await t.rawQuery(
          'SELECT a.word_id FROM article_word a JOIN word w ON w.id=a.word_id WHERE a.article_id=? AND w.deleted=0',
          [article]);
      for (final w in words) {
        await _sync(t, article, w['word_id'] as String);
      }
    });
    articlesChanged();
  }

  Future<({Set<String> books, Set<String> scenes})> categories(
      String article) async {
    final books = await db.rawQuery(
        'SELECT b.id FROM article_wordbook a JOIN wordbook b ON b.id=a.wordbook_id WHERE a.article_id=?',
        [article]);
    final scenes = await db.rawQuery(
        'SELECT t.id FROM article_scene a JOIN tag t ON t.id=a.tag_id WHERE a.article_id=?',
        [article]);
    return (
      books: books.map((r) => r['id'] as String).toSet(),
      scenes: scenes.map((r) => r['id'] as String).toSet()
    );
  }

  /// Review only currently valid original ranges; never show stale/deleted quotes.
  Future<List<ReadingReviewContext>> readingContexts(String word) async {
    final rows = await db.rawQuery("""
      SELECT a.id article_id,a.title,a.body,a.updated_at AS article_updated_at,x.id source_id,
        x.start_pos start_pos,x.end_pos end_pos,x.text quote
      FROM article_anchor x JOIN article a ON a.id=x.article_id
      JOIN word w ON w.id=x.word_id
      WHERE x.word_id=? AND x.status='active' AND a.deleted=0 AND w.deleted=0
      UNION ALL
      SELECT a.id,a.title,a.body,a.updated_at,s.id,s.source_start,s.source_end,s.source_text
      FROM usage_article_source s JOIN article a ON a.id=s.article_id
      JOIN usage_item u ON u.id=s.usage_id JOIN word w ON w.id=s.word_id
      WHERE s.word_id=? AND s.source_status='active' AND u.status='active'
        AND a.deleted=0 AND w.deleted=0
        AND ((u.scope='word' AND EXISTS(SELECT 1 FROM word owner WHERE owner.id=u.owner_id AND owner.deleted=0))
          OR (u.scope='family' AND EXISTS(SELECT 1 FROM word_family f WHERE f.id=u.owner_id AND f.deleted=0)))
      ORDER BY article_updated_at DESC,source_id LIMIT 50
    """, [word, word]);
    final result = <ReadingReviewContext>[];
    final seen = <String>{};
    for (final row in rows) {
      final body = row['body'] as String;
      final start = row['start_pos'] as int?, end = row['end_pos'] as int?;
      if (start == null || end == null || start < 0 || end <= start ||
          end > body.length || body.substring(start, end) != row['quote']) continue;
      final prior = RegExp(r'[.!?\n]').allMatches(body.substring(0, start)).lastOrNull;
      final from = prior?.end ?? 0;
      final next = RegExp(r'[.!?\n]').hasMatch(body[end - 1])
          ? end - 1 : body.indexOf(RegExp(r'[.!?\n]'), end);
      final sentence = body.substring(from, next < 0 ? body.length : next + 1).trim();
      final article = row['article_id'] as String;
      if (sentence.isEmpty || !seen.add('$article\u0000$sentence')) continue;
      result.add((articleId: article, title: row['title'] as String,
          sentence: sentence, sourceId: row['source_id'] as String));
      if (result.length == 3) break;
    }
    return result;
  }

  Future<List<Map<String, Object?>>> anchors(String article) => db.rawQuery(
      'SELECT a.*,w.deleted AS word_deleted FROM article_anchor a LEFT JOIN word w ON w.id=a.word_id WHERE a.article_id=? ORDER BY a.start_pos,a.id',
      [article]);
  Future<List<Map<String, Object?>>> words(String article) => db.rawQuery(
      '''SELECT w.*, (SELECT MIN(position) FROM (SELECT x.start_pos AS position FROM article_anchor x WHERE x.article_id=a.article_id AND x.word_id=w.id AND x.status='active' UNION ALL SELECT s.source_start AS position FROM usage_article_source s JOIN usage_item u ON u.id=s.usage_id WHERE s.article_id=a.article_id AND s.word_id=w.id AND s.source_status='active' AND u.status='active')) AS first_position,
 (SELECT group_concat(gloss,'；') FROM (SELECT gloss FROM effective_sense WHERE word_id=w.id ORDER BY rank LIMIT 2)) AS gloss
 FROM article_word a JOIN word w ON w.id=a.word_id JOIN article p ON p.id=a.article_id WHERE a.article_id=? AND p.deleted=0 AND w.deleted=0 ORDER BY first_position IS NULL,first_position,w.id''',
      [article]);
  Future<String?> _link(DatabaseExecutor t, String article, String word,
      {int? start, int? end, String? text, int? revision}) async {
    await _ensure(t, article, word);
    if (start == null || end == null) return null;
    final a = await _article(t, article), body = a['body'] as String;
    if (revision != null && a['revision'] != revision)
      throw StateError('正文已更新，请重新选中文字');
    if (start < 0 ||
        end <= start ||
        end > body.length ||
        body.substring(start, end) != text) throw StateError('选区已失效，请重新选择');
    final existing = await t.query('article_anchor',
        where: 'article_id=? AND status=? AND start_pos<? AND end_pos>?',
        whereArgs: [article, 'active', end, start]);
    for (final row in existing) {
      if (row['word_id'] == word &&
          row['start_pos'] == start &&
          row['end_pos'] == end) return row['id'] as String;
      throw StateError('选区与已有链接重叠，请先修改或取消原链接');
    }
    final id = newId();
    await t.insert('article_anchor', {
      'id': id,
      'article_id': article,
      'word_id': word,
      'start_pos': start,
      'end_pos': end,
      'text': text,
      'revision': a['revision'],
      'status': 'active'
    });
    return id;
  }

  Future<void> _readingExample(DatabaseExecutor t, String article, String word,
      int start, int end, {String? exampleText, String? note}) async {
    final row = await _article(t,article), body = row['body'] as String;
    final candidate = readingSentence(body,start,end);
    final en = exampleText?.trim() ?? candidate.text;
    if (!validReadingExample(body,start,end,en)) throw StateError('例句不属于当前原文选区');
    if ((await t.query('example',columns:['id'],where:'word_id=? AND lower(trim(en))=lower(?)',
        whereArgs:[word,en],limit:1)).isNotEmpty) return;
    await t.insert('example', {'id':newId(),'word_id':word,'en':en,'zh':null,
      'source':'reading','remark':'来源文章：${row['title']}\n${note ?? (candidate.needsAi ? '原文片段，可在详情中调整' : '原文例句')} ',
      'added_at':DateTime.now().millisecondsSinceEpoch,'favorite':0,'sort':0,'is_primary':0,
      'inflected_form':body.substring(start,end)});
  }

  Future<String?> link(String article, String word,
      {int? start, int? end, String? text, int? revision, String? exampleText, String? exampleNote}) async {
    final id = await db.transaction((t) async {
      final id = await _link(t, article, word, start:start,end:end,text:text,revision:revision);
      if (start != null && end != null) await _readingExample(t,article,word,start,end,
          exampleText:exampleText,note:exampleNote);
      return id;
    });
    articlesChanged();
    return id;
  }

  Future<void> _prune(DatabaseExecutor t, String article, String word) async {
    if ((await t.query('article_anchor',
                columns: ['id'],
                where: 'article_id=? AND word_id=?',
                whereArgs: [article, word],
                limit: 1))
            .isEmpty &&
        (await t.query('usage_article_source',
                columns: ['id'],
                where: 'article_id=? AND word_id=?',
                whereArgs: [article, word],
                limit: 1))
            .isEmpty)
      await t.delete('article_word',
          where: 'article_id=? AND word_id=?', whereArgs: [article, word]);
  }

  Future<void> unlink(String id) async {
    await db.transaction((t) async {
      final rows =
          await t.query('article_anchor', where: 'id=?', whereArgs: [id]);
      if (rows.isEmpty) return;
      await t.update('usage_article_source', {'anchor_id': null},
          where: 'anchor_id=?', whereArgs: [id]);
      await t.delete('article_anchor', where: 'id=?', whereArgs: [id]);
      await _prune(t, rows.single['article_id'] as String,
          rows.single['word_id'] as String);
    });
    articlesChanged();
  }

  Future<void> changeAnchor(String id, String word, {String? exampleText, String? exampleNote}) async {
    await db.transaction((t) async {
      final rows =
          await t.query('article_anchor', where: 'id=?', whereArgs: [id]);
      if (rows.isEmpty) throw StateError('链接已不存在');
      final a = rows.single;
      await _ensure(t, a['article_id'] as String, word);
      await t.update('article_anchor', {'word_id': word},
          where: 'id=?', whereArgs: [id]);
      await t.update('usage_article_source', {'anchor_id': null},
          where: 'anchor_id=? AND word_id!=?', whereArgs: [id, word]);
      if (a['status'] == 'active') await _readingExample(t,a['article_id'] as String,word,
          a['start_pos'] as int,a['end_pos'] as int,exampleText:exampleText,note:exampleNote);
      await _prune(t, a['article_id'] as String, a['word_id'] as String);
    });
    articlesChanged();
  }

  Future<void> repairAnchor(
      String id, int start, int end, String text, int revision) async {
    await db.transaction((t) async {
      final rows =
          await t.query('article_anchor', where: 'id=?', whereArgs: [id]);
      if (rows.isEmpty) throw StateError('链接已不存在');
      final row = rows.single,
          a = await _article(t, row['article_id'] as String),
          body = a['body'] as String;
      if (a['revision'] != revision ||
          start < 0 ||
          end <= start ||
          end > body.length ||
          body.substring(start, end) != text) throw StateError('选区已失效');
      final overlaps = await t.query('article_anchor',
          where:
              'article_id=? AND id!=? AND status=? AND start_pos<? AND end_pos>?',
          whereArgs: [row['article_id'], id, 'active', end, start]);
      if (overlaps.isNotEmpty) throw StateError('选区与其他链接重叠');
      await t.update(
          'article_anchor',
          {
            'start_pos': start,
            'end_pos': end,
            'text': text,
            'revision': revision,
            'status': 'active'
          },
          where: 'id=?',
          whereArgs: [id]);
    });
    articlesChanged();
  }

  Future<void> removeWord(String article, String word) async {
    await db.transaction((t) async {
      await t.update('usage_article_source', {'anchor_id': null},
          where: 'article_id=? AND word_id=?', whereArgs: [article, word]);
      await t.delete('article_anchor',
          where: 'article_id=? AND word_id=?', whereArgs: [article, word]);
      await _prune(t, article, word);
    });
    articlesChanged();
  }

  Future<({String text, String id})> _note(
      DatabaseExecutor t, String scope, String owner) async {
    if (scope == 'word') {
      final rows =
          await t.query('note', where: 'word_id=?', whereArgs: [owner]);
      var text = rows.isEmpty ? '' : rows.first['markdown'] as String;
      final id = rows.isEmpty ? newId() : rows.first['id'] as String;
      if ((await t.query('user_settings',
              where: 'key=?', whereArgs: ['word_notes_unified:$owner']))
          .isEmpty) {
        final legacy = await t.query('usage_note',
            where: 'scope=? AND word_id=?', whereArgs: ['word', owner]);
        text = combineLegacyWordNotes(
            text, legacy.isEmpty ? '' : legacy.first['markdown'] as String);
      }
      return (text: text, id: id);
    }
    if (scope != 'family') throw ArgumentError('未知用法类型');
    if ((await t.query('word_family',
            where: 'id=? AND deleted=0', whereArgs: [owner]))
        .isEmpty) throw StateError('词族不存在');
    final rows = await t.query('usage_note',
        where: 'scope=? AND family_id=?', whereArgs: ['family', owner]);
    return (
      text: rows.isEmpty ? '' : rows.first['markdown'] as String,
      id: rows.isEmpty ? newId() : rows.first['id'] as String
    );
  }

  Future<void> _writeNote(
      DatabaseExecutor t, String scope, String owner, String text) async {
    final old = await _note(t, scope, owner);
    await rebaseUsageItems(t, scope, owner, old.text, text);
    if (scope == 'word') {
      await t.insert(
          'note',
          {
            'id': old.id,
            'word_id': owner,
            'markdown': text,
            'updated_at': DateTime.now().millisecondsSinceEpoch
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
      await t.insert(
          'user_settings', {'key': 'word_notes_unified:$owner', 'value': '1'},
          conflictAlgorithm: ConflictAlgorithm.replace);
    } else {
      await t.insert(
          'usage_note',
          {
            'id': old.id,
            'scope': 'family',
            'family_id': owner,
            'markdown': text,
            'source': 'manual',
            'updated_at': DateTime.now().millisecondsSinceEpoch
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<String> _owner(DatabaseExecutor t, String word, String scope) async {
    await _word(t, word);
    if (scope == 'word') return word;
    if (scope != 'family') throw ArgumentError('未知用法类型');
    final rows = await t.rawQuery(
        'SELECT m.family_id FROM word_family_member m JOIN word_family f ON f.id=m.family_id WHERE m.word_id=? AND f.deleted=0',
        [word]);
    if (rows.isEmpty) throw StateError('这个词尚未加入词族，请先在详情页创建或加入词族');
    return rows.single['family_id'] as String;
  }

  Future<({String owner, String text})> usageDocument(
      String word, String scope) async {
    final owner = await _owner(db, word, scope);
    return (owner: owner, text: (await _note(db, scope, owner)).text);
  }

  Future<String> registerUsage(
      String word, String scope, int start, int end, String expected,
      {String? repairId}) async {
    final id = await db.transaction((t) async {
      final owner = await _owner(t, word, scope);
      final note = await _note(t, scope, owner);
      if (note.text != expected ||
          start < 0 ||
          end <= start ||
          end > expected.length) throw StateError('笔记已更新，请重新选择用法');
      await _writeNote(t, scope, owner, expected);
      final existing = await t.query('usage_item',
          where:
              'scope=? AND owner_id=? AND start_pos=? AND end_pos=? AND status=?',
          whereArgs: [scope, owner, start, end, 'active']);
      if (existing.isNotEmpty && repairId == null)
        return existing.first['id'] as String;
      if (repairId != null) {
        final match = await t.query('usage_item',
            where: 'id=? AND scope=? AND owner_id=?',
            whereArgs: [repairId, scope, owner]);
        if (match.isEmpty) throw StateError('用法不存在');
        await t.update(
            'usage_item',
            {
              'start_pos': start,
              'end_pos': end,
              'text': expected.substring(start, end),
              'status': 'active'
            },
            where: 'id=?',
            whereArgs: [repairId]);
        return repairId;
      }
      final id = newId();
      await t.insert('usage_item', {
        'id': id,
        'scope': scope,
        'owner_id': owner,
        'start_pos': start,
        'end_pos': end,
        'text': expected.substring(start, end),
        'status': 'active'
      });
      return id;
    });
    articlesChanged();
    return id;
  }

  Future<String> appendUsage(String article, String word, String scope,
      int start, int end, String selected, int revision) async {
    final id = await db.transaction((t) async {
      final a = await _article(t, article), body = a['body'] as String;
      if (a['revision'] != revision ||
          start < 0 ||
          end <= start ||
          end > body.length ||
          body.substring(start, end) != selected)
        throw StateError('正文已变更，请重新选取');
      final owner = await _owner(t, word, scope);
      final duplicate = await t.rawQuery(
          "SELECT u.id FROM usage_item u JOIN usage_article_source s ON s.usage_id=u.id WHERE u.scope=? AND u.owner_id=? AND u.status='active' AND s.article_id=? AND s.word_id=? AND s.source_start=? AND s.source_end=? AND s.source_text=? AND s.source_status='active'",
          [scope, owner, article, word, start, end, selected]);
      if (duplicate.isNotEmpty) return duplicate.first['id'] as String;
      final old = await _note(t, scope, owner),
          prefix = old.text.isEmpty || old.text.endsWith('\n') ? '' : '\n';
      final itemText = selected.replaceAll('\r\n', '\n');
      final addition = '- ${itemText.replaceAll('\n', '\n  ')}';
      final combined = '${old.text}$prefix$addition';
      await _writeNote(t, scope, owner, combined);
      final id = newId(), pos = old.text.length + prefix.length + 2;
      await t.insert('usage_item', {
        'id': id,
        'scope': scope,
        'owner_id': owner,
        'start_pos': pos,
        'end_pos': combined.length,
        'text': combined.substring(pos),
        'status': 'active'
      });
      // Link an exact matching word inside the selected sentence when unambiguous;
      // otherwise keep the selected real range as the explicit usage anchor.
      final overlaps = await t.query('article_anchor',
          where:
              'article_id=? AND word_id=? AND status=? AND start_pos<? AND end_pos>?',
          whereArgs: [article, word, 'active', end, start]);
      String? anchor;
      if (overlaps.isNotEmpty) {
        anchor = overlaps.first['id'] as String;
      } else {
        final any = await t.query('article_anchor',
            where: 'article_id=? AND status=? AND start_pos<? AND end_pos>?',
            whereArgs: [article, 'active', end, start]);
        if (any.isEmpty)
          anchor = await _link(t, article, word,
              start: start, end: end, text: selected, revision: revision);
      }
      await _ensure(t, article, word);
      await t.insert('usage_article_source', {
        'id': newId(),
        'usage_id': id,
        'article_id': article,
        'word_id': word,
        'anchor_id': anchor,
        'source_start': start,
        'source_end': end,
        'source_text': selected,
        'source_revision': revision,
        'source_status': 'active'
      });
      return id;
    });
    articlesChanged();
    return id;
  }

  /// User-entered usage has a source article, but no invented body position.
  Future<String> appendTypedUsage(
      String article, String word, String scope, String text) async {
    if (text.trim().isEmpty) throw ArgumentError('用法不能为空');
    final id = await db.transaction((t) async {
      await _article(t, article);
      final owner = await _owner(t, word, scope);
      final duplicate = await t.rawQuery(
          "SELECT u.id FROM usage_item u JOIN usage_article_source s ON s.usage_id=u.id WHERE u.scope=? AND u.owner_id=? AND u.text=? AND u.status='active' AND s.article_id=? AND s.word_id=?",
          [scope, owner, text.trim(), article, word]);
      if (duplicate.isNotEmpty) return duplicate.first['id'] as String;
      final old = await _note(t, scope, owner);
      final prefix = old.text.isEmpty || old.text.endsWith('\n') ? '' : '\n';
      final addition =
          '- ${text.trim().replaceAll('\r\n', '\n').replaceAll('\n', '\n  ')}';
      final combined = '${old.text}$prefix$addition', id = newId();
      await _writeNote(t, scope, owner, combined);
      final start = old.text.length + prefix.length + 2;
      await t.insert('usage_item', {
        'id': id,
        'scope': scope,
        'owner_id': owner,
        'start_pos': start,
        'end_pos': combined.length,
        'text': combined.substring(start),
        'status': 'active'
      });
      await _ensure(t, article, word);
      await t.insert('usage_article_source', {
        'id': newId(),
        'usage_id': id,
        'article_id': article,
        'word_id': word
      });
      return id;
    });
    articlesChanged();
    return id;
  }

  Future<void> addSource(String usage, String article, String word,
      {String? anchor}) async {
    await db.transaction((t) async {
      final u = await t.query('usage_item',
          where: 'id=? AND status!=?', whereArgs: [usage, 'deleted']);
      if (u.isEmpty) throw StateError('用法已删除');
      final owner = await _owner(t, word, u.single['scope'] as String);
      if (owner != u.single['owner_id']) throw StateError('用法不属于这个词或词族');
      await _ensure(t, article, word);
      if (anchor != null &&
          (await t.query('article_anchor',
                  where: 'id=? AND article_id=? AND word_id=? AND status=?',
                  whereArgs: [anchor, article, word, 'active']))
              .isEmpty) throw StateError('来源位置不匹配');
      await t.rawInsert(
          'INSERT INTO usage_article_source(id,usage_id,article_id,word_id,anchor_id) VALUES (?,?,?,?,?) ON CONFLICT(usage_id,article_id,word_id) DO UPDATE SET anchor_id=COALESCE(excluded.anchor_id,usage_article_source.anchor_id)',
          [newId(), usage, article, word, anchor]);
    });
    articlesChanged();
  }

  Future<void> removeSource(String id) async {
    await db.transaction((t) async {
      final rows =
          await t.query('usage_article_source', where: 'id=?', whereArgs: [id]);
      if (rows.isEmpty) return;
      final r = rows.single;
      await t.delete('usage_article_source', where: 'id=?', whereArgs: [id]);
      await _prune(t, r['article_id'] as String, r['word_id'] as String);
    });
    articlesChanged();
  }

  Future<
      List<
          Map<String,
              Object?>>> articleUsages(String article, String word) => db.rawQuery(
      '''SELECT DISTINCT u.* FROM usage_item u JOIN usage_article_source s ON s.usage_id=u.id WHERE s.article_id=? AND s.word_id=? AND u.status='active' AND (u.scope='word' AND u.owner_id=? OR u.scope='family' AND EXISTS (SELECT 1 FROM word_family_member m JOIN word_family f ON f.id=m.family_id WHERE m.word_id=? AND m.family_id=u.owner_id AND f.deleted=0)) ORDER BY u.scope DESC,u.start_pos,u.id''',
      [article, word, word, word]);
  Future<List<Map<String, Object?>>> ownerUsages(String scope, String owner) =>
      db.query('usage_item',
          where: 'scope=? AND owner_id=? AND status!=?',
          whereArgs: [scope, owner, 'deleted'],
          orderBy: 'start_pos,id');
  Future<List<Map<String, Object?>>> sources(String usage) => db.rawQuery(
      '''SELECT s.*,a.title,x.status AS anchor_status,x.start_pos FROM usage_article_source s JOIN article a ON a.id=s.article_id LEFT JOIN article_anchor x ON x.id=s.anchor_id WHERE s.usage_id=? AND a.deleted=0 ORDER BY a.title,s.id''',
      [usage]);
}
