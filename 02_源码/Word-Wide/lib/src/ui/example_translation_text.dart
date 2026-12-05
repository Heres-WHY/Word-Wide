import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../core/services.dart';
import '../data/models.dart';
import '../learning/reading_recommender.dart';

class ExampleTranslationText extends StatefulWidget {
  const ExampleTranslationText({super.key, required this.example, this.onSaved, this.clientFactory});
  final Example example;
  final Future<void> Function()? onSaved;
  final http.Client Function()? clientFactory;
  @override
  State<ExampleTranslationText> createState() => _ExampleTranslationTextState();
}
class _ExampleTranslationTextState extends State<ExampleTranslationText> {
  static Future<void> _queue = Future.value();
  http.Client? _client;
  String? _error, _translation;
  bool _busy = false;
  int _generation = 0;
  @override
  void initState() { super.initState(); _translation = widget.example.zh; _schedule(); }
  @override
  void didUpdateWidget(ExampleTranslationText old) {
    super.didUpdateWidget(old);
    if (old.example.en != widget.example.en || old.example.id != widget.example.id) {
      _generation++; _client?.close(); _busy = false; _translation = widget.example.zh; _schedule();
    } else if ((widget.example.zh ?? '').trim().isNotEmpty) { _translation = widget.example.zh; }
  }
  void _schedule() {
    if ((_translation ?? '').trim().isNotEmpty || _busy) return;
    _busy = true;
    final generation = ++_generation;
    _queue = _queue.catchError((_) {}).then((_) async {
      if (mounted && generation == _generation) await _translate(generation);
    });
  }
  Future<void> _translate(int generation) async {
    final example = widget.example;
    final client = _client = widget.clientFactory?.call() ?? http.Client();
    try {
      final prefs = AppServices.interfacePrefs;
      final cloud = prefs.text('ai_provider', 'ollama') == 'api';
      final model = prefs.text(cloud ? 'ai_api_model' : 'ollama_context_model', '');
      if (model.isEmpty || (cloud && prefs.aiApiKey.isEmpty)) {
        throw const AiRequestException('请先在 AI 管理中配置模型');
      }
      final translated = await ReadingRecommender(client).translateExample(model, example.en,
        api: cloud ? AiApiConfig(baseUrl: prefs.text('ai_api_base_url', ''), model: model, apiKey: prefs.aiApiKey) : null);
      if (!mounted || generation != _generation || widget.example.id != example.id || widget.example.en != example.en) return;
      if (await AppServices.words.fillExampleTranslation(example.id, example.en, translated)) {
        if (mounted) setState(() => _translation = translated);
        await widget.onSaved?.call();
      } else { await widget.onSaved?.call(); }
    } on AiRequestException catch (e) { if (mounted && generation == _generation) setState(() => _error = e.message); }
      catch (_) { if (mounted && generation == _generation) setState(() => _error = '译文生成失败，可重试或手动编辑'); }
    finally { client.close(); if (identical(_client, client)) _client = null;
      if (mounted && generation == _generation && widget.example.en == example.en) setState(() => _busy = false); }
  }
  @override
  void dispose() { _generation++; _client?.close(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final text = (_translation ?? '').trim();
    final style = AppServices.interfacePrefs.contentStyle('example', TextStyle(
      fontSize: 15, height: 1.7, color: Theme.of(context).colorScheme.onSurfaceVariant), chinese: true);
    if (text.isNotEmpty) return SelectableText(text, style: style);
    return Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(_busy ? '正在生成译文…' : _error ?? '暂无译文', style: style),
      if (!_busy) OutlinedButton(onPressed: () => setState(() { _error = null; _schedule(); }),
        child: const Text('重试翻译')),
    ]);
  }
}
