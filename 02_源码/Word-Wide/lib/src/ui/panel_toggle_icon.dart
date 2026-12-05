import 'package:flutter/material.dart';

/// Pane outline, deliberately different from navigation arrows.
class PanelToggleIcon extends StatelessWidget {
  const PanelToggleIcon({super.key, this.right = false, this.size = 20});
  final bool right;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
          painter: _Pane(
              right,
              IconTheme.of(context).color ??
                  Theme.of(context).colorScheme.onSurfaceVariant)));
}

class _Pane extends CustomPainter {
  _Pane(this.right, this.color);
  final bool right;
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(1.5, 2.5, s.width - 3, s.height - 5),
        const Radius.circular(3));
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    c.drawRRect(r, p);
    final x = right ? s.width * .64 : s.width * .36;
    c.drawLine(Offset(x, 3), Offset(x, s.height - 3), p);
    c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(right ? x + 2 : 4, 5, s.width * .18, s.height - 10),
            const Radius.circular(1)),
        Paint()..color = color.withValues(alpha: .6));
  }

  @override
  bool shouldRepaint(_Pane old) => old.right != right || old.color != color;
}
