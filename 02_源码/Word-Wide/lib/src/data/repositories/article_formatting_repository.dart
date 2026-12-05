import 'package:sqflite/sqflite.dart';
import '../../core/ids.dart';
import '../../core/interface_preferences.dart';
import '../article_events.dart';

class ArticleFormattingRepository {
  ArticleFormattingRepository(this.db);
  final Database db;
  Future<List<Map<String, Object?>>> list(String article) =>
      db.query('article_format',
          where: 'article_id=? AND status!=?',
          whereArgs: [article, 'deleted'],
          orderBy: 'start_pos,id');
  Future<void> apply(String article, int revision, int start, int end,
      String expected, String kind,
      {String? value}) async {
    if (!['bold', 'italic', 'underline', 'highlight', 'font', 'size']
        .contains(kind)) throw ArgumentError('未知格式');
    if (kind == 'font' && !validFontFamily(value))
      throw ArgumentError('不支持的字体');
    if (kind == 'size' &&
        (double.tryParse(value ?? '') == null ||
            !double.parse(value!).isFinite ||
            double.parse(value) < 12 ||
            double.parse(value) > 72)) throw ArgumentError('字号应为 12–72');
    await db.transaction((t) async {
      final a = await t.query('article',
          where: 'id=? AND revision=? AND deleted=0',
          whereArgs: [article, revision]);
      if (a.isEmpty) throw StateError('文章已更新，请重新选择');
      final body = a.single['body'] as String;
      if (start < 0 ||
          end <= start ||
          end > body.length ||
          body.substring(start, end) != expected) throw StateError('文字选区已失效');
      final rows = await t.query('article_format',
          where:
              'article_id=? AND kind=? AND status=? AND start_pos<? AND end_pos>?',
          whereArgs: [article, kind, 'active', end, start],
          orderBy: 'start_pos');
      var coverage = start;
      for (final row in rows) {
        if ((row['start_pos'] as int) > coverage) break;
        if ((!['font', 'size'].contains(kind) || row['value'] == value) &&
            (row['end_pos'] as int) > coverage)
          coverage = row['end_pos'] as int;
      }
      final remove =
          value == null && !['font', 'size'].contains(kind) && coverage >= end;
      for (final row in rows) {
        await t.delete('article_format', where: 'id=?', whereArgs: [row['id']]);
        final from = row['start_pos'] as int, to = row['end_pos'] as int;
        if (from < start)
          await t.insert('article_format', {
            ...row,
            'id': newId(),
            'end_pos': start,
            'text': body.substring(from, start)
          });
        if (to > end)
          await t.insert('article_format', {
            ...row,
            'id': newId(),
            'start_pos': end,
            'text': body.substring(end, to)
          });
      }
      if (!remove)
        await t.insert('article_format', {
          'id': newId(),
          'article_id': article,
          'start_pos': start,
          'end_pos': end,
          'text': expected,
          'kind': kind,
          'value': value ?? '1',
          'status': 'active'
        });
    });
    articlesChanged();
  }

  Future<void> clear(String article) async {
    await db
        .delete('article_format', where: 'article_id=?', whereArgs: [article]);
    articlesChanged();
  }
}
