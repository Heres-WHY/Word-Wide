import '../../core/definition_parts.dart';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show compute;
import '../text_ranges.dart';
import '../article_events.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/ids.dart';
import '../../core/search_query.dart';
import '../../core/word_forms.dart';
import 'package:flutter/services.dart' show rootBundle;
import '../../core/wiki_links.dart';
import '../../sync/sync_engine.dart';
import '../models.dart';

/// 单词核心仓储：单词、义项、音标、笔记、例句。
/// 传入 [sync] 后，每次写操作会自动记录同步日志（离线优先）。
class WordRepository {
  final Database db;
  final SyncEngine? sync;
  WordRepository(this.db, {this.sync});

  Future<void> _record(
      String entity, String entityId, String op, Map<String, Object?> payload,
      {int baseVersion = 0}) async {
    final s = sync;
    if (s == null) return;
    await s.recordLocal(
        entity: entity,
        entityId: entityId,
        op: op,
        payload: payload,
        baseVersion: baseVersion);
  }

  // ---- Word ----

  static const personalWordPredicate = '''
    (w.source IN ('manual', 'reading') OR
      (w.source = 'import' AND (
        NOT EXISTS (SELECT 1 FROM wordbook_entry e WHERE e.word_id = w.id) OR
        EXISTS (SELECT 1 FROM example x WHERE x.word_id = w.id
                AND x.source IN ('reading', 'reading_ai')) OR
        EXISTS (SELECT 1 FROM word_relation r WHERE r.to_word_id = w.id
                AND r.type IN ('synonym', 'derivation'))
      )))
    ''';

  Future<bool> isPersonal(String id) async {
    final rows = await db.rawQuery(
        'SELECT 1 FROM word w WHERE w.id = ? AND w.deleted = 0 AND $personalWordPredicate',
        [id]);
    return rows.isNotEmpty;
  }

  Future<Word> addPersonalWord(String headword,
      {String source = 'manual'}) async {
    final word = await upsertByHeadword(headword, source: source);
    if (word.source == 'manual' || word.source == 'reading') return word;
    final changes = {'source': source, 'updated_at': nowMs()};
    await db.update('word', changes, where: 'id = ?', whereArgs: [word.id]);
    final updated = {...word.toMap(), ...changes};
    await _record('word', word.id, 'upsert', updated,
        baseVersion: word.updatedAt);
    return Word.fromMap(updated);
  }

  static const referenceDictionaryId='reference:ecdict';
  static const referenceDictionaryName='ECDICT 完整英汉词典';
  static const referenceDictionaryCount=399980;
  static const referenceDictionary=Wordbook(id:referenceDictionaryId,
    name:referenceDictionaryName,source:'builtin:ecdict-reference');
  static Future<Map<String, dynamic>>? _dictionaryLoading;
  static List<String>? _dictionaryHeadwords;

  /// Read-only resource book: no 400k personal words or learning cards created.
  Future<({int total,List<({String word,String gloss})> entries})> dictionaryPage(
      String query,{int offset=0,int limit=50}) async {
    final dictionary=await dictionaryEntries();
    final keys=_dictionaryHeadwords??=(dictionary.keys.toList()..sort());
    final prefix=query.trim().toLowerCase();
    int bound(String value) {
      var lo=0,hi=keys.length;
      while(lo<hi){final mid=(lo+hi)~/2;if(keys[mid].compareTo(value)<0){lo=mid+1;}else{hi=mid;}}
      return lo;
    }
    final start=prefix.isEmpty?0:bound(prefix);
    final end=prefix.isEmpty?keys.length:bound('$prefix\uffff');
    final total=end-start;
    final first=(start+offset.clamp(0,total)).clamp(start,end);
    final last=(first+limit.clamp(1,100)).clamp(first,end);
    return (total:total,entries:[for(var i=first;i<last;i++)
      (word:keys[i],gloss:definitionTextLines('',(dictionary[keys[i]] as List)[0] as String))]);
  }

  Future<List<Sense>> dictionaryMeaningChoice(String word) async {
    final row=(await dictionaryEntries())[word.trim().toLowerCase()] as List?;
    if(row==null) return [];
    return [for(final part in definitionParts('',row[0] as String))
      Sense(id:newId(),wordId:'',pos:part.pos,gloss:part.gloss,source:'dictionary')];
  }

  static Map<String, dynamic> _decodeDictionary(List<int> bytes) =>
      jsonDecode(utf8.decode(GZipDecoder().decodeBytes(bytes)))
          as Map<String, dynamic>;
  static Future<Map<String, dynamic>> dictionaryEntries() =>
      _dictionaryLoading ??= () async {
        final asset = await rootBundle.load('assets/dictionary/ecdict.json.gz');
        return compute(_decodeDictionary, asset.buffer.asUint8List());
      }();
  static Map<String, Map<String, Object?>>? _lookupLexicon;
  Future<List<({String word, String gloss, String source})>> lookup(
      String selected) async {
    final forms = await WordFormResolver(db).resolve(selected);
    final candidates = {selected.trim().toLowerCase(), ...forms};
    final results = <({String word, String gloss, String source})>[];
    for (final form in candidates) {
      final word = await findByNormalized(form);
      if (word != null) {
        final senses = await sensesOf(word.id);
        if (senses.isNotEmpty)
          results.add((
            word: word.headword,
            gloss: senses.map((s) => '${s.pos} ${s.gloss}'.trim()).join('；'),
            source: '现有词库'
          ));
      }
    }
    if (_lookupLexicon == null) {
      final lexicon = <String, Map<String, Object?>>{};
      for (final name in ['cet4', 'cet6']) {
        final rows = jsonDecode(
            await rootBundle.loadString('assets/wordbooks/$name.json')) as List;
        for (final row in rows) {
          lexicon[(row['word'] as String).toLowerCase()] = {
            'gloss': row['meaning'],
            'source': name == 'cet4' ? '内置四级词表' : '内置六级词表'
          };
        }
      }
      _lookupLexicon = lexicon;
    }
    for (final form in candidates) {
      final entry = _lookupLexicon![form];
      if (entry != null && !results.any((r) => r.word.toLowerCase() == form)) {
        final gloss = entry['gloss'];
        results.add((
          word: form,
          gloss: gloss is List ? gloss.join('；') : '$gloss',
          source: entry['source'] as String
        ));
      }
    }
    final dictionary = await dictionaryEntries();
    final normalized = selected.trim().toLowerCase();
    final allForms = {
      ...candidates,
      ...?irregularForms[normalized],
      ...regularWordRoots(normalized)
    };
    for (final form in allForms) {
      final row = dictionary[form] as List?;
      if (row != null && !results.any((r) => r.word.toLowerCase() == form)) {
        results.add(
            (word: form, gloss: row[0] as String, source: 'ECDICT 离线英汉词典'));
      }
    }
    return results;
  }

  /// Reading lookup is deliberately strict: personal meanings, then ranked
  /// imported books. Bundled dictionary fallback remains in legacy lookup().
  Future<({String word, String gloss, String source})?> readingMeaning(
    String selected,
  ) async {
    final forms = {
      selected.trim().toLowerCase(),
      ...await WordFormResolver(db).resolve(selected),
    };
    final books = await readingMeaningBooks();
    final found = <({Word word, List<Sense> senses})>[];
    for (final form in forms) {
      final word = await findByNormalized(form);
      if (word != null)
        found.add((word: word, senses: await allSensesOf(word.id)));
    }
    String gloss(List<Sense> senses) => senses
      .map((sense)=>definitionTextLines(sense.pos,
        sense.gloss.trim().isEmpty?sense.glossEn??'':sense.gloss))
      .where((value)=>value.trim().isNotEmpty).join('\n');
    for (final entry in found) {
      if (!await isPersonal(entry.word.id)) continue;
      final senses = await sensesOf(entry.word.id);
      final text = gloss(senses);
      if (text.isNotEmpty)
        return (word: entry.word.headword, gloss: text, source: '我的词库');
    }
    for (final book in books) {
      if(book.id==referenceDictionaryId){
        final dictionary=await dictionaryEntries();
        final candidates={...forms,...?irregularForms[selected.trim().toLowerCase()],
          ...regularWordRoots(selected.trim().toLowerCase())};
        for(final form in candidates){
          final row=dictionary[form] as List?;
          if(row!=null) return (word:form,gloss:definitionTextLines('',row[0] as String),source:'词书：$referenceDictionaryName');
        }
        continue;
      }
      for (final entry in found) {
        final senses = entry.senses.where((s) {
          if (!s.source.startsWith('book:') && !s.source.startsWith('book6:'))
            return false;
          return s.source
                  .substring(s.source.indexOf(':') + 1)
                  .split('|')
                  .first ==
              book.id;
        }).toList();
        final text = gloss(senses);
        if (text.isNotEmpty)
          return (
            word: entry.word.headword,
            gloss: text,
            source: '词书：${book.name}',
          );
        final bundled = await _importedBuiltinMeaning(book.id, entry.word);
        if (bundled != null)
          return (
            word: entry.word.headword,
            gloss: bundled,
            source: '词书：${book.name}',
          );
      }
    }
    return null;
  }

  static final _readingBookAssets = <String, Future<Map<String, dynamic>>>{};
  Future<String?> _importedBuiltinMeaning(String book, Word word) async {
    // Older imports discarded lower-priority senses. Read their original asset
    // only when this exact builtin book and its word membership really exist.
    final rows = await db.rawQuery(
      'SELECT b.source FROM wordbook b JOIN wordbook_entry e ON e.wordbook_id=b.id WHERE b.id=? AND e.word_id=? LIMIT 1',
      [book, word.id],
    );
    if (rows.isEmpty) return null;
    final source = rows.first['source'];
    final asset = source == 'builtin: ecdict cet4'
        ? 'cet4'
        : source == 'builtin: ecdict cet6'
        ? 'cet6'
        : null;
    if (asset == null) return null;
    final index = await _readingBookAssets.putIfAbsent(asset, () async {
      final data = jsonDecode(
        await rootBundle.loadString('assets/wordbooks/$asset.json'),
      ) as List;
      return {
        for (final row in data) (row['word'] as String).toLowerCase(): row,
      };
    });
    final row = index[word.normalized];
    if (row == null) return null;
    final meaning = row['meaning'];
    final gloss = meaning is List
        ? meaning.join('；')
        : meaning?.toString() ?? '';
    if (gloss.trim().isEmpty) return null;
    return definitionTextLines(row['part_of_speech'] as String? ?? '',gloss);
  }

  /// Per-book reader preference shares the existing persistent priority table.
  Future<List<({String id, String name})>> readingMeaningBooks() async {
    final rows = await db.rawQuery("""
      SELECT id,name FROM (
        SELECT b.id,b.name,coalesce(p.priority,0) AS priority FROM wordbook b
        LEFT JOIN meaning_source_priority p ON p.source='reading-book:' || b.id
        UNION ALL SELECT ?,?,coalesce((SELECT priority FROM meaning_source_priority WHERE source=?),-1)
      ) ORDER BY priority DESC,name,id
    """,[referenceDictionaryId,referenceDictionaryName,'reading-book:$referenceDictionaryId']);
    return rows
        .map((r) => (id: r['id'] as String, name: r['name'] as String))
        .toList();
  }

  Future<void> setReadingMeaningBooks(List<String> ids) async {
    await db.transaction((t) async {
      for (var i = 0; i < ids.length; i++) {
        await t.insert('meaning_source_priority', {
          'source': 'reading-book:${ids[i]}',
          'priority': ids.length - i,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
    articlesChanged();
  }

  Future<Word?> findByNormalized(String normalized) async {
    final rows = await db.query(
      'word',
      where: 'normalized = ? AND deleted = 0',
      whereArgs: [normalized],
      limit: 1,
    );
    return rows.isEmpty ? null : Word.fromMap(rows.first);
  }

  Future<Word?> findById(String id) async {
    final rows =
        await db.query('word', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Word.fromMap(rows.first);
  }

  /// 若已存在同 headword 的未删除词条则返回之，否则新建。重复时不做覆盖。
  Future<Word> upsertByHeadword(String headword,
      {String source = 'manual', String kind = 'word'}) async {
    final normalized = normalizeHeadword(headword);
    final existing = await findByNormalized(normalized);
    if (existing != null) return existing;
    final now = nowMs();
    final word = Word(
      id: newId(),
      headword: headword.trim(),
      normalized: normalized,
      kind: kind,
      source: source,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert('word', word.toMap());
    await _record('word', word.id, 'upsert', word.toMap());
    return word;
  }

  Future<void> softDelete(String id) async {
    final now = nowMs();
    await db.update('word', {'deleted': 1, 'updated_at': now},
        where: 'id = ?', whereArgs: [id]);
    await _record(
        'word', id, 'delete', {'id': id, 'deleted': 1, 'updated_at': now});
  }

  Future<List<Word>> list(
      {int? limit, int? offset, bool personalOnly = false}) async {
    final rows = await db.query(
      'word w',
      where:
          'w.deleted = 0${personalOnly ? ' AND $personalWordPredicate' : ''}',
      orderBy: 'normalized ASC',
      limit: limit,
      offset: offset,
    );
    return rows.map(Word.fromMap).toList();
  }

  // ---- Sense / Pronunciation ----

  Future<bool> addSense(Sense sense) async {
    final imported =
        sense.source == 'dictionary' ||
        sense.source.startsWith('book:') ||
        sense.source.startsWith('book6:');
    if (!imported) {
      await db.insert('sense', sense.toMap());
      await _record('sense', sense.id, 'upsert', sense.toMap());
      return true;
    }
    // Keep each book's provenance. Priority controls display, not retention.
    var inserted = false;
    await db.transaction((t) async {
      final rows = await t.query(
        'sense',
        where: 'word_id=? AND source=?',
        whereArgs: [sense.wordId, sense.source],
      );
      if (rows.any(
        (r) =>
            r['pos'] == sense.pos &&
            r['gloss'] == sense.gloss &&
            r['gloss_en'] == sense.glossEn,
      ))
        return;
      await t.insert('sense', sense.toMap());
      inserted = true;
    });
    if (inserted) await _record('sense', sense.id, 'upsert', sense.toMap());
    return inserted;
  }

  Future<void> selectMeaningSource(String word, String? source) async {
    if (source == null) {
      await db
          .delete('meaning_preference', where: 'word_id=?', whereArgs: [word]);
    } else {
      if ((await db.query('sense',
              where: 'word_id=? AND source=?', whereArgs: [word, source]))
          .isEmpty) throw StateError('此来源暂无释义');
      await db.insert('meaning_preference', {'word_id': word, 'source': source},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    articlesChanged();
  }

  Future<void> storeMeaningChoice(List<Sense> senses) async {
    await db.transaction((t) async {
      for (final sense in senses) {
        final existing = await t.query('sense',
            where: 'word_id=? AND source=? AND pos=? AND gloss=?',
            whereArgs: [sense.wordId, sense.source, sense.pos, sense.gloss]);
        if (existing.isEmpty) await t.insert('sense', sense.toMap());
      }
    });
  }

  Future<String> senseSourceLabel(String source) async {
    if (source == 'manual') return '我添加的';
    if (source.startsWith('book:') || source.startsWith('book6:')) {
      final parts = source.substring(source.indexOf(':') + 1).split('|');
      final rows = await db.query('wordbook',
          columns: ['name'], where: 'id=?', whereArgs: [parts.first]);
      return rows.isNotEmpty
          ? '词书：${rows.first['name']}'
          : parts.length > 1
              ? '词书：${Uri.decodeComponent(parts[1])}'
              : '已移除的词书';
    }
    return source == 'dictionary'
        ? '字典导入（旧数据未记录词书）'
        : source == 'ai'
            ? 'AI 生成'
            : source;
  }

  Future<List<Sense>> allSensesOf(String id) async => (await db.query('sense',
          where: 'word_id=?', whereArgs: [id], orderBy: 'rank'))
      .map(Sense.fromMap)
      .toList();
  Future<List<Sense>> sensesOf(String wordId) async {
    final rows = await db.query('effective_sense',
        where: 'word_id = ?', whereArgs: [wordId], orderBy: 'rank ASC');
    return rows.map(Sense.fromMap).toList();
  }

  Future<void> addPronunciation(Pronunciation p) async {
    await db.insert('pronunciation', p.toMap());
    await _record('pronunciation', p.id, 'upsert', p.toMap());
  }

  /// A late AI response cannot overwrite a corrected IPA or attach to a renamed word.
  Future<int> storeMissingPronunciations(String id, String expectedName,
      List<({String accent, String ipa})> values) async {
    return db.transaction((txn) async {
      final word = await txn.query('word', where: 'id=? AND deleted=0', whereArgs: [id]);
      if (word.isEmpty || word.single['normalized'] != normalizeHeadword(expectedName)) return 0;
      var count = 0;
      for (final value in values) {
        if (!const ['uk', 'us'].contains(value.accent) || value.ipa.trim().isEmpty) continue;
        final rows = await txn.query('pronunciation', where: 'word_id=? AND accent=?', whereArgs: [id, value.accent]);
        if (rows.any((r) => (r['ipa'] as String? ?? '').trim().isNotEmpty)) continue;
        if (rows.isEmpty) {
          final p = Pronunciation(id: newId(), wordId: id, accent: value.accent,
              ipa: value.ipa.trim(), source: 'ai:web');
          await txn.insert('pronunciation', p.toMap());
        } else {
          await txn.update('pronunciation', {'ipa': value.ipa.trim(), 'source': 'ai:web'},
            where: 'id=?', whereArgs: [rows.first['id']]);
        }
        count++;
      }
      return count;
    });
  }

  Future<List<Pronunciation>> pronunciationsOf(String wordId) async {
    final rows = await db
        .query('pronunciation', where: 'word_id = ?', whereArgs: [wordId]);
    return rows.map(Pronunciation.fromMap).toList();
  }

  // ---- Note ----

  Future<Note> noteOf(String wordId) async {
    final rows = await db.query('note',
        where: 'word_id = ?', whereArgs: [wordId], limit: 1);
    if (rows.isNotEmpty) return Note.fromMap(rows.first);
    final note = Note(id: newId(), wordId: wordId, updatedAt: nowMs());
    await db.insert('note', note.toMap());
    await _record('note', note.id, 'upsert', note.toMap());
    return note;
  }

  Future<void> saveNote(String wordId, String markdown) async {
    final rows = await db.query('note',
        where: 'word_id = ?', whereArgs: [wordId], limit: 1);
    if (rows.isEmpty) {
      final note = Note(
          id: newId(), wordId: wordId, markdown: markdown, updatedAt: nowMs());
      await db.insert('note', note.toMap());
      await _record('note', note.id, 'upsert', note.toMap());
    } else {
      final prev = Note.fromMap(rows.first);
      final now = nowMs();
      await db.transaction((txn) async {
        await rebaseUsageItems(txn, 'word', wordId, prev.markdown, markdown);
        await txn.update('note', {'markdown': markdown, 'updated_at': now},
            where: 'word_id = ?', whereArgs: [wordId]);
      });
      articlesChanged();
      await _record(
          'note',
          prev.id,
          'upsert',
          {
            'id': prev.id,
            'word_id': prev.wordId,
            'markdown': markdown,
            'updated_at': now,
          },
          baseVersion: prev.updatedAt);
    }
  }

  // ---- Example ----

  Future<void> addExample(Example e) async {
    await db.insert('example', e.toMap());
    await _record('example', e.id, 'upsert', e.toMap());
  }

  Future<bool> addExampleIfAbsent(Example example) async {
    final inserted = await db.transaction((t) async {
      if ((await t.query('word',columns:['id'],where:'id=? AND deleted=0',
          whereArgs:[example.wordId])).isEmpty) throw StateError('词条已删除');
      if ((await t.query('example',columns:['id'],where:'word_id=? AND lower(trim(en))=lower(?)',
          whereArgs:[example.wordId,example.en.trim()],limit:1)).isNotEmpty) return false;
      await t.insert('example',example.toMap()); return true;
    });
    if (inserted) await _record('example',example.id,'upsert',example.toMap());
    return inserted;
  }

  Future<List<Example>> examplesOf(String wordId) async {
    final rows = await db.query('example',
        where: 'word_id = ?',
        whereArgs: [wordId],
        orderBy: 'is_primary DESC, sort ASC, added_at ASC');
    return rows.map(Example.fromMap).toList();
  }

  Future<void> updateExample(Example example) async {
    await db.update('example', example.toMap(),
        where: 'id = ?', whereArgs: [example.id]);
    await _record('example', example.id, 'upsert', example.toMap());
  }

  Future<void> setExamplePrimary(Example example) async {
    await db.transaction((txn) async {
      await txn.update('example', {'is_primary': 0},
          where: 'word_id = ?', whereArgs: [example.wordId]);
      if (!example.isPrimary) {
        await txn.update('example', {'is_primary': 1},
            where: 'id = ?', whereArgs: [example.id]);
      }
    });
  }

  Future<void> toggleExampleFavorite(Example example) async {
    await db.update('example', {'favorite': example.favorite ? 0 : 1},
        where: 'id = ?', whereArgs: [example.id]);
  }

  Future<void> moveExample(Example example, int direction) async {
    await db.transaction((txn) async {
      final rows = await txn.query('example',
          columns: ['id'],
          where: 'word_id = ? AND is_primary = ?',
          whereArgs: [example.wordId, example.isPrimary ? 1 : 0],
          orderBy: 'sort ASC, added_at ASC, id ASC');
      final ids = rows.map((row) => row['id'] as String).toList();
      final from = ids.indexOf(example.id);
      final to = from + direction;
      if (from < 0 || to < 0 || to >= ids.length) return;
      ids.insert(to, ids.removeAt(from));
      for (var i = 0; i < ids.length; i++) {
        await txn.update('example', {'sort': i},
            where: 'id = ?', whereArgs: [ids[i]]);
      }
    });
  }

  /// A delayed translation cannot overwrite a manual translation or a changed sentence.
  Future<bool> fillExampleTranslation(String id, String expectedEnglish, String translation) async {
    if (translation.trim().isEmpty) return false;
    Map<String, Object?>? updated;
    await db.transaction((txn) async {
      final rows = await txn.query('example', where: 'id=? AND en=?', whereArgs: [id, expectedEnglish]);
      if (rows.isEmpty || (rows.single['zh'] as String? ?? '').trim().isNotEmpty) return;
      updated = {...rows.single, 'zh': translation.trim()};
      await txn.update('example', {'zh': translation.trim()}, where: 'id=?', whereArgs: [id]);
    });
    if (updated == null) return false;
    await _record('example', id, 'upsert', updated!);
    return true;
  }

  Future<void> deleteExample(String id) async {
    await db.delete('example', where: 'id = ?', whereArgs: [id]);
    await _record('example', id, 'delete', {'id': id});
  }

  // ---- 搜索 / 编辑 / 删除 ----

  /// 搜索：包含匹配（不必从首字母开始），支持英文单词与中文释义，大小写无关。
  Future<List<Word>> search(
    String q, {
    bool personalOnly = false,
    bool unclassifiedOnly = false,
    String? tagId,
    String? wordbookId,
    String? unitId,
    String? studyState,
    String prefix = '',
  }) async {
    final settings = await db.query('user_settings',
        columns: ['value'],
        where: 'key=?',
        whereArgs: ['interface_preferences']);
    Map<String, String> aliases = {};
    try {
      final raw = settings.isEmpty
          ? null
          : (jsonDecode(settings.first['value'] as String)
              as Map)['search_aliases'];
      if (raw is Map)
        aliases = {
          for (final e in raw.entries)
            if (e.value is String) e.key.toString(): e.value as String
        };
    } catch (_) {}
    final parsed = SearchQuery.parse(q, aliases: aliases);
    final conditions = ['w.deleted = 0'];
    final args = <Object?>[];
    if (personalOnly) conditions.add(personalWordPredicate);
    if (unclassifiedOnly)
      conditions.add(
          'NOT EXISTS (SELECT 1 FROM word_family_member fm JOIN word_family ff ON ff.id = fm.family_id WHERE fm.word_id = w.id AND ff.deleted = 0)');
    if (prefix.isNotEmpty) {
      conditions.add('substr(w.normalized, 1, ?) = ?');
      args.addAll([prefix.length, prefix.toLowerCase()]);
    }
    if (tagId != null) {
      conditions.add(
          'EXISTS (SELECT 1 FROM word_tag wt WHERE wt.word_id = w.id AND wt.tag_id = ?)');
      args.add(tagId);
    }
    if (wordbookId != null || unitId != null) {
      conditions
          .add('EXISTS (SELECT 1 FROM wordbook_entry e WHERE e.word_id = w.id '
              '${wordbookId == null ? '' : 'AND e.wordbook_id = ? '}'
              '${unitId == null ? '' : 'AND e.unit_id = ?'})');
      if (wordbookId != null) args.add(wordbookId);
      if (unitId != null) args.add(unitId);
    }
    if (studyState != null) {
      conditions.add(
          "COALESCE((SELECT state FROM study_card WHERE word_id = w.id), 'new') = ?");
      args.add(studyState);
    }
    for (final category in parsed.categories) {
      if (category == '我的词库' || category == '个人词库') {
        conditions.add(personalWordPredicate);
        continue;
      }
      var kind = '';
      var keyword = category;
      final colon = category.replaceAll('：', ':').indexOf(':');
      if (colon >= 0) {
        kind = category.substring(0, colon);
        keyword = category.substring(colon + 1);
      }
      if (category == '词书') {
        kind = '词书';
        keyword = '';
      }
      if (category == '场景') {
        kind = '场景';
        keyword = '';
      }
      final alternatives = <String>[];
      if (kind.isEmpty || kind == '词书' || kind == '单元') {
        alternatives.add(
            'EXISTS (SELECT 1 FROM wordbook_entry ce JOIN wordbook cb ON cb.id = ce.wordbook_id LEFT JOIN unit cu ON cu.id = ce.unit_id WHERE ce.word_id = w.id AND (instr(lower(cb.name), ?) > 0 OR instr(lower(cu.name), ?) > 0))');
        args.addAll([keyword, keyword]);
      }
      if (kind.isEmpty || kind == '场景') {
        alternatives.add(
            'EXISTS (SELECT 1 FROM word_tag ct JOIN tag cg ON cg.id = ct.tag_id WHERE ct.word_id = w.id AND instr(lower(cg.name), ?) > 0)');
        args.add(keyword);
      }
      conditions.add(
          alternatives.isEmpty ? '0 = 1' : '(${alternatives.join(' OR ')})');
    }
    for (final term in parsed.terms) {
      // Once a category is specified, text must match content, not the category
      // name again (e.g. the letter d in an ECDICT book title).
      if (parsed.categories.isNotEmpty) {
        conditions.add("""
          (instr(lower(w.headword), ?) > 0
           OR EXISTS (SELECT 1 FROM effective_sense s WHERE s.word_id = w.id AND
             (instr(lower(s.gloss), ?) > 0 OR instr(lower(s.gloss_en), ?) > 0))
           OR EXISTS (SELECT 1 FROM note n WHERE n.word_id = w.id AND instr(lower(n.markdown), ?) > 0)
           OR EXISTS (SELECT 1 FROM example x WHERE x.word_id = w.id AND
             (instr(lower(x.en), ?) > 0 OR instr(lower(x.zh), ?) > 0)))
        """);
        args.addAll(List.filled(6, term));
        continue;
      }
      conditions.add("""
        (instr(lower(w.headword), ?) > 0
         OR EXISTS (SELECT 1 FROM effective_sense s WHERE s.word_id = w.id
                    AND (instr(lower(s.gloss), ?) > 0 OR instr(lower(s.gloss_en), ?) > 0))
         OR EXISTS (SELECT 1 FROM note n WHERE n.word_id = w.id AND instr(lower(n.markdown), ?) > 0)
         OR EXISTS (SELECT 1 FROM example x WHERE x.word_id = w.id
                    AND (instr(lower(x.en), ?) > 0 OR instr(lower(x.zh), ?) > 0))
         OR EXISTS (SELECT 1 FROM word_tag wt JOIN tag t ON t.id = wt.tag_id
                    WHERE wt.word_id = w.id AND instr(lower(t.name), ?) > 0)
         OR EXISTS (SELECT 1 FROM wordbook_entry e JOIN wordbook b ON b.id = e.wordbook_id
                    LEFT JOIN unit u ON u.id = e.unit_id WHERE e.word_id = w.id
                    AND (instr(lower(b.name), ?) > 0 OR instr(lower(u.name), ?) > 0)))
      """);
      args.addAll(List.filled(9, term));
    }
    final rows = await db.rawQuery(
      'SELECT w.* FROM word w WHERE ${conditions.join(' AND ')} ORDER BY w.normalized ASC'
      '${q.trim().isNotEmpty ? ' LIMIT 100' : ''}',
      args,
    );
    return rows.map(Word.fromMap).toList();
  }

  /// 重命名单词（同步更新归一化字段）。
  Future<void> renameWord(String id, String newHeadword) async {
    final updated = await db.transaction((txn) => _renameInTransaction(txn, id, newHeadword));
    if (updated != null) await _record('word', id, 'upsert', updated);
  }

  Future<Map<String, Object?>?> _renameInTransaction(
      DatabaseExecutor txn, String id, String newHeadword) async {
    final name = newHeadword.trim();
    final normalized = normalizeHeadword(name);
    if (name.isEmpty || name.contains('[') || name.contains(']')) {
      throw ArgumentError('请输入不含方括号的单词或短语');
    }
      final rows = await txn
          .query('word', where: 'id = ? AND deleted = 0', whereArgs: [id]);
      if (rows.isEmpty) return null;
      final duplicate = await txn.query('word',
          columns: ['id'],
          where: 'normalized = ? AND deleted = 0 AND id != ?',
          whereArgs: [normalized, id],
          limit: 1);
      if (duplicate.isNotEmpty) throw StateError('已有同名单词');
      final old = rows.single;
      final changes = {
        'headword': name,
        'normalized': normalized,
        'updated_at': nowMs()
      };
      await txn.update('word', changes, where: 'id = ?', whereArgs: [id]);
      for (final table in ['note', 'usage_note']) {
        final linked = await txn.query(table,
            columns: ['id', 'markdown'], where: "instr(markdown, '[[') > 0");
        for (final row in linked) {
          final markdown = row['markdown'] as String;
          final rewritten =
              markdown.replaceAllMapped(WikiLinks.pattern, (match) {
            final link = WikiLinks.parse(match[1]!);
            final matches = link.id != null
                ? link.id == id
                : normalizeHeadword(link.label) == old['normalized'];
            return matches ? WikiLinks.format(name, link.id) : match[0]!;
          });
          if (rewritten != markdown) {
            await txn.update(
                table, {'markdown': rewritten, 'updated_at': nowMs()},
                where: 'id = ?', whereArgs: [row['id']]);
          }
        }
      }
      return {...old, ...changes};
  }

  Future<({Set<String> books, Set<String> scenes})> wordCollections(String id) async {
    final books = await db.query('wordbook_entry', columns: ['wordbook_id'],
        where: 'word_id=?', whereArgs: [id]);
    final scenes = await db.query('word_tag', columns: ['tag_id'],
        where: 'word_id=?', whereArgs: [id]);
    return (books: books.map((r) => r['wordbook_id'] as String).toSet(),
      scenes: scenes.map((r) => r['tag_id'] as String).toSet());
  }

  /// One edit is all-or-nothing; imported senses, stable word IDs, notes and SRS survive.
  Future<Word> saveEditedWord(String id, String name, List<Sense> senses,
      {required bool imported, required Set<String> books, required Set<String> scenes}) async {
    final records = <({String entity, String id, String op, Map<String, Object?> data})>[];
    void record(String entity, String key, String op, Map<String, Object?> data) =>
        records.add((entity: entity, id: key, op: op, data: data));
    final result = await db.transaction((txn) async {
      final changed = await _renameInTransaction(txn, id, name);
      if (changed == null) throw StateError('单词已删除，请重新打开');
      changed['source'] = changed['source'] == 'reading' ? 'reading' : 'manual';
      await txn.update('word', {'source': changed['source']}, where: 'id=?', whereArgs: [id]);
      record('word', id, 'upsert', changed);
      if (!imported) {
        final previous = await txn.query('sense', where: 'word_id=? AND source=?', whereArgs: [id, 'manual']);
        final retained = senses.map((s) => s.id).toSet();
        for (final row in previous.where((r) => !retained.contains(r['id']))) {
          await txn.delete('sense', where: 'id=?', whereArgs: [row['id']]);
          record('sense', row['id'] as String, 'delete', {'id': row['id']});
        }
      }
      for (final sense in senses) {
        if (sense.wordId != id || (!imported && sense.source != 'manual')) {
          throw StateError('释义所属词条或来源不正确');
        }
        final existing = await txn.query('sense', where: 'id=?', whereArgs: [sense.id]);
        if (existing.isNotEmpty && (existing.single['word_id'] != id ||
            (!imported && existing.single['source'] != 'manual'))) {
          throw StateError('不能覆盖词书原始释义');
        }
        if (imported && (await txn.query('sense', where: 'word_id=? AND source=? AND pos=? AND gloss=?',
            whereArgs: [id, sense.source, sense.pos, sense.gloss])).isNotEmpty) continue;
        await txn.insert('sense', sense.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
        record('sense', sense.id, 'upsert', sense.toMap());
      }
      await txn.delete('meaning_preference', where: 'word_id=?', whereArgs: [id]);
      if (senses.isNotEmpty) await txn.insert('meaning_preference',
        {'word_id': id, 'source': imported ? senses.first.source : 'manual'});
      final entries = await txn.query('wordbook_entry', where: 'word_id=?', whereArgs: [id]);
      for (final row in entries.where((e) => !books.contains(e['wordbook_id']))) {
        await txn.delete('wordbook_entry', where: 'id=?', whereArgs: [row['id']]);
        record('wordbook_entry', row['id'] as String, 'delete', {'id': row['id']});
      }
      for (final book in books.where((b) => !entries.any((e) => e['wordbook_id'] == b))) {
        final sort = Sqflite.firstIntValue(await txn.rawQuery(
            'SELECT MAX(sort) FROM wordbook_entry WHERE wordbook_id=?', [book])) ?? -1;
        final entry = WordbookEntry(id: newId(), wordbookId: book, wordId: id, sort: sort + 1);
        await txn.insert('wordbook_entry', entry.toMap());
        record('wordbook_entry', entry.id, 'upsert', entry.toMap());
      }
      final tags = await txn.query('word_tag', where: 'word_id=?', whereArgs: [id]);
      for (final row in tags.where((t) => !scenes.contains(t['tag_id']))) {
        await txn.delete('word_tag', where: 'word_id=? AND tag_id=?', whereArgs: [id, row['tag_id']]);
        record('word_tag', '$id:${row['tag_id']}', 'delete', {'word_id': id, 'tag_id': row['tag_id']});
      }
      for (final tag in scenes.where((t) => !tags.any((r) => r['tag_id'] == t))) {
        final row = {'word_id': id, 'tag_id': tag};
        await txn.insert('word_tag', row);
        record('word_tag', '$id:$tag', 'upsert', row);
      }
      return Word.fromMap(changed);
    });
    for (final event in records) {
      await _record(event.entity, event.id, event.op, event.data);
    }
    articlesChanged();
    return result;
  }

  Future<void> updateSense(Sense sense) async {
    await db
        .update('sense', sense.toMap(), where: 'id = ?', whereArgs: [sense.id]);
    await _record('sense', sense.id, 'upsert', sense.toMap());
  }

  Future<void> deleteSense(String id) async {
    await db.delete('sense', where: 'id = ?', whereArgs: [id]);
    await _record('sense', id, 'delete', {'id': id});
  }

  // ---- 回收站 ----

  /// 已软删除的单词（回收站）。
  Future<List<Word>> deletedWords() async {
    final rows = await db.query('word',
        where: 'deleted = 1', orderBy: 'updated_at DESC');
    return rows.map(Word.fromMap).toList();
  }

  /// 恢复已删除的单词。
  Future<void> restoreWord(String id) async {
    await db.update('word', {'deleted': 0, 'updated_at': nowMs()},
        where: 'id = ?', whereArgs: [id]);
    final rows =
        await db.query('word', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isNotEmpty) {
      await _record('word', id, 'upsert', rows.first);
    }
  }

  /// 彻底删除单词（物理删除，连同关联数据，不可恢复）。
  Future<void> permanentlyDeleteWord(String id) async {
    await db.transaction((txn) async {
      final usages = await txn.query('usage_item',
          columns: ['id'],
          where: 'scope=? AND owner_id=?',
          whereArgs: ['word', id]);
      for (final usage in usages) {
        await txn.delete('usage_article_source',
            where: 'usage_id=?', whereArgs: [usage['id']]);
      }
      await txn.delete('usage_item',
          where: 'scope=? AND owner_id=?', whereArgs: ['word', id]);
      await txn
          .delete('usage_article_source', where: 'word_id=?', whereArgs: [id]);
      await txn.delete('article_anchor', where: 'word_id=?', whereArgs: [id]);
      await txn.delete('article_word', where: 'word_id=?', whereArgs: [id]);
      await txn.delete('user_settings',
          where: 'key IN (?,?)',
          whereArgs: ['word_attention:$id', 'word_notes_unified:$id']);

      await txn.delete('word_relation',
          where: 'from_word_id = ? OR to_word_id = ?', whereArgs: [id, id]);
      await txn.delete('wordbook_entry', where: 'word_id = ?', whereArgs: [id]);
      await txn.delete('word_tag', where: 'word_id = ?', whereArgs: [id]);
      await txn
          .delete('word_family_member', where: 'word_id = ?', whereArgs: [id]);
      await txn.delete('usage_note', where: 'word_id = ?', whereArgs: [id]);
      await txn.delete('study_card', where: 'word_id = ?', whereArgs: [id]);
      await txn.delete('daily_task', where: 'word_id = ?', whereArgs: [id]);
      await txn.delete('review_event', where: 'word_id = ?', whereArgs: [id]);
      await txn.delete('quiz_attempt', where: 'word_id = ?', whereArgs: [id]);
      await txn.delete('word', where: 'id = ?', whereArgs: [id]);
    });
    articlesChanged();
    await _record('word', id, 'delete', {'id': id});
  }

  /// 清空回收站（彻底删除所有已删除单词）。
  Future<void> clearRecycleBin() async {
    final deleted = await deletedWords();
    for (final w in deleted) {
      await permanentlyDeleteWord(w.id);
    }
  }

  // ---- 反向链接 ----

  /// 按标签（场景）筛选单词。
  Future<List<Word>> byTag(String tagId, {bool personalOnly = false}) async {
    final rows = await db.rawQuery(
        'SELECT w.* FROM word w JOIN word_tag wt ON wt.word_id = w.id '
        'WHERE wt.tag_id = ? AND w.deleted = 0 '
        '${personalOnly ? 'AND $personalWordPredicate ' : ''}ORDER BY w.normalized ASC',
        [tagId]);
    return rows.map(Word.fromMap).toList();
  }

  /// 按词书筛选单词。
  Future<List<Word>> byWordbook(String wordbookId,
      {bool personalOnly = false}) async {
    final rows = await db.rawQuery(
        'SELECT DISTINCT w.* FROM word w '
        'JOIN wordbook_entry e ON e.word_id = w.id '
        'WHERE e.wordbook_id = ? AND w.deleted = 0 '
        '${personalOnly ? 'AND $personalWordPredicate ' : ''}ORDER BY w.normalized ASC',
        [wordbookId]);
    return rows.map(Word.fromMap).toList();
  }

  /// 笔记中提到 [[headword]] 的其它单词（反向链接）。
  Future<List<Word>> backlinks(String headword) async {
    final target = normalizeHeadword(headword);
    final targetId = (await findByNormalized(target))?.id;
    final links = await db.rawQuery("""
      SELECT word_id, markdown FROM note WHERE instr(markdown, '[[') > 0
      UNION ALL
      SELECT word_id, markdown FROM usage_note WHERE scope = 'word' AND instr(markdown, '[[') > 0
      UNION ALL
      SELECT m.word_id, n.markdown FROM usage_note n
      JOIN word_family_member m ON m.family_id = n.family_id
      WHERE n.scope = 'family' AND instr(n.markdown, '[[') > 0
    """);
    final sourceIds = <String>{
      for (final row in links)
        if (WikiLinks.pattern
            .allMatches(row['markdown'] as String)
            .any((match) {
          final link = WikiLinks.parse(match[1]!);
          return link.id != null
              ? link.id == targetId
              : normalizeHeadword(link.label) == target;
        }))
          row['word_id'] as String,
    };
    if (sourceIds.isEmpty) return [];
    return (await list()).where((word) => sourceIds.contains(word.id)).toList();
  }
}
