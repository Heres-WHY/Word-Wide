import '../learning/srs.dart';
import 'package:flutter/material.dart';

class StudyPanel extends StatelessWidget {
  const StudyPanel(
      {super.key,
      required this.title,
      required this.icon,
      required this.child,
      this.actions = const []});
  final String title;
  final IconData icon;
  final Widget child;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 14,
              runSpacing: 8,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, color: t.colorScheme.primary),
                  const SizedBox(width: 10),
                  Flexible(
                      child: Text(title,
                          style: t.textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800))),
                ]),
                ...actions,
              ]),
          const SizedBox(height: 18),
          child,
        ]),
      ),
    );
  }
}

class StudyActionCard extends StatelessWidget {
  const StudyActionCard(
      {super.key,
      required this.title,
      required this.description,
      required this.label,
      required this.icon,
      required this.color,
      this.onTap});
  final String title, description, label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
          onTap: onTap,
          child: Row(children: [
            Container(
              width: 100,
              height: 180,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      color.withValues(alpha: .10),
                      color.withValues(alpha: .24)
                    ]),
                borderRadius: const BorderRadius.horizontal(
                    right: Radius.elliptical(36, 90)),
              ),
              child: Center(
                  child: Transform.rotate(
                      angle: -.13,
                      child: Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: t.colorScheme.surface,
                          borderRadius: BorderRadius.circular(15),
                          boxShadow: [
                            BoxShadow(
                                color: color.withValues(alpha: .22),
                                offset: const Offset(4, 7),
                                blurRadius: 0)
                          ],
                        ),
                        child: Icon(icon, size: 42, color: color),
                      ))),
            ),
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: t.textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 9),
                        Text(description,
                            style: t.textTheme.bodySmall?.copyWith(
                                color: t.colorScheme.onSurfaceVariant)),
                        const SizedBox(height: 12),
                        TextButton(
                            onPressed: onTap,
                            style: TextButton.styleFrom(
                                foregroundColor: color,
                                backgroundColor: color.withValues(alpha: .1)),
                            child:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              Flexible(child: Text(label)),
                              const SizedBox(width: 8),
                              const Icon(Icons.arrow_forward, size: 19)
                            ])),
                      ],
                    ))),
          ])),
    );
  }
}

class PageBannerArt extends StatelessWidget {
  const PageBannerArt({super.key});
  @override
  Widget build(BuildContext context) => IgnorePointer(
          child: SizedBox(
        width: 230,
        height: 115,
        child: Stack(alignment: Alignment.center, children: [
          Positioned(
              right: 5,
              bottom: -20,
              child: Container(
                  width: 220,
                  height: 110,
                  decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(90)))),
          Transform.rotate(
              angle: -.15,
              child: Container(
                  width: 103,
                  height: 73,
                  decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        Color.lerp(Theme.of(context).colorScheme.primary,
                            Colors.white, .45)!,
                        Theme.of(context).colorScheme.primary
                      ]),
                      borderRadius: BorderRadius.circular(13),
                      boxShadow: [
                        BoxShadow(
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: .22),
                            blurRadius: 15,
                            offset: Offset(5, 9))
                      ]),
                  child: const Icon(Icons.auto_stories_rounded,
                      color: Colors.white, size: 60))),
          Positioned(
              right: 15,
              top: 20,
              child: Icon(Icons.eco_rounded,
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: .6),
                  size: 38)),
          Positioned(
              right: 70,
              bottom: 4,
              child: Icon(Icons.bookmark_rounded,
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: .8),
                  size: 37)),
        ]),
      ));
}

/// Preview through the same scheduler used by the actual review transaction.
class SrsRatingButton extends StatelessWidget {
  const SrsRatingButton({super.key, required this.rating, required this.state,
    required this.isNew, required this.scheduler, this.onPressed});
  final String rating;
  final SrsState state;
  final bool isNew;
  final SrsScheduler scheduler;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) {
    final result = scheduler.review(SrsState.fromJson(state.toJson()), rating, isNew: isNew);
    final minutes = (result.state.intervalDays * 1440).round();
    final interval = minutes < 60 ? '$minutes分钟' : minutes < 1440
        ? '${(minutes / 60).round()}小时' : '${(minutes / 1440).round()}天';
    final colors = {'again': Colors.red, 'hard': Colors.orange,
      'good': Colors.blue, 'easy': Colors.green};
    return Column(mainAxisSize: MainAxisSize.min, children: [
      FilledButton(style: FilledButton.styleFrom(
        minimumSize: const Size(94, 42),
        backgroundColor: colors[rating], foregroundColor: Colors.black),
        onPressed: onPressed, child: Text(ratingLabels[rating] ?? rating,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
      const SizedBox(height: 6),
      Text('约 $interval后', style: TextStyle(fontSize: 12,
        color: Theme.of(context).colorScheme.onSurfaceVariant)),
    ]);
  }
}
