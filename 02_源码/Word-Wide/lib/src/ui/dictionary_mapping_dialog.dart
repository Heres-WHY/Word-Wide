import 'package:flutter/material.dart';

import '../import_export/wordbook_importer.dart';

Future<List<ImportRow>?> chooseImportFields(
    BuildContext context, List<ImportRow> rows,
    {required bool dictionary}) {
  final labels = {
    'word': '单词（必选）',
    'meaning': '释义',
    'english_meaning': '英文释义',
    'phonetic': '通用音标',
    if (dictionary) 'synonyms': '近义词',
    if (dictionary) 'derivatives': '派生词',
    if (dictionary) 'usage': '用法与搭配',
    'part_of_speech': '词性',
    'example': '英文例句',
    'example_zh': '例句译文',
    if (!dictionary) 'note': '笔记',
    if (!dictionary) 'tags': '标签（逗号或分号分隔）',
  };
  const aliases = {
    'word': ['word', 'headword', '单词', '词条'],
    'meaning': ['meaning', 'translation', '释义', '中文释义'],
    'english_meaning': ['english_meaning', 'definition', 'gloss_en', '英文释义'],
    'phonetic': ['phonetic', 'ipa', '音标'],
    'synonyms': ['synonyms', '近义词'],
    'derivatives': ['derivatives', '派生词'],
    'usage': ['usage', '用法', '搭配'],
    'part_of_speech': ['part_of_speech', '词性'],
    'example': ['example', 'sentence', '英文例句', '例句'],
    'example_zh': ['example_zh', 'sentence_zh', '例句译文', '中文例句'],
    'note': ['note', '笔记', '备注'],
    'unit': ['unit', '单元', '章节'],
    'tags': ['tags', 'tag', '标签'],
  };
  final columns = {
    for (final row in rows)
      for (final column in row.fields.keys)
        if (column.isNotEmpty) column,
  };
  final selected = {
    for (final key in labels.keys)
      key: aliases[key]!
              .map((alias) => columns
                  .where((column) => column.toLowerCase() == alias)
                  .firstOrNull)
              .whereType<String>()
              .firstOrNull ??
          '',
  };

  return showDialog<List<ImportRow>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(dictionary ? '匹配字典字段' : '匹配词书字段'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in labels.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('import-field-${entry.key}'),
                      initialValue: selected[entry.key],
                      isExpanded: true,
                      decoration: InputDecoration(labelText: entry.value),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('不导入')),
                        for (final column in columns)
                          DropdownMenuItem(
                            value: column,
                            child:
                                Text(column, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => selected[entry.key] = value ?? ''),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: selected['word']!.isEmpty ||
                    (dictionary &&
                        [
                          'meaning',
                          'english_meaning',
                          'phonetic',
                          'example',
                          'synonyms',
                          'derivatives',
                          'usage'
                        ].every((field) => selected[field]!.isEmpty))
                ? null
                : () => Navigator.pop(context, [
                      for (final row in rows)
                        ImportRow({
                          for (final entry in selected.entries)
                            if (entry.value.isNotEmpty)
                              entry.key: row.fields[entry.value] ?? '',
                        }),
                    ]),
            child: const Text('预览匹配'),
          ),
        ],
      ),
    ),
  );
}
