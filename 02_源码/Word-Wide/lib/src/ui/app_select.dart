import 'package:flutter/material.dart';

/// Shared rounded selector, including the floating options surface.
class AppSelect<T> extends StatelessWidget {
  const AppSelect(
      {super.key,
      required this.value,
      required this.label,
      required this.items,
      required this.onChanged,
      this.compact = false});
  final T value;
  final bool compact;
  final String label;
  final List<({T value, String label})> items;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final selected = items.where((item) => item.value == value).firstOrNull;
    return PopupMenuButton<T>(
      tooltip: label,
      initialValue: value,
      onSelected: onChanged,
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 5,
      constraints:
          const BoxConstraints(minWidth: 185, maxWidth: 320, maxHeight: 360),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: c.outlineVariant)),
      itemBuilder: (_) => [
        for (final item in items)
          PopupMenuItem<T>(
              value: item.value,
              child: Row(children: [
                Expanded(
                    child: Text(item.label,
                        style: TextStyle(
                            fontSize: 14,
                            color: item.value == value
                                ? c.primary
                                : c.onSurface))),
                if (item.value == value)
                  Icon(Icons.check_rounded, size: 17, color: c.primary)
              ]))
      ],
      child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: c.outlineVariant)),
          child: Row(children: [
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                  if (!compact)
                    Text(label,
                        style:
                            TextStyle(fontSize: 10, color: c.onSurfaceVariant)),
                  if (!compact) const SizedBox(height: 3),
                  Text(selected?.label ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'Microsoft YaHei', fontSize: 14, fontWeight: FontWeight.w400)),
                ])),
            const SizedBox(width: 6),
            Icon(Icons.keyboard_arrow_down_rounded,
                size: 20, color: c.onSurfaceVariant)
          ])),
    );
  }
}
