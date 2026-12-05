import 'package:flutter/material.dart';

/// Only paints persisted usage ranges; text, selection and Markdown stay canonical.
class UsageEditingController extends TextEditingController {
  TextSpan Function(TextSpan)? formatSpan;
  List<Map<String, Object?>> markers = [];
  void setMarkers(List<Map<String, Object?>> value) {
    markers = value;
    notifyListeners();
  }

  TextSpan _format(TextSpan span) => formatSpan?.call(span) ?? span;
  @override
  TextSpan buildTextSpan(
      {required BuildContext context,
      TextStyle? style,
      required bool withComposing}) {
    if (withComposing &&
        value.composing.isValid &&
        !value.composing.isCollapsed)
      return _format(super.buildTextSpan(
          context: context, style: style, withComposing: withComposing));
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final item in markers) {
      final start = item['start_pos'] as int, end = item['end_pos'] as int;
      if (start < cursor ||
          end > text.length ||
          start < 0 ||
          end <= start ||
          text.substring(start, end) != item['text']) continue;
      spans.add(TextSpan(text: text.substring(cursor, start)));
      spans.add(TextSpan(
          text: text.substring(start, end),
          style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              decoration: TextDecoration.underline)));
      cursor = end;
    }
    spans.add(TextSpan(text: text.substring(cursor)));
    return _format(TextSpan(style: style, children: spans));
  }
}
