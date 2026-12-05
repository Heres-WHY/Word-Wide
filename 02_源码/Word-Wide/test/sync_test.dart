import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/sync/sync_engine.dart';
import 'package:english_vocab/src/sync/transports/directory_transport.dart';

import 'test_db.dart';

void main() {
  test('同步冲突：双方并发修改 Markdown，保留双版本', () async {
    final tmp = await Directory.systemTemp.createTemp('sync_test');
    final dbA = await newTestDb();
    final dbB = await newTestDb();

    await dbA.insert('note', {
      'id': 'n1',
      'word_id': 'w1',
      'markdown': 'base',
      'updated_at': 100,
    });
    await dbB.insert('note', {
      'id': 'n1',
      'word_id': 'w1',
      'markdown': 'base',
      'updated_at': 100,
    });

    final engineA = SyncEngine(
        db: dbA, deviceId: 'devA', transport: DirectoryTransport(tmp.path));
    final engineB = SyncEngine(
        db: dbB, deviceId: 'devB', transport: DirectoryTransport(tmp.path));

    // 设备 A 本地修改并推送（base_version = 修改前 updated_at=100）
    await dbA.update('note', {'markdown': 'from-A', 'updated_at': 200},
        where: 'id = ?', whereArgs: ['n1']);
    await engineA.recordLocal(
        entity: 'note',
        entityId: 'n1',
        op: 'upsert',
        baseVersion: 100,
        payload: {'id': 'n1', 'word_id': 'w1', 'markdown': 'from-A', 'updated_at': 200});
    await engineA.push();

    // 设备 B 也本地修改（updated_at=150 > base_version=100），再拉取 A 的修改
    await dbB.update('note', {'markdown': 'from-B', 'updated_at': 150},
        where: 'id = ?', whereArgs: ['n1']);
    final (applied, conflicts) = await engineB.pull();

    expect(conflicts, 1);
    final local = await dbB.query('note', where: 'id = ?', whereArgs: ['n1']);
    expect(local.first['markdown'], 'from-B'); // 本地不被覆盖
    final conflictRows = await dbB.query('sync_conflict');
    expect(conflictRows.length, 1); // 远端版本被保留，待用户处理
    expect(applied, 0);
  });
}
