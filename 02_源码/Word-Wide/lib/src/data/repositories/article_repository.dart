import '../text_ranges.dart';
import '../article_events.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/ids.dart';

class Article {
  const Article(
      {required this.id,
      required this.title,
      required this.body,
      required this.draft,
      required this.revision,
      required this.createdAt,
      required this.updatedAt});
  final String id, title, body;
  final bool draft;
  final int revision, createdAt, updatedAt;
  factory Article.fromMap(Map<String, Object?> r) => Article(
      id: r['id'] as String,
      title: r['title'] as String,
      body: r['body'] as String,
      draft: r['draft'] == 1,
      revision: r['revision'] as int,
      createdAt: r['created_at'] as int,
      updatedAt: r['updated_at'] as int);
}

class ArticleSummary {
  const ArticleSummary(
      {required this.id,
      required this.title,
      required this.draft,
      required this.updatedAt,
      required this.length});
  final String id, title;
  final bool draft;
  final int updatedAt, length;
}

class ArticleConflict implements Exception {
  @override
  String toString() => '文章已在其他位置修改或删除，请先保留当前文本并重新打开文章。';
}

class ArticleRepository {
  ArticleRepository(this.db);
  final Database db;
  Future<List<ArticleSummary>> list(
      [String query = '', String? bookId, String? sceneId]) async {
    final q = query.trim().toLowerCase();
    final rows = await db.rawQuery(
        'SELECT id,title,draft,updated_at,length(body) AS length FROM article WHERE deleted = 0 AND (? IS NULL OR EXISTS(SELECT 1 FROM article_wordbook b WHERE b.article_id=article.id AND b.wordbook_id=?)) AND (? IS NULL OR EXISTS(SELECT 1 FROM article_scene s WHERE s.article_id=article.id AND s.tag_id=?)) AND (instr(lower(title), ?) > 0 OR instr(lower(body), ?) > 0) ORDER BY updated_at DESC,id',
        [bookId, bookId, sceneId, sceneId, q, q]);
    return rows
        .map((r) => ArticleSummary(
            id: r['id'] as String,
            title: r['title'] as String,
            draft: r['draft'] == 1,
            updatedAt: r['updated_at'] as int,
            length: r['length'] as int))
        .toList();
  }

  Future<Article?> get(String id) async {
    final rows = await db
        .query('article', where: 'id = ? AND deleted = 0', whereArgs: [id]);
    return rows.isEmpty ? null : Article.fromMap(rows.first);
  }

  Future<Article> create(String title, String body) async {
    if (title.trim().isEmpty) throw ArgumentError('请输入文章标题');
    final id = newId(), now = DateTime.now().millisecondsSinceEpoch;
    final map = <String, Object?>{
      'id': id,
      'title': title.trim(),
      'body': body,
      'draft': 1,
      'revision': 1,
      'created_at': now,
      'updated_at': now,
      'deleted': 0
    };
    await db.insert('article', map);
    articlesChanged();
    return Article.fromMap(map);
  }

  Future<Article> save(Article current, String title, String body,
      {bool? draft, List<Map<String, Object?>>? restoredFormats}) async {
    if (title.trim().isEmpty) throw ArgumentError('文章标题不能为空');
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final actual = await txn.query('article',
          where: 'id=? AND revision=? AND deleted=0',
          whereArgs: [current.id, current.revision]);
      if (actual.isEmpty) throw ArticleConflict();
      final oldBody = actual.first['body'] as String;
      if (restoredFormats != null) {
        for (final row
            in restoredFormats.where((r) => r['status'] == 'active')) {
          final start = row['start_pos'] as int, end = row['end_pos'] as int;
          if (start < 0 ||
              end <= start ||
              end > body.length ||
              body.substring(start, end) != row['text'])
            throw StateError('格式选区已失效');
        }
      }
      final changed = await txn.update(
          'article',
          {
            'title': title.trim(),
            'body': body,
            'draft': (draft ?? current.draft) ? 1 : 0,
            'revision': current.revision + 1,
            'updated_at': now
          },
          where: 'id = ? AND revision = ? AND deleted = 0',
          whereArgs: [current.id, current.revision]);
      if (changed != 1) throw ArticleConflict();
      final comments = await txn.query('article_comment',
          where: 'article_id=? AND status=?',
          whereArgs: [current.id, 'active']);
      for (final row in comments) {
        final moved = moveTextRange(
            oldBody, body, row['start_pos'] as int, row['end_pos'] as int,
            editable: true);
        await txn.update(
            'article_comment',
            {
              'start_pos': moved.start,
              'end_pos': moved.end,
              'status': moved.status,
              if (moved.status == 'active')
                'text': body.substring(moved.start, moved.end)
            },
            where: 'id=?',
            whereArgs: [row['id']]);
      }
      final anchors = await txn.query('article_anchor',
          where: 'article_id=? AND status=?',
          whereArgs: [current.id, 'active']);
      for (final row in anchors) {
        final m = moveTextRange(
            oldBody, body, row['start_pos'] as int, row['end_pos'] as int);
        await txn.update(
            'article_anchor',
            {
              'start_pos': m.start,
              'end_pos': m.end,
              'status': m.status,
              'revision': current.revision + 1
            },
            where: 'id=?',
            whereArgs: [row['id']]);
      }
      if (restoredFormats != null) {
        await txn.delete('article_format',
            where: 'article_id=?', whereArgs: [current.id]);
        for (final row in restoredFormats) {
          await txn.insert('article_format',
              {...row, 'id': newId(), 'article_id': current.id});
        }
      } else {
        final formats = await txn.query('article_format',
            where: 'article_id=? AND status=?',
            whereArgs: [current.id, 'active']);
        for (final row in formats) {
          final moved = moveTextRange(
              oldBody, body, row['start_pos'] as int, row['end_pos'] as int,
              editable: true);
          await txn.update(
              'article_format',
              {
                'start_pos': moved.start,
                'end_pos': moved.end,
                'status': moved.status,
                if (moved.status == 'active')
                  'text': body.substring(moved.start, moved.end)
              },
              where: 'id=?',
              whereArgs: [row['id']]);
        }
      }
      final sources = await txn.query('usage_article_source',
          where: 'article_id=? AND source_status=?',
          whereArgs: [current.id, 'active']);
      for (final row in sources) {
        final m = moveTextRange(oldBody, body, row['source_start'] as int,
            row['source_end'] as int);
        await txn.update(
            'usage_article_source',
            {
              'source_start': m.start,
              'source_end': m.end,
              'source_status': m.status,
              'source_revision': current.revision + 1
            },
            where: 'id=?',
            whereArgs: [row['id']]);
      }
    });
    articlesChanged();
    return Article(
        id: current.id,
        title: title.trim(),
        body: body,
        draft: draft ?? current.draft,
        revision: current.revision + 1,
        createdAt: current.createdAt,
        updatedAt: now);
  }

  Future<int> delete(String id) async {
    final changed = await db.update('article',
        {'deleted': 1, 'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id=?', whereArgs: [id]);
    articlesChanged();
    return changed;
  }
}
