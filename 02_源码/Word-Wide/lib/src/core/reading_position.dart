import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:archive/archive.dart';
import 'word_forms.dart';
import 'package:sqflite/sqflite.dart';

class ReadingPositions {
  const ReadingPositions(this.db);
  final DatabaseExecutor db;
  Future<Map<String, dynamic>> read(String key) async {
    final rows = await db
        .query('user_settings', where: 'key=?', whereArgs: ['resume:$key']);
    if (rows.isEmpty) return {};
    try {
      final value = jsonDecode(rows.first['value'] as String);
      return value is Map ? Map<String, dynamic>.from(value) : {};
    } catch (_) {
      return {};
    }
  }

  /// Progress and explicit daily check-ins share the existing settings/backup store.
  Future<void> saveProgress(String id, double progress,
      {bool completed = false}) async {
    final previous = await read('article_progress:$id');
    await write('article_progress:$id', {
      'progress': completed || previous['completed'] == true
          ? 1.0
          : progress.clamp(0.0, 1.0),
      'completed': completed || previous['completed'] == true,
    });
  }

  Future<void> checkIn(String id, {DateTime? date}) async {
    final now = date ?? DateTime.now();
    final day =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    await (db as Database).transaction((txn) async {
      final positions = ReadingPositions(txn);
      final saved = await positions.read('reading_day:$day');
      final articles = {
        ...(saved['articles'] as List? ?? []).cast<String>(),
        id
      };
      await positions
          .write('reading_day:$day', {'articles': articles.toList()});
    });
  }

  Future<Map<String, int>> readingDays() async {
    final rows = await db.query('user_settings',
        where: 'key LIKE ?', whereArgs: ['resume:reading_day:%']);
    final result = <String, int>{};
    for (final row in rows) {
      try {
        final value = jsonDecode(row['value'] as String) as Map;
        result[(row['key'] as String).substring('resume:reading_day:'.length)] =
            (value['articles'] as List).toSet().length;
      } catch (_) {/* Ignore damaged optional preferences. */}
    }
    return result;
  }

  static Map<String, dynamic>? _difficultyIndex;
  static Future<void>? _indexLoading;
  static Future<void> prepareDifficulty() => _indexLoading ??= () async {
        final bytes =
            await rootBundle.load('assets/dictionary/difficulty.json.gz');
        _difficultyIndex = jsonDecode(utf8
                .decode(GZipDecoder().decodeBytes(bytes.buffer.asUint8List())))
            as Map<String, dynamic>;
      }();

  /// Explainable heuristic; exam-list membership is not a CEFR certification.
  static ({String label, String reason}) difficulty(String body) {
    final tokens = RegExp(r"[A-Za-z]+(?:['’-][A-Za-z]+)*")
        .allMatches(body)
        .map((m) => m.group(0)!.toLowerCase())
        .toList();
    if (tokens.isEmpty) return (label: '待评估', reason: '没有可分析的英文正文');
    final sentences = body
        .split(RegExp(r'[.!?]+'))
        .where((s) => RegExp('[A-Za-z]').hasMatch(s))
        .length;
    final average = tokens.length / (sentences == 0 ? 1 : sentences);
    if (_difficultyIndex == null)
      return (
        label: average < 15
            ? '入门'
            : average < 25
                ? '中等'
                : '较难',
        reason: '词汇索引加载中，暂按句长估计'
      );
    final counts = <int, int>{1: 0, 4: 0, 6: 0, 0: 0};
    for (final word in tokens) {
      int? level = _difficultyIndex![word] as int?;
      if (level == null) {
        for (final root in {
          ...?irregularForms[word],
          ...regularWordRoots(word)
        }) {
          if (_difficultyIndex!.containsKey(root)) {
            level = _difficultyIndex![root] as int;
            break;
          }
        }
      }
      counts[level ?? 0] = (counts[level ?? 0] ?? 0) + 1;
    }
    final lexical =
        ((counts[6]! * .45 + counts[0]!) / tokens.length).clamp(0.0, 1.0);
    final score = 65 * lexical + 35 * (average / 35).clamp(0.0, 1.0);
    return (
      label: score < 20
          ? '入门'
          : score < 45
              ? '中等'
              : '较难',
      reason: '${tokens.length} 个词次 / ${tokens.toSet().length} 个不同词项 · 常用基础 ${counts[1]} · 四级 ${counts[4]} · 仅六级 ${counts[6]} · 词表外 ${counts[0]}\n'
          '平均句长 ${average.toStringAsFixed(1)} 词 · 综合分 ${score.round()}/100（词汇65%、句长35%）\n'
          '按出现次数统计并尝试词形还原；常用词由词频/核心词表识别。词表外可能包含专名，不直接等同生僻词；非CEFR认证。'
    );
  }

  Future<void> write(String key, Map<String, dynamic> value) => db
      .insert(
          'user_settings', {'key': 'resume:$key', 'value': jsonEncode(value)},
          conflictAlgorithm: ConflictAlgorithm.replace)
      .then((_) {});
}
