import '../core/definition_parts.dart';
import 'word_label.dart';
import 'part_of_speech.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/services.dart';
import '../data/models.dart';

class WordListInfo {
  const WordListInfo({this.pos = '', this.gloss = '', this.favorite = false});
  final String pos;
  final String gloss;
  final bool favorite;
}

/// Bulk-load summaries once per list refresh, rather than querying each row.
Future<Map<String, WordListInfo>> loadWordListInfo(List<Word> words) async {
  final result = <String, WordListInfo>{};
  for (var start = 0; start < words.length; start += 400) {
    final ids = words
        .sublist(start, math.min(start + 400, words.length))
        .map((w) => w.id)
        .toList();
    final placeholders = List.filled(ids.length, '?').join(',');
    final senses = await AppServices.db.rawQuery(
        'SELECT word_id, pos, gloss, gloss_en FROM effective_sense WHERE word_id IN ($placeholders) ORDER BY rank ASC',
        ids);
    final favorites = await AppServices.db.rawQuery(
        'SELECT wt.word_id FROM word_tag wt JOIN tag t ON t.id = wt.tag_id WHERE t.name = ? AND wt.word_id IN ($placeholders)',
        ['收藏', ...ids]);
    final favoriteIds = favorites.map((r) => r['word_id']).toSet();
    final byWord = <String, List<Map<String, Object?>>>{};
    for (final row in senses) {
      byWord.putIfAbsent(row['word_id'] as String, () => []).add(row);
    }
    for (final id in ids) {
      final rows = byWord[id] ?? [];
      result[id] = WordListInfo(
          pos: rows
              .expand((r) => definitionParts(
                      r['pos']?.toString() ?? '', r['gloss']?.toString() ?? '')
                  .map((p) => p.pos))
              .where((p) => p.isNotEmpty)
              .toSet()
              .take(3)
              .join(' / '),
          gloss: rows
              .take(2)
              .map((r) => (r['gloss']?.toString() ?? '').trim().isEmpty
                  ? r['gloss_en']?.toString() ?? ''
                  : definitionParts(
                          r['pos']?.toString() ?? '', r['gloss'].toString())
                      .map((p) => p.gloss)
                      .join('；'))
              .where((g) => g.isNotEmpty)
              .join('；'),
          favorite: favoriteIds.contains(id));
    }
  }
  return result;
}

class WordTableHeading extends StatelessWidget {
  const WordTableHeading({super.key, required this.showMeanings});
  final bool showMeanings;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 650;
        return Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .primary
                    .withValues(alpha: .07),
                borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              const SizedBox(width: 40, child: Text('#')),
              const Expanded(flex: 3, child: Text('单词')),
              if (showMeanings && wide) ...[
                const Expanded(child: Center(child: Text('词性'))),
                const Expanded(flex: 5, child: Text('中文释义（简要）')),
              ],
              const SizedBox(width: 100),
            ]));
      });
}

class WordTableRow extends StatefulWidget {
  const WordTableRow(
      {super.key,
      required this.word,
      required this.index,
      required this.info,
      required this.showMeanings,
      required this.onTap,
      this.actions,
      this.leading,
      this.indent = false});
  final Word word;
  final int index;
  final WordListInfo info;
  final bool showMeanings;
  final VoidCallback onTap;
  final Widget? actions;
  final Widget? leading;
  final bool indent;
  @override
  State<WordTableRow> createState() => _WordTableRowState();
}

class _WordTableRowState extends State<WordTableRow> {
  late bool _favorite = widget.info.favorite;
  bool _saving = false;
  @override
  void didUpdateWidget(WordTableRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.word.id != widget.word.id || oldWidget.info != widget.info)
      _favorite = widget.info.favorite;
  }

  Future<void> _toggle() async {
    setState(() => _saving = true);
    try {
      final tag = await AppServices.wordbooks.ensureTag('收藏');
      if (_favorite) {
        await AppServices.wordbooks.untagWord(widget.word.id, tag.id);
      } else {
        await AppServices.wordbooks.tagWord(widget.word.id, tag.id);
      }
      if (mounted) setState(() => _favorite = !_favorite);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 650;
        final c = Theme.of(context).colorScheme;
        final w = widget;
        final word = WordLabel(w.word.headword,
            wordId: w.word.id,
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: w.indent ? c.onSurfaceVariant : c.onSurface));
        final meaning = Text(w.info.gloss.isEmpty ? '暂无释义' : w.info.gloss,
            maxLines: wide ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, height: 1.55));
        final pos = Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
                color: c.primary.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(12)),
            child: PartOfSpeechText(w.info.pos));
        return ColoredBox(color: c.surface, child: IconButtonTheme(
            data: IconButtonThemeData(
                style: IconButton.styleFrom(
                    minimumSize: const Size(30, 30),
                    fixedSize: const Size(30, 30),
                    padding: const EdgeInsets.all(3),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap)),
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Material(
                    color: c.surface,
                    child: InkWell(
                      onTap: w.onTap,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                          constraints: const BoxConstraints(minHeight: 38),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 2),
                          decoration: BoxDecoration(
                              border: Border(
                                  bottom: BorderSide(color: c.outlineVariant))),
                          child: Row(children: [
                            SizedBox(
                                width: 40,
                                child: Text('${w.index + 1}',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: c.onSurfaceVariant))),
                            Expanded(
                                flex: 3,
                                child: Padding(
                                    padding: EdgeInsets.only(
                                        left: w.indent ? 20 : 0),
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          word,
                                          if (w.showMeanings && !wide) ...[
                                            const SizedBox(height: 5),
                                            pos,
                                            const SizedBox(height: 4),
                                            meaning,
                                          ],
                                        ]))),
                            if (w.showMeanings && wide) ...[
                              Expanded(
                                  child: Align(
                                      alignment: Alignment.center, child: pos)),
                              Expanded(
                                  flex: 5,
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                      child: meaning)),
                            ],
                            SizedBox(
                                width: 100,
                                child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      if (w.leading != null) w.leading!,
                                      IconButton(
                                          tooltip: _favorite ? '取消收藏' : '收藏',
                                          onPressed: _saving ? null : _toggle,
                                          icon: Icon(
                                              _favorite
                                                  ? Icons.star_rounded
                                                  : Icons.star_outline_rounded,
                                              size: 20,
                                              color: _favorite
                                                  ? c.primary
                                                  : c.onSurfaceVariant)),
                                      w.actions ??
                                          const Icon(Icons.chevron_right,
                                              size: 20),
                                    ])),
                          ])),
                    )))));
      });
}

class MeaningVisibilityButton extends StatelessWidget {
  const MeaningVisibilityButton(
      {super.key, required this.visible, required this.onChanged});
  final bool visible;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
      onPressed: () => onChanged(!visible),
      icon: Icon(
          visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          size: 18),
      label: Text(visible ? '隐藏词性和释义' : '显示词性和释义'));
}
