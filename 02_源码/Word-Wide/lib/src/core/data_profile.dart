import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class DataProfile {
  const DataProfile(this.directory, this.words);
  final String directory;
  final int words;
}

class DataProfileChoice implements Exception {
  const DataProfileChoice(this.profiles);
  final List<DataProfile> profiles;
}

/// Never moves or merges databases. Branding must not hide the original library.
Future<String> resolveWindowsDataDirectory(String current,
    {DatabaseFactory? factory, String? executable}) async {
  // The marker makes release bundles portable without changing explicit --data-dir.
  if (executable != null) {
    final bundle = p.dirname(executable);
    if (await File(p.join(bundle, 'word_wide.portable')).exists()) {
      return p.join(bundle, 'userdata');
    }
  }
  final legacy = p.join(p.dirname(current), 'english_vocab');
  if (p.equals(current, legacy)) return current;
  final oldFile = p.join(legacy, 'english_vocab.db');
  final newFile = p.join(current, 'english_vocab.db');
  if (!await File(oldFile).exists()) return current;
  if (!await File(newFile).exists()) return legacy;

  Future<int> count(String path) async {
    final db = await (factory ?? databaseFactory).openDatabase(path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    try {
      return Sqflite.firstIntValue(await db
              .rawQuery('SELECT COUNT(*) FROM word WHERE deleted = 0')) ??
          0;
    } finally {
      await db.close();
    }
  }

  final oldCount = await count(oldFile);
  final newCount = await count(newFile);
  if (newCount == 0) return legacy;
  if (oldCount == 0) return current;
  throw DataProfileChoice(
      [DataProfile(legacy, oldCount), DataProfile(current, newCount)]);
}
