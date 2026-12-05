import 'package:flutter/material.dart';
import '../core/services.dart';
import '../data/models.dart';
import '../data/article_events.dart';
import 'article_actions.dart';

class UsageRange {
  UsageRange(this.scope, this.text, this.start, this.end);
  final String scope, text;
  final int start, end;
}

Future<void> linkWordToUsage(BuildContext context, Word word) async {
  final target = await pickArticleWord(context);
  if (target == null || !context.mounted) return;
  if (target.id == word.id) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('请选择另一个词条')));
    return;
  }
  final range = await showDialog<UsageRange>(
      context: context, builder: (_) => _UsageRangeDialog(word: target));
  if (range == null) return;
  final id = await AppServices.articleLinks.registerUsage(
      target.id, range.scope, range.start, range.end, range.text);
  await AppServices.usageWordLinks.add(word.id, id, target.id);
}

class _UsageRangeDialog extends StatefulWidget {
  const _UsageRangeDialog({required this.word});
  final Word word;
  @override
  State<_UsageRangeDialog> createState() => _UsageRangeDialogState();
}

class _UsageRangeDialogState extends State<_UsageRangeDialog> {
  final _text = TextEditingController();
  String _scope = 'word';
  bool _loading = true;
  String? _error;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() => _loading = true);
    try {
      final doc =
          await AppServices.articleLinks.usageDocument(widget.word.id, _scope);
      if (mounted && request == _request)
        setState(() {
          _text.text = doc.text;
          _error = null;
          _loading = false;
        });
    } catch (e) {
      if (mounted && request == _request)
        setState(() {
          _error = '$e';
          _loading = false;
        });
    }
  }

  void _submit({bool all = false}) {
    final s = all
        ? TextSelection(baseOffset: 0, extentOffset: _text.text.length)
        : _text.selection;
    if (s.isValid && !s.isCollapsed)
      Navigator.pop(context, UsageRange(_scope, _text.text, s.start, s.end));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text('选择 ${widget.word.headword} 的用法'),
          content: SizedBox(
              width: 640,
              height: 420,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'word', label: Text('单词用法库')),
                          ButtonSegment(value: 'family', label: Text('词族用法库'))
                        ],
                        selected: {
                          _scope
                        },
                        onSelectionChanged: (v) {
                          _scope = v.first;
                          _load();
                        }),
                    const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('选中要链接的一段用法，再点击“链接选中用法”。不会修改原文。')),
                    Expanded(
                        child: _loading
                            ? const Center(child: CircularProgressIndicator())
                            : _error != null
                                ? Center(child: Text(_error!))
                                : _text.text.isEmpty
                                    ? const Center(
                                        child: Text('这里还没有用法，请先在对应词条中添加。'))
                                    : TextField(
                                        key: const ValueKey(
                                            'usage-target-range'),
                                        controller: _text,
                                        readOnly: true,
                                        maxLines: null,
                                        expands: true,
                                        style: const TextStyle(
                                            fontSize: 16, height: 1.6),
                                        decoration: const InputDecoration(
                                            border: OutlineInputBorder()))),
                  ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消')),
            if (!_loading && _error == null && _text.text.isNotEmpty)
              TextButton(
                  onPressed: () => _submit(all: true),
                  child: const Text('链接全部用法')),
            ValueListenableBuilder<TextEditingValue>(
                valueListenable: _text,
                builder: (_, v, __) => FilledButton(
                    onPressed: !_loading &&
                            _error == null &&
                            v.selection.isValid &&
                            !v.selection.isCollapsed
                        ? () => _submit()
                        : null,
                    child: const Text('链接选中用法')))
          ]);
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }
}

/// Both directions use the same row; no copied usage text or mirror links.
class UsageWordLinksPanel extends StatelessWidget {
  const UsageWordLinksPanel(
      {super.key,
      required this.word,
      required this.openOwner,
      required this.beforeOpen});
  final Word word;
  final Future<bool> Function() beforeOpen;
  final Future<void> Function(String, String) openOwner;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
      valueListenable: articleDataChanges,
      builder: (_, __, ___) => FutureBuilder(
          future: AppServices.usageWordLinks.incoming(word.id),
          builder: (c, s) {
            final rows = s.data ?? <Map<String, Object?>>[];
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                          key: const ValueKey('link-to-other-usage'),
                          onPressed: () async {
                            try {
                              if (await beforeOpen() && context.mounted)
                                await linkWordToUsage(context, word);
                            } catch (e) {
                              if (context.mounted)
                                ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('$e')));
                            }
                          },
                          icon: const Icon(Icons.add_link, size: 18),
                          label: const Text('链接到其他词条用法'))),
                  if (s.hasError)
                    const Text('暂时无法读取链接，请重新打开词条。')
                  else if (rows.isEmpty)
                    const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('暂无链接。可把本词或词组链接到另一个词条的用法。')),
                  for (final row in rows)
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        key: ValueKey('usage-incoming-${row['usage_id']}'),
                        leading: const Icon(Icons.link),
                        title: Text(
                            '${row['owner_headword']} · ${row['scope'] == 'family' ? '词族用法库' : '单词用法库'}'),
                        subtitle: Text(
                            '${row['text']}${row['status'] == 'active' ? '' : '（原用法已修改，需重新选择）'}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis),
                        onTap: row['status'] == 'active'
                            ? () async {
                                if (await beforeOpen())
                                  await openOwner(
                                      row['owner_word_id'] as String,
                                      row['usage_id'] as String);
                              }
                            : null,
                        trailing: IconButton(
                            tooltip: '取消用法链接',
                            icon: const Icon(Icons.link_off, size: 18),
                            onPressed: () => AppServices.usageWordLinks
                                .remove(row['usage_id'] as String, word.id))),
                ]);
          }));
}

class UsageTargetsPanel extends StatelessWidget {
  const UsageTargetsPanel(
      {super.key,
      required this.scope,
      required this.owner,
      required this.openWord});
  final String scope, owner;
  final Future<void> Function(String) openWord;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
      valueListenable: articleDataChanges,
      builder: (_, __, ___) => FutureBuilder(
          future: AppServices.usageWordLinks.outgoing(scope, owner),
          builder: (c, s) {
            final rows = s.data ?? <Map<String, Object?>>[];
            if (rows.isEmpty) return const SizedBox.shrink();
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text('用法中的词条链接',
                          style: TextStyle(fontWeight: FontWeight.bold))),
                  for (final row in rows)
                    Container(
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                            border: Border.all(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant),
                            borderRadius: BorderRadius.circular(12)),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(row['text'] as String,
                                  maxLines: 3, overflow: TextOverflow.ellipsis),
                              Row(children: [
                                Expanded(
                                    child: TextButton.icon(
                                        onPressed: () =>
                                            openWord(row['word_id'] as String),
                                        icon: const Icon(Icons.link, size: 16),
                                        label:
                                            Text(row['headword'] as String))),
                                IconButton(
                                    tooltip: '取消词条链接',
                                    icon: const Icon(Icons.link_off, size: 17),
                                    onPressed: () => AppServices.usageWordLinks
                                        .remove(row['usage_id'] as String,
                                            row['word_id'] as String))
                              ]),
                              if (row['status'] != 'active')
                                const Text('用法位置已变更，请重新链接。',
                                    style: TextStyle(fontSize: 12)),
                            ]))
                ]);
          }));
}
