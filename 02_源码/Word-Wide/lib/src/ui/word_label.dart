import 'package:flutter/material.dart';
import '../core/services.dart';

class WordLabel extends StatelessWidget {
  const WordLabel(this.text,
      {super.key,
      required this.wordId,
      this.style,
      this.maxLines,
      this.overflow,
      this.textAlign});
  final String text, wordId;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation:
          Listenable.merge([AppServices.marks, AppServices.interfacePrefs]),
      builder: (context, _) => Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: textAlign == TextAlign.center
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Flexible(
                    child: Text(text,
                        style: AppServices.interfacePrefs
                            .fontStyle('word', style ?? const TextStyle()),
                        maxLines: maxLines,
                        overflow: overflow,
                        textAlign: textAlign)),
                if (AppServices.marks.stars.contains(wordId))
                  Padding(
                      padding: const EdgeInsets.only(left: 5),
                      child: Tooltip(
                          message: '星标词',
                          child: Icon(Icons.star_rounded,
                              color: Theme.of(context).colorScheme.primary,
                              size: 17))),
                if (AppServices.marks.attention(wordId))
                  Padding(
                      padding: const EdgeInsets.only(left: 5),
                      child: Tooltip(
                          message: AppServices.marks.low.contains(wordId)
                              ? '熟练度低于70%，需要巩固'
                              : '手动标记：需要巩固',
                          child: Icon(Icons.error_outline_rounded,
                              color: Theme.of(context).colorScheme.primary,
                              size: 17)))
              ]));
}

class WordAttentionButton extends StatelessWidget {
  const WordAttentionButton({super.key, required this.wordId});
  final String wordId;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: AppServices.marks,
      builder: (context, _) => FilterChip(
          selected: AppServices.marks.attention(wordId),
          avatar: const Icon(Icons.error_outline, size: 17),
          label:
              Text(AppServices.marks.low.contains(wordId) ? '待巩固 · 自动' : '叹号标'),
          onSelected: (_) => AppServices.marks.toggle(wordId),
          tooltip: AppServices.marks.low.contains(wordId)
              ? '检测熟练度低于70%；恢复到70%后自动取消，手动标记另行保留'
              : '手动添加或取消待巩固标记'));
}
