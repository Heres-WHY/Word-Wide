import 'package:flutter/material.dart';

import '../core/windows_speech.dart';

/// Owns playback for this selection and stops it when the dialog closes.
class SentenceSpeechControls extends StatefulWidget {
  const SentenceSpeechControls({super.key, required this.text, this.starter});
  final String text;
  final SpeechStarter? starter;
  @override
  State<SentenceSpeechControls> createState() => _SentenceSpeechControlsState();
}

class _SentenceSpeechControlsState extends State<SentenceSpeechControls> {
  late final _speech = WindowsSpeechController(start: widget.starter);
  bool _british = false, _slow = false;
  String? _error;
  int _generation = 0;
  Future<void> _play() async {
    final generation = ++_generation;
    setState(() => _error = null);
    try {
      final played = await _speech.speak(
        widget.text,
        british: _british,
        slow: _slow,
      );
      if (!played && mounted && generation == _generation) {
        // A deliberate stop is not an unavailable-voice error.
        setState(() => _error = '本机缺少所选英语语音，请在 Windows 语音设置中安装。');
      }
    } catch (_) {
      if (mounted && generation == _generation)
        setState(() => _error = '朗读失败，请检查 Windows 英语语音。');
    }
  }

  @override
  void dispose() {
    _generation++;
    _speech.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _speech,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<bool>(
              value: _british,
              items: const [
                DropdownMenuItem(value: false, child: Text('美式')),
                DropdownMenuItem(value: true, child: Text('英式')),
              ],
              onChanged: _speech.playing
                  ? null
                  : (v) => setState(() => _british = v!),
            ),
            FilterChip(
              label: const Text('慢速'),
              selected: _slow,
              onSelected: _speech.playing
                  ? null
                  : (v) => setState(() => _slow = v),
            ),
            FilledButton.icon(
              onPressed: _speech.playing
                  ? null
                  : () {
                      _play();
                    },
              icon: const Icon(Icons.volume_up_outlined),
              label: const Text('朗读选句'),
            ),
            OutlinedButton(
              onPressed: !_speech.playing
                  ? null
                  : () {
                      _generation++;
                      _speech.stop();
                    },
              child: const Text('停止朗读'),
            ),
          ],
        ),
        if (_error != null) Text(_error!),
      ],
    ),
  );
}
