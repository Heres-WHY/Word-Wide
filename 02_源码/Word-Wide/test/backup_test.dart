import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/import_export/backup.dart';

import 'test_db.dart';

void main() {
  test('普通备份排除旧同步设置，恢复保留本机设置并拒绝缺表文件', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final backup = BackupService(db);
    final word = await words.upsertByHeadword('apple');
    await db.insert(
        'user_settings', {'key': 'sync_webdav_pass', 'value': 'old-local'});
    final exported = await backup.exportJson();
    expect(exported, isNot(contains('sync_webdav_pass')));
    await expectLater(
        backup.restore(
            '{"format":"english_vocab_backup","format_version":1,"tables":{}}'),
        throwsFormatException);
    expect(await words.findById(word.id), isNotNull);
    await backup.restore(exported);
    expect((await db.query('user_settings')).single['value'], 'old-local');
  });

  test('备份与恢复：完整往返', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final backup = BackupService(db);

    // 写入数据
    final w = await words.upsertByHeadword('apple');
    await words.saveNote(w.id, '苹果笔记');

    // 导出 JSON
    final json = await backup.exportJson();
    final preview = await backup.preview(json);
    expect(preview['word'], 1);
    expect(preview['note'], 1);

    // 清空当前库（模拟数据丢失）
    await db.delete('note');
    await db.delete('word');

    // 恢复
    await backup.restore(json);

    final list = await words.list();
    expect(list.map((w) => w.headword), contains('apple'));
    final note = await words.noteOf(w.id);
    expect(note.markdown, '苹果笔记');
  });
}
