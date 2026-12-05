import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// JSON 版本化完整备份 / 恢复。区别于 Markdown 导出：保留学习历史、调度状态、
/// 词族与用法、同步标识、测试记录等全部数据。
class BackupService {
  static const int formatVersion = 1;
  final Database db;
  final void Function()? onRestored;
  BackupService(this.db, {this.onRestored});
  static const _backupFolderKey = 'local_backup_folder';
  String? _backupFolder;

  static const List<String> _tables = [
    'word',
    'sense',
    'meaning_preference',
    'meaning_source_priority',
    'pronunciation',
    'note',
    'example',
    'word_relation',
    'word_family',
    'word_family_member',
    'usage_note',
    'wordbook',
    'unit',
    'wordbook_entry',
    'tag',
    'word_tag',
    'study_card',
    'daily_task',
    'review_event',
    'quiz_session',
    'quiz_attempt',
    'user_settings',
    'article',
    'article_comment',
    'article_format',
    'article_word',
    'article_anchor',
    'article_wordbook',
    'article_scene',
    'usage_item',
    'usage_article_source',
    'catalog_folder',
    'catalog_folder_book',
    'catalog_folder_scene',
    'usage_word_link',
  ];
  static const _ordinarySettings =
      "key NOT GLOB 'sync_*' AND key NOT IN ('device_id', 'local_backup_folder')";

  Future<String> exportJson() => db.transaction((txn) async {
        final payload = <String, Object?>{
          'format': 'english_vocab_backup',
          'format_version': formatVersion,
          'created_at': DateTime.now().toIso8601String(),
          'tables': <String, Object?>{},
        };
        final tables = payload['tables'] as Map<String, Object?>;
        for (final t in _tables) {
          tables[t] = await txn.query(t,
              where: t == 'user_settings' ? _ordinarySettings : null);
        }
        return const JsonEncoder.withIndent('  ').convert(payload);
      });

  Directory get backupDirectory =>
      Directory(_backupFolder ?? p.join(p.dirname(db.path), 'backups'));

  Future<void> loadBackupDirectory() async {
    final rows = await db.query('user_settings',
        where: 'key = ?', whereArgs: [_backupFolderKey]);
    final saved = rows.firstOrNull?['value'];
    _backupFolder = saved is String && p.isAbsolute(saved) ? saved : null;
  }

  Future<void> setBackupParent(String? parent) async {
    if (parent == null) {
      await db.delete('user_settings',
          where: 'key = ?', whereArgs: [_backupFolderKey]);
      _backupFolder = null;
      return;
    }
    if (!p.isAbsolute(parent)) throw ArgumentError('请选择完整的文件夹路径');
    final directory = Directory(p.join(parent, 'EnglishVocabBackups'));
    await directory.create(recursive: true);
    await db.insert(
        'user_settings', {'key': _backupFolderKey, 'value': directory.path},
        conflictAlgorithm: ConflictAlgorithm.replace);
    _backupFolder = directory.path;
  }

  Future<List<File>> automaticBackups() async {
    final directory = backupDirectory;
    if (!await directory.exists()) return [];
    final files = await directory
        .list()
        .where((item) =>
            item is File &&
            RegExp(r'^daily_[0-9]+\.json$').hasMatch(p.basename(item.path)))
        .cast<File>()
        .toList();
    return files..sort((a, b) => b.path.compareTo(a.path));
  }

  Future<File> writeLocalBackup(String prefix) async {
    final directory = backupDirectory;
    await directory.create(recursive: true);
    final name = '${prefix}_${DateTime.now().microsecondsSinceEpoch}.json';
    final target = File(p.join(directory.path, name));
    final staging = File('${target.path}.tmp');
    try {
      await staging.writeAsString(await exportJson(), flush: true);
      return await staging.rename(target.path);
    } finally {
      if (await staging.exists()) await staging.delete();
    }
  }

  Future<({int interval, int retention})> schedule() async {
    final rows = await db.rawQuery(
      "SELECT key, value FROM user_settings WHERE key IN ('backup_interval_days', 'backup_retention_days')",
    );
    final settings = {for (final row in rows) row['key']: row['value']};
    final interval =
        int.tryParse(settings['backup_interval_days']?.toString() ?? '');
    final retention =
        int.tryParse(settings['backup_retention_days']?.toString() ?? '');
    return (
      interval: const [0, 1, 7].contains(interval) ? interval! : 1,
      retention: const [14, 30, 90].contains(retention) ? retention! : 30,
    );
  }

  Future<void> setSchedule(int interval, int retention) async {
    await db.transaction((txn) async {
      await txn.rawInsert(
        'INSERT OR REPLACE INTO user_settings (key, value) VALUES (?, ?), (?, ?)',
        [
          'backup_interval_days',
          '$interval',
          'backup_retention_days',
          '$retention'
        ],
      );
    });
  }

  Future<File?> ensureDailyBackup() async {
    final settings = await schedule();
    if (settings.interval == 0) return null;
    final now = DateTime.now();
    final files = await automaticBackups();
    if (files.isNotEmpty &&
        now.difference(await files.first.lastModified()) <
            Duration(days: settings.interval)) {
      return files.first;
    }
    final created = await writeLocalBackup('daily');
    for (final file in files) {
      if (now.difference(await file.lastModified()) >
          Duration(days: settings.retention)) {
        await file.delete();
      }
    }
    return created;
  }

  Map<String, Object?> _readTables(String json) {
    final payload = jsonDecode(json);
    if (payload is! Map ||
        payload['format'] != 'english_vocab_backup' ||
        payload['format_version'] is! int ||
        (payload['format_version'] as int) < 1 ||
        (payload['format_version'] as int) > formatVersion) {
      throw const FormatException('备份格式或版本不受支持');
    }
    final tables = payload['tables'];
    if (tables is! Map<String, Object?> ||
        _tables
            .where((table) =>
                !table.startsWith('article') &&
                !table.startsWith('meaning_') &&
                table != 'usage_item' &&
                table != 'usage_article_source' &&
                table != 'usage_word_link' &&
                table != 'article_comment' &&
                !table.startsWith('catalog_folder'))
            .any((table) => tables[table] is! List) ||
        _tables.any(
            (table) => tables.containsKey(table) && tables[table] is! List)) {
      throw const FormatException('备份缺少必要数据表');
    }
    return tables;
  }

  /// 预览恢复内容：返回各表行数，供用户确认。
  Future<Map<String, int>> preview(String json) async {
    final tables = _readTables(json);
    final out = <String, int>{};
    tables.forEach((k, v) => out[k] = (v as List).length);
    return out;
  }

  ({int version, DateTime? createdAt}) metadata(String json) {
    _readTables(json);
    final payload = jsonDecode(json) as Map<String, Object?>;
    return (
      version: payload['format_version'] as int,
      createdAt: DateTime.tryParse(payload['created_at']?.toString() ?? ''),
    );
  }

  Future<void> restore(String json) async {
    final tables = _readTables(json);
    await db.transaction((txn) async {
      // 反向删除以尊重外键；再整体重建。
      for (final t in _tables.reversed) {
        await txn.delete(t,
            where: t == 'user_settings' ? _ordinarySettings : null);
      }
      for (final t in _tables) {
        final rows = (tables[t] as List?) ?? const [];
        for (final row in rows) {
          if (t == 'user_settings' &&
              row is Map &&
              (row['key'] == 'device_id' ||
                  row['key'] == _backupFolderKey ||
                  row['key'].toString().startsWith('sync_'))) continue;
          await txn.insert(
              t, (row as Map).map((k, v) => MapEntry(k.toString(), v)),
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
    });
    onRestored?.call();
  }
}
