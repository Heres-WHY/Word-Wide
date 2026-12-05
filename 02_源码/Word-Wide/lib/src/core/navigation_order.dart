import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

class NavigationOrder extends ChangeNotifier {
  NavigationOrder([this.db]);
  final Database? db;
  List<String> _order = [];
  Future<void> load() async {
    _order = [];
    if (db == null) {
      notifyListeners();
      return;
    }
    final rows = await db!
        .query('user_settings', where: 'key=?', whereArgs: ['sidebar_order']);
    if (rows.isNotEmpty) {
      try {
        _order = List<String>.from(
            jsonDecode(rows.first['value'] as String) as List);
      } on FormatException {
        _order = [];
      } on TypeError {
        _order = [];
      }
    }
    notifyListeners();
  }

  List<T> sorted<T>(List<T> items, String Function(T) id) {
    final known = {for (var i = 0; i < _order.length; i++) _order[i]: i};
    final base = {for (var i = 0; i < items.length; i++) id(items[i]): i};
    return List<T>.from(items)
      ..sort((a, b) => (known[id(a)] ?? _order.length + base[id(a)]!)
          .compareTo(known[id(b)] ?? _order.length + base[id(b)]!));
  }

  Future<void> save(List<String> paths) async {
    final value = paths.toSet().toList();
    if (db != null)
      await db!.insert(
          'user_settings', {'key': 'sidebar_order', 'value': jsonEncode(value)},
          conflictAlgorithm: ConflictAlgorithm.replace);
    _order = value;
    notifyListeners();
  }
}
