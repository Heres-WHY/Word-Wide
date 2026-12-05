import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../core/services.dart';
import '../data/models.dart';
import '../data/repositories/vocabulary_search.dart';
import '../learning/reading_recommender.dart';
import 'add_word_dialog.dart';
import 'word_label.dart';

class VocabularySearchDialog extends StatefulWidget {
  const VocabularySearchDialog({super.key});

  @override
  State<VocabularySearchDialog> createState() => _VocabularySearchDialogState();
}

class _VocabularySearchDialogState extends State<VocabularySearchDialog> {
  final _input = FocusNode();
  final _text = TextEditingController();
  http.Client? _client;
  bool _aiBusy = false;
  final _scroll = ScrollController();
  Timer? _debounce;
  List<VocabularyHit> _words = [];
  int _selected = -1, _generation = 0;
  bool _loading = false, _searched = false, _dictionaryPending = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _input.onKeyEvent = _key;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _client?.close();
    _text.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _query(String value) {
    _debounce?.cancel();
    _client?.close();
    _aiBusy = false;
    final request = ++_generation;
    final query = value.trim();
    setState(() {
      _dictionaryPending = false;
      _words = [];
      _selected = -1;
      _error = null;
      _loading = query.isNotEmpty && query != '#';
      _searched = query.isNotEmpty;
    });
    if (!_loading) return;
    _debounce = Timer(const Duration(milliseconds: 140), () async {
      try {
        final result = await VocabularySearch(AppServices.words).search(
          query,
          aliases: AppServices.interfacePrefs.searchAliases,
          onLocal: (hits) {
            if (!mounted || request != _generation) return;
            setState(() {
              _words = hits;
              _selected = hits.isEmpty ? -1 : 0;
              _loading = false;
              _dictionaryPending = true;
            });
          },
        );
        if (!mounted || request != _generation) return;
        setState(() {
          final selected = _selected >= 0 ? _words[_selected].headword : null;
          _words = result;
          final index = result.indexWhere((hit) => hit.headword == selected);
          _selected = result.isEmpty
              ? -1
              : index >= 0
              ? index
              : 0;
          _loading = false;
          _dictionaryPending = false;
        });
        if (_scroll.hasClients) _scroll.jumpTo(0);
      } catch (_) {
        if (mounted && request == _generation)
          setState(() {
            _loading = false;
            _dictionaryPending = false;
            _error = '词典暂不可用，可重试或使用 AI 辅助查询';
          });
      }
    });
  }

  void _move(int delta) {
    if (_words.isEmpty) return;
    setState(() => _selected = (_selected + delta) % _words.length);
    if (_scroll.hasClients)
      _scroll.animateTo(
        (_selected * 72.0 - 72).clamp(0.0, _scroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
      );
  }

  Future<void> _open() async {
    if (_selected < 0 || _selected >= _words.length) return;
    await _openHit(_words[_selected]);
  }

  Future<void> _openHit(VocabularyHit hit) async {
    final existing =
        hit.word ?? await AppServices.words.findByNormalized(hit.headword);
    if (!mounted) return;
    if (existing != null) {
      Navigator.pop(context, existing);
      return;
    }
    final word = await showDialog<Word>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(hit.headword),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(child: SelectableText(hit.gloss)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () async {
              final meanings = await AppServices.words.dictionaryMeaningChoice(
                hit.headword,
              );
              if (!c.mounted) return;
              final added = await showDialog<Word>(
                context: c,
                builder: (_) => AddWordDialog(
                  initialHeadword: hit.headword,
                  initialMeanings: meanings,
                  manualMeanings: meanings.isEmpty
                      ? [Sense(id: '', wordId: '', pos: '', gloss: hit.gloss)]
                      : [],
                  requireMeaning: true,
                ),
              );
              if (c.mounted && added != null) Navigator.pop(c, added);
            },
            child: const Text('添加到我的词库'),
          ),
        ],
      ),
    );
    if (mounted && word != null) Navigator.pop(context, word);
  }

  Future<void> _assist() async {
    if (_aiBusy || _text.text.trim().isEmpty) return;
    final generation = _generation;
    final query = _text.text.trim();
    final client = _client = http.Client();
    setState(() {
      _aiBusy = true;
      _error = null;
    });
    try {
      final prefs = AppServices.interfacePrefs;
      final cloud = prefs.text('ai_provider', 'ollama') == 'api';
      final model = prefs.text(
        cloud ? 'ai_api_model' : 'ollama_context_model',
        '',
      );
      if (model.isEmpty) throw const AiRequestException('请先在 AI 管理中配置模型。');
      final books = await AppServices.wordbooks.wordbooks();
      final tags = await AppServices.wordbooks.allTags();
      final result = await ReadingRecommender(client).assistVocabularySearch(
        model,
        query,
        [
          '我的词库',
          '词书',
          '场景',
          ...books.map((b) => b.name),
          ...tags.map((t) => t.name),
          ...prefs.searchAliases.keys,
        ],
        api: cloud
            ? AiApiConfig(
                baseUrl: prefs.text('ai_api_base_url', ''),
                model: model,
                apiKey: prefs.aiApiKey,
              )
            : null,
      );
      if (!mounted || generation != _generation) return;
      final suggestion = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('AI 辅助查询'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '模型生成，仅供参考；不会自动修改筛选或收录词条。',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    result.explanation.isEmpty
                        ? '请尝试更具体的词义或描述。'
                        : result.explanation,
                  ),
                  if (result.query.isNotEmpty && result.query != query)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(c, result.query),
                        child: Text('使用建议查询：${result.query}'),
                      ),
                    ),
                  for (final row in result.entries)
                    Card(
                      child: ListTile(
                        title: SelectableText(row.word),
                        subtitle: SelectableText(row.definition),
                        trailing: IconButton(
                          tooltip: '查看或添加',
                          icon: const Icon(Icons.open_in_new),
                          onPressed: () async {
                            Navigator.pop(c);
                            await _openHit((
                              headword: row.word,
                              gloss: row.definition,
                              word: null,
                            ));
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
      if (mounted && suggestion != null) {
        _text.text = suggestion;
        _query(suggestion);
      }
    } on AiRequestException catch (e) {
      if (mounted && generation == _generation)
        setState(() => _error = e.message);
    } catch (_) {
      if (mounted && generation == _generation)
        setState(() => _error = 'AI 查询失败，请检查配置或稍后重试');
    } finally {
      client.close();
      if (identical(_client, client)) _client = null;
      if (mounted && generation == _generation) setState(() => _aiBusy = false);
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _words.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp ||
        event.logicalKey == LogicalKeyboardKey.tab) {
      _move(
        event.logicalKey == LogicalKeyboardKey.arrowUp ||
                (event.logicalKey == LogicalKeyboardKey.tab &&
                    HardwareKeyboard.instance.isShiftPressed)
            ? -1
            : 1,
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _open();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('搜索词汇'),
    content: SizedBox(
      width: 560,
      height: 400,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('workspace-search-input'),
            focusNode: _input,
            controller: _text,
            autofocus: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: '输入英文、中文释义，或 #四级 d',
            ),
            onChanged: _query,
            onSubmitted: (_) => _open(),
          ),
          const SizedBox(height: 8),
          const Text(
            '支持中英文；#分类 + 内容，多个 # 条件同时生效',
            style: TextStyle(fontSize: 12),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              key: const ValueKey('search-ai-assist'),
              onPressed: _aiBusy || !_searched ? null : _assist,
              icon: const Icon(Icons.auto_awesome_outlined, size: 17),
              label: Text(_aiBusy ? 'AI 分析中…' : 'AI 辅助查询'),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : !_searched
                ? const Center(
                    child: Text(
                      '搜索我的词库、词书与完整英汉词典\n例如：#词书 d、#四级 #校园 d、#unit1 a',
                      textAlign: TextAlign.center,
                      style: TextStyle(height: 1.8),
                    ),
                  )
                : _words.isEmpty
                ? Center(
                    child: Text(
                      _dictionaryPending
                          ? '正在查询完整词典…'
                          : '没有匹配的词条；可用 AI 查词或分析筛选条件',
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    itemExtent: 72,
                    itemCount: _words.length,
                    itemBuilder: (context, i) => ListTile(
                      key: ValueKey('search-result-$i'),
                      selected: i == _selected,
                      selectedTileColor: Theme.of(context).colorScheme.primary
                          .withValues(alpha: .09),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: const Icon(Icons.text_fields),
                      title: WordLabel(
                        _words[i].headword,
                        wordId: _words[i].word?.id ?? '',
                      ),
                      subtitle: Text(
                        _words[i].gloss.isEmpty ? '暂无释义' : _words[i].gloss,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right, size: 18),
                      onTap: () => _openHit(_words[i]),
                    ),
                  ),
          ),
        ],
      ),
    ),
    actions: [
      const Text('↑↓ / Tab 切换 · Enter 打开', style: TextStyle(fontSize: 12)),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
    ],
  );
}
