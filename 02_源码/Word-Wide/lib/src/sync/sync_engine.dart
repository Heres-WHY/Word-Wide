import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../core/ids.dart';
import '../data/models.dart';
import 'transports/sync_transport.dart';

/// 本地优先同步引擎：操作日志 + 幂等合并 + 冲突保留（不静默覆盖）。
///
/// 原则：
/// - 稳定 ID 标识记录，每次操作唯一 ID，重复执行不产生重复结果。
/// - 不同字段自动合并（整行 upsert）；Markdown 类实体并发修改保留双版本。
/// - 删除使用软删除标记传播，不立即物理删除。
class SyncEngine {
  final Database db;
  final String deviceId;
  final SyncTransport transport;

  SyncEngine({
    required this.db,
    required String? deviceId,
    required this.transport,
  }) : deviceId = deviceId ?? newId();

  /// 从 user_settings 读取或创建本设备稳定 ID（跨启动保持不变）。
  static Future<String> getOrCreateDeviceId(Database db) async {
    final rows = await db.query('user_settings',
        where: 'key = ?', whereArgs: ['device_id'], limit: 1);
    if (rows.isNotEmpty) return rows.first['value'] as String;
    final id = newId();
    await db.insert('user_settings', {'key': 'device_id', 'value': id});
    return id;
  }

  static const Set<String> _markdownEntities = {'note', 'usage_note', 'word_family'};

  /// 记录本地写操作（由各仓储在写操作时调用）。
  /// 在业务事务内必须传入同一 executor，避免日志提前提交或等待外层连接。
  Future<void> recordLocal({
    required String entity,
    required String entityId,
    required String op,
    required Map<String, Object?> payload,
    int baseVersion = 0,
    DatabaseExecutor? executor,
  }) async {
    await (executor ?? db).insert(
        'sync_operation',
        SyncOperation(
          id: newId(),
          entity: entity,
          entityId: entityId,
          op: op,
          baseVersion: baseVersion,
          timestamp: nowMs(),
          deviceId: deviceId,
          payload: jsonEncode(payload),
        ).toMap());
  }

  /// 将本设备未推送操作导出为同步文件（每设备一个固定文件，覆盖式写入）。
  Future<int> push() async {
    final rows = await db.query('sync_operation',
        where: 'device_id = ?', whereArgs: [deviceId], orderBy: 'timestamp ASC');
    if (rows.isEmpty) return 0;
    final ops = rows.map((r) => Map<String, Object?>.from(r)).toList();
    final name = 'ops_$deviceId.json';
    await transport.write(name, jsonEncode({'operations': ops}));
    return ops.length;
  }

  /// 拉取远端文件并幂等合并。返回（应用数, 冲突数）。
  Future<(int, int)> pull() async {
    var applied = 0;
    var conflicts = 0;
    final files = await transport.listFiles();
    for (final f in files) {
      final content = await transport.read(f);
      final data = jsonDecode(content) as Map<String, Object?>;
      final ops = (data['operations'] as List?) ?? const [];
      for (final raw in ops) {
        final op = SyncOperation.fromMap(
            (raw as Map).map((k, v) => MapEntry(k.toString(), v)));
        if (await _isApplied(op.id)) continue;
        if (_markdownEntities.contains(op.entity)) {
          if (await _applyMarkdown(op)) {
            conflicts++;
          } else {
            applied++;
          }
        } else {
          await _applyPlain(op);
          applied++;
        }
        await _markApplied(op.id);
      }
    }
    return (applied, conflicts);
  }

  Future<bool> _isApplied(String id) async {
    final rows = await db.query('applied_op', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> _markApplied(String id) => db.insert(
      'applied_op', {'id': id, 'applied_at': nowMs()},
      conflictAlgorithm: ConflictAlgorithm.ignore);

  Future<void> _applyPlain(SyncOperation op) async {
    final payload = op.payload == null
        ? <String, Object?>{}
        : (jsonDecode(op.payload!) as Map).map((k, v) => MapEntry(k.toString(), v));

    // word_tag 为复合主键（无 id 列），按 word_id + tag_id 处理。
    if (op.entity == 'word_tag') {
      final wordId = payload['word_id'] as String;
      final tagId = payload['tag_id'] as String;
      if (op.op == 'delete') {
        await db.delete('word_tag',
            where: 'word_id = ? AND tag_id = ?', whereArgs: [wordId, tagId]);
      } else {
        await db.insert('word_tag', {'word_id': wordId, 'tag_id': tagId},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      return;
    }

    payload['id'] = op.entityId;
    if (op.op == 'delete') {
      if (payload.containsKey('deleted')) {
        await db.update(op.entity, {'deleted': 1},
            where: 'id = ?', whereArgs: [op.entityId]);
      } else {
        await db.delete(op.entity, where: 'id = ?', whereArgs: [op.entityId]);
      }
    } else {
      await db.insert(op.entity, payload,
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  /// Markdown 类实体：乐观并发检查。本地已修改且与远端不同则保留双版本并生成冲突记录。
  /// 返回 true 表示产生了冲突（未覆盖本地），false 表示安全应用。
  Future<bool> _applyMarkdown(SyncOperation op) async {
    final local = await _entityById(op.entity, op.entityId);
    final remote = op.payload == null
        ? <String, Object?>{}
        : (jsonDecode(op.payload!) as Map).map((k, v) => MapEntry(k.toString(), v));
    final localMarkdown = (local?['markdown'] as String?) ?? '';
    final remoteMarkdown = (remote['markdown'] as String?) ?? '';
    final localUpdated = (local?['updated_at'] as int?) ?? 0;

    if (local != null && localUpdated > op.baseVersion && localMarkdown != remoteMarkdown) {
      // 双方并发修改：保留两份版本，不覆盖本地。
      await db.insert(
          'sync_conflict',
          {
            'id': newId(),
            'entity': op.entity,
            'entity_id': op.entityId,
            'local_json': jsonEncode(local),
            'remote_json': op.payload,
            'created_at': nowMs(),
            'resolved': 0,
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
      return true;
    }

    if (op.op == 'delete') {
      if (op.entity == 'word_family') {
        // 词族删除使用软删除标记，避免共享内容被静默删除。
        await db.update('word_family', {'deleted': 1, 'updated_at': nowMs()},
            where: 'id = ?', whereArgs: [op.entityId]);
      } else {
        await db.delete(op.entity, where: 'id = ?', whereArgs: [op.entityId]);
      }
    } else if (local == null) {
      remote['id'] = op.entityId;
      await db.insert(op.entity, remote);
    } else {
      await db.update(op.entity, remote,
          where: 'id = ?', whereArgs: [op.entityId]);
    }
    return false;
  }

  Future<Map<String, Object?>?> _entityById(String table, String id) async {
    final rows =
        await db.query(table, where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }
}
