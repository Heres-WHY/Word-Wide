import 'dart:convert';
import 'package:sqflite/sqflite.dart';

class CatalogPreferences {
  CatalogPreferences(this.db, this.kind);
  final Database db;
  final String kind;
  String sort = 'custom';
  List<String> order = [];
  Set<String> stars = {}, pins = {};
  Map<String, int> created = {};
  Future<void> load() async {
    final rows = await db
        .query('user_settings', where: 'key = ?', whereArgs: ['catalog:$kind']);
    if (rows.isNotEmpty) {
      final r = jsonDecode(rows.first['value'] as String) as Map;
      sort = r['sort'] as String? ?? 'custom';
      order = List<String>.from(r['order'] as List? ?? []);
      stars = Set<String>.from(r['stars'] as List? ?? []);
      pins = Set<String>.from(r['pins'] as List? ?? []);
    }
    final times = await db.query('user_settings',
        where: 'key LIKE ?', whereArgs: ['catalog_created:$kind:%']);
    created = {
      for (final row in times)
        (row['key'] as String).substring('catalog_created:$kind:'.length):
            int.tryParse(row['value'] as String) ?? 0
    };
  }

  Future<void> save() => db.rawInsert(
          'INSERT OR REPLACE INTO user_settings(key,value) VALUES (?,?)', [
        'catalog:$kind',
        jsonEncode({
          'sort': sort,
          'order': order,
          'stars': stars.toList(),
          'pins': pins.toList()
        })
      ]).then((_) {});
  List<T> arrange<T>(
      List<T> items, String Function(T) id, Map<String, int> counts) {
    final base = {for (var i = 0; i < items.length; i++) id(items[i]): i};
    final result = List<T>.from(items);
    int rank(String s) =>
        order.contains(s) ? order.indexOf(s) : order.length + (base[s] ?? 0);
    result.sort((a, b) {
      final x = id(a), y = id(b);
      final pinned = (pins.contains(y) ? 1 : 0) - (pins.contains(x) ? 1 : 0);
      if (pinned != 0) return pinned;
      int n = 0;
      switch (sort) {
        case 'newest':
          n = (created[y] ?? 0).compareTo(created[x] ?? 0);
          break;
        case 'oldest':
          n = (created[x] ?? 0).compareTo(created[y] ?? 0);
          break;
        case 'most':
          n = (counts[y] ?? 0).compareTo(counts[x] ?? 0);
          break;
        case 'least':
          n = (counts[x] ?? 0).compareTo(counts[y] ?? 0);
          break;
      }
      return n != 0 ? n : rank(x).compareTo(rank(y));
    });
    return result;
  }
}
