import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';

import 'test_db.dart';

/// 端到端验证核心流程：添加单词 → 查看释义 → 修改 Markdown 笔记 → 保存 → 重新读取。
void main() {
  test('单词笔记：保存后能重新读取，多次修改以最后一次为准', () async {
    final db = await newTestDb();
    final words = WordRepository(db);

    // 1. 添加单词
    final word = await words.upsertByHeadword('apple');
    expect(word.headword, 'apple');

    // 2. 添加释义
    await words.addSense(
        Sense(id: newId(), wordId: word.id, pos: 'n', gloss: '苹果'));
    final senses = await words.sensesOf(word.id);
    expect(senses.single.gloss, '苹果');

    // 3. 初始笔记为空
    final note0 = await words.noteOf(word.id);
    expect(note0.markdown, '');

    // 4. 保存笔记并重新读取
    const md1 = '## 苹果\n\n一种常见水果\n- 例句：I like apples.';
    await words.saveNote(word.id, md1);
    final note1 = await words.noteOf(word.id);
    expect(note1.markdown, md1);

    // 5. 再次修改并重新读取（以最后一次为准）
    const md2 = '## 苹果\n\n修改后的内容';
    await words.saveNote(word.id, md2);
    final note2 = await words.noteOf(word.id);
    expect(note2.markdown, md2);

    // 6. 词库列表能看到该单词
    final list = await words.list();
    expect(list.map((w) => w.headword), contains('apple'));
  });
}
