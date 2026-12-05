import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show Database;
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/sync/sync_engine.dart';
import 'package:english_vocab/src/sync/transports/directory_transport.dart';

import 'test_db.dart';

/// 构造一个"设备"：独立内存库 + 同步引擎 + 带同步记录的仓储，共享同一个同步目录。
Future<(Database, SyncEngine, WordRepository, WordbookRepository)> device(
    String dirPath, String deviceId) async {
  final db = await newTestDb();
  final engine =
      SyncEngine(db: db, deviceId: deviceId, transport: DirectoryTransport(dirPath));
  return (db, engine, WordRepository(db, sync: engine), WordbookRepository(db, sync: engine));
}

void main() {
  test('写操作自动记录同步日志', () async {
    final tmp = await Directory.systemTemp.createTemp('sync_log');
    final (db, _, words, _) = await device(tmp.path, 'devA');

    final w = await words.upsertByHeadword('apple');
    await words.saveNote(w.id, '笔记');
    await words.addSense(Sense(id: newId(), wordId: w.id, pos: 'n', gloss: '苹果'));

    final ops = await db.query('sync_operation');
    expect(ops.length, 3); // word + note + sense
  });

  test('离线改动通过 push/pull 同步到另一设备（断网后恢复）', () async {
    final tmp = await Directory.systemTemp.createTemp('sync_offline');
    final (_, engineA, wordsA, _) = await device(tmp.path, 'devA');
    final (dbB, engineB, wordsB, _) = await device(tmp.path, 'devB');

    // A 离线添加单词与释义（此时只写本地 + 日志）
    final w = await wordsA.upsertByHeadword('apple');
    await wordsA.addSense(Sense(id: newId(), wordId: w.id, pos: 'n', gloss: '苹果'));

    // 上线后 push → pull
    await engineA.push();
    await engineB.pull();

    final listB = await wordsB.list();
    expect(listB.map((e) => e.headword), contains('apple'));
    expect(listB.single.id, w.id); // 同一条记录，稳定 ID
    final sensesB = await wordsB.sensesOf(w.id);
    expect(sensesB.single.gloss, '苹果');
    expect(dbB, isNotNull);
  });

  test('重复同步幂等：同一操作只应用一次', () async {
    final tmp = await Directory.systemTemp.createTemp('sync_idem');
    final (_, engineA, wordsA, _) = await device(tmp.path, 'devA');
    final (_, engineB, wordsB, _) = await device(tmp.path, 'devB');

    await wordsA.upsertByHeadword('apple');
    await engineA.push();
    await engineB.pull();
    await engineB.pull(); // 重复拉取

    final listB = await wordsB.list();
    expect(listB.where((w) => w.headword == 'apple').length, 1);
  });

  test('两设备同时修改不同字段：自动合并，互不丢失', () async {
    final tmp = await Directory.systemTemp.createTemp('sync_merge');
    final (_, engineA, wordsA, _) = await device(tmp.path, 'devA');
    final (_, engineB, wordsB, _) = await device(tmp.path, 'devB');

    // 先同步一个共同单词
    final w = await wordsA.upsertByHeadword('apple');
    await engineA.push();
    await engineB.pull();

    // A 加释义，B 加笔记（并发修改不同字段）
    await wordsA.addSense(Sense(id: newId(), wordId: w.id, pos: 'n', gloss: '苹果'));
    await wordsB.saveNote(w.id, 'B 的笔记');

    await engineA.push();
    await engineB.pull(); // B 得到 A 的释义
    await engineB.push();
    await engineA.pull(); // A 得到 B 的笔记

    expect((await wordsB.sensesOf(w.id)).single.gloss, '苹果');
    expect((await wordsA.noteOf(w.id)).markdown, 'B 的笔记');
  });

  test('Markdown 冲突：双方并发修改同一笔记，保留双版本', () async {
    final tmp = await Directory.systemTemp.createTemp('sync_md');
    final (dbA, engineA, wordsA, _) = await device(tmp.path, 'devA');
    final (dbB, engineB, wordsB, _) = await device(tmp.path, 'devB');

    // 先同步共同单词 + 基础笔记
    final w = await wordsA.upsertByHeadword('apple');
    await wordsA.saveNote(w.id, 'base');
    await engineA.push();
    await engineB.pull();

    // 双方并发修改同一笔记
    await wordsA.saveNote(w.id, 'from-A');
    await wordsB.saveNote(w.id, 'from-B');

    await engineA.push();
    final (applied, conflicts) = await engineB.pull();

    expect(conflicts, 1);
    expect(applied, 0);
    // B 本地不被覆盖
    expect((await wordsB.noteOf(w.id)).markdown, 'from-B');
    // 远端版本被保留到冲突表
    final conflictRows = await dbB.query('sync_conflict');
    expect(conflictRows.length, 1);
  });
}
