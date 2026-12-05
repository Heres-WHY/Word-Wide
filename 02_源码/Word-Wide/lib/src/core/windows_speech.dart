import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// A handle for one owned speech process; no unrelated process is stopped.
class SpeechProcess {
  const SpeechProcess(this.exitCode, this.stop);
  final Future<int> exitCode;
  final void Function() stop;
}

typedef SpeechStarter = Future<SpeechProcess> Function(
  String text,
  bool british,
  bool slow,
);

class WindowsSpeechController extends ChangeNotifier {
  WindowsSpeechController({SpeechStarter? start})
    : _start = start ?? _startSpeech;
  final SpeechStarter _start;
  SpeechProcess? _process;
  int _generation = 0;
  bool _disposed = false, _playing = false;
  bool get playing => _playing;

  Future<bool> speak(
    String text, {
    bool british = false,
    bool slow = false,
  }) async {
    if (_disposed || text.trim().isEmpty) return false;
    stop();
    final generation = _generation;
    _playing = true;
    notifyListeners();
    try {
      final process = await _start(text, british, slow);
      if (_disposed || generation != _generation) {
        process.stop();
        return false;
      }
      _process = process;
      final code = await process.exitCode;
      if (_disposed || generation != _generation || code == 3) return false;
      if (code != 0) throw StateError('Windows 语音播放失败');
      return true;
    } finally {
      if (!_disposed && generation == _generation) {
        _process = null;
        _playing = false;
        notifyListeners();
      }
    }
  }

  void stop() {
    _generation++;
    _process?.stop();
    _process = null;
    final changed = _playing;
    _playing = false;
    if (changed && !_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    stop();
    super.dispose();
  }
}

Future<SpeechProcess> _startSpeech(String text, bool british, bool slow) async {
  if (kIsWeb || !Platform.isWindows) {
    return SpeechProcess(Future.value(3), () {});
  }
  const script = r'''
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Speech
$speaker = [System.Speech.Synthesis.SpeechSynthesizer]::new()
try {
  $voice = $speaker.GetInstalledVoices() | Where-Object {
    $_.Enabled -and $_.VoiceInfo.Culture.Name -eq $env:VOCAB_SPEECH_CULTURE
  } | Select-Object -First 1
  if ($null -eq $voice) { exit 3 }
  $speaker.SelectVoice($voice.VoiceInfo.Name)
  $speaker.Rate = [int]$env:VOCAB_SPEECH_RATE
  $speaker.Speak($env:VOCAB_SPEECH_TEXT)
} finally {
  $speaker.Dispose()
}
''';
  final process = await Process.start(
    'powershell.exe',
    [
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      '-Command',
      script,
    ],
    environment: {
      'VOCAB_SPEECH_CULTURE': british ? 'en-GB' : 'en-US',
      'VOCAB_SPEECH_RATE': slow ? '-3' : '0',
      'VOCAB_SPEECH_TEXT': text,
    },
  );
  unawaited(process.stdout.drain<void>());
  unawaited(process.stderr.drain<void>());
  return SpeechProcess(process.exitCode, () {
    process.kill();
  });
}

/// Compatibility entry point for existing word pronunciation controls.
Future<bool> speakEnglish(
  String text, {
  required bool british,
  bool slow = false,
}) async {
  final speech = WindowsSpeechController();
  try {
    return await speech.speak(text, british: british, slow: slow);
  } finally {
    speech.dispose();
  }
}
