import 'package:flutter/painting.dart';

/// Font-only splitting preserves the original UTF-16 text and recognizers.
TextSpan bilingualSpan(TextSpan span, String english, String chinese) {
  final runs = <InlineSpan>[];
  final text = span.text ?? '';
  for (final m in RegExp(r'[\u2E80-\u9FFF\uF900-\uFAFF\u3000-\u303F\uFF00-\uFFEF]+|[^\u2E80-\u9FFF\uF900-\uFAFF\u3000-\u303F\uFF00-\uFFEF]+').allMatches(text)) {
    final c = m.group(0)!;
    final zh = RegExp(r'[\u2E80-\u9FFF\uF900-\uFAFF\u3000-\u303F\uFF00-\uFFEF]').hasMatch(c);
    runs.add(TextSpan(text: c, recognizer: span.recognizer,
      style: TextStyle(fontFamily: zh ? chinese : english)));
  }
  for (final child in span.children ?? <InlineSpan>[]) {
    runs.add(child is TextSpan ? bilingualSpan(child, english, chinese) : child);
  }
  return TextSpan(style: span.style, children: runs);
}
