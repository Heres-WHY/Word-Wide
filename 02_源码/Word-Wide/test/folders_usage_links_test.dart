import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:sqflite/sqflite.dart' as sql;
import 'package:english_vocab/src/data/schema.dart';
import 'package:english_vocab/src/data/database.dart';
import 'package:english_vocab/src/data/repositories/catalog_folder_repository.dart';
import 'package:english_vocab/src/data/repositories/usage_word_links_repository.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/data/repositories/relation_repository.dart';
import 'package:english_vocab/src/data/repositories/article_links_repository.dart';
import 'package:english_vocab/src/import_export/backup.dart';
import 'test_db.dart';

void main() {
  test(
      'folder types stay separate and deleting a folder preserves its entries and words',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    await db.execute("PRAGMA foreign_keys=ON");
    final folders = CatalogFolderRepository(db), books = WordbookRepository(db);
    final book = await books.createWordbook('Book'),
        scene = await books.ensureTag('Scene');
    final w = await WordRepository(db).addPersonalWord('retained');
    await books.addEntry(book.id, w.id);
    await books.tagWord(w.id, scene.id);
    final f = await folders.create('book', 'School'),
        s = await folders.create('scene', 'School');
    await folders.move('book', book.id, f);
    await folders.move('scene', scene.id, s);
    expect((await folders.list('book')).single['count'], 1);
    expect((await folders.list('scene')).single['count'], 1);
    await expectLater(folders.move('book', book.id, s), throwsStateError);
    expect((await folders.assignments('book'))[book.id], f);
    await folders.rename(f, 'Learning');
    expect((await folders.list('book')).single['name'], 'Learning');
    await folders.delete(f);
    expect(await folders.assignments('book'), isEmpty);
    expect((await books.wordsOfWordbook(book.id)).single.id, w.id);
    expect((await folders.assignments('scene'))[scene.id], s);
    await folders.move('scene', scene.id, null);
    expect(await folders.assignments('scene'), isEmpty);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
      'word and phrase usage links are bidirectional, stable through rename and editing, and reversible',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    await db.execute("PRAGMA foreign_keys=ON");
    final words = WordRepository(db),
        articles = ArticleLinksRepository(db),
        links = UsageWordLinksRepository(db);
    final phrase = await words.addPersonalWord('take off'),
        owner = await words.addPersonalWord('launch');
    await words.saveNote(owner.id, '- take off into the sky');
    final doc = await articles.usageDocument(owner.id, 'word');
    final usage =
        await articles.registerUsage(owner.id, 'word', 2, 10, doc.text);
    await links.add(phrase.id, usage, owner.id);
    await links.add(phrase.id, usage, owner.id);
    expect(await links.targets(usage), hasLength(1));
    expect((await links.incoming(phrase.id)).single['owner_word_id'], owner.id);
    expect(
        (await links.outgoing('word', owner.id)).single['word_id'], phrase.id);
    await words.renameWord(phrase.id, 'lift off');
    expect((await links.targets(usage)).single['headword'], 'lift off');
    await words.saveNote(owner.id, 'Intro\n- take off into the sky');
    final moved = (await links.incoming(phrase.id)).single;
    expect(moved['start_pos'], 8);
    expect(moved['status'], 'active');
    await words.saveNote(owner.id, 'Entirely replaced.');
    expect((await links.incoming(phrase.id)).single['status'], isNot('active'));
    await links.remove(usage, phrase.id);
    expect(await links.incoming(phrase.id), isEmpty);
    expect(await links.targets(usage), isEmpty);
    expect((await words.noteOf(owner.id)).markdown, 'Entirely replaced.');
    expect(await words.findById(phrase.id), isNotNull);
  });

  test(
      'family usage links share a stable usage and survive full backup and old backup restore',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    await db.execute("PRAGMA foreign_keys=ON");
    final words = WordRepository(db),
        rel = RelationRepository(db),
        links = UsageWordLinksRepository(db),
        articles = ArticleLinksRepository(db);
    final a = await words.addPersonalWord('expression'),
        b = await words.addPersonalWord('express');
    final f = await rel.createFamily('express family');
    await rel.addMember(f.id, b.id);
    final note = await rel.familyUsage(f.id);
    await rel.saveUsage(note.id, '- shared expression');
    final doc = await articles.usageDocument(b.id, 'family');
    final u = await articles.registerUsage(
        b.id, 'family', 2, doc.text.length, doc.text);
    await links.add(a.id, u, b.id);
    final folder = await CatalogFolderRepository(db).create('book', 'Folder');
    final book = await WordbookRepository(db).createWordbook('Book');
    await CatalogFolderRepository(db).move('book', book.id, folder);
    final backup = BackupService(db), saved = await backup.exportJson();
    await backup.restore(saved);
    expect((await links.incoming(a.id)).single['scope'], 'family');
    expect((await links.outgoing('family', f.id)).single['usage_id'], u);
    expect((await CatalogFolderRepository(db).assignments('book'))[book.id],
        folder);
    final payload = jsonDecode(saved) as Map<String, dynamic>,
        tables = payload['tables'] as Map<String, dynamic>;
    for (final t in [
      'catalog_folder',
      'catalog_folder_book',
      'catalog_folder_scene',
      'usage_word_link'
    ]) {
      tables.remove(t);
    }
    await backup.restore(jsonEncode(payload));
    expect((await WordbookRepository(db).wordbooks()).single.id, book.id);
    expect(await CatalogFolderRepository(db).list('book'), isEmpty);
    expect(await links.incoming(a.id), isEmpty);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('v6 upgrade adds folder and link tables without changing previous notes',
      () async {
    ffi.sqfliteFfiInit();
    sql.databaseFactory = ffi.databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('folders-upgrade-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/old.db';
    final old = await ffi.databaseFactoryFfi.openDatabase(path,
        options: ffi.OpenDatabaseOptions(
            version: 6,
            onCreate: (db, v) async {
              for (final migration in migrationVersions.take(6)) {
                for (final statement in migration.split(';')) {
                  if (statement.trim().isNotEmpty) await db.execute(statement);
                }
              }
            }));
    final w = await WordRepository(old).addPersonalWord('old');
    await WordRepository(old).saveNote(w.id, 'Original note');
    await old.close();
    final upgraded = await AppDatabase.open(path);
    expect(await upgraded.getVersion(), 8);
    expect((await WordRepository(upgraded).noteOf(w.id)).markdown,
        'Original note');
    expect(await CatalogFolderRepository(upgraded).list('book'), isEmpty);
    await upgraded.close();
  });
}
