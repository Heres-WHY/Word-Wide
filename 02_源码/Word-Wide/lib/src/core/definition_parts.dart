import '../data/models.dart';

String normalizePos(String value) => value
    .toLowerCase()
    .split(RegExp(r'[.,/;&\s]+'))
    .where((s) => s.isNotEmpty)
    .map(
      (s) => s == 'a'
          ? 'adj'
          : s == 'vt' || s == 'vi'
          ? 'v'
          : s,
    )
    .toSet()
    .join('&');

/// Parse dictionary prefixes without altering the stored original text.
List<({String pos, String gloss})> definitionParts(String pos, String gloss) {
  final expression = RegExp(
    r'(?<![A-Za-z])((?:adj|adv|prep|pron|conj|int|num|aux|det|phr|vt|vi|n|v|a)(?:\.(?:\s*[/&]\s*(?:adj|adv|vt|vi|n|v|a)\.)?|\s+(?=[\u4e00-\u9fff])))\s*',
    caseSensitive: false,
  );
  final matches = expression.allMatches(gloss).toList();
  final parts = <({String pos, String gloss})>[];
  void add(String p, String g) {
    final clean = g.trim().replaceAll(RegExp(r'^[;；\s]+|[;；\s]+$'), '');
    for (final line in clean.split(RegExp(r'\r?\n'))) {
      final part = (pos: normalizePos(p), gloss: line.trim());
      if (part.gloss.isNotEmpty && !parts.contains(part)) parts.add(part);
    }
  }

  if (matches.isEmpty) {
    add(pos, gloss);
    return parts;
  }
  if (matches.first.start > 0)
    add(pos, gloss.substring(0, matches.first.start));
  for (var i = 0; i < matches.length; i++) {
    add(
      matches[i].group(1)!,
      gloss.substring(
        matches[i].end,
        i + 1 < matches.length ? matches[i + 1].start : gloss.length,
      ),
    );
  }
  return parts;
}

/// Canonical presentation only: never rewrite the user's stored definitions.
String definitionTextLines(
  String pos,
  String gloss, {
  bool markUnknown = false,
}) => definitionParts(pos, gloss)
    .map((p) {
      final label = p.pos.isEmpty
          ? (markUnknown ? '— ' : '')
          : '${p.pos.split('&').map((v) => '$v.').join(' & ')} ';
      return '$label${p.gloss}';
    })
    .join('\n');

String definitionLines(Sense sense) =>
    definitionTextLines(sense.pos, sense.gloss);
