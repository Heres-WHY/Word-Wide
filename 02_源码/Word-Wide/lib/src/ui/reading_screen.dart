import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'workspace_page.dart';
import 'study_components.dart';

import '../core/services.dart';
import '../data/models.dart';
import '../learning/reading_recommender.dart';
import '../learning/reading_vocabulary.dart';

class ReadingScreen extends StatefulWidget {
  const ReadingScreen({super.key});

  @override
  State<ReadingScreen> createState() => _ReadingScreenState();
}

class _ReadingScreenState extends State<ReadingScreen> {
  final _text = TextEditingController();
  final _model = TextEditingController(
      text: AppServices.interfacePrefs.text('ollama_context_model', ''));
  late final _reading = ReadingVocabulary(AppServices.words);
  late final _wordbooks = AppServices.wordbooks.wordbooks();
  final _selected = <String>{};
  List<ReadingCandidate>? _candidates;
  Map<String, ReadingRecommendation> _recommendations = {};
  List<String> _localModels = const [];
  String? _modelStatus;
  bool _busy = false;
  bool _keepSentence = true;
  bool _addBuiltinMeaning = true;
  bool _useAiMeaning = false;
  bool _useAiTranslation = false;
  ReadingLevel _level = ReadingLevel.general;
  String _targetBook = '';

  @override
  void dispose() {
    _text.dispose();
    _model.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _analyze() async {
    setState(() => _busy = true);
    try {
      final candidates = await _reading.analyze(_text.text);
      if (!mounted) return;
      setState(() {
        _selected.clear();
        _candidates = candidates;
        _recommendations = {};
        _useAiMeaning = false;
        _useAiTranslation = false;
      });
    } catch (error) {
      _showMessage('提取失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recommend() async {
    final model = _model.text.trim();
    setState(() => _busy = true);
    final client = http.Client();
    try {
      final recommendations = await ReadingRecommender(client)
          .recommend(model, _candidates!, level: _level);
      if (!mounted) return;
      setState(() {
        _recommendations = recommendations;
        _useAiMeaning = false;
        _useAiTranslation = false;
      });
      if (recommendations.isEmpty) _showMessage('本次没有返回可用推荐');
    } catch (error) {
      _showMessage('模型推荐失败，请确认本机 Ollama 已启动：$error');
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadLocalModels() async {
    setState(() {
      _busy = true;
      _modelStatus = '正在检测本机 Ollama…';
    });
    final client = http.Client();
    try {
      final models = await ReadingRecommender(client).listLocalModels();
      if (!mounted) return;
      setState(() {
        _localModels = models;
        if (_model.text.trim().isEmpty && models.length == 1) {
          _model.text = models.single;
        }
        _modelStatus = models.isEmpty
            ? '已连接 Ollama，模型列表中没有可用的本地模型。'
            : '已检测到 ${models.length} 个本地模型。';
      });
    } on http.ClientException {
      if (!mounted) return;
      setState(() {
        _localModels = const [];
        _modelStatus = '无法连接本机 Ollama，请确认服务已启动。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _localModels = const [];
        _modelStatus = '无法读取本机模型列表：$error';
      });
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editRecommendation(ReadingCandidate candidate) async {
    final original = _recommendations[candidate.word];
    if (original == null) return;
    final fields = [original.pos, original.meaning, original.sentenceZh];
    const labels = ['词性', '释义', '原句译文'];
    final edited = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('校对建议 · ${candidate.word}'),
        content: SingleChildScrollView(
            child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(candidate.sentence),
            for (var i = 0; i < fields.length; i++)
              TextFormField(
                  initialValue: fields[i],
                  onChanged: (value) => fields[i] = value,
                  decoration: InputDecoration(labelText: labels[i])),
          ],
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('采用修改')),
        ],
      ),
    );
    if (edited != true || !mounted) return;
    setState(() => _recommendations = {
          ..._recommendations,
          candidate.word: (
            reason: original.reason,
            pos: fields[0].trim(),
            meaning: fields[1].trim(),
            sentenceZh: fields[2].trim(),
          ),
        });
  }

  Future<void> _save() async {
    final candidates = _candidates!
        .where((candidate) => _selected.contains(candidate.word))
        .toList();
    final keepSentence = _keepSentence;
    final addBuiltinMeaning = _addBuiltinMeaning;
    final targetBook = _targetBook;
    setState(() => _busy = true);
    var saved = 0;
    try {
      final books = AppServices.wordbooks;
      final members = targetBook.isEmpty
          ? <String>{}
          : (await books.wordsOfWordbook(targetBook))
              .map((word) => word.id)
              .toSet();
      for (final candidate in candidates) {
        final recommendation = _recommendations[candidate.word];
        final suggestion = _useAiMeaning ? recommendation : null;
        final word = await _reading.save(candidate,
            keepSentence: keepSentence,
            aiMeaning: suggestion?.meaning,
            aiPartOfSpeech: suggestion?.pos ?? '',
            aiSentenceZh:
                _useAiTranslation ? recommendation?.sentenceZh : null);
        if (addBuiltinMeaning) {
          await AppServices.importer.supplementFromBuiltin(word);
        }
        if (targetBook.isNotEmpty && !members.contains(word.id)) {
          await books.addEntry(targetBook, word.id);
          members.add(word.id);
        }
        saved++;
        if (!mounted) return;
        _selected.remove(candidate.word);
      }
      final refreshed = await _reading.analyze(_text.text);
      if (!mounted) return;
      setState(() {
        _candidates = refreshed;
        for (final candidate in candidates) {
          _recommendations.remove(candidate.word);
        }
      });
      _showMessage('已保存 $saved 个候选词');
    } catch (error) {
      _showMessage('已保存 $saved 个候选词，保存中断：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showReadingList() async {
    final text = StringBuffer('# 阅读词汇清单\n\n');
    for (final candidate
        in _candidates!.where((item) => _selected.contains(item.word))) {
      final suggestion = _recommendations[candidate.word];
      text.writeln('## ${candidate.word}');
      if (suggestion != null && suggestion.meaning.isNotEmpty) {
        text.writeln('AI 建议：${suggestion.pos} ${suggestion.meaning}'.trim());
      }
      text.writeln('原句：${candidate.sentence}');
      if (suggestion != null && suggestion.sentenceZh.isNotEmpty) {
        text.writeln('AI 译文：${suggestion.sentenceZh}');
      }
      text.writeln();
    }
    final copy = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('阅读词汇清单'),
        content: SizedBox(
            width: 550,
            height: 380,
            child: SingleChildScrollView(
              child: SelectableText(text.toString()),
            )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('关闭')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('复制 Markdown')),
        ],
      ),
    );
    if (copy != true || !mounted) return;
    await Clipboard.setData(ClipboardData(text: text.toString()));
    _showMessage('词汇清单已复制');
  }

  @override
  Widget build(BuildContext context) {
    final candidates = _candidates;
    final displayed = candidates == null
        ? const <ReadingCandidate>[]
        : [
            ...candidates
                .where((word) => _recommendations.containsKey(word.word)),
            ...candidates
                .where((word) => !_recommendations.containsKey(word.word)),
          ];
    return WorkspacePage(
      area: WorkspaceArea.reading,
      subtitle: '从文章中提取想学的单词和短语',
      title: const Text('阅读提词'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          StudyPanel(
              title: '阅读工作区',
              icon: Icons.article_outlined,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('粘贴文章 → 提取候选词 → 勾选保存',
                      style: TextStyle(
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _text,
                    enabled: !_busy,
                    minLines: 3,
                    maxLines: 8,
                    maxLength: 30000,
                    decoration: const InputDecoration(
                      labelText: '粘贴英文段落',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {
                      _candidates = null;
                      _selected.clear();
                      _recommendations = {};
                      _useAiMeaning = false;
                      _useAiTranslation = false;
                    }),
                  ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton(
                        onPressed: _busy || _text.text.trim().isEmpty
                            ? null
                            : _analyze,
                        child: const Text('提取候选词'),
                      ),
                      if (candidates != null && candidates.isNotEmpty)
                        FilledButton.tonal(
                          onPressed: _busy || _selected.isEmpty ? null : _save,
                          child: Text('保存所选（${_selected.length}）'),
                        ),
                      if (_selected.isNotEmpty)
                        OutlinedButton(
                          onPressed: _busy ? null : _showReadingList,
                          child: const Text('生成词汇清单'),
                        ),
                      if (_busy)
                        const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                ],
              )),
          const SizedBox(height: 18),
          if (candidates != null && candidates.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text('没有提取到英文单词。'),
            ),
          if (candidates != null && candidates.isNotEmpty) ...[
            if (candidates.any((candidate) => !candidate.inLibrary))
              ExpansionTile(
                title: const Text('Ollama 模型推荐'),
                subtitle: const Text('使用已在本机安装的模型筛选未收录词'),
                children: [
                  ListTile(
                    title: const Text('推荐难度'),
                    trailing: DropdownButton<ReadingLevel>(
                      value: _level,
                      items: [
                        for (final level in ReadingLevel.values)
                          DropdownMenuItem(
                              value: level, child: Text(level.label)),
                      ],
                      onChanged: _busy
                          ? null
                          : (level) => setState(() => _level = level!),
                    ),
                  ),
                  TextField(
                    controller: _model,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: '本机模型名称',
                      suffixIcon: _localModels.isEmpty
                          ? null
                          : PopupMenuButton<String>(
                              enabled: !_busy,
                              tooltip: '选择本机模型',
                              onSelected: (name) =>
                                  setState(() => _model.text = name),
                              itemBuilder: (context) => [
                                for (final name in _localModels)
                                  PopupMenuItem(value: name, child: Text(name)),
                              ],
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (_modelStatus case final status?) Text(status),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: _busy ? null : _loadLocalModels,
                        child: const Text('检测本机模型'),
                      ),
                      TextButton(
                        onPressed: _busy || _model.text.trim().isEmpty
                            ? null
                            : _recommend,
                        child: const Text('请求推荐'),
                      ),
                    ],
                  ),
                ],
              ),
            if (_recommendations.isNotEmpty)
              TextButton(
                onPressed: _busy
                    ? null
                    : () =>
                        setState(() => _selected.addAll(_recommendations.keys)),
                child: Text('勾选推荐词（${_recommendations.length}）'),
              ),
            if (_recommendations.values.any((item) => item.meaning.isNotEmpty))
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('保存所选词的 AI 释义'),
                subtitle: const Text('仅填补空白释义。若同时启用内置释义，优先保存已查看的 AI 建议。'),
                value: _useAiMeaning,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _useAiMeaning = value!),
              ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('同时保存原句'),
              value: _keepSentence,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _keepSentence = value!),
            ),
            if (_keepSentence &&
                _recommendations.values
                    .any((item) => item.sentenceZh.isNotEmpty))
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('同时保存 AI 原句译文'),
                value: _useAiTranslation,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _useAiTranslation = value!),
              ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('从四六级词表补全空白的词性、释义和音标'),
              value: _addBuiltinMeaning,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _addBuiltinMeaning = value!),
            ),
            FutureBuilder<List<Wordbook>>(
              future: _wordbooks,
              builder: (context, snapshot) {
                final books = snapshot.data ?? const [];
                if (books.isEmpty) return const SizedBox.shrink();
                return DropdownButtonFormField<String>(
                  initialValue: _targetBook,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '同时归入词书'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('仅保存到词库')),
                    for (final book in books)
                      DropdownMenuItem(value: book.id, child: Text(book.name)),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _targetBook = value!),
                );
              },
            ),
            Text('候选词 ${candidates.length} 个，推荐词和未收录词排在前面。'),
            for (final candidate in displayed)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${candidate.word} · ${candidate.occurrences} 次'
                    '${candidate.inLibrary ? ' · 已收录' : ''}'
                    '${_recommendations.containsKey(candidate.word) ? ' · 推荐' : ''}'),
                secondary: !_recommendations.containsKey(candidate.word)
                    ? null
                    : IconButton(
                        onPressed:
                            _busy ? null : () => _editRecommendation(candidate),
                        tooltip: '校对 AI 建议',
                        icon: const Icon(Icons.edit_outlined),
                      ),
                subtitle: Text(
                    [
                      if (_recommendations[candidate.word]
                          case final suggestion?) ...[
                        if (suggestion.meaning.isNotEmpty)
                          'AI 释义：${suggestion.pos} ${suggestion.meaning}'
                              .trim(),
                        suggestion.reason,
                      ],
                      candidate.sentence,
                      if (_recommendations[candidate.word]?.sentenceZh
                          case final translation?)
                        if (translation.isNotEmpty) 'AI 译文：$translation',
                    ].join('\n'),
                    maxLines:
                        _recommendations.containsKey(candidate.word) ? null : 4,
                    overflow: TextOverflow.ellipsis),
                value: _selected.contains(candidate.word),
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                          if (value == true) {
                            _selected.add(candidate.word);
                          } else {
                            _selected.remove(candidate.word);
                          }
                        }),
              ),
          ],
        ],
      ),
    );
  }
}

/// Uses the existing local model discovery API and shared default-model setting.
class AiManagementScreen extends StatefulWidget {
  const AiManagementScreen({super.key, this.client});
  final http.Client? client;
  @override
  State<AiManagementScreen> createState() => _AiManagementScreenState();
}

class _AiManagementScreenState extends State<AiManagementScreen> {
  late final http.Client _client = widget.client ?? http.Client();
  final _prefs = AppServices.interfacePrefs;
  late final _url = TextEditingController(text: _prefs.text('ai_api_base_url', ''));
  late final _apiModel = TextEditingController(text: _prefs.text('ai_api_model', ''));
  late final _apiKey = TextEditingController(text: _prefs.aiApiKey);
  bool get _cloud => _prefs.text('ai_provider', 'ollama') == 'api';
  String? _apiStatus;

  Future<void> _saveApi({bool test = false}) async {
    setState(() { _busy = true; _apiStatus = null; });
    try {
      final config = AiApiConfig(baseUrl: _url.text.trim(),
          model: _apiModel.text.trim(), apiKey: _apiKey.text.trim());
      config.validate();
      await _prefs.set('ai_api_base_url', config.baseUrl);
      await _prefs.set('ai_api_model', config.model);
      await _prefs.saveAiKey(config.apiKey);
      if (test) {
        final result = await ReadingRecommender(_client).explainContext(
            config.model, 'bank', 'He sat on the river bank.', api: config);
        if (mounted) setState(() => _apiStatus = '调用成功：${result.meaning}');
      } else if (mounted) {
        setState(() => _apiStatus = '配置已保存；密钥已由 Windows 加密保存，重启自动读取。');
      }
    } on AiRequestException catch (e) {
      if (mounted) setState(() => _apiStatus = e.message);
    } catch (_) {
      if (mounted) setState(() => _apiStatus = '调用或保存失败，请检查网络、服务配置和模型的 JSON 输出支持。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> _models = [];
  bool _busy = false;
  String _status = '尚未检测本机服务';
  String get _selected =>
      AppServices.interfacePrefs.text('ollama_context_model', '');
  Future<void> _detect() async {
    setState(() {
      _busy = true;
      _status = '正在检测本机服务…';
    });
    try {
      final models = await ReadingRecommender(_client).listLocalModels();
      if (!mounted) return;
      setState(() {
        _models = models;
        _status =
            models.isEmpty ? '服务已连接，尚无可用的本地模型' : '已连接 · ${models.length} 个本地模型';
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _models = [];
          _status = '无法连接本机Ollama，请先启动服务';
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _apiModel.dispose();
    _apiKey.dispose();
    if (widget.client == null) _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
      area: WorkspaceArea.settings,
      title: const Text('AI 管理'),
      subtitle: '选择本地 Ollama 或云端 API，配置文章语境释义',
      body: AnimatedBuilder(
          animation: AppServices.interfacePrefs,
          builder: (context, _) =>
              ListView(padding: const EdgeInsets.all(16), children: [
                Card(child: Padding(padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('语境释义服务'),
                    const SizedBox(height: 12),
                    Wrap(spacing: 12, runSpacing: 8, children: [
                      ChoiceChip(label: const Text('本地 Ollama'),
                        selected: !_cloud, onSelected: _busy ? null : (_) =>
                          _prefs.set('ai_provider', 'ollama')),
                      ChoiceChip(label: const Text('云端 API'),
                        selected: _cloud, onSelected: _busy ? null : (_) =>
                          _prefs.set('ai_provider', 'api')),
                    ]),
                  ]))),
                if (_cloud) Card(child: Padding(padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('OpenAI 兼容接口'),
                    const SizedBox(height: 12),
                    TextField(key: const ValueKey('ai-api-url'), controller: _url,
                      enabled: !_busy, autocorrect: false,
                      decoration: const InputDecoration(labelText: '服务地址（Base URL）',
                        hintText: '例如 https://api.deepseek.com',
                        helperText: '填写基础地址；自动补充 /chat/completions。')),
                    const SizedBox(height: 12),
                    TextField(key: const ValueKey('ai-api-model'), controller: _apiModel,
                      enabled: !_busy, autocorrect: false,
                      decoration: const InputDecoration(labelText: '模型名称',
                        helperText: '填写服务商控制台中的完整模型 ID。')),
                    const SizedBox(height: 12),
                    TextField(key: const ValueKey('ai-api-key'), controller: _apiKey,
                      enabled: !_busy, obscureText: true, autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(labelText: 'API Key',
                        helperText: '本机 Windows 账户加密保存，重启可用，不进入 JSON 备份。')),
                    const SizedBox(height: 12),
                    if (_prefs.aiKeyError != null) Text(_prefs.aiKeyError!),
                    const Text('支持 Chat Completions 与 JSON 输出。生成时发送所选词和原句；'
                      '测试会发送固定示例，也可能产生调用费用。'),
                    const SizedBox(height: 12),
                    Wrap(spacing: 12, runSpacing: 8, children: [
                      FilledButton(onPressed: _busy ? null : () => _saveApi(),
                        child: const Text('保存配置')),
                      OutlinedButton(onPressed: _busy ? null : () => _saveApi(test: true),
                        child: const Text('保存并测试调用')),
                      TextButton(onPressed: _busy ? null : () async {
                        try { await _prefs.clearAiKey(); _apiKey.clear();
                          if (mounted) setState(() => _apiStatus = 'API Key 已清除。');
                        } catch (_) { if (mounted) setState(() => _apiStatus = '密钥清除失败，请重试。'); }
                      }, child: const Text('清除密钥')),
                    ]),
                    if (_busy) const LinearProgressIndicator(),
                    if (_apiStatus != null) Padding(padding: const EdgeInsets.only(top: 12),
                      child: Text(_apiStatus!)),
                  ]))),
                if (!_cloud) ...[
                Card(
                    child: ListTile(
                        contentPadding: const EdgeInsets.all(18),
                        leading: const Icon(Icons.router_outlined),
                        title: const Text('本机连接'),
                        subtitle: Text('127.0.0.1:11434\n$_status'),
                        isThreeLine: true,
                        trailing: OutlinedButton(
                            onPressed: _busy ? null : _detect,
                            child: const Text('检测连接')))),
                if (_busy) const LinearProgressIndicator(),
                Card(
                    child: ListTile(
                        contentPadding: const EdgeInsets.all(18),
                        leading: const Icon(Icons.check_circle_outline),
                        title: const Text('默认语境模型'),
                        subtitle: Text(_selected.isEmpty
                            ? '尚未选择；检测后可在模型列表中设置'
                            : _selected))),
                Card(
                    child: ExpansionTile(
                        initiallyExpanded: true,
                        leading: const Icon(Icons.view_list_outlined),
                        title: const Text('本地模型'),
                        subtitle: Text('检测到 ${_models.length} 个模型'),
                        children: [
                      if (_models.isEmpty)
                        const Padding(
                            padding: EdgeInsets.all(18),
                            child: Text('先在Ollama中准备支持聊天的本地模型，再点击检测连接。')),
                      for (final model in _models)
                        ListTile(
                            title: Text(model),
                            leading: Icon(_selected == model
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off),
                            trailing: _selected == model
                                ? const Text('当前默认')
                                : const Text('设为默认'),
                            onTap: () => AppServices.interfacePrefs
                                .set('ollama_context_model', model)),
                    ])),
                ],
                const Card(
                    child: ListTile(
                        contentPadding: EdgeInsets.all(18),
                        leading: Icon(Icons.info_outline),
                        title: Text('使用方式'),
                        subtitle: Text(
                            '文章选词 → 查词 → AI语境释义，使用此处选定的服务。离线词典始终可用。阅读提词的批量推荐仍使用本地 Ollama。此处不自动下载或删除模型。'))),
              ])));
}
