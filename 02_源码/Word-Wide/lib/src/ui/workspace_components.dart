import 'package:flutter/material.dart';

/// Responsive rows of content panels; children retain their own scroll-free layout.
class WorkspaceGrid extends StatelessWidget {
  const WorkspaceGrid({super.key, required this.children, this.minWidth = 410});
  final List<Widget> children;
  final double minWidth;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final columns = (box.maxWidth / minWidth).floor().clamp(1, 3);
        final width = (box.maxWidth - 18 * (columns - 1)) / columns;
        return Wrap(spacing: 18, runSpacing: 18, children: [
          for (final child in children) SizedBox(width: width, child: child),
        ]);
      });
}

class WorkspaceEmpty extends StatelessWidget {
  const WorkspaceEmpty(
      {super.key,
      required this.icon,
      required this.title,
      required this.description,
      this.action});
  final IconData icon;
  final String title, description;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
        child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                      padding: const EdgeInsets.all(23),
                      decoration: BoxDecoration(
                          color: t.colorScheme.primary.withValues(alpha: .08),
                          borderRadius: BorderRadius.circular(28)),
                      child:
                          Icon(icon, size: 46, color: t.colorScheme.primary)),
                  const SizedBox(height: 20),
                  Text(title,
                      style: t.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  Text(description,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
                  if (action != null) ...[const SizedBox(height: 20), action!],
                ]))));
  }
}

class WorkspaceMetric extends StatelessWidget {
  const WorkspaceMetric(
      {super.key,
      required this.label,
      required this.value,
      required this.icon,
      required this.color});
  final String label, value;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Card(
      margin: EdgeInsets.zero,
      child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(children: [
            Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(13)),
                child:
                    Icon(icon, color: Theme.of(context).colorScheme.primary)),
            const SizedBox(width: 15),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(value,
                      style: const TextStyle(
                          fontSize: 23, fontWeight: FontWeight.w800)),
                  Text(label,
                      style: TextStyle(
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                ])),
          ])));
}

/// Refreshes read models when returning through page history, preserving scroll state.
class WorkspaceResume extends StatefulWidget {
  const WorkspaceResume({super.key, required this.child, this.onResume});
  final Widget child;
  final VoidCallback? onResume;
  @override
  State<WorkspaceResume> createState() => _WorkspaceResumeState();
}

class _WorkspaceResumeState extends State<WorkspaceResume> {
  bool? _wasCurrent;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    if (_wasCurrent == false && current) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? true))
          widget.onResume?.call();
      });
    }
    _wasCurrent = current;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
