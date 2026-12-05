class ReadingSentence {
  const ReadingSentence(this.start, this.end, this.text, this.needsAi);
  final int start, end;
  final String text;
  final bool needsAi;
}

/// Source UTF-16 coordinates; decimals, initials and common abbreviations are
/// not treated as sentence endings. Never rewrites the original quotation.
ReadingSentence readingSentence(String body, int start, int end) {
  if (start < 0 || end <= start || end > body.length)
    throw ArgumentError('原文选区无效');
  final boundaries = <int>[0];
  const abbreviations = {
    'mr',
    'mrs',
    'ms',
    'dr',
    'prof',
    'sr',
    'jr',
    'st',
    'vs',
    'etc',
    'e.g',
    'i.e',
    'no',
    'fig',
  };
  final uncertain = <int>[];
  for (var i = 0; i < body.length; i++) {
    final ch = body[i];
    if (ch == '\n' && i + 1 < body.length && body[i + 1] == '\n') {
      boundaries.add(i + 1);
      continue;
    }
    if (!'.!?。！？'.contains(ch)) continue;
    if (ch == '.') {
      if (i > 0 &&
          i + 1 < body.length &&
          RegExp(r'\d').hasMatch(body[i - 1]) &&
          RegExp(r'\d').hasMatch(body[i + 1]))
        continue;
      final token =
          RegExp(r'[A-Za-z.]+$')
              .firstMatch(body.substring((i - 16).clamp(0, i), i))
              ?.group(0) ??
          '';
      if (abbreviations.contains(token.toLowerCase())) continue;
      if (RegExp(r'^[A-Z]$').hasMatch(token) ||
          RegExp(r'^(?:[A-Za-z]\.)+[A-Za-z]$').hasMatch(token)) {
        uncertain.add(i);
        continue;
      }
      if (i + 1 < body.length && body[i + 1] == '.') {
        uncertain.add(i);
        continue;
      }
    }
    var stop = i + 1;
    while (stop < body.length && '"”’)]'.contains(body[stop])) stop++;
    boundaries.add(stop);
  }
  boundaries.add(body.length);
  var from = boundaries.where((p) => p <= start).last;
  var to = boundaries.where((p) => p >= end).first;
  while (from < start && RegExp(r'\s').hasMatch(body[from])) from++;
  while (to > end && RegExp(r'\s').hasMatch(body[to - 1])) to--;
  final full = body.substring(from, to);
  final multi = boundaries.any((p) => p > start && p < end);
  final irregular =
      full.length > 450 ||
      !RegExp(r'[.!?。！？]["”’)]*\s*$').hasMatch(full) ||
      multi;
  if (full.length > 800) {
    // Safe bounded fallback around the selected range; AI may choose an exact
    // subrange of this window, but may never paraphrase it into an example.
    from = (start - 300).clamp(from, start);
    to = (end + 400).clamp(end, to);
    if (from > 0 && RegExp(r'[A-Za-z]').hasMatch(body[from - 1])) {
      while (from < start && RegExp(r'[A-Za-z]').hasMatch(body[from])) from++;
    }
    while (to > end &&
        to < body.length &&
        RegExp(r'[A-Za-z]').hasMatch(body[to]))
      to--;
  }
  while (from < start && RegExp(r'\s').hasMatch(body[from])) from++;
  while (to > end && RegExp(r'\s').hasMatch(body[to - 1])) to--;
  return ReadingSentence(
    from,
    to,
    body.substring(from, to),
    irregular || (uncertain.any((p) => p >= from && p <= to)),
  );
}

/// An AI quote is accepted only when it is an exact, contiguous source range
/// that contains this particular occurrence of the selected word.
bool validReadingExample(String body, int start, int end, String quote) {
  if (start < 0 || end <= start || end > body.length) return false;
  while (start < end && RegExp(r'\s').hasMatch(body[start])) start++;
  while (end > start && RegExp(r'\s').hasMatch(body[end - 1])) end--;
  if (start == end) return false;
  if (quote.trim().isEmpty || quote.length > 2000) return false;
  var at = body.indexOf(quote);
  while (at >= 0) {
    if (at <= start && at + quote.length >= end) return true;
    at = body.indexOf(quote, at + 1);
  }
  return false;
}
