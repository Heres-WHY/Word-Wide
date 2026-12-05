import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:english_vocab/src/core/data_profile.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'test_db.dart';

void main() {
  test('portable bundles use userdata beside either executable name', () async {
    final root = await Directory.systemTemp.createTemp('word-wide-portable-');
    addTearDown(() => root.delete(recursive: true));
    final bundle = Directory(p.join(root.path, 'bundle'));
    await bundle.create();
    await File(p.join(bundle.path, 'word_wide.portable'))
        .writeAsString('portable');
    for (final name in ['Word Wide.exe', 'english_vocab.exe']) {
      expect(
          await resolveWindowsDataDirectory(p.join(root.path, 'legacy'),
              executable: p.join(bundle.path, name)),
          p.join(bundle.path, 'userdata'));
    }
    // Moving the whole bundle also moves its profile, independently of AppData.
    final relocated = await bundle.rename(p.join(root.path, 'relocated'));
    expect(
        await resolveWindowsDataDirectory(p.join(root.path, 'legacy'),
            executable: p.join(relocated.path, 'Word Wide.exe')),
        p.join(relocated.path, 'userdata'));
  });

  test('unmarked executables retain the normal profile directory', () async {
    final root = await Directory.systemTemp.createTemp('word-wide-unmarked-');
    addTearDown(() => root.delete(recursive: true));
    final current = p.join(root.path, 'normal');
    expect(
        await resolveWindowsDataDirectory(current,
            executable: p.join(root.path, 'Word Wide.exe')),
        current);
  });

  test('branding reuses a populated legacy library when new directory is empty',
      () async {
    final root =
        await Directory.systemTemp.createTemp('word-wide-profile-test-');
    addTearDown(() => root.delete(recursive: true));
    final legacy = Directory(p.join(root.path, 'english_vocab'));
    final current = Directory(p.join(root.path, 'Word Wide'));
    await legacy.create();
    await current.create();
    final old = await newTestDb(path: p.join(legacy.path, 'english_vocab.db'));
    await WordRepository(old).addPersonalWord('retained-word');
    await old.close();
    final fresh =
        await newTestDb(path: p.join(current.path, 'english_vocab.db'));
    await fresh.close();
    expect(
        await resolveWindowsDataDirectory(current.path,
            factory: databaseFactoryFfi),
        legacy.path);
    final verify =
        await newTestDb(path: p.join(legacy.path, 'english_vocab.db'));
    expect(
        (await WordRepository(verify).list()).single.headword, 'retained-word');
    await verify.close();
  });

  test('two populated libraries require explicit selection without merging',
      () async {
    final root =
        await Directory.systemTemp.createTemp('word-wide-profile-test-');
    addTearDown(() => root.delete(recursive: true));
    for (final name in ['english_vocab', 'Word Wide']) {
      final dir = Directory(p.join(root.path, name));
      await dir.create();
      final db = await newTestDb(path: p.join(dir.path, 'english_vocab.db'));
      await WordRepository(db)
          .addPersonalWord(name == 'english_vocab' ? 'old' : 'new');
      await db.close();
    }
    await expectLater(
        resolveWindowsDataDirectory(p.join(root.path, 'Word Wide'),
            factory: databaseFactoryFfi),
        throwsA(isA<DataProfileChoice>().having(
            (e) => e.profiles.map((p) => p.words).toList(), 'counts', [1, 1])));
  });
}
