import 'package:sqflite/sqflite.dart';
import '../core/wiki_links.dart';

import '../data/models.dart';
import '../data/repositories/relation_repository.dart';
import '../data/repositories/word_repository.dart';

/// Markdown 导出：保留格式、笔记、例句、词性释义、双链、分类、本词用法与词族用法库。
class MarkdownExporter {
  final Database db;
  final WordRepository words;
  final RelationRepository relations;

  MarkdownExporter(this.db, this.words, this.relations);

  /// 导出单个单词；[embedFamily] 为 true 时内嵌当前词族的共享用法。
  Future<String> exportWord(Word word,
      {bool embedFamily = true, String? familyFile}) async {
    final senses = await words.sensesOf(word.id);
    final examples = await words.examplesOf(word.id);
    final note = await words.noteOf(word.id);
    final usage = await relations.wordUsage(word.id);
    final tags = await _tagsOf(word.id);
    final units = await _unitsOf(word.id);
    final family = await relations.familyOf(word.id);
    final pronunciations = await words.pronunciationsOf(word.id);

    final b = StringBuffer();
    b.writeln('---');
    b.writeln('word: ${word.headword}');
    if (senses.isNotEmpty) {
      b.writeln('part_of_speech:');
      for (final s in senses) {
        b.writeln('  - ${s.pos}');
      }
    }
    if (tags.isNotEmpty) {
      b.writeln('tags:');
      for (final t in tags) {
        b.writeln('  - $t');
      }
    }
    if (units.isNotEmpty) {
      b.writeln('units:');
      for (final u in units) {
        b.writeln('  - $u');
      }
    }
    if (family != null) b.writeln('word_family: ${family.name}');
    b.writeln('---');
    b.writeln();
    b.writeln('# ${word.headword}');
    b.writeln();

    final uk = pronunciations
        .where((p) => p.accent == 'uk')
        .map((p) => p.ipa)
        .whereType<String>()
        .join(', ');
    final us = pronunciations
        .where((p) => p.accent == 'us')
        .map((p) => p.ipa)
        .whereType<String>()
        .join(', ');
    if (uk.isNotEmpty || us.isNotEmpty) {
      b.writeln('## 音标');
      b.writeln();
      if (uk.isNotEmpty) b.writeln('英式：$uk');
      if (us.isNotEmpty) b.writeln('美式：$us');
      b.writeln();
    }

    if (senses.isNotEmpty) {
      b.writeln('## 释义');
      b.writeln();
      for (final s in senses) {
        final pos = s.pos.isEmpty ? '' : '${s.pos}. ';
        b.writeln('- $pos${s.gloss}');
      }
      b.writeln();
    }

    if (note.markdown.trim().isNotEmpty) {
      b.writeln('## 单词用法库');
      b.writeln();
      b.writeln(WikiLinks.portable(note.markdown));
      b.writeln();
    }

    if (examples.isNotEmpty) {
      b.writeln('## 例句');
      b.writeln();
      for (var i = 0; i < examples.length; i++) {
        b.writeln('${i + 1}. ${examples[i].en}');
        if (examples[i].zh != null && examples[i].zh!.isNotEmpty) {
          b.writeln('   ${examples[i].zh}');
        }
      }
      b.writeln();
    }

    if (usage.markdown.trim().isNotEmpty) {
      b.writeln('## 单词用法库（旧版内容）');
      b.writeln();
      b.writeln(WikiLinks.portable(usage.markdown));
      b.writeln();
    }

    if (family != null) {
      if (embedFamily) {
        final familyUsage = await relations.familyUsage(family.id);
        if (familyUsage.markdown.trim().isNotEmpty) {
          b.writeln('## 词族用法库');
          b.writeln();
          b.writeln(WikiLinks.portable(familyUsage.markdown));
          b.writeln();
        }
      } else {
        b.writeln('## 词族用法库');
        b.writeln();
        b.writeln(
            '参见：[${family.name}](${Uri.encodeComponent(familyFile ?? '词族-${family.name}.md')})');
        b.writeln();
      }
    }

    final derived = await relations.outgoing(word.id, type: 'derivation');
    final synonyms = await relations.outgoing(word.id, type: 'synonym');
    if (derived.isNotEmpty) {
      b.writeln('## 派生词');
      b.writeln();
      for (final r in derived) {
        b.writeln('- [[${await _headwordOf(r.toWordId)}]]');
      }
      b.writeln();
    }
    if (synonyms.isNotEmpty) {
      b.writeln('## 近义词');
      b.writeln();
      for (final r in synonyms) {
        b.writeln('- [[${await _headwordOf(r.toWordId)}]]');
      }
      b.writeln();
    }
    return b.toString();
  }

  /// 批量导出：每个词族单独一份文件，单词文件引用，避免共享内容多份副本。
  Future<Map<String, String>> exportBatch(List<Word> words) async {
    final out = <String, String>{};
    final seenFamilies = <String, WordFamily>{};
    final familyFiles = <String, String>{};
    final names = <String>{};
    String reserve(String name) {
      var safe = name
          .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
          .replaceAll(RegExp(r'[. ]+$'), '');
      if (safe.isEmpty) safe = 'word';
      if (RegExp(r'^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(?:\.|$)',
              caseSensitive: false)
          .hasMatch(safe)) safe = '_$safe';
      if (safe.length > 120) safe = String.fromCharCodes(safe.runes.take(100));
      var candidate = '$safe.md';
      for (var i = 2; !names.add(candidate.toLowerCase()); i++) {
        candidate = '$safe-$i.md';
      }
      return candidate;
    }

    for (final w in words) {
      final family = await relations.familyOf(w.id);
      if (family != null) seenFamilies[family.id] = family;
      final familyFile = family == null
          ? null
          : familyFiles.putIfAbsent(
              family.id,
              () => reserve('词族-${family.name}'),
            );
      out[reserve(w.headword)] =
          await exportWord(w, embedFamily: false, familyFile: familyFile);
    }
    for (final f in seenFamilies.values) {
      final usage = await relations.familyUsage(f.id);
      final members = await relations.familyMemberIds(f.id);
      final b = StringBuffer()
        ..writeln('---')
        ..writeln('word_family: ${f.name}')
        ..writeln('---')
        ..writeln()
        ..writeln('# 词族：${f.name}')
        ..writeln()
        ..writeln(
            '成员：${(await Future.wait(members.map(_headwordOf))).join('、')}')
        ..writeln()
        ..writeln(WikiLinks.portable(usage.markdown));
      out[familyFiles[f.id]!] = b.toString();
    }
    return out;
  }

  Future<List<String>> _tagsOf(String wordId) async {
    final rows = await db.rawQuery(
        'SELECT t.name FROM tag t JOIN word_tag wt ON wt.tag_id = t.id WHERE wt.word_id = ?',
        [wordId]);
    return rows.map((r) => r['name'] as String).toList();
  }

  Future<List<String>> _unitsOf(String wordId) async {
    final rows = await db.rawQuery(
        'SELECT u.name FROM unit u JOIN wordbook_entry e ON e.unit_id = u.id WHERE e.word_id = ?',
        [wordId]);
    return rows.map((r) => r['name'] as String).toList();
  }

  Future<String> _headwordOf(String wordId) async {
    final rows =
        await db.query('word', where: 'id = ?', whereArgs: [wordId], limit: 1);
    return rows.isEmpty ? wordId : (rows.first['headword'] as String);
  }
}
