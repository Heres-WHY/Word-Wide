import 'part_of_speech.dart';
import 'package:flutter/material.dart';

const quizFont = 'Microsoft YaHei';

class QuizOptionCard extends StatelessWidget {
  const QuizOptionCard(
      {super.key,
      required this.letter,
      required this.text,
      required this.selected,
      required this.submitted,
      required this.correct,
      this.onTap,
      this.compact = false});
  final String letter, text;
  final bool selected, submitted, correct;
  final VoidCallback? onTap;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final blue = colors.primary;
    final Color accent = submitted && correct
        ? const Color(0xFF198659)
        : submitted && selected
            ? const Color(0xFFCB4545)
            : blue;
    final highlighted = selected || submitted && correct;
    final background = highlighted
        ? accent.withValues(alpha: dark ? .19 : .075)
        : dark
            ? const Color(0xFF252F3D)
            : const Color(0xFFFAFBFD);
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: '$letter，$text',
      excludeSemantics: true,
      child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              constraints: const BoxConstraints(minHeight: 76),
              padding: EdgeInsets.symmetric(
                  horizontal: compact ? 12 : 18, vertical: 16),
              decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: highlighted ? accent : colors.outlineVariant,
                      width: highlighted ? 1.5 : 1)),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Container(
                    width: compact ? 28 : 36,
                    height: compact ? 28 : 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: highlighted
                            ? accent.withValues(alpha: .12)
                            : colors.surface,
                        borderRadius: BorderRadius.circular(10)),
                    child: Text(letter,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: highlighted
                                ? accent
                                : colors.onSurfaceVariant))),
                SizedBox(width: compact ? 10 : 18),
                Expanded(
                    child: DefinitionText(text,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                            fontSize: compact ? 15 : 17,
                            height: 1.6,
                            color: highlighted ? accent : colors.onSurface))),
                if (submitted && (correct || selected)) ...[
                  const SizedBox(width: 10),
                  Icon(
                      correct
                          ? Icons.check_circle_outline
                          : Icons.cancel_outlined,
                      color: accent,
                      size: 22),
                ],
              ]),
            ),
          )),
    );
  }
}

class QuizStage extends StatelessWidget {
  const QuizStage(
      {super.key,
      required this.index,
      required this.total,
      required this.children});
  final int index, total;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
        body: SafeArea(
            child: DefaultTextStyle.merge(
      style: const TextStyle(),
      child: Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Row(children: [
              if (MediaQuery.sizeOf(context).width < 920) const BackButton(),
              Expanded(
                  child: Text('检测 $index/$total',
                      style: t.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700))),
              Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                      color: t.colorScheme.primary.withValues(alpha: .07),
                      borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.fact_check_outlined,
                      size: 20, color: t.colorScheme.primary)),
            ])),
        LinearProgressIndicator(
            value: total == 0 ? 0 : (index - 1) / total,
            minHeight: 3,
            backgroundColor: t.colorScheme.primary.withValues(alpha: .07)),
        Expanded(
            child: SingleChildScrollView(
          padding:
              EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 14 : 28),
          child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: EdgeInsets.all(
                          MediaQuery.sizeOf(context).width < 600 ? 18 : 32),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: children),
                    )),
              )),
        )),
      ]),
    )));
  }
}

class QuizOptionGrid extends StatelessWidget {
  const QuizOptionGrid({super.key, required this.options});
  final List<Widget> options;
  @override
  Widget build(BuildContext context) => Column(children: [
        for (var row = 0; row < options.length; row += 2) ...[
          if (row > 0) const SizedBox(height: 14),
          IntrinsicHeight(
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                Expanded(child: options[row]),
                const SizedBox(width: 14),
                Expanded(
                    child: row + 1 < options.length
                        ? options[row + 1]
                        : const SizedBox.shrink()),
              ])),
        ],
      ]);
}
