import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

class WordMarks extends ChangeNotifier {
  WordMarks(this.db);
  final Database db;
  bool _queued = false;
  Set<String> stars = {}, manual = {}, low = {};
  bool attention(String id) => manual.contains(id) || low.contains(id);
  void schedule() {
    if (_queued || !db.isOpen) return;
    _queued = true;
    scheduleMicrotask(() async {
      try {
        await refresh();
      } finally {
        _queued = false;
      }
    });
  }

  Future<void> refresh() async {
    if (!db.isOpen) return;
    final favorites = await db.rawQuery(
        "SELECT wt.word_id FROM word_tag wt JOIN tag t ON t.id=wt.tag_id WHERE t.name='收藏'");
    final flags = await db.rawQuery(
        "SELECT key FROM user_settings WHERE key LIKE 'word_attention:%' AND value='1'");
    final scores = await db.rawQuery(
        "SELECT word_id FROM review_event WHERE mode='quiz' AND rating IN ('good','again') GROUP BY word_id HAVING 1.0*SUM(CASE WHEN rating='good' THEN 1 ELSE 0 END)/COUNT(*) < 0.7");
    stars = favorites.map((r) => r['word_id'] as String).toSet();
    manual = flags
        .map((r) => (r['key'] as String).substring('word_attention:'.length))
        .toSet();
    low = scores.map((r) => r['word_id'] as String).toSet();
    notifyListeners();
  }

  Future<void> toggle(String id) async {
    await db.rawInsert(
        'INSERT OR REPLACE INTO user_settings(key,value) VALUES (?,?)',
        ['word_attention:$id', manual.contains(id) ? '0' : '1']);
    await refresh();
  }

  @override
  void dispose() {
    super.dispose();
  }
}
