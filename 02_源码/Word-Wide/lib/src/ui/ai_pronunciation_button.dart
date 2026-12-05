import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../core/services.dart';
import '../learning/reading_recommender.dart';

class AiPronunciationButton extends StatefulWidget {
  const AiPronunciationButton({super.key, required this.wordId,
    required this.headword, required this.onSaved, this.clientFactory});
  final String wordId, headword;
  final Future<void> Function() onSaved;
  final http.Client Function()? clientFactory;
  @override
  State<AiPronunciationButton> createState() => _AiPronunciationButtonState();
}

class _AiPronunciationButtonState extends State<AiPronunciationButton> {
  http.Client? _client;
  bool _busy = false;
  @override
  void dispose() { _client?.close(); super.dispose(); }

  Future<void> _search() async {
    if (_busy) return;
    setState(() => _busy = true);
    final name = widget.headword, id = widget.wordId;
    final client = _client = widget.clientFactory?.call() ?? http.Client();
    String message;
    try {
      final prefs = AppServices.interfacePrefs;
      if (prefs.aiApiKey.isEmpty) {
        throw const AiRequestException('请先在 AI 管理中配置支持联网搜索的 DeepSeek 官方 API');
      }
      final api = AiApiConfig(baseUrl: prefs.text('ai_api_base_url', ''),
          model: prefs.text('ai_api_model', ''), apiKey: prefs.aiApiKey);
      final values = await ReadingRecommender(client).searchPronunciations(name, api);
      if (!mounted || widget.headword != name || widget.wordId != id) return;
      final count = await AppServices.words.storeMissingPronunciations(id, name, values);
      if (!mounted) return;
      await widget.onSaved();
      message = count == 0 ? '已有音标或单词已修改，未覆盖原数据' : '已补全 $count 项音标';
    } on AiRequestException catch (error) {
      message = error.message;
    } on FormatException {
      message = 'AI 音标与检索资料不符，未保存，请重试';
    } catch (_) {
      message = '音标查询失败，请检查网络及 AI 管理中的 DeepSeek 搜索配置';
    } finally {
      client.close();
      if (identical(_client, client)) _client = null;
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: _busy ? null : _search,
    icon: Icon(_busy ? Icons.hourglass_top : Icons.auto_awesome_outlined, size: 17),
    label: Text(_busy ? '查询音标中…' : 'AI 补全音标'),
  );
}
