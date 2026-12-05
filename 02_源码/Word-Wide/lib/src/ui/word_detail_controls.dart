import 'package:flutter/material.dart';
import '../core/control_theme.dart';

/// The word workflow also pins UI text to YaHei; word/article fonts stay separate.
class WordDetailControls extends StatelessWidget {
  const WordDetailControls({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Theme(data: wordEditorTheme(Theme.of(context)), child: child);
  }
}

/// Derives quiet state fills from any active accent and surface, including dark themes.
({Color fill, Color foreground, Color border}) masteryColors(
    ColorScheme scheme, String? mastery) {
  final accent = HSLColor.fromColor(scheme.primary);
  final dark = scheme.brightness == Brightness.dark;
  final opposite = HSLColor.fromAHSL(1, (accent.hue + 150) % 360,
      .24, dark ? .64 : .46).toColor();
  final tint = switch (mastery) {
    'unknown' => opposite,
    'mastered' || 'learning' => scheme.primary,
    _ => HSLColor.fromColor(scheme.onSurface).withSaturation(0).toColor(),
  };
  final amount = switch (mastery) {
    'unknown' => dark ? .30 : .22,
    'mastered' => .06,
    'learning' => .12,
    _ => .10,
  };
  final fill = Color.alphaBlend(tint.withValues(alpha: amount), scheme.surface);
  double contrast(Color text) {
    final a = text.computeLuminance(), b = fill.computeLuminance();
    return (a > b ? a + .05 : b + .05) / (a > b ? b + .05 : a + .05);
  }
  var foreground = scheme.onSurface;
  if (contrast(foreground) < 4.5) {
    foreground = contrast(Colors.black) >= contrast(Colors.white)
        ? Colors.black : Colors.white;
  }
  return (fill: fill, foreground: foreground,
      border: Color.lerp(fill, foreground, .24)!);
}

Future<void> showWordDetailWindow(BuildContext context, String title,
    WidgetBuilder body) => showDialog<void>(context: context,
      builder: (ctx) => WordDetailControls(child: Dialog.fullscreen(
        child: SafeArea(child: Column(children: [
          Padding(padding: const EdgeInsets.all(16), child: Row(children: [
            Expanded(child: Text(title, style: const TextStyle(
                fontSize: 22, fontWeight: FontWeight.w700))),
            OutlinedButton.icon(onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close, size: 17), label: const Text('关闭')),
          ])),
          Expanded(child: SingleChildScrollView(
              padding: const EdgeInsets.all(20), child: body(ctx))),
        ])),
      )));
