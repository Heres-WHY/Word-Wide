import 'package:sqflite/sqflite.dart';
import 'models.dart';
import '../learning/word_mastery.dart';

Word? chooseFamilyMain(
    List<Word> members, Set<String> verbs, String? selected) {
  if (members.isEmpty) return null;
  for (final word in members) {
    if (word.id == selected) return word;
  }
  final candidates = members.where((w) => verbs.contains(w.id)).toList();
  if (candidates.isNotEmpty) {
    candidates.sort((a, b) {
      final length = a.headword.length.compareTo(b.headword.length);
      return length != 0 ? length : a.id.compareTo(b.id);
    });
    return candidates.first;
  }
  final ordered = [...members]..sort((a, b) {
      final time = a.createdAt.compareTo(b.createdAt);
      return time != 0 ? time : a.id.compareTo(b.id);
    });
  return ordered.first;
}

class FamilyGroup {
  const FamilyGroup(
      {required this.family,
      required this.members,
      required this.main,
      required this.mastery,
      required this.sceneIds,
      required this.bookIds});
  final WordFamily family;
  final List<Word> members;
  final Word? main;
  final WordMastery mastery;
  final Set<String> sceneIds, bookIds;
  bool matches(
      {String query = '', String? scene, String? book, String band = 'all'}) {
    final q = query.trim().toLowerCase();
    return (q.isEmpty ||
            family.name.toLowerCase().contains(q) ||
            members.any((w) => w.normalized.contains(q))) &&
        (scene == null || sceneIds.contains(scene)) &&
        (book == null || bookIds.contains(book)) &&
        (band == 'all' || mastery.band == band);
  }
}

class FamilyCatalogRepository {
  FamilyCatalogRepository(this.db);
  final Database db;
  Future<Word?> mainWordFor(String familyId) async {
    final members = await db.rawQuery(
        'SELECT w.* FROM word_family_member m JOIN word w ON w.id = m.word_id WHERE m.family_id = ? AND w.deleted = 0',
        [familyId]);
    final verbs = await db.rawQuery(
        "SELECT DISTINCT s.word_id FROM effective_sense s JOIN word_family_member m ON m.word_id = s.word_id WHERE m.family_id = ? AND lower(s.pos) LIKE '%v%'",
        [familyId]);
    final preference = await db.query('user_settings',
        where: 'key = ?', whereArgs: ['family_main:$familyId']);
    return chooseFamilyMain(
        members.map(Word.fromMap).toList(),
        verbs.map((r) => r['word_id'] as String).toSet(),
        preference.firstOrNull?['value'] as String?);
  }

  Future<List<FamilyGroup>> load() async {
    final families = await db.query('word_family',
        where: 'deleted = 0', orderBy: 'name COLLATE NOCASE');
    final memberRows = await db.rawQuery(
        'SELECT m.family_id, w.* FROM word_family_member m JOIN word w ON w.id = m.word_id JOIN word_family f ON f.id = m.family_id WHERE w.deleted = 0 AND f.deleted = 0');
    final verbRows = await db.rawQuery(
        "SELECT DISTINCT word_id FROM effective_sense WHERE lower(pos) LIKE '%v%'");
    final preferences = await db.rawQuery(
        "SELECT key, value FROM user_settings WHERE key LIKE 'family_main:%'");
    final tags = await db.query('word_tag');
    final books = await db.query('wordbook_entry');
    final mastery = await loadWordMastery(db);
    final members = <String, List<Word>>{};
    for (final row in memberRows) {
      members
          .putIfAbsent(row['family_id'] as String, () => [])
          .add(Word.fromMap(row));
    }
    final verbs = verbRows.map((r) => r['word_id'] as String).toSet();
    final chosen = {
      for (final r in preferences) r['key'] as String: r['value'] as String?
    };
    Set<String> related(
            List<Map<String, Object?>> rows, String? id, String field) =>
        rows
            .where((r) => r['word_id'] == id)
            .map((r) => r[field] as String)
            .toSet();
    return [
      for (final row in families)
        (() {
          final family = WordFamily.fromMap(row);
          final words = members[family.id] ?? <Word>[];
          final main = chooseFamilyMain(
              words, verbs, chosen['family_main:${family.id}']);
          return FamilyGroup(
              family: family,
              members: words,
              main: main,
              mastery: mastery[main?.id] ?? const WordMastery(),
              sceneIds: related(tags, main?.id, 'tag_id'),
              bookIds: related(books, main?.id, 'wordbook_id'));
        })()
    ];
  }
}
