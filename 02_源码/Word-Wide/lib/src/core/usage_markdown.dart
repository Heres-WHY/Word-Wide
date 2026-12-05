String usageLinkedMarkdown(String text, List<Map<String, Object?>> items) {
  final spans = <({int start, int end, String id})>[];
  for (final item in items) {
    final start = item['start_pos'] as int, end = item['end_pos'] as int;
    if (start < 0 ||
        end > text.length ||
        end <= start ||
        text.substring(start, end) != item['text']) continue;
    spans.add((start: start, end: end, id: item['id'] as String));
  }
  final edits = <({int start, int end, String value})>[];
  var offset = 0;
  var fenced = false;
  for (final line in text.split('\n')) {
    if (RegExp(r'^\s*(```|~~~)').hasMatch(line)) {
      fenced = !fenced;
      offset += line.length + 1;
      continue;
    }
    if (!fenced && line.trim().isNotEmpty) {
      final prefix = RegExp(r'^\s{0,3}(?:(?:#{1,6}|>|[-+*]|\d+[.)])\s+)*')
          .firstMatch(line)!
          .end;
      for (final span in spans) {
        var start = span.start > offset + prefix ? span.start : offset + prefix;
        var end =
            span.end < offset + line.length ? span.end : offset + line.length;
        if (end <= start) continue;
        final value = text.substring(start, end);
        // Existing Markdown hyperlinks/code keep their original semantics.
        if (value.contains(RegExp(r'\]\(|`'))) continue;
        edits.add((
          start: start,
          end: end,
          value: '[$value](wordwide-usage:${Uri.encodeComponent(span.id)})'
        ));
      }
    }
    offset += line.length + 1;
  }
  edits.sort((a, b) => b.start.compareTo(a.start));
  var result = text;
  var boundary = text.length;
  for (final e in edits) {
    if (e.end > boundary) continue;
    result = result.replaceRange(e.start, e.end, e.value);
    boundary = e.start;
  }
  return result;
}
