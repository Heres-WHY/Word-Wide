import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../core/ids.dart';
import '../core/services.dart';
import '../data/models.dart';
import '../learning/reading_recommender.dart';
import 'workspace_page.dart';

class ExampleSearchScreen extends StatefulWidget {
  const ExampleSearchScreen({
    super.key,
    required this.word,
    this.clientFactory,
  });
  final Word word;
  final http.Client Function()? clientFactory;
  @override
  State<ExampleSearchScreen> createState() => _ExampleSearchScreenState();
}

class _ExampleSearchScreenState extends State<ExampleSearchScreen> {
  late final _query = TextEditingController(text: widget.word.headword);
  late http.Client _client = _newClient();
  http.Client _newClient() => widget.clientFactory?.call() ?? http.Client();
  String _category = '综合';
  bool _busy = false;
  int _generation = 0;
  String? _error;
  List<FamousExample> _examples = [];
  List<ExampleSearchSource> _sources = [];
  final _adding = <int>{}, _added = <int>{};
  Future<void> _search() async {
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
      _examples = [];
      _sources = [];
      _added.clear();
    });
    final prefs = AppServices.interfacePrefs;
    try {
      final result = await ReadingRecommender(_client).searchFamousExamples(
        _query.text.trim(),
        _category,
        AiApiConfig(
          baseUrl: prefs.text('ai_api_base_url', ''),
          model: prefs.text('ai_api_model', ''),
          apiKey: prefs.aiApiKey,
        ),
      );
      if (mounted && generation == _generation)
        setState(() {
          _examples = result.examples;
          _sources = result.sources;
          if (_examples.isEmpty) _error = '没有找到可直接核对的短句，可查看下面的来源或换个关键词。';
        });
    } on AiRequestException catch (e) {
      if (mounted && generation == _generation)
        setState(() => _error = e.message);
    } catch (_) {
      if (mounted && generation == _generation)
        setState(() => _error = '搜索或选句失败，请检查网络、服务权限或稍后重试。');
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  void _cancel() {
    _generation++;
    _client.close();
    _client = _newClient();
    setState(() => _busy = false);
  }

  Future<void> _add(int index) async {
    if (_adding.contains(index) || _added.contains(index)) return;
    final example = _examples[index];
    setState(() => _adding.add(index));
    try {
      final inserted = await AppServices.words.addExampleIfAbsent(
        Example(
          id: newId(),
          wordId: widget.word.id,
          en: example.quote,
          zh: example.translation,
          source: 'web',
          addedAt: nowMs(),
          remark: '来源：${example.title}\n${example.url}\n${example.reason}',
        ),
      );
      if (mounted) {
        setState(() => _added.add(index));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(inserted ? '已添加为单词例句' : '该例句已经存在')),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = '例句添加失败，请确认词条仍存在后重试。');
    } finally {
      if (mounted) setState(() => _adding.remove(index));
    }
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !const ['https', 'http'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty)
      return;
    try {
      if (Platform.isWindows)
        await Process.start('explorer.exe', [uri.toString()]);
    } catch (_) {
      if (mounted) setState(() => _error = '无法打开来源，请检查默认浏览器。');
    }
  }

  @override
  void dispose() {
    _generation++;
    _client.close();
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _adding.isEmpty,
    child: WorkspacePage(
      area: WorkspaceArea.vocabulary,
      title: Text('名句例句搜索 · ${widget.word.headword}'),
      subtitle: '联网找出处，再选择适合自己的短句',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _query,
                    enabled: !_busy && _adding.isEmpty,
                    decoration: const InputDecoration(
                      labelText: '单词或短语',
                      hintText: '也可以输入实际词形',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final name in ['综合', '莎士比亚', '哈利波特', '电影'])
                        ChoiceChip(
                          label: Text(name),
                          selected: _category == name,
                          onSelected: _busy || _adding.isNotEmpty
                              ? null
                              : (_) => setState(() => _category = name),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '使用 AI 管理中的 DeepSeek 官方接口进行联网搜索与选句，可能计费。结果附来源，中文为 AI 参考译文；作品归属与引文可打开网页核对。',
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _busy || _adding.isNotEmpty ? null : _search,
                        icon: const Icon(Icons.travel_explore),
                        label: const Text('联网搜索'),
                      ),
                      if (_busy)
                        TextButton(
                          onPressed: _cancel,
                          child: const Text('取消搜索'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
          for (var i = 0; i < _examples.length; i++)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      _examples[i].quote,
                      style: const TextStyle(fontSize: 18, height: 1.5),
                    ),
                    if (_examples[i].translation.isNotEmpty)
                      Text('AI 参考译文：${_examples[i].translation}'),
                    if (_examples[i].reason.isNotEmpty)
                      Text(_examples[i].reason),
                    Text(
                      '来源：${_examples[i].title}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => _open(_examples[i].url),
                          child: const Text('查看来源'),
                        ),
                        FilledButton.tonal(
                          onPressed: _added.contains(i) || _adding.contains(i)
                              ? null
                              : () => _add(i),
                          child: Text(_added.contains(i) ? '已添加' : '添加为例句'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (_sources.isNotEmpty && _examples.isEmpty) ...[
            const Text('检索来源'),
            for (final source in _sources)
              ListTile(
                title: Text(source.title),
                subtitle: Text(
                  source.url,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => _open(source.url),
                trailing: const Icon(Icons.open_in_new),
              ),
          ],
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('“不背单词”例句库暂未接入，当前未发现官方开放的例句导出接口。自己的例句仍可在详情页手动添加。'),
          ),
        ],
      ),
    ),
  );
}
