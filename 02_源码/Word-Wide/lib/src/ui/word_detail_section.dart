import 'package:flutter/material.dart';

/// A consistent reading hierarchy for the word detail page and its dialogs.
class WordDetailSection extends StatelessWidget {
  const WordDetailSection({super.key, required this.title, required this.icon,
    required this.child, this.actions = const [], this.backgroundColor, this.trailing});

  final String title;
  final IconData icon;
  final Widget child;
  final List<Widget> actions;
  final Color? backgroundColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: backgroundColor ?? colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: colors.outlineVariant)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          LayoutBuilder(builder: (context, box) {
            final heading = Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 21, color: colors.primary),
              const SizedBox(width: 9),
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ]);
            final controls = Wrap(spacing: 6, runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [...actions, if (trailing != null) trailing!]);
            return box.maxWidth >= 600
              ? Row(children: [heading, const SizedBox(width: 12), Expanded(child: Align(
                  alignment: Alignment.centerRight, child: controls))])
              : Wrap(spacing: 12, runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center, children: [heading, controls]);
          }),
          const SizedBox(height: 16),
          child,
        ]),
      ),
    );
  }
}
