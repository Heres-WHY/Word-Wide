import 'core/control_theme.dart';
import 'ui/app_select.dart';
import 'ui/interface_settings.dart';
import 'ui/articles_screen.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/workspace_page.dart';
import 'ui/dialog_submit.dart';
import 'core/services.dart';

import 'ui/data_screen.dart';
import 'ui/home_screen.dart';
import 'ui/families_screen.dart';
import 'ui/learning_screen.dart';
import 'ui/recycle_bin_screen.dart';
import 'ui/reading_screen.dart';
import 'ui/stats_screen.dart';
import 'ui/vocabulary_screen.dart';
import 'ui/wordbooks_screen.dart';
import 'ui/workspace_frame.dart';

class VocabApp extends StatefulWidget {
  const VocabApp({super.key});

  @override
  State<VocabApp> createState() => _VocabAppState();
}

class _VocabAppState extends State<VocabApp> {
  final _navigation = WorkspaceNavigation();
  final _navigator = GlobalKey<NavigatorState>();
  ThemeMode _mode = ThemeMode.system;
  double _scale = 1;
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  Timer? _reminderTimer;
  int? _reminderMinute;
  String? _lastReminder;
  bool _checkingReminder = false;

  @override
  void initState() {
    super.initState();
    _loadAppearance();
    _reminderTimer =
        Timer.periodic(const Duration(seconds: 30), (_) => _checkReminder());
  }

  @override
  void dispose() {
    _reminderTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadAppearance() async {
    final rows = await AppServices.db.rawQuery(
      "SELECT key, value FROM user_settings WHERE key IN ('theme_mode', 'text_scale', 'learning_reminder_minute', 'learning_reminder_last')",
    );
    if (!mounted) return;
    final values = {for (final row in rows) row['key']: row['value']};
    setState(() {
      _mode = ThemeMode.values
              .where((mode) => mode.name == values['theme_mode'])
              .firstOrNull ??
          ThemeMode.system;
      final scale = double.tryParse(values['text_scale']?.toString() ?? '');
      _scale = scale != null && scale.isFinite
          ? scale.clamp(1.0, 1.3).toDouble()
          : 1;
      final reminder =
          int.tryParse(values['learning_reminder_minute']?.toString() ?? '');
      _reminderMinute = reminder != null && reminder >= 0 && reminder < 1440
          ? reminder
          : null;
      _lastReminder = values['learning_reminder_last']?.toString();
    });
  }

  Future<void> _saveAppearance(String key, String value) async {
    await AppServices.db.rawInsert(
      'INSERT OR REPLACE INTO user_settings (key, value) VALUES (?, ?)',
      [key, value],
    );
  }

  Future<void> _checkReminder() async {
    final minute = _reminderMinute;
    final now = DateTime.now();
    final today = '${now.year}-${now.month}-${now.day}';
    if (minute == null ||
        _checkingReminder ||
        _lastReminder == today ||
        now.hour * 60 + now.minute < minute) return;
    _checkingReminder = true;
    try {
      final summary = await AppServices.learning.todaySummary();
      if (!mounted ||
          _reminderMinute == null ||
          (summary.total > 0 && summary.done >= summary.total)) return;
      if (summary.total == 0 && await AppServices.learning.totalWords() == 0)
        return;
      if (!mounted) return;
      await _saveAppearance('learning_reminder_last', today);
      _lastReminder = today;
      _messenger.currentState?.showSnackBar(const SnackBar(
        content: Text('到学习时间了，可以打开「今日学习」继续。'),
      ));
    } catch (_) {
      // Local reminders must not interfere with learning.
    } finally {
      _checkingReminder = false;
    }
  }

  Future<void> _configureReminder(BuildContext context) async {
    final current = _reminderMinute;
    final selected = await showTimePicker(
      context: context,
      initialTime: current == null
          ? const TimeOfDay(hour: 20, minute: 0)
          : TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (selected == null || !mounted) return;
    final minute = selected.hour * 60 + selected.minute;
    await _saveAppearance('learning_reminder_minute', '$minute');
    if (mounted) setState(() => _reminderMinute = minute);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: AppServices.interfacePrefs,
      builder: (context, _) => _buildApp(context));
  Widget _buildApp(BuildContext context) {
    return MaterialApp(
      title: 'Word Wide',
      scaffoldMessengerKey: _messenger,
      navigatorKey: _navigator,
      navigatorObservers: [_navigation],
      themeMode: switch (
          AppServices.interfacePrefs.text('reader_mode', 'system')) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => _mode
      },
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(_scale),
        ),
        child: DialogSubmitScope(
            child: WorkspaceFrame(
                navigation: _navigation,
                navigatorKey: _navigator,
                child: child!)),
      ),
      theme: AppServices.interfacePrefs.readingTheme(_workspaceTheme(
          Brightness.light, Color(AppServices.interfacePrefs.themeSeed))),
      darkTheme: AppServices.interfacePrefs.readingTheme(_workspaceTheme(
          Brightness.dark, Color(AppServices.interfacePrefs.themeSeed))),
      home: const HomeScreen(),
      routes: {
        '/articles': (_) => const ArticlesScreen(),
        '/vocabulary': (_) => const VocabularyScreen(),
        '/families': (_) => const FamiliesScreen(),
        '/data': (_) => const DataScreen(),
        '/wordbooks': (_) => const WordbooksScreen(),
        '/learning': (_) => const LearningScreen(),
        '/reading': (_) => const ReadingScreen(),
        '/stats': (_) => const StatsScreen(),
        '/ollama': (_) => const AiManagementScreen(),
        '/recycle': (_) => const RecycleBinScreen(),
        '/settings': (context) => StatefulBuilder(
            builder: (context, refresh) => WorkspacePage(
                  area: WorkspaceArea.settings,
                  subtitle: '调整外观、学习偏好与提醒',
                  title: const Text('设置'),
                  body: ListView(padding: const EdgeInsets.all(16), children: [
                    InterfaceSettingsPanel(
                      textSize: workspaceRow(ListTile(
                        leading: const Icon(Icons.text_fields),
                        title: const Text('文字大小'),
                        trailing: SizedBox(
                            width: 180,
                            child: AppSelect<double>(
                              compact: true,
                              value: const [1.0, 1.15, 1.3].contains(_scale)
                                  ? _scale
                                  : 1.0,
                              label: '界面文字大小',
                              items: const [
                                (value: 1.0, label: '默认'),
                                (value: 1.15, label: '较大'),
                                (value: 1.3, label: '最大')
                              ],
                              onChanged: (scale) async {
                                if (scale == null) return;
                                await _saveAppearance('text_scale', '$scale');
                                if (mounted) setState(() => _scale = scale);
                                if (context.mounted) refresh(() {});
                              },
                            )),
                      )),
                    ),
                    workspaceRow(ListTile(
                      leading: const Icon(Icons.inventory_2_outlined),
                      title: const Text('数据与备份'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pushNamed(context, '/data'),
                    )),
                    workspaceRow(ListTile(
                      leading: const Icon(Icons.track_changes),
                      title: const Text('每日学习目标与词书'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (_) => const LearningSettingsDialog(),
                      ),
                    )),
                    workspaceRow(ListTile(
                      leading: const Icon(Icons.notifications_none),
                      title: const Text('学习提醒（软件打开时）'),
                      subtitle: Text(_reminderMinute == null
                          ? '已关闭'
                          : TimeOfDay(
                                  hour: _reminderMinute! ~/ 60,
                                  minute: _reminderMinute! % 60)
                              .format(context)),
                      onTap: () async {
                        await _configureReminder(context);
                        if (context.mounted) refresh(() {});
                      },
                      trailing: _reminderMinute == null
                          ? const Icon(Icons.chevron_right)
                          : TextButton(
                              onPressed: () async {
                                await _saveAppearance(
                                    'learning_reminder_minute', '');
                                if (mounted)
                                  setState(() => _reminderMinute = null);
                                if (context.mounted) refresh(() {});
                              },
                              child: const Text('关闭'),
                            ),
                    )),
                  ]),
                )),
      },
    );
  }
}

ThemeData _workspaceTheme(Brightness brightness, Color seed) {
  final dark = brightness == Brightness.dark;
  final colors = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
  ).copyWith(
    primary: dark ? Color.lerp(seed, Colors.white, .22)! : seed,
    onPrimary: (dark ? Color.lerp(seed, Colors.white, .22)! : seed)
                .computeLuminance() >
            .42
        ? Colors.black
        : Colors.white,
    primaryContainer:
        Color.lerp(seed, dark ? const Color(0xFF1C2430) : Colors.white, .88),
    surface: dark ? const Color(0xFF1C2430) : Colors.white,
    onSurface: dark ? const Color(0xFFEBF0F8) : const Color(0xFF202733),
    onSurfaceVariant: dark ? const Color(0xFFB5C2D6) : const Color(0xFF626E81),
    outlineVariant: dark ? const Color(0xFF394557) : const Color(0xFFE9EDF3),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return capsuleControlTheme(ThemeData(
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: _InstantTransitions(),
      TargetPlatform.iOS: _InstantTransitions(),
      TargetPlatform.fuchsia: _InstantTransitions(),
      TargetPlatform.windows: _InstantTransitions(),
      TargetPlatform.linux: _InstantTransitions(),
      TargetPlatform.macOS: _InstantTransitions()
    }),
    colorScheme: colors,
    useMaterial3: true,
    expansionTileTheme:
        const ExpansionTileThemeData(shape: Border(), collapsedShape: Border()),
    textTheme: _configuredFonts(ThemeData(brightness: brightness).textTheme),
    textSelectionTheme: TextSelectionThemeData(
        selectionColor: colors.primary.withValues(alpha: .16),
        cursorColor: colors.primary,
        selectionHandleColor: colors.primary),
    fontFamilyFallback: const ['Microsoft YaHei', 'Segoe UI'],
    fontFamily: AppServices.interfacePrefs.globalFont,
    scaffoldBackgroundColor:
        dark ? const Color(0xFF202936) : const Color(0xFFFCFDFE),
    appBarTheme: AppBarThemeData(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      titleTextStyle: TextStyle(
        color: colors.onSurface,
        fontFamily: AppServices.interfacePrefs.globalFont,
        fontSize: 20,
        fontWeight: FontWeight.w800,
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: shape.copyWith(side: BorderSide(color: colors.outlineVariant)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: .12),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.outlineVariant)),
      textStyle: TextStyle(
          fontFamily: AppServices.interfacePrefs.globalFont,
          fontSize: 14,
          color: colors.onSurface),
    ),
    menuTheme: MenuThemeData(
        style: MenuStyle(
      backgroundColor: WidgetStatePropertyAll(colors.surface),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.outlineVariant))),
    )),
    segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? colors.primary
              : colors.surface),
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? colors.onPrimary
              : colors.onSurfaceVariant),
      side: WidgetStatePropertyAll(BorderSide(color: colors.outlineVariant)),
      shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 16, vertical: 12)),
    )),
    chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        selectedColor: colors.primary.withValues(alpha: .10),
        backgroundColor: colors.surface,
        side: BorderSide(color: colors.outlineVariant)),
    canvasColor: colors.surface,
    listTileTheme: ListTileThemeData(shape: shape),
    dividerTheme: DividerThemeData(color: colors.outlineVariant, thickness: 1),
    dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
      textStyle: const TextStyle(fontWeight: FontWeight.w700),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
    )),
  ));
}

TextTheme _configuredFonts(TextTheme base) {
  final p = AppServices.interfacePrefs;
  return TextTheme(
      displayLarge:
          p.fontStyle('global', base.displayLarge ?? const TextStyle()),
      displayMedium:
          p.fontStyle('global', base.displayMedium ?? const TextStyle()),
      displaySmall:
          p.fontStyle('global', base.displaySmall ?? const TextStyle()),
      headlineLarge:
          p.fontStyle('global', base.headlineLarge ?? const TextStyle()),
      headlineMedium:
          p.fontStyle('global', base.headlineMedium ?? const TextStyle()),
      headlineSmall:
          p.fontStyle('global', base.headlineSmall ?? const TextStyle()),
      titleLarge: p.fontStyle('global', base.titleLarge ?? const TextStyle()),
      titleMedium: p.fontStyle('global', base.titleMedium ?? const TextStyle()),
      titleSmall: p.fontStyle('global', base.titleSmall ?? const TextStyle()),
      bodyLarge: p.fontStyle('global', base.bodyLarge ?? const TextStyle()),
      bodyMedium: p.fontStyle('global', base.bodyMedium ?? const TextStyle()),
      bodySmall: p.fontStyle('global', base.bodySmall ?? const TextStyle()),
      labelLarge: p.fontStyle('global', base.labelLarge ?? const TextStyle()),
      labelMedium: p.fontStyle('global', base.labelMedium ?? const TextStyle()),
      labelSmall: p.fontStyle('global', base.labelSmall ?? const TextStyle()));
}

/// Show route content immediately, including named routes, details and history.
class _InstantTransitions extends PageTransitionsBuilder {
  const _InstantTransitions();
  @override
  Duration get transitionDuration => Duration.zero;
  @override
  Duration get reverseTransitionDuration => Duration.zero;
  @override
  Widget buildTransitions<T>(
          PageRoute<T> route,
          BuildContext context,
          Animation<double> animation,
          Animation<double> secondaryAnimation,
          Widget child) =>
      child;
}
