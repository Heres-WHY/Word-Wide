import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../core/services.dart';
import '../learning/reading_recommender.dart';

/// Shared lookup controls: both providers use the same prompt and result.
class AiContextPanel extends StatefulWidget {
  const AiContextPanel({
    super.key,
    required this.word,
    required this.sentence,
    this.clientFactory,
    this.sentenceAnalysis = false,
  });
  final String word, sentence;
  final bool sentenceAnalysis;
  final http.Client Function()? clientFactory;
  @override
  State<AiContextPanel> createState() => _AiContextPanelState();
}

class _AiContextPanelState extends State<AiContextPanel> {
  final _prefs = AppServices.interfacePrefs;
  late final _model = TextEditingController(
    text: _prefs.text('ollama_context_model', ''),
  );
  late http.Client _client = _newClient();
  http.Client _newClient() => widget.clientFactory?.call() ?? http.Client();
  bool _busy = false;
  int _request = 0;
  String? _error;
  String _resultModel = '';
  ReadingRecommendation? _result;
  SentenceAnalysis? _analysis;
  List<String> _models = [];
  bool get _cloud => _prefs.text('ai_provider', 'ollama') == 'api';

  Future<void> _run({bool detect = false}) async {
    final token = ++_request;
    final cloud = _cloud;
    final model = cloud ? _prefs.text('ai_api_model', '') : _model.text.trim();
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
      _analysis = null;
    });
    try {
      final service = ReadingRecommender(_client);
      if (detect) {
        final found = await service.listLocalModels();
        if (!mounted || token != _request) return;
        setState(() {
          _models = found;
          if (found.isEmpty) {
            _error = '本机尚无可用本地模型，请在 Ollama 中先安装模型。';
          } else if (!found.contains(_model.text.trim())) {
            _model.text = found.first;
          }
        });
      } else {
        if (!cloud) await _prefs.set('ollama_context_model', model);
        if (!mounted || token != _request) return;
        final api = cloud
            ? AiApiConfig(
                baseUrl: _prefs.text('ai_api_base_url', ''),
                model: model,
                apiKey: _prefs.aiApiKey,
              )
            : null;
        final result = widget.sentenceAnalysis
            ? null
            : await service.explainContext(
                model,
                widget.word,
                widget.sentence,
                api: api,
              );
        final analysis = widget.sentenceAnalysis
            ? await service.analyseSentence(model, widget.sentence, api: api)
            : null;
        if (!mounted || token != _request) return;
        setState(() {
          _result = result;
          _analysis = analysis;
          _resultModel = model;
        });
      }
    } on AiRequestException catch (e) {
      if (mounted && token == _request) setState(() => _error = e.message);
    } on FormatException {
      if (mounted && token == _request) {
        setState(() => _error = '模型返回格式不完整或引用不符，请重试或更换模型。');
      }
    } on TimeoutException {
      if (mounted && token == _request) {
        setState(() => _error = '请求超时，请稍后重试或选择更快的模型。');
      }
    } catch (_) {
      if (mounted && token == _request) {
        setState(
          () => _error = cloud
              ? '语境释义失败，请检查网络和 AI 管理中的配置。离线释义仍可使用。'
              : '无法获得本地释义，请检查 Ollama 服务和模型。离线释义仍可使用。',
        );
      }
    } finally {
      if (mounted && token == _request) setState(() => _busy = false);
    }
  }

  void _cancel() {
    _request++;
    _client.close();
    _client = _newClient();
    setState(() => _busy = false);
  }

  @override
  void dispose() {
    _request++;
    _client.close();
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (_cloud) ...[
        Text('云端 API · ${_prefs.text('ai_api_model', '未配置')}'),
        const Text('点击生成时，将所选词和原句发送到已配置的服务。', style: TextStyle(fontSize: 12)),
      ] else
        TextField(
          controller: _model,
          enabled: !_busy,
          decoration: const InputDecoration(
            labelText: 'Ollama 本机模型',
            hintText: '先启动 Ollama，再检测已安装模型',
          ),
        ),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          if (!_cloud) ...[
            TextButton(
              onPressed: _busy ? null : () => _run(detect: true),
              child: const Text('检测本机模型'),
            ),
            if (_models.isNotEmpty)
              PopupMenuButton<String>(
                tooltip: '选择模型',
                enabled: !_busy,
                onSelected: (value) => setState(() => _model.text = value),
                itemBuilder: (_) => [
                  for (final model in _models)
                    PopupMenuItem(value: model, child: Text(model)),
                ],
                child: const Padding(
                  padding: EdgeInsets.all(10),
                  child: Text('选择模型'),
                ),
              ),
          ],
          FilledButton.tonal(
            onPressed: _busy ? null : () => _run(),
            child: Text(widget.sentenceAnalysis ? '解析句子' : 'AI语境释义'),
          ),
          if (_busy) TextButton(onPressed: _cancel, child: const Text('取消生成')),
        ],
      ),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!),
      if (_analysis != null) ...[
        const SizedBox(height: 12),
        const Text('AI 辅助解析，请结合原句核对。'),
        SelectableText('句子主干\n${_analysis!.backbone}'),
        const SizedBox(height: 12),
        const Text('结构拆分'),
        for (final part in _analysis!.parts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SelectableText(
              '${part.text}\n${part.role} · ${part.explanation}',
            ),
          ),
        const Text('理解难点'),
        for (final item in _analysis!.difficulties) SelectableText('• $item'),
        const SizedBox(height: 12),
        SelectableText('整句译文\n${_analysis!.translation}'),
      ],
      if (_result != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: SelectableText(
            'AI语境释义 · $_resultModel\n'
            '${_result!.pos} ${_result!.meaning}\n${_result!.reason}\n${_result!.sentenceZh}',
          ),
        ),
    ],
  );
}
