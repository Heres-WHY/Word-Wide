import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/ids.dart';
import 'package:english_vocab/src/core/wiki_links.dart';
import 'package:english_vocab/src/data/models.dart';
import 'package:english_vocab/src/data/repositories/relation_repository.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/wordbook_repository.dart';
import 'package:english_vocab/src/import_export/markdown_exporter.dart';

import 'test_db.dart';

void main() {
  test('搜索例句和标签时仍可组合 Unit 与学习状态', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final books = WordbookRepository(db);
    final apple = await words.addPersonalWord('apple');
    final book = await books.createWordbook('教材');
    final unit = await books.createUnit(book.id, '第一单元');
    final tag = await books.ensureTag('重点复习');
    await books.addEntry(book.id, apple.id, unitId: unit.id);
    await books.tagWord(apple.id, tag.id);
    await words.addExample(Example(
        id: 'example-search',
        wordId: apple.id,
        en: 'An apple fell.',
        addedAt: 0));
    expect(
        (await words.search('FELL',
                unitId: unit.id,
                tagId: tag.id,
                studyState: 'new',
                personalOnly: true))
            .single
            .id,
        apple.id);
    expect((await words.search('重点复习', unitId: unit.id)).single.id, apple.id);
    expect(await words.search('FELL', unitId: 'missing'), isEmpty);
    expect(await words.search('%'), isEmpty);
  });

  test('移动词族成员保留两份共享用法和个人归属', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final relations = RelationRepository(db);
    final apple = await words.addPersonalWord('apple');
    final pear = await words.addPersonalWord('pear');
    final source = await relations.createFamily('原词族');
    final target = await relations.createFamily('目标');
    await relations.addMember(source.id, apple.id);
    await relations.addMember(source.id, pear.id);
    final from = await relations.familyUsage(source.id);
    final to = await relations.familyUsage(target.id);
    await relations.saveUsage(from.id, '旧笔记');
    await relations.saveUsage(to.id, '新笔记');
    expect(
        await relations.moveFamilyMembers(
            sourceId: source.id,
            targetId: target.id,
            onlyWordId: apple.id,
            copySharedUsage: true),
        1);
    expect((await relations.familyOf(apple.id))!.id, target.id);
    expect((await relations.familyOf(pear.id))!.id, source.id);
    expect((await relations.familyUsage(source.id)).markdown, '旧笔记');
    expect((await relations.familyUsage(target.id)).markdown, '新笔记\n\n旧笔记');
  });
  test('ID 双链以目标 ID 为准，导出保留可读名称', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final source = await words.addPersonalWord('source');
    final target = await words.addPersonalWord('target');
    final other = await words.addPersonalWord('other');
    await words.saveNote(
        source.id, WikiLinks.format(other.headword, target.id));
    expect(await words.backlinks(other.headword), isEmpty);
    expect((await words.backlinks(target.headword)).single.id, source.id);
    await words.renameWord(target.id, 'renamed');
    final markdown = (await words.noteOf(source.id)).markdown;
    expect(markdown, WikiLinks.format('renamed', target.id));
    expect(WikiLinks.portable(markdown), '[[renamed]]');
  });

  test('重命名更新笔记和词族用法中的双链，保留词条 ID', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final relations = RelationRepository(db);
    final a = await words.upsertByHeadword('act');
    final b = await words.upsertByHeadword('action');
    await words.saveNote(a.id, 'See [[ Action ]] and [[actionable]].');
    final family = await relations.createFamily('行为');
    await relations.addMember(family.id, a.id);
    final usage = await relations.familyUsage(family.id);
    await relations.saveUsage(usage.id, 'Shared [[action]].');
    expect((await words.backlinks('action')).single.id, a.id);
    await words.renameWord(b.id, 'activity');
    expect((await words.findByNormalized('activity'))!.id, b.id);
    expect((await words.noteOf(a.id)).markdown,
        'See [[activity]] and [[actionable]].');
    expect((await relations.familyUsage(family.id)).markdown,
        'Shared [[activity]].');
    expect((await words.backlinks('activity')).single.id, a.id);
  });

  test('Markdown 批量导出避免路径穿越与文件名碰撞', () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final words = WordRepository(db);
    final relations = RelationRepository(db);
    final a = await words.upsertByHeadword('../word');
    final b = await words.upsertByHeadword('.._word');
    final reserved = await words.upsertByHeadword('CON');
    final files = await MarkdownExporter(db, words, relations)
        .exportBatch([a, b, reserved]);
    expect(files.keys, containsAll(['.._word.md', '.._word-2.md', '_CON.md']));
    expect(
        files.keys.every((name) => !name.contains('/') && !name.contains('\\')),
        isTrue);
  });
  test('搜索：前缀匹配、大小写无关', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    await words.upsertByHeadword('apple');
    await words.upsertByHeadword('banana');
    await words.upsertByHeadword('apply');

    final r1 = await words.search('app');
    expect(r1.map((w) => w.headword).toSet(), {'apple', 'apply'});

    final r2 = await words.search('APP');
    expect(r2.map((w) => w.headword).toSet(), {'apple', 'apply'});
  });

  test('重命名单词同步更新归一化', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final w = await words.upsertByHeadword('apple');
    await words.renameWord(w.id, 'Apple');
    final found = await words.findById(w.id);
    expect(found!.headword, 'Apple');
    expect(found.normalized, 'apple');
  });

  test('释义增删改', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final w = await words.upsertByHeadword('run');
    final s = Sense(id: newId(), wordId: w.id, pos: 'v', gloss: '跑');
    await words.addSense(s);

    var senses = await words.sensesOf(w.id);
    expect(senses.single.gloss, '跑');

    await words
        .updateSense(Sense(id: s.id, wordId: w.id, pos: 'v', gloss: '奔跑'));
    senses = await words.sensesOf(w.id);
    expect(senses.single.gloss, '奔跑');

    await words.deleteSense(s.id);
    senses = await words.sensesOf(w.id);
    expect(senses, isEmpty);
  });

  test('删除单词：软删除后不再出现在列表', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final w = await words.upsertByHeadword('apple');
    await words.softDelete(w.id);
    final list = await words.list();
    expect(list.map((e) => e.id), isNot(contains(w.id)));
  });

  test('回收站：恢复已删除的单词', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final w = await words.upsertByHeadword('apple');
    await words.softDelete(w.id);
    expect(await words.deletedWords(), hasLength(1));

    await words.restoreWord(w.id);
    expect(await words.deletedWords(), isEmpty);
    expect((await words.list()).map((e) => e.headword), contains('apple'));
  });

  test('反向链接：笔记中 [[单词]] 引用', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final apple = await words.upsertByHeadword('apple');
    final fruit = await words.upsertByHeadword('fruit');
    await words.saveNote(fruit.id, '一种 [[apple]] 相关的水果');

    final backlinks = await words.backlinks('apple');
    expect(backlinks.map((w) => w.headword), contains('fruit'));
  });

  test('标签：添加、查看、取消', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final wordbooks = WordbookRepository(db);
    final w = await words.upsertByHeadword('apple');

    final tag = await wordbooks.ensureTag('四级');
    await wordbooks.tagWord(w.id, tag.id);
    var tags = await wordbooks.tagsOf(w.id);
    expect(tags.map((t) => t.name), ['四级']);

    await wordbooks.untagWord(w.id, tag.id);
    tags = await wordbooks.tagsOf(w.id);
    expect(tags, isEmpty);

    final tag2 = await wordbooks.ensureTag('四级');
    expect(tag2.id, tag.id);
  });

  test('关系：建立派生词自动生成双向链接', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final relations = RelationRepository(db);
    final apple = await words.upsertByHeadword('apple');
    final fruit = await words.upsertByHeadword('fruit');

    await relations.addRelation(
        fromWordId: apple.id, toWordId: fruit.id, type: 'derivation');

    // apple 能看到 fruit，fruit 也能看到 apple（双向）
    final fromApple = await relations.outgoing(apple.id);
    final fromFruit = await relations.outgoing(fruit.id);
    expect(fromApple.map((r) => r.toWordId), contains(fruit.id));
    expect(fromFruit.map((r) => r.toWordId), contains(apple.id));
  });

  test('修复历史单向关系为双向', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final relations = RelationRepository(db);
    final a = await words.upsertByHeadword('apple');
    final b = await words.upsertByHeadword('fruit');
    // 模拟历史单向关系（只有 a→b）
    await db.insert('word_relation', {
      'id': newId(),
      'from_word_id': a.id,
      'to_word_id': b.id,
      'type': 'derivation',
      'source': 'manual',
    });

    await relations.repairBidirectionalRelations();

    final fromB = await relations.outgoing(b.id);
    expect(fromB.map((r) => r.toWordId), contains(a.id));
  });

  test('彻底删除单词（物理删除）', () async {
    final db = await newTestDb();
    final words = WordRepository(db);
    final w = await words.upsertByHeadword('apple');
    await words.softDelete(w.id);
    await words.permanentlyDeleteWord(w.id);
    expect(await words.deletedWords(), isEmpty);
    expect(await words.findById(w.id), isNull);
  });
}
