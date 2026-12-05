import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show
        Database,
        OpenDatabaseOptions,
        databaseFactoryFfi,
        inMemoryDatabasePath,
        sqfliteFfiInit;

import 'package:english_vocab/src/data/schema.dart';

Future<Database> newTestDb({String? path}) async {
  sqfliteFfiInit();
  return databaseFactoryFfi.openDatabase(
    path ?? inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: schemaVersion,
      singleInstance: false, // 每次调用返回独立内存库，避免多设备测试互相串库
      onCreate: (db, version) async {
        for (final script in migrationVersions) {
          await db.execute(script);
        }
      },
    ),
  );
}
