import '../../core/search_query.dart';
import '../../core/definition_parts.dart';
import '../dictionary_index.dart';
import '../models.dart';
import 'word_repository.dart';

typedef VocabularyHit = ({String headword, String gloss, Word? word});

class VocabularySearch {
  VocabularySearch(this.words);
  final WordRepository words;
  static Future<DictionaryIndex>? _index;
  static Future<DictionaryIndex> _createIndex() async =>
      DictionaryIndex.create(await WordRepository.dictionaryEntries());
  Future<List<VocabularyHit>> search(
    String query, {
    Map<String, String> aliases = const {},
    void Function(List<VocabularyHit>)? onLocal,
  }) async {
    final parsed = SearchQuery.parse(query, aliases: aliases);
    final local = await words.search(query);
    final hits = <String, VocabularyHit>{};
    final definitions = <String, List<Sense>>{};
    if (local.isNotEmpty) {
      final rows = await words.db.query(
        'effective_sense',
        where: 'word_id IN (${List.filled(local.length, '?').join(',')})',
        whereArgs: local.map((w) => w.id).toList(),
        orderBy: 'rank ASC',
      );
      for (final row in rows) {
        final sense = Sense.fromMap(row);
        definitions.putIfAbsent(sense.wordId, () => []).add(sense);
      }
    }
    for (final word in local) {
      hits[word.normalized] = (
        headword: word.headword,
        gloss: (definitions[word.id] ?? []).map(definitionLines).join('；'),
        word: word,
      );
    }
    onLocal?.call(hits.values.toList());
    // A scoped query must never leak entries outside its selected collections.
    if (parsed.categories.isEmpty && parsed.terms.isNotEmpty) {
      final index = await (_index ??= _createIndex());
      for (final row in await index.search(parsed.terms)) {
        final key = row.word.toLowerCase();
        final previous = hits[key];
        if (previous == null || previous.gloss.isEmpty) {
          hits[key] = (
            headword: previous?.headword ?? row.word,
            gloss: definitionTextLines('', row.gloss),
            word: previous?.word,
          );
        }
      }
    }
    final result = hits.values.toList();
    final originalOrder = {
      for (var i = 0; i < result.length; i++) result[i].headword: i,
    };
    final text = parsed.terms.join(' ');
    int rank(VocabularyHit h) => h.headword.toLowerCase() == text
        ? 0
        : h.headword.toLowerCase().startsWith(text)
        ? 1
        : 2;
    result.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      if (rank(a) == 2)
        return originalOrder[a.headword]!.compareTo(originalOrder[b.headword]!);
      return a.headword.toLowerCase().compareTo(b.headword.toLowerCase());
    });
    return result.take(100).toList();
  }
}
