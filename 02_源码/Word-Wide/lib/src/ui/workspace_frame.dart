import '../core/performance_probe.dart';
import 'navigation_editor.dart';
import 'panel_toggle_icon.dart';
import 'article_focus.dart';

import 'vocabulary_search_dialog.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/services.dart';
import '../data/models.dart';
import 'word_detail_screen.dart';

Future<void> openWorkspaceSearch(BuildContext context) async {
  if (ModalRoute.of(context)?.isCurrent == false) return;
  final word = await showDialog<Word>(
    context: context,
    builder: (_) => const VocabularySearchDialog(),
  );
  if (context.mounted && word != null) {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => WordDetailScreen(word: word)),
    );
  }
}

class WorkspaceNavigation extends NavigatorObserver {
  final changed = ValueNotifier(0);
  final _routes = <Route<dynamic>>[];
  final _forward = <MaterialPageRoute<dynamic>>[];
  bool _replaying = false;
  bool? sidebarOverride;

  bool get canGoForward =>
      _forward.isNotEmpty && (_routes.isEmpty || _routes.last is PageRoute);
  Future<void> back() async {
    if (!canGoBack) return;
    await navigator?.maybePop();
  }

  void forward() {
    if (!canGoForward) return;
    final previous = _forward.removeLast();
    _replaying = true;
    try {
      navigator?.push(
        MaterialPageRoute<dynamic>(
          builder: previous.builder,
          settings: previous.settings,
          fullscreenDialog: previous.fullscreenDialog,
        ),
      );
    } finally {
      _replaying = false;
    }
  }

  String get section =>
      _routes.reversed
          .map((route) => route.settings.name)
          .whereType<String>()
          .firstOrNull ??
      '/';
  bool get usesReaderTheme =>
      _routes.whereType<PageRoute>().lastOrNull?.settings.name == '/articles';
  bool get usesCatalogSidebar =>
      _routes.whereType<PageRoute>().lastOrNull?.settings.name == '/wordbooks';
  bool get canGoBack =>
      _routes.isNotEmpty &&
      _routes.last is PageRoute &&
      _routes.whereType<PageRoute>().length > 1;

  void _notify() {
    WidgetsBinding.instance.addPostFrameCallback((_) => changed.value++);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute && !_replaying) _forward.clear();
    _routes.add(route);
    if (route is PageRoute)
      sidebarOverride = route.settings.name == '/wordbooks'
          ? false
          : route.settings.name == '/articles'
              ? false
              : null;
    PerformanceProbe.route(navigator);
    _notify();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is MaterialPageRoute<dynamic>) _forward.add(route);
    _routes.remove(route);
    PerformanceProbe.route(navigator);
    _notify();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    PerformanceProbe.route(navigator);
    _notify();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (index >= 0 && newRoute != null) _routes[index] = newRoute;
    _notify();
  }
}

/// Lets a page-specific sidebar retain the shared back/forward history.
class WorkspaceHistoryScope extends InheritedWidget {
  const WorkspaceHistoryScope({
    super.key,
    required this.navigation,
    required super.child,
  });
  final WorkspaceNavigation navigation;
  static WorkspaceNavigation? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<WorkspaceHistoryScope>()
      ?.navigation;
  @override
  bool updateShouldNotify(WorkspaceHistoryScope oldWidget) =>
      navigation != oldWidget.navigation;
}

class WorkspaceFrame extends StatelessWidget {
  const WorkspaceFrame({
    super.key,
    required this.navigation,
    required this.navigatorKey,
    required this.child,
  });
  final WorkspaceNavigation navigation;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  static const breakpoint = 920.0;
  List<(String, String, IconData)> _ordered(bool primary) =>
      AppServices.navigationOrder.sorted(
        primary
            ? workspaceSections.take(8).toList()
            : workspaceSections.skip(8).toList(),
        (s) => s.$1,
      );
  bool get _collapsed =>
      navigation.sidebarOverride ?? AppServices.interfacePrefs.sidebarCollapsed;
  void _toggleSidebar() {
    if (navigation.sidebarOverride != null) {
      navigation.sidebarOverride = !_collapsed;
      navigation.changed.value++;
    } else {
      AppServices.interfacePrefs.set('sidebar_collapsed', !_collapsed);
    }
  }

  void _go(String path) {
    final nav = navigatorKey.currentState;
    if (nav != null &&
        (path != navigation.section ||
            navigation._routes.lastOrNull?.settings.name == null))
      nav.pushNamed(path);
  }

  Future<void> _search() async {
    final c = navigatorKey.currentState?.overlay?.context;
    if (c == null || navigation._routes.lastOrNull is PopupRoute) return;
    await openWorkspaceSearch(c);
  }

  @override
  Widget build(BuildContext context) => WorkspaceHistoryScope(
        navigation: navigation,
        child: ValueListenableBuilder<bool>(
          valueListenable: articleFocus,
          builder: (context, focused, _) => focused
              ? child
              : AnimatedBuilder(
                  animation: Listenable.merge([
                    navigation.changed,
                    AppServices.navigationOrder,
                    AppServices.interfacePrefs,
                  ]),
                  builder: (context, _) => _frame(context),
                ),
        ),
      );
  Widget _frame(BuildContext context) {
    if (navigation.usesReaderTheme) {
      return Theme(
        data: AppServices.interfacePrefs.readingTheme(Theme.of(context)),
        child: Builder(builder: _frameContent),
      );
    }
    return _frameContent(context);
  }

  Widget _frameContent(BuildContext context) {
    final prefs = AppServices.interfacePrefs;
    return CallbackShortcuts(
      bindings: prefs.bindings({
        'search': _search,
        'back': navigation.back,
        'forward': navigation.forward,
        'sidebar': _toggleSidebar,
        'settings': () => _go('/settings'),
      }),
      child: Focus(
        child: Overlay.wrap(
          child: LayoutBuilder(
            builder: (context, box) {
              if (box.maxWidth < breakpoint) return child;
              final colors = Theme.of(context).colorScheme;
              return ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Material(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...[
                          SizedBox(
                            width: _collapsed ? 58 : 238,
                            child: _sidebar(context),
                          ),
                          const VerticalDivider(width: 1),
                        ],
                        Expanded(child: child),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _sidebar(BuildContext context) {
    final collapsed = _collapsed, colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(collapsed ? 5 : 14, 10, 5, 4),
          child: SizedBox(
              height: 48,
              child: Row(
                children: [
                  if (!collapsed) ...[
                    Image.asset(
                      'assets/branding/word_wide.png',
                      width: 30,
                      height: 30,
                      semanticLabel: 'Word Wide',
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Word Wide',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                  IconButton(
                    tooltip: collapsed ? '展开导航' : '收起导航',
                    onPressed: _toggleSidebar,
                    icon: const PanelToggleIcon(),
                  ),
                ],
              )),
        ),
        _navigationControls(context, collapsed),
        const Divider(key: ValueKey('workspace-header-divider'), height: 12),
        Expanded(
          child: ListView(
            padding: EdgeInsets.symmetric(
              horizontal: collapsed ? 5 : 12,
              vertical: 8,
            ),
            children: [
              if (!collapsed)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '学习空间',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '自定义导航顺序',
                      icon: const Icon(Icons.tune_rounded, size: 16),
                      onPressed: () => editNavigationOrder(
                        navigatorKey.currentState!.overlay!.context,
                      ),
                    ),
                  ],
                ),
              for (final item in _ordered(true))
                _link(context, item, collapsed),
              const SizedBox(height: 14),
              if (collapsed)
                const Divider()
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 0, 8),
                  child: Text(
                    '数据管理',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              for (final item in _ordered(false))
                _link(context, item, collapsed),
            ],
          ),
        ),
      ],
    );
  }

  Widget _navigationControls(BuildContext context, bool collapsed) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: collapsed ? 2 : 10,
        vertical: 4,
      ),
      child: collapsed
          ? Column(
              children: [
                IconButton(
                  tooltip: '搜索词条、释义或例句',
                  onPressed: _search,
                  icon: const Icon(Icons.search),
                ),
                Row(
                  children: [
                    Expanded(child: _historyButton(false)),
                    Expanded(child: _historyButton(true)),
                  ],
                ),
              ],
            )
          : SizedBox(
              height: 48,
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _search,
                      icon: const Icon(Icons.search, size: 16),
                      label: const Text('搜索词条'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                    ),
                  ),
                  _historyButton(false),
                  _historyButton(true),
                ],
              )),
    );
  }

  Widget _historyButton(bool forward) => IconButton(
        tooltip: forward ? '前进（Alt+→）' : '后退（Alt+←）',
        onPressed: forward
            ? (navigation.canGoForward ? navigation.forward : null)
            : (navigation.canGoBack ? navigation.back : null),
        style: IconButton.styleFrom(
          minimumSize: const Size(28, 32),
          padding: EdgeInsets.zero,
        ),
        icon: Icon(
          forward ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
          size: 23,
        ),
      );
  Widget _link(
    BuildContext context,
    (String, String, IconData) item,
    bool collapsed,
  ) {
    final colors = Theme.of(context).colorScheme,
        active = navigation.section == item.$1;
    if (collapsed)
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: IconButton(
          tooltip: item.$2,
          onPressed: () => _go(item.$1),
          style: IconButton.styleFrom(
            backgroundColor: active
                ? colors.primary.withValues(alpha: .1)
                : Colors.transparent,
            foregroundColor: active ? colors.primary : colors.onSurfaceVariant,
          ),
          icon: Icon(item.$3, size: 20),
        ),
      );
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: ListTile(
        dense: true,
        minLeadingWidth: 20,
        horizontalTitleGap: 10,
        selected: active,
        selectedColor: colors.primary,
        selectedTileColor: colors.primary.withValues(alpha: .08),
        leading: Icon(item.$3, size: 18),
        title: Text(
          item.$2,
          style: TextStyle(
            fontWeight: active ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
        onTap: () => _go(item.$1),
      ),
    );
  }
}

