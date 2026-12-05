import 'package:flutter/material.dart';

class DashboardGroup extends StatelessWidget {
  const DashboardGroup(
      {super.key, required this.title, required this.child, this.action});
  final String title;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
                child: Text(title,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                        ))),
            if (action != null) action!,
          ]),
          const SizedBox(height: 13),
          child,
        ],
      );
}

class DashboardTiles extends StatelessWidget {
  const DashboardTiles({super.key, required this.tiles});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth >= 710 ? 4 : 2;
        const gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final tile in tiles) SizedBox(width: width, child: tile)
          ],
        );
      });
}

class DashboardMetric extends StatelessWidget {
  const DashboardMetric(
      {super.key,
      required this.label,
      required this.value,
      required this.icon,
      required this.tint});
  final String label;
  final String value;
  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(label,
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
              DecoratedBox(
                decoration: BoxDecoration(
                    color: tint.withValues(alpha: .13),
                    borderRadius: BorderRadius.circular(7)),
                child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Icon(icon, size: 15, color: tint)),
              ),
            ]),
            const SizedBox(height: 7),
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w900)),
          ]),
        ),
      );
}

class DashboardFeature extends StatelessWidget {
  const DashboardFeature(
      {super.key,
      required this.title,
      required this.caption,
      required this.icon,
      required this.colors,
      required this.onPressed});

  final String title;
  final String caption;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          boxShadow: [
            BoxShadow(
                color: colors.last.withValues(alpha: .19),
                blurRadius: 15,
                offset: const Offset(0, 7))
          ],
        ),
        child: Material(
          borderRadius: BorderRadius.circular(13),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            height: 156,
            decoration: BoxDecoration(
                gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            )),
            child: InkWell(
              onTap: onPressed,
              child: Stack(fit: StackFit.expand, children: [
                const CustomPaint(painter: _FeatureLines()),
                Positioned(
                  right: -3,
                  bottom: 17,
                  child: Transform.rotate(
                      angle: -.24,
                      child: Icon(icon,
                          size: 94,
                          color: Colors.white.withValues(alpha: .25))),
                ),
                Padding(
                  padding: const EdgeInsets.all(13),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 20)),
                        const Spacer(),
                        Text(caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12)),
                        const SizedBox(height: 6),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius:
                                  BorderRadius.all(Radius.circular(20))),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            child: Icon(Icons.arrow_forward_rounded,
                                size: 16, color: Color(0xFF205BAA)),
                          ),
                        ),
                      ]),
                ),
              ]),
            ),
          ),
        ),
      );
}

class _FeatureLines extends CustomPainter {
  const _FeatureLines();

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Paint()
      ..color = const Color(0x33FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final center = Offset(size.width * .91, size.height * .64);
    for (final radius in [26.0, 47.0, 68.0, 89.0]) {
      canvas.drawCircle(center, radius, outline);
    }
    canvas.drawPath(
      Path()
        ..moveTo(size.width * .38, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, size.height * .32)
        ..close(),
      Paint()..color = const Color(0x1DFFFFFF),
    );
  }

  @override
  bool shouldRepaint(_FeatureLines oldDelegate) => false;
}
