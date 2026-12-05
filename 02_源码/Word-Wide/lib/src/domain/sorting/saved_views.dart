import 'dart:convert';
import 'package:sqflite/sqflite.dart';

class SavedVocabularyViews {
  SavedVocabularyViews(this.db);
  final Database db;
  static const _key = 'vocabulary_saved_views';

  Future<Map<String, Map<String, dynamic>>> load() async {
    final rows =
        await db.query('user_settings', where: 'key = ?', whereArgs: [_key]);
    if (rows.isEmpty) return {};
    try {
      final data = jsonDecode(rows.single['value'] as String);
      if (data is! Map) return {};
      return {
        for (final entry in data.entries)
          if (entry.key is String && entry.value is Map)
            entry.key as String: Map<String, dynamic>.from(entry.value as Map)
      };
    } on FormatException {
      return {};
    }
  }

  Future<void> save(String name, Map<String, dynamic> settings) async {
    final label = name.trim();
    if (label.isEmpty || label.length > 60)
      throw const FormatException('视图名称需要 1–60 个字符');
    final views = await load();
    if (!views.containsKey(label) && views.length >= 50)
      throw const FormatException('最多保存 50 个视图');
    views[label] = settings;
    await db.insert('user_settings', {'key': _key, 'value': jsonEncode(views)},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> remove(String name) async {
    final views = await load();
    views.remove(name);
    await db.insert('user_settings', {'key': _key, 'value': jsonEncode(views)},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
