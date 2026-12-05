import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/ids.dart';
import '../data/models.dart';
import '../data/repositories/relation_repository.dart';
import '../data/repositories/study_repository.dart';
import '../data/repositories/word_repository.dart';
import '../data/repositories/wordbook_repository.dart';
import 'cet4_sample.dart';
import 'cet6_sample.dart';

enum BuiltinWordbook {
  cet4('四级词书（ECDICT）', 'builtin: ecdict cet4', asset: 'cet4.json'),
  cet6('六级词书（ECDICT）', 'builtin: ecdict cet6', asset: 'cet6.json'),
  cet4Sample('四级示例词书', 'builtin: cet4 sample', csv: cet4SampleCsv),
  cet6Sample('六级示例词书', 'builtin: cet6 sample', csv: cet6SampleCsv);

  const BuiltinWordbook(this.title, this.source, {this.csv, this.asset});

  final String title;
  final String source;
  final String? csv;
  final String? asset;
}

/// 默认字段映射键。
const Map<String, String> defaultFieldMap = {
  'word': 'word',
  'meaning': 'meaning',
  'english_meaning': 'english_meaning',
  'phonetic': 'phonetic',
  'synonyms': 'synonyms',
  'derivatives': 'derivatives',
  'usage': 'usage',
  'part_of_speech': 'part_of_speech',
  'unit': 'unit',
  'example': 'example',
  'example_zh': 'example_zh',
  'translation': 'translation',
  'note': 'note',
  'tags': 'tags',
};

class ImportResult {
  int added = 0;
  int existed = 0;
  int skipped = 0;
  int failed = 0;
  final List<String> errors = [];
}

class ImportRow {
  final Map<String, String> fields;
  const ImportRow(this.fields);
}

class DictionaryImportResult {
  int sensesAdded = 0;
  int pronunciationsAdded = 0;
  int relationsAdded = 0;
  int usageAdded = 0;
  int examplesAdded = 0;
  int skipped = 0;
  final List<String> errors = [];
}

typedef BuiltinFields = ({String pos, String meaning, String ipa});

/// 词书 / 结构化数据导入：CSV、JSON；字段映射 + 预览 + 统计。
class WordbookImporter {
  final WordRepository words;
  final WordbookRepository books;
  final StudyRepository study;
  final RelationRepository? relations;
  WordbookImporter(this.words, this.books, this.study, {this.relations});

  final _builtinImports = <BuiltinWordbook, Future<ImportResult>>{};
  Future<Map<String, BuiltinFields>>? _builtinFields;
  final _builtinSources = <String, String>{};

  Future<List<Sense>> meaningChoices(String headword, String wordId) async {
    final result = <Sense>[];
    for (final book in [BuiltinWordbook.cet6, BuiltinWordbook.cet4]) {
      final row = (await _builtinRows(book))
          .where((r) =>
              normalizeHeadword(r.fields['word'] ?? '') ==
              normalizeHeadword(headword))
          .firstOrNull;
      if (row == null) continue;
      final meaning = _dictionaryMeaning(row);
      if (meaning.trim().isEmpty) continue;
      result.add(Sense(
          id: newId(),
          wordId: wordId,
          pos: row.fields['part_of_speech'] ?? '',
          gloss: meaning,
          source:
              '${book == BuiltinWordbook.cet6 ? 'book6' : 'book'}:builtin-${book.name}|${Uri.encodeComponent(book.title)}'));
    }
    return result;
  }

  Future<String?> lookupBuiltinMeaning(String headword) async {
    return (await _lookupBuiltinFields(headword))?.meaning;
  }

  Future<BuiltinFields?> _lookupBuiltinFields(String headword) async {
    final index = _builtinFields ??= _loadBuiltinFields();
    try {
      return (await index)[normalizeHeadword(headword)];
    } catch (_) {
      if (identical(_builtinFields, index)) _builtinFields = null;
      rethrow;
    }
  }

  Future<Map<String, BuiltinFields>> _loadBuiltinFields() async {
    final fields = <String, BuiltinFields>{};
    for (final book in [BuiltinWordbook.cet6, BuiltinWordbook.cet4]) {
      for (final row in await _builtinRows(book)) {
        final key = normalizeHeadword(row.fields['word']!);
        final previous = fields[key];
        _builtinSources.putIfAbsent(
            key,
            () =>
                '${book == BuiltinWordbook.cet6 ? 'book6' : 'book'}:builtin-${book.name}|${Uri.encodeComponent(book.title)}');
        final pos = (row.fields['part_of_speech'] ?? '').trim();
        final ipa = (row.fields['phonetic'] ?? '').trim();
        fields[key] = (
          pos: previous != null && previous.pos.isNotEmpty ? previous.pos : pos,
          meaning: previous?.meaning ?? _dictionaryMeaning(row),
          ipa: previous != null && previous.ipa.isNotEmpty ? previous.ipa : ipa,
        );
      }
    }
    return fields;
  }

  Future<({BuiltinFields fields, Sense? sense})?> _missingBuiltinFields(
      Word word) async {
    if (!await words.isPersonal(word.id)) return null;
    final match = await _lookupBuiltinFields(word.headword);
    if (match == null) return null;
    final senses = await words.sensesOf(word.id);
    final pronunciations = await words.pronunciationsOf(word.id);
    final pos =
        senses.any((sense) => sense.pos.trim().isNotEmpty) ? '' : match.pos;
    final meaning = senses.any((sense) => sense.gloss.trim().isNotEmpty)
        ? ''
        : match.meaning;
    final ipa =
        pronunciations.any((item) => item.ipa?.trim().isNotEmpty ?? false)
            ? ''
            : match.ipa;
    if (pos.isEmpty && meaning.isEmpty && ipa.isEmpty) return null;
    final sense = senses
            .where(
              (item) =>
                  item.gloss.trim().isNotEmpty || item.pos.trim().isNotEmpty,
            )
            .firstOrNull ??
        senses.firstOrNull;
    return (fields: (pos: pos, meaning: meaning, ipa: ipa), sense: sense);
  }

  Future<BuiltinFields?> previewBuiltinSupplement(Word word) async =>
      (await _missingBuiltinFields(word))?.fields;

  Future<bool> supplementFromBuiltin(Word word) async {
    final current = await words.findById(word.id);
    if (current == null || current.normalized != word.normalized) return false;
    final missing = await _missingBuiltinFields(current);
    if (missing == null) return false;
    final fields = missing.fields;
    final previous = missing.sense;
    if (fields.pos.isNotEmpty || fields.meaning.isNotEmpty) {
      final sense = Sense(
        id: previous?.id ?? newId(),
        wordId: word.id,
        pos: fields.pos.isNotEmpty ? fields.pos : previous?.pos ?? '',
        gloss:
            fields.meaning.isNotEmpty ? fields.meaning : previous?.gloss ?? '',
        glossEn: previous?.glossEn,
        rank: previous?.rank ?? 0,
        source: fields.meaning.isNotEmpty
            ? (_builtinSources[word.normalized] ?? 'dictionary')
            : previous?.source ?? 'dictionary',
      );
      if (previous == null) {
        await words.addSense(sense);
      } else {
        await words.updateSense(sense);
      }
    }
    if (fields.ipa.isNotEmpty) {
      await words.addPronunciation(Pronunciation(
        id: newId(),
        wordId: word.id,
        accent: 'unspecified',
        ipa: fields.ipa,
      ));
    }
    return true;
  }

  Future<List<ImportRow>> _builtinRows(BuiltinWordbook book) async {
    final asset = book.asset;
    return asset == null
        ? previewCsv(book.csv!)
        : previewJson(await rootBundle.loadString('assets/wordbooks/$asset'));
  }

  Future<void> repairLegacySenseSources() async {
    final catalog = (await books.wordbooks())
        .where((b) => b.source.contains('cet4') || b.source.contains('cet6'))
        .toList()
      ..sort((a, b) => (b.source.contains('cet6') ? 1 : 0)
          .compareTo(a.source.contains('cet6') ? 1 : 0));
    for (final book in catalog) {
      final builtin = book.source.contains('cet6')
          ? BuiltinWordbook.cet6
          : BuiltinWordbook.cet4;
      final fields = {
        for (final row in await _builtinRows(builtin))
          normalizeHeadword(row.fields['word'] ?? ''): row.fields
      };
      final rows = await words.db.rawQuery(
          "SELECT DISTINCT s.*,w.normalized FROM sense s JOIN word w ON w.id=s.word_id JOIN wordbook_entry e ON e.word_id=w.id WHERE e.wordbook_id=? AND s.source='dictionary'",
          [book.id]);
      await words.db.transaction((t) async {
        for (final row in rows) {
          final field = fields[row['normalized']];
          if (field != null &&
              (field['meaning'] ?? '').trim() ==
                  (row['gloss'] as String).trim()) {
            await t.update(
                'sense',
                {
                  'source':
                      '${builtin == BuiltinWordbook.cet6 ? 'book6' : 'book'}:${book.id}|${Uri.encodeComponent(book.name)}'
                },
                where: 'id=? AND source=?',
                whereArgs: [row['id'], 'dictionary']);
          }
        }
      });
    }
  }

  Future<ImportResult> importBuiltin(BuiltinWordbook wordbook) async {
    final pending = _builtinImports[wordbook];
    if (pending != null) return pending;
    final operation =
        _importBuiltin(wordbook, _builtinImports.values.lastOrNull);
    _builtinImports[wordbook] = operation;
    try {
      return await operation;
    } finally {
      _builtinImports.remove(wordbook);
    }
  }

  Future<ImportResult> _importBuiltin(
      BuiltinWordbook wordbook, Future<ImportResult>? previous) async {
    try {
      await previous;
    } catch (_) {
      // A failed import should not prevent importing a different book.
    }
    final rows = await _builtinRows(wordbook);
    final existing = await books.wordbooks();
    final book =
        existing.where((book) => book.source == wordbook.source).firstOrNull ??
            await books.createWordbook(wordbook.title, source: wordbook.source);
    final members = await books.wordsOfWordbook(book.id);
    final imported = members.map((word) => word.normalized).toSet();
    final missing = rows
        .where(
            (row) => !imported.contains(normalizeHeadword(row.fields['word']!)))
        .toList();
    final result =
        await import(missing, wordbookId: book.id, deduplicateSenses: true);
    result.skipped += rows.length - missing.length;
    return result;
  }

  List<ImportRow> previewCsv(String csv,
      {Map<String, String>? mapping = defaultFieldMap}) {
    final records = _parseCsv(csv.replaceFirst(RegExp(r'^\uFEFF'), ''));
    if (records.isEmpty) return [];
    final header = records.first.map((field) => field.trim()).toList();
    return [
      for (final record in records.skip(1))
        ImportRow(_mapRow(header, record, mapping)),
    ];
  }

  List<ImportRow> previewText(String text) {
    final lines = const LineSplitter()
        .convert(text.replaceFirst(RegExp(r'^\uFEFF'), ''))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    return [
      for (final line in lines) ImportRow({'word': line})
    ];
  }

  List<ImportRow> previewMarkdown(String text, String filename) {
    final title = RegExp(r'^#\s+(.+)$', multiLine: true)
        .firstMatch(text)
        ?.group(1)
        ?.trim();
    final name =
        filename.replaceFirst(RegExp(r'\.md$', caseSensitive: false), '');
    return text.trim().isEmpty
        ? []
        : [
            ImportRow({'word': title ?? name, 'note': text})
          ];
  }

  List<ImportRow> previewJson(String json,
      {Map<String, String> mapping = defaultFieldMap}) {
    final data = jsonDecode(json.replaceFirst(RegExp(r'^\uFEFF'), ''));
    final list = data is List ? data : (data['items'] as List? ?? []);
    return list
        .whereType<Map>()
        .map((m) => ImportRow(
            m.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''))))
        .toList();
  }

  Future<List<ImportRow>> previewDictionary(List<ImportRow> rows) async {
    final matched = <ImportRow>[];
    final known = <String, bool>{};
    for (final row in rows) {
      final key = normalizeHeadword(row.fields['word'] ?? '');
      if (key.isEmpty ||
          (_dictionaryMeaning(row).isEmpty &&
              [
                'english_meaning',
                'phonetic',
                'example',
                'synonyms',
                'derivatives',
                'usage'
              ].every((field) => (row.fields[field] ?? '').trim().isEmpty))) {
        continue;
      }
      final exists = known[key] ?? (await words.findByNormalized(key) != null);
      known[key] = exists;
      if (exists) matched.add(row);
    }
    return matched;
  }

  bool _importingDictionary = false;

  Future<DictionaryImportResult> importDictionary(List<ImportRow> rows) async {
    if (_importingDictionary) throw StateError('已有字典导入正在进行');
    _importingDictionary = true;
    final result = DictionaryImportResult();
    try {
      for (final row in rows) {
        final headword = (row.fields['word'] ?? '').trim();
        try {
          final word =
              await words.findByNormalized(normalizeHeadword(headword));
          if (word == null) {
            result.skipped++;
            continue;
          }
          final meaning = _dictionaryMeaning(row);
          final english = (row.fields['english_meaning'] ?? '').trim();
          final pos = (row.fields['part_of_speech'] ?? '').trim();
          final example = (row.fields['example'] ?? '').trim();
          final translation = (row.fields['example_zh'] ?? '').trim();
          var added = false;
          if ((meaning.isNotEmpty || english.isNotEmpty) &&
              !(await words.allSensesOf(word.id)).any((sense) =>
                  sense.gloss.trim() == meaning &&
                  (english.isEmpty || sense.glossEn?.trim() == english) &&
                  (pos.isEmpty || sense.pos.trim() == pos))) {
            final senseAdded = await words.addSense(Sense(
              id: newId(),
              wordId: word.id,
              pos: pos,
              gloss: meaning,
              glossEn: english.isEmpty ? null : english,
              source: 'dictionary',
            ));
            if (senseAdded) {
              result.sensesAdded++;
              added = true;
            }
          }
          if (await _addImportedPhonetic(word.id, row.fields['phonetic'])) {
            result.pronunciationsAdded++;
            added = true;
          }
          if (example.isNotEmpty &&
              !(await words.examplesOf(word.id)).any((item) =>
                  item.en.trim() == example &&
                  (translation.isEmpty || item.zh?.trim() == translation))) {
            await words.addExample(Example(
              id: newId(),
              wordId: word.id,
              en: example,
              zh: translation.isEmpty ? null : translation,
              source: 'dictionary',
              addedAt: nowMs(),
            ));
            result.examplesAdded++;
            added = true;
          }
          final related = await _importDictionaryRelations(word, row);
          result.relationsAdded += related;
          if (related > 0) added = true;
          final usage = (row.fields['usage'] ?? '').trim();
          final repository = relations;
          if (repository != null && usage.isNotEmpty) {
            final note = await repository.wordUsage(word.id);
            final addition = '### 字典导入用法\n\n$usage';
            if (!note.markdown.contains(addition)) {
              await repository.saveUsage(
                  note.id,
                  [
                    if (note.markdown.trim().isNotEmpty)
                      note.markdown.trimRight(),
                    addition,
                  ].join('\n\n'));
              result.usageAdded++;
              added = true;
            }
          }
          if (!added) result.skipped++;
        } catch (error) {
          result.errors.add('$headword: $error');
        }
      }
      return result;
    } finally {
      _importingDictionary = false;
    }
  }

  Future<int> _importDictionaryRelations(Word word, ImportRow row) async {
    final repository = relations;
    if (repository == null) return 0;
    var added = 0;
    for (final entry
        in {'synonyms': 'synonym', 'derivatives': 'derivation'}.entries) {
      final value = (row.fields[entry.key] ?? '').trim();
      if (value.isEmpty) continue;
      final names = value.split(RegExp(r'[,;，；]'));
      final existing = (await repository.outgoing(word.id, type: entry.value))
          .map((relation) => relation.toWordId)
          .toSet();
      for (final name in names
          .map(normalizeHeadword)
          .where((name) => name.isNotEmpty)
          .toSet()) {
        final target = await words.findByNormalized(name);
        if (target == null || target.id == word.id || !existing.add(target.id))
          continue;
        final relation = await repository.addRelation(
          fromWordId: word.id,
          toWordId: target.id,
          type: entry.value,
          source: 'dictionary',
        );
        if (relation != null) added++;
      }
    }
    return added;
  }

  String _dictionaryMeaning(ImportRow row) {
    final meaning = (row.fields['meaning'] ?? '').trim();
    return (meaning.isEmpty ? row.fields['translation'] ?? '' : meaning)
        .replaceAll(r'\n', '\n')
        .trim();
  }

  Future<bool> _addImportedPhonetic(String wordId, String? value) async {
    final ipa = (value ?? '').trim().replaceAll(RegExp(r'^/+|/+$'), '').trim();
    if (ipa.isEmpty ||
        (await words.pronunciationsOf(wordId))
            .any((item) => item.ipa?.trim().isNotEmpty ?? false)) {
      return false;
    }
    await words.addPronunciation(Pronunciation(
      id: newId(),
      wordId: wordId,
      accent: 'unspecified',
      ipa: ipa,
    ));
    return true;
  }

  Future<ImportResult> import(
    List<ImportRow> rows, {
    String? wordbookId,
    String? unitId,
    bool deduplicateSenses = false,
  }) async {
    final result = ImportResult();
    final book = wordbookId == null
        ? null
        : (await books.wordbooks())
            .where((b) => b.id == wordbookId)
            .firstOrNull;
    final senseSource = book == null
        ? 'dictionary'
        : '${book.source.contains('cet6') || book.name.contains('六级') ? 'book6' : 'book'}:${book.id}|${Uri.encodeComponent(book.name)}';
    final units = <String, Unit>{
      if (wordbookId != null && unitId == null)
        for (final unit in await books.unitsOf(wordbookId))
          unit.name.trim(): unit,
    };
    final tags = <String, Tag>{};
    final existingEntries = wordbookId != null && unitId == null
        ? (await books.wordsOfWordbook(wordbookId))
            .map((word) => word.id)
            .toSet()
        : <String>{};
    for (final row in rows) {
      final headword = (row.fields['word'] ?? '').trim();
      if (headword.isEmpty) {
        result.skipped++;
        result.errors.add('缺少 word 字段：$row');
        continue;
      }
      try {
        final existed =
            await words.findByNormalized(normalizeHeadword(headword));
        final word = existed ??
            await words.upsertByHeadword(headword,
                source: wordbookId == null ? 'import' : 'wordbook');
        if (existed != null) {
          result.existed++;
        } else {
          result.added++;
        }
        if (existed == null || deduplicateSenses) {
          await study.cardOf(word.id);
        }

        final meaning = (row.fields['meaning'] ?? '').trim();
        final english = (row.fields['english_meaning'] ?? '').trim();
        final pos = (row.fields['part_of_speech'] ?? '').trim();
        if ((meaning.isNotEmpty || english.isNotEmpty || pos.isNotEmpty) &&
            (!deduplicateSenses ||
                !(await words.allSensesOf(word.id)).any((sense) =>
                    sense.pos == pos &&
                    sense.gloss == meaning &&
                    sense.source == senseSource))) {
          await words.addSense(Sense(
            id: newId(),
            wordId: word.id,
            pos: pos,
            gloss: meaning,
            glossEn: english.isEmpty ? null : english,
            source: senseSource,
          ));
        }
        await _addImportedPhonetic(word.id, row.fields['phonetic']);
        final example = (row.fields['example'] ?? '').trim();
        if (example.isNotEmpty) {
          final translation = (row.fields['example_zh'] ?? '').trim();
          await words.addExample(Example(
            id: newId(),
            wordId: word.id,
            en: example,
            zh: translation.isEmpty ? null : translation,
            source: 'import',
            addedAt: nowMs(),
          ));
        }
        final note = (row.fields['note'] ?? '').trim();
        if (note.isNotEmpty) {
          final current = await words.noteOf(word.id);
          await words.saveNote(word.id, '${current.markdown}\n$note'.trim());
        }
        final names = (row.fields['tags'] ?? '')
            .split(RegExp(r'[,;，；]'))
            .map((name) => name.trim())
            .where((name) => name.isNotEmpty)
            .toSet();
        for (final name in names) {
          final tag = tags[name] ??= await books.ensureTag(name);
          await books.tagWord(word.id, tag.id);
        }
        if (wordbookId != null) {
          final unitName = (row.fields['unit'] ?? '').trim();
          var targetUnit = unitId;
          if (targetUnit == null && unitName.isNotEmpty) {
            final unit = units[unitName] ??= await books.createUnit(
              wordbookId,
              unitName,
              sort: units.length,
            );
            targetUnit = unit.id;
          }
          if (targetUnit != null || existingEntries.add(word.id)) {
            try {
              await books.addEntry(wordbookId, word.id, unitId: targetUnit);
            } catch (_) {
              if (targetUnit == null) existingEntries.remove(word.id);
              rethrow;
            }
          }
        }
      } catch (e) {
        result.failed++;
        result.errors.add('$headword: $e');
      }
    }
    return result;
  }

  List<List<String>> _parseCsv(String csv) {
    final records = <List<String>>[];
    var record = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    void finishField() {
      record.add(buf.toString());
      buf.clear();
    }

    void finishRecord() {
      finishField();
      if (record.any((field) => field.trim().isNotEmpty)) records.add(record);
      record = [];
    }

    for (var i = 0; i < csv.length; i++) {
      final c = csv[i];
      if (inQuotes && c == '"' && i + 1 < csv.length && csv[i + 1] == '"') {
        buf.write('"');
        i++;
      } else if (c == '"' && (inQuotes || buf.isEmpty)) {
        inQuotes = !inQuotes;
      } else if (c == ',' && !inQuotes) {
        finishField();
      } else if (!inQuotes && (c == '\r' || c == '\n')) {
        finishRecord();
        if (c == '\r' && i + 1 < csv.length && csv[i + 1] == '\n') i++;
      } else {
        buf.write(c);
      }
    }
    if (inQuotes) throw const FormatException('CSV 引号未闭合');
    finishRecord();
    return records;
  }

  Map<String, String> _mapRow(
      List<String> header, List<String> values, Map<String, String>? mapping) {
    final raw = <String, String>{};
    for (var i = 0; i < header.length; i++) {
      raw[header[i]] = i < values.length ? values[i] : '';
    }
    if (mapping == null) return raw;
    final out = <String, String>{};
    mapping.forEach((target, source) {
      out[target] = raw[source] ?? '';
    });
    return out;
  }
}
