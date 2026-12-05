import 'example_translation_text.dart';
import 'package:flutter/material.dart';

import '../data/models.dart';

/// Existing example presentation, extracted to keep the detail page small.
class WordExampleList extends StatelessWidget {
  const WordExampleList({
    super.key,
    required this.examples,
    required this.expanded,
    required this.showAll,
    required this.onToggle,
    required this.renderExample,
    required this.onMenu,
    this.onTranslationSaved,
  });
  final Future<void> Function()? onTranslationSaved;
  final List<Example> examples;
  final bool expanded, showAll;
  final VoidCallback onToggle;
  final Widget Function(Example) renderExample;
  final void Function(Example, String) onMenu;
  String _source(Example e) {
    final remark = e.remark ?? '';
    final source = RegExp(r'来源文章[:：]\s*([^\n]+)').firstMatch(remark);
    if (source != null) return '来源文章：${source.group(1)!.trim()}';
    return remark.split('\n').where((s) => s.trim() != '原文例句').join(' · ').trim();
  }
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (examples.isEmpty) const Text('暂无例句，可添加阅读原句或自己的例句。'),
      for (final (i, e) in examples.take(expanded || showAll ? examples.length : 2).indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (examples.length > 1) Padding(padding: const EdgeInsets.only(right: 10, top: 2),
                child: Text('${i + 1}.', key: ValueKey('example-number-$i'),
                  style: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 18))),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    renderExample(e),
                    Padding(padding: const EdgeInsets.only(top: 5),
                      child: ExampleTranslationText(key: ValueKey('translation-${e.id}'),
                        example: e, onSaved: onTranslationSaved)),
                    if (_source(e).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5),
                      child: Align(alignment: Alignment.centerRight,
                        child: Text('—— ${_source(e)}', textAlign: TextAlign.right,
                          style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)))),
                    if (e.isPrimary || e.favorite)
                      Text(
                        [
                          if (e.isPrimary) '主要例句',
                          if (e.favorite) '已收藏',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12),
                      ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '例句选项',
                onSelected: (v) => onMenu(e, v),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('编辑例句')),
                  const PopupMenuItem(value: 'delete', child: Text('删除例句')),
                  PopupMenuItem(
                    value: 'primary',
                    child: Text(e.isPrimary ? '取消主要例句' : '设为主要例句'),
                  ),
                  PopupMenuItem(
                    value: 'favorite',
                    child: Text(e.favorite ? '取消收藏' : '收藏例句'),
                  ),
                  if (!e.isPrimary) ...const [
                    PopupMenuItem(value: 'up', child: Text('上移')),
                    PopupMenuItem(value: 'down', child: Text('下移')),
                  ],
                ],
              ),
            ],
          ),
        ),
      if (!expanded && examples.length > 2)
        TextButton(
          onPressed: onToggle,
          child: Text(showAll ? '收起例句' : '更多例句（${examples.length - 2}）'),
        ),
    ],
  );
}
