import 'package:sqflite/sqflite.dart';

import 'schema.dart';

/// 数据库连接管理。桌面端使用 ffi，移动端使用原生 sqflite。
class AppDatabase {
  AppDatabase._();

  static Database? _db;

  static Future<Database> open(String dbPath) async {
    if (_db != null) return _db!;
    _db = await openDatabase(
      dbPath,
      version: schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        for (final script in migrationVersions) {
          await _executeScript(db, script);
        }
      },
      onUpgrade: _applyMigrations,
    );
    return _db!;
  }

  static Future<void> _applyMigrations(
      Database db, int oldVersion, int newVersion) async {
    // 示例：后续版本把新增建表语句追加到 migrationVersions 并按索引执行。
    for (var v = oldVersion; v < newVersion; v++) {
      if (v < migrationVersions.length) {
        await _executeScript(db, migrationVersions[v]);
      }
    }
  }

  /// 逐条执行多语句脚本（Android 的 execSQL 不支持一次执行多条）。
  static Future<void> _executeScript(Database db, String script) async {
    for (final stmt in script.split(';')) {
      final s = stmt.trim();
      if (s.isEmpty) continue;
      await db.execute(s);
    }
  }

}
