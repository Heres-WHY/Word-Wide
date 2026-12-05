import 'package:flutter/material.dart';

import 'ai_context_panel.dart';
import 'sentence_speech_controls.dart';

Future<void> showSentenceStudyDialog(
  BuildContext context,
  String text, {
  required bool analyse,
}) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: Text(analyse ? '长难句解析' : '选句朗读'),
    content: SizedBox(
      width: 600,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * .65,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(text),
              const SizedBox(height: 16),
              if (analyse) ...[
                AiContextPanel(
                  word: '',
                  sentence: text,
                  sentenceAnalysis: true,
                ),
                const Divider(height: 24),
              ],
              SentenceSpeechControls(text: text),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('继续阅读'),
      ),
    ],
  ),
);
