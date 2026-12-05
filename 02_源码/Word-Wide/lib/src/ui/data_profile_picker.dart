import 'package:flutter/material.dart';
import '../core/data_profile.dart';
import '../core/services.dart';
import '../app.dart';

class DataProfilePicker extends StatefulWidget {
  const DataProfilePicker({super.key, required this.profiles});
  final List<DataProfile> profiles;
  @override
  State<DataProfilePicker> createState() => _DataProfilePickerState();
}

class _DataProfilePickerState extends State<DataProfilePicker> {
  bool _busy = false;
  String? _error;
  Future<void> _open(DataProfile profile) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppServices.init(dataDirectory: profile.directory);
      runApp(const VocabApp());
    } catch (error) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = '打开词库失败：$error';
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      body: Center(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(Icons.auto_stories_rounded,
                            size: 54, color: Color(0xFF287CF2)),
                        const SizedBox(height: 20),
                        const Text('Word Wide · 选择已有词库',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 26, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 14),
                        const Text(
                            '检测到新旧两个目录都有资料。请选择要打开的词库；文件不会被移动、合并或覆盖。下次启动仍会询问。'),
                        const SizedBox(height: 20),
                        for (final profile in widget.profiles)
                          Card(
                              child: Padding(
                                  padding: const EdgeInsets.all(18),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text('${profile.words} 个词条',
                                            style: const TextStyle(
                                                fontSize: 20,
                                                fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 8),
                                        SelectableText(profile.directory),
                                        const SizedBox(height: 12),
                                        FilledButton(
                                            onPressed: _busy
                                                ? null
                                                : () => _open(profile),
                                            child: const Text('打开这个词库')),
                                      ]))),
                        if (_error != null) Text(_error!),
                      ])))));
}
