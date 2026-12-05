import 'part_of_speech.dart';

import 'package:flutter/material.dart';

import '../core/services.dart';
import '../core/definition_parts.dart';
import '../data/models.dart';

Future<List<Sense>?> chooseMeaning(
  BuildContext context,
  String headword,
  String wordId, {
  VoidCallback? onManual,
}) async {
  final raw = await AppServices.words.allSensesOf(wordId);
  final builtin = await AppServices.importer.meaningChoices(headword, wordId);
  final dictionary = await AppServices.words.dictionaryMeaningChoice(headword);
  final groups = <String, List<Sense>>{};
  for (final s in [...raw, ...builtin, ...dictionary]) {
    final group = groups.putIfAbsent(s.source, () => []);
    if (!group.any((v) => v.gloss == s.gloss && v.pos == s.pos)) group.add(s);
  }
  if (!context.mounted) return null;
  return showDialog<List<Sense>>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('选择释义来源'),
      content: SizedBox(
        width: 520,
        height: groups.isEmpty ? 70 : 400,
        child: ListView(
          children: [
            if (groups.isEmpty) const Text('此词暂无词书释义，请手动输入。'),
            for (final entry in groups.entries)
              FutureBuilder<String>(
                future: AppServices.words.senseSourceLabel(entry.key),
                builder: (c, s) => Card(
                  child: ListTile(
                    title: Text(s.data ?? '来源…'),
                    subtitle: DefinitionText(
                      entry.value.map(definitionLines).join('\n'),
                    ),
                    onTap: () => Navigator.pop(c, entry.value),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (onManual != null)
          TextButton(
            onPressed: () {
              Navigator.pop(c);
              onManual();
            },
            child: const Text('手动输入释义'),
          ),
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
      ],
    ),
  );
}

class MeaningPrioritySettings extends StatefulWidget {
  const MeaningPrioritySettings({super.key});
  @override
  State<MeaningPrioritySettings> createState() =>
      _MeaningPrioritySettingsState();
}

class _MeaningPrioritySettingsState extends State<MeaningPrioritySettings> {
  List<String> _order = [];
  List<({String id, String name})> _books = [];
  static const labels = {
    'manual': '手动输入',
    'book6': '六级词书',
    'book': '其他词书',
    'dictionary': '字典导入',
    'ai': 'AI 释义',
  };
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await AppServices.db.query(
      'meaning_source_priority',
      orderBy: 'priority DESC',
    );
    final books = await AppServices.words.readingMeaningBooks();
    if (mounted) _books = books;
    if (mounted)
      setState(
        () => _order = rows.isEmpty
            ? labels.keys.toList()
            : rows
                  .map((r) => r['source'] as String)
                  .where((s) => !s.startsWith('reading-book:'))
                  .toList(),
      );
  }

  Future<void> _move(int index, int delta) async {
    final next = index + delta;
    if (next < 0 || next >= _order.length) return;
    final order = [..._order];
    final value = order.removeAt(index);
    order.insert(next, value);
    await AppServices.db.transaction((t) async {
      for (var i = 0; i < order.length; i++) {
        await t.rawInsert(
          'INSERT OR REPLACE INTO meaning_source_priority(source,priority) VALUES (?,?)',
          [order[i], (order.length - i) * 100],
        );
      }
    });
    if (mounted) setState(() => _order = order);
  }

  Future<void> _moveBook(int index, int delta) async {
    final next = index + delta;
    if (next < 0 || next >= _books.length) return;
    final books = [..._books];
    books.insert(next, books.removeAt(index));
    await AppServices.words.setReadingMeaningBooks(
      books.map((b) => b.id).toList(),
    );
    if (mounted) setState(() => _books = books);
  }

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      leading: const Icon(Icons.translate_rounded),
      title: const Text('释义来源默认顺序'),
      subtitle: const Text('从上到下优先；单词单独选择的来源优先于默认顺序'),
      children: [
        const ListTile(
          title: Text('阅读查词：词书优先级'),
          subtitle: Text('先用我的词库释义；没有时按下列词书顺序查找。顺序自动保存。'),
        ),
        if (_books.isEmpty) const ListTile(title: Text('尚未导入词书')),
        for (var i = 0; i < _books.length; i++)
          ListTile(
            title: Text('${i + 1}. ${_books[i].name}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '提高词书优先级',
                  onPressed: i == 0 ? null : () => _moveBook(i, -1),
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
                IconButton(
                  tooltip: '降低词书优先级',
                  onPressed: i == _books.length - 1
                      ? null
                      : () => _moveBook(i, 1),
                  icon: const Icon(Icons.arrow_downward_rounded),
                ),
              ],
            ),
          ),
        const Divider(),
        const ListTile(title: Text('词条详情：释义来源顺序')),
        for (var i = 0; i < _order.length; i++)
          ListTile(
            title: Text('${i + 1}. ${labels[_order[i]] ?? _order[i]}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '提高优先级',
                  onPressed: i == 0 ? null : () => _move(i, -1),
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
                IconButton(
                  tooltip: '降低优先级',
                  onPressed: i == _order.length - 1 ? null : () => _move(i, 1),
                  icon: const Icon(Icons.arrow_downward_rounded),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
