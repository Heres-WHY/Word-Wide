import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:sqflite/sqflite.dart' as sqlite;
import 'package:english_vocab/src/data/database.dart';
import 'package:english_vocab/src/data/schema.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/article_repository.dart';

void main() {
  test(
      'version 1 upgrades without changing notes and articles survive closing database',
      () async {
    ffi.sqfliteFfiInit();
    sqlite.databaseFactory = ffi.databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('article-upgrade-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/test.db';
    final old = await ffi.databaseFactoryFfi.openDatabase(path,
        options: ffi.OpenDatabaseOptions(
            version: 1,
            onCreate: (db, v) async {
              for (final stmt in schemaV1.split(';')) {
                if (stmt.trim().isNotEmpty) await db.execute(stmt);
              }
            }));
    final words = WordRepository(old);
    final word = await words.addPersonalWord('preserved');
    await words.saveNote(word.id, '原有 Markdown\n- 不改变');
    await old.close();
    final db = await AppDatabase.open(path);
    expect(await db.getVersion(), schemaVersion);
    expect((await WordRepository(db).noteOf(word.id)).markdown,
        '原有 Markdown\n- 不改变');
    final article =
        await ArticleRepository(db).create('Persistence', 'One\n\nTwo');
    await db.close();
    final reopened = await ffi.databaseFactoryFfi.openDatabase(path);
    expect((await ArticleRepository(reopened).get(article.id))!.body,
        'One\n\nTwo');
    await reopened.close();
  });
}
