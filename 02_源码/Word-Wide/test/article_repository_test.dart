import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/data/repositories/article_repository.dart';
import 'package:english_vocab/src/import_export/backup.dart';
import 'test_db.dart';

void main() {
  test('articles preserve multiline drafts, versions, search and safe deletion',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final repo = ArticleRepository(db);
    final a = await repo.create(
        'Reading', 'First paragraph.\n\nSecond paragraph.\nEnd.');
    expect((await repo.get(a.id))!.body, a.body);
    expect(a.draft, isTrue);
    final b =
        await repo.save(a, 'Reading updated', a.body + '\nMore.', draft: false);
    expect(b.revision, 2);
    expect(b.draft, isFalse);
    await expectLater(
        repo.save(a, 'stale', 'wrong'), throwsA(isA<ArticleConflict>()));
    expect((await repo.list('second')).single.id, a.id);
    await expectLater(repo.save(b, '  ', 'lost'), throwsArgumentError);
    expect((await repo.get(a.id))!.body, b.body);
    await repo.delete(a.id);
    expect(await repo.get(a.id), isNull);
    expect(await repo.list(), isEmpty);
  });
  test('article backups round trip and pre-article backups remain valid',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final repo = ArticleRepository(db);
    final backup = BackupService(db);
    final a = await repo.create('草稿', 'a\n\nb');
    final data = await backup.exportJson();
    await repo.delete(a.id);
    await backup.restore(data);
    expect((await repo.get(a.id))!.body, 'a\n\nb');
    final old = jsonDecode(data) as Map<String, dynamic>;
    (old['tables'] as Map).remove('article');
    await backup.restore(jsonEncode(old));
    expect(await repo.list(), isEmpty);
  });
}
