import '../data/models.dart';

/// Display-only digest. The original dictionary senses remain unchanged.
String conciseGloss(List<Sense> senses,
    {int maxTerms = 2, String separator = '  '}) {
  final terms = <String, Set<String>>{};
  String pos(String p) => switch (p.trim().toLowerCase().replaceAll('.', '')) {
        'vt' || 'vi' || 'verb' => 'v',
        'a' || 'adjective' => 'adj',
        'adverb' => 'adv',
        'noun' => 'n',
        final x => x
      };
  void add(String raw, String label) {
    final clean = raw
        .replaceAll(RegExp(r'\[[^\]]+\][^；;\n]*'), '')
        .replaceAll(RegExp(r'[（(][^）)]*[）)]'), '')
        .trim();
    final ps = label
        .split(RegExp(r'[/&、\s]+'))
        .map(pos)
        .where((v) => v.isNotEmpty)
        .toSet();
    var n = 0;
    for (final part in clean.split(RegExp(r'[，,；;\n]+'))) {
      final word = part.trim().replaceAll(RegExp(r'^[.。:：\s]+|[.。\s]+$'), '');
      if (word.isEmpty ||
          word.length > 24 ||
          !RegExp(r'[a-zA-Z\u4e00-\u9fff]').hasMatch(word)) continue;
      terms.putIfAbsent(word, () => {}).addAll(ps);
      if (++n >= maxTerms) break;
    }
  }

  final pattern = RegExp(
      r'\b((?:vt|vi|v|n|adj|adv|a|prep|pron|conj|int|num|aux)\.(?:\s*[/&]\s*(?:vt|vi|v|n|adj|adv|a|prep|pron|conj|int|num|aux)\.)*)\s*',
      caseSensitive: false);
  for (final sense in senses) {
    final matches = pattern.allMatches(sense.gloss).toList();
    if (matches.isEmpty) {
      add(sense.gloss, sense.pos);
      continue;
    }
    if (matches.first.start > 0)
      add(sense.gloss.substring(0, matches.first.start), sense.pos);
    for (var i = 0; i < matches.length; i++) {
      add(
          sense.gloss.substring(
              matches[i].end,
              i + 1 < matches.length
                  ? matches[i + 1].start
                  : sense.gloss.length),
          matches[i].group(1)!);
    }
  }
  final grouped = <String, List<String>>{};
  for (final entry in terms.entries) {
    final ordered = entry.value.toList()
      ..sort((a, b) {
        const order = ['v', 'n', 'adj', 'adv'];
        final ai = order.indexOf(a), bi = order.indexOf(b);
        return (ai < 0 ? 99 : ai).compareTo(bi < 0 ? 99 : bi);
      });
    final label = ordered.map((p) => '$p.').join('&');
    grouped.putIfAbsent(label, () => []);
    if (grouped[label]!.length < maxTerms) grouped[label]!.add(entry.key);
  }
  return grouped.isEmpty
      ? '暂无简要释义'
      : grouped.entries
          .take(3)
          .map((e) => '${e.key.isEmpty ? '' : '${e.key} '}${e.value.join('；')}')
          .join(separator);
}
