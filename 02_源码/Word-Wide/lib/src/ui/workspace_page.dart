import 'navigation_editor.dart';
import 'panel_toggle_icon.dart';
import 'theme_colors.dart';
import 'package:flutter/material.dart';
import 'study_components.dart';
import 'workspace_components.dart';
export 'workspace_components.dart';

enum WorkspaceArea {
  vocabulary(Icons.auto_stories_outlined, 0xFF287CF2),
  books(Icons.collections_bookmark_outlined, 0xFF6A58DB),
  families(Icons.hub_outlined, 0xFF526DDD),
  study(Icons.play_circle_outline, 0xFF0A8964),
  reading(Icons.article_outlined, 0xFF087F9A),
  stats(Icons.bar_chart_outlined, 0xFF6856C7),
  data(Icons.inventory_2_outlined, 0xFF287CF2),
  recycle(Icons.delete_outline, 0xFFB25C32),
  settings(Icons.settings_outlined, 0xFF287CF2);

  const WorkspaceArea(this.icon, this.color);
  final IconData icon;
  final int color;
}

/// The shared page header and reading width for routes inside the workspace.
class WorkspacePage extends StatelessWidget {
  const WorkspacePage({
    super.key,
    required this.area,
    required this.title,
    required this.subtitle,
    required this.body,
    this.actions = const [],
    this.floatingActionButton,
    this.onResume,
    this.compactHeader = false,
  });

  final WorkspaceArea area;
  final Widget title;
  final String subtitle;
  final Widget body;
  final List<Widget> actions;
  final Widget? floatingActionButton;
  final VoidCallback? onResume;
  final bool compactHeader;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accent = scheme.primary;
    return WorkspaceResume(
        onResume: onResume,
        child: Scaffold(
          drawer: const WorkspaceDrawer(),
          floatingActionButton: floatingActionButton,
          body: SafeArea(
            child: LayoutBuilder(builder: (context, viewport) {
              final compact = viewport.maxWidth < 660;
              final short = viewport.maxHeight < 450;
              final gutter = compact
                  ? 12.0
                  : compactHeader
                      ? 16.0
                      : 24.0;
              final route = ModalRoute.of(context);
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1440),
                  child: NestedScrollView(
                    headerSliverBuilder: (context, innerBoxIsScrolled) => [
                      SliverToBoxAdapter(
                          child: Padding(
                        padding: EdgeInsets.fromLTRB(
                            gutter, short ? 6 : gutter, gutter, short ? 2 : 8),
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [
                              scheme.surface,
                              themeWash(
                                  context,
                                  dark
                                      ? .17
                                      : compactHeader
                                          ? .06
                                          : .10)
                            ]),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Stack(children: [
                            if (!compact && !short && !compactHeader)
                              const Positioned(
                                  right: 8, bottom: 0, child: PageBannerArt()),
                            Material(
                              color: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                                side: BorderSide.none,
                              ),
                              child: Padding(
                                padding: EdgeInsets.all(
                                    short ? 6 : (compact ? 10 : 16)),
                                child:
                                    LayoutBuilder(builder: (context, header) {
                                  final stacked =
                                      !short && (!compactHeader || compact);
                                  final controls = Wrap(
                                    spacing: 4,
                                    runSpacing: 2,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: actions,
                                  );
                                  final heading = Row(
                                    children: [
                                      if (MediaQuery.sizeOf(context).width <
                                          920)
                                        Builder(
                                            builder: (c) => IconButton(
                                                tooltip: '展开导航',
                                                onPressed: () =>
                                                    Scaffold.of(c).openDrawer(),
                                                icon: const PanelToggleIcon())),
                                      if ((route?.impliesAppBarDismissal ??
                                              false) &&
                                          MediaQuery.sizeOf(context).width <
                                              920)
                                        BackButton(
                                            onPressed: () =>
                                                Navigator.maybePop(context)),
                                      ExcludeSemantics(
                                        child: Container(
                                          width:
                                              short || compactHeader ? 36 : 58,
                                          height:
                                              short || compactHeader ? 36 : 58,
                                          decoration: BoxDecoration(
                                            color:
                                                accent.withValues(alpha: .12),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: Icon(area.icon,
                                              color: accent, size: 22),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Semantics(
                                              header: true,
                                              child: DefaultTextStyle(
                                                style: theme
                                                    .textTheme.titleLarge!
                                                    .copyWith(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: compactHeader
                                                      ? 24
                                                      : compact
                                                          ? 23
                                                          : 30,
                                                  color: scheme.onSurface,
                                                ),
                                                maxLines: short ? 1 : 2,
                                                overflow: TextOverflow.ellipsis,
                                                child: title,
                                              ),
                                            ),
                                            if (!short && !compactHeader)
                                              Text(subtitle,
                                                  style: theme
                                                      .textTheme.bodySmall
                                                      ?.copyWith(
                                                          color: scheme
                                                              .onSurfaceVariant)),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                  final bannerHeading = !compact &&
                                          !short &&
                                          !compactHeader
                                      ? Padding(
                                          padding:
                                              const EdgeInsets.only(right: 190),
                                          child: heading)
                                      : heading;
                                  if (actions.isEmpty) return bannerHeading;
                                  if (stacked) {
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        bannerHeading,
                                        const SizedBox(height: 12),
                                        controls
                                      ],
                                    );
                                  }
                                  return Row(children: [
                                    Expanded(child: heading),
                                    const SizedBox(width: 6),
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                          maxWidth: header.maxWidth * .49),
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        reverse: true,
                                        child: controls,
                                      ),
                                    ),
                                  ]);
                                }),
                              ),
                            ),
                          ]),
                        ),
                      )),
                    ],
                    body: body,
                  ),
                ),
              );
            }),
          ),
        ));
  }
}

Widget workspaceRow(ListTile tile) => Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: tile,
    );

/// Keeps exercises centered on tall screens and scrollable on short ones.
class WorkspaceExercise extends StatelessWidget {
  const WorkspaceExercise({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, viewport) => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
                minHeight:
                    (viewport.maxHeight - 32).clamp(0.0, double.infinity)),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: children,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
