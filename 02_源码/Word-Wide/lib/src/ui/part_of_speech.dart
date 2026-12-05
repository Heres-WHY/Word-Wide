import '../core/definition_parts.dart';
import 'package:flutter/material.dart';

String formatPartOfSpeech(String value) => normalizePos(value).split('&')
    .where((p)=>p.isNotEmpty).map((p)=>'$p.').join(' & ');
TextStyle partOfSpeechStyle(BuildContext context) => TextStyle(
    fontFamily: 'Georgia',
    fontStyle: FontStyle.italic,
    fontSize: 14.5,
    fontWeight: FontWeight.normal,
    color: Theme.of(context).colorScheme.primary);

class PartOfSpeechText extends StatelessWidget {
  const PartOfSpeechText(this.value, {super.key});
  final String value;
  @override
  Widget build(BuildContext context) =>
      Text(value.trim().isEmpty ? '—' : formatPartOfSpeech(value),
          style: partOfSpeechStyle(context));
}

/// Parts of speech have an independent style; Chinese definitions keep the normal font.
class DefinitionText extends StatelessWidget {
  const DefinitionText(this.value,
      {super.key, this.style, this.maxLines, this.overflow, this.textAlign});
  final String value;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  @override
  Widget build(BuildContext context) {
    final pattern = RegExp(
        r'(?<![A-Za-z])(?:adj|adv|prep|pron|conj|int|num|aux|det|phr|vt|vi|n|v|a)\.(?:\s*&\s*(?:adj|adv|vt|vi|n|v|a)\.)*',
        caseSensitive: false);
    final text = definitionTextLines('',value);
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in pattern.allMatches(text)) {
      spans.add(TextSpan(text: text.substring(cursor, match.start)));
      spans.add(TextSpan(
          text: formatPartOfSpeech(match[0]!),
          style: partOfSpeechStyle(context)));
      cursor = match.end;
    }
    spans.add(TextSpan(text: text.substring(cursor)));
    return Text.rich(TextSpan(children: spans),
        style: style,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign);
  }
}
