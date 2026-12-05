import 'package:flutter/material.dart';

const controlFont = 'Microsoft YaHei';
const controlTextStyle = TextStyle(
  fontFamily: controlFont, fontFamilyFallback: ['微软雅黑', 'Segoe UI'],
  fontSize: 14, fontWeight: FontWeight.w400, fontStyle: FontStyle.normal,
  decoration: TextDecoration.none, height: 1.3,
);

/// Shared command styling. Surface/background colors and reading fonts are untouched.
ThemeData capsuleControlTheme(ThemeData theme) {
  final c = theme.colorScheme;
  final outline = TextButton.styleFrom(
    foregroundColor: c.onSurface, iconColor: c.primary,
    minimumSize: const Size(36, 36),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    textStyle: controlTextStyle, shape: const StadiumBorder(),
    side: BorderSide(color: c.outlineVariant),
  );
  return theme.copyWith(
    textButtonTheme: TextButtonThemeData(style: outline),
    outlinedButtonTheme: OutlinedButtonThemeData(style: outline),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      shape: const StadiumBorder(), textStyle: controlTextStyle,
      minimumSize: const Size(36, 36),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8))),
    elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(
      shape: const StadiumBorder(), textStyle: controlTextStyle,
      minimumSize: const Size(36, 36))),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(
      foregroundColor: c.primary, shape: const CircleBorder(),
      minimumSize: const Size(36, 36), side: BorderSide.none)),
    chipTheme: theme.chipTheme.copyWith(shape: const StadiumBorder(),
      labelStyle: controlTextStyle.copyWith(color: c.onSurface)),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: (theme.segmentedButtonTheme.style ?? const ButtonStyle()).copyWith(
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        textStyle: const WidgetStatePropertyAll(controlTextStyle))),
    toggleButtonsTheme: theme.toggleButtonsTheme.copyWith(
      borderRadius: BorderRadius.circular(999), textStyle: controlTextStyle),
    menuButtonTheme: MenuButtonThemeData(style:
      (theme.menuButtonTheme.style ?? const ButtonStyle()).copyWith(
        textStyle: const WidgetStatePropertyAll(controlTextStyle))),
    popupMenuTheme: theme.popupMenuTheme.copyWith(
      textStyle: controlTextStyle.copyWith(color: c.onSurface)),
    floatingActionButtonTheme: theme.floatingActionButtonTheme.copyWith(
      shape: const StadiumBorder()),
  );
}

ThemeData wordEditorTheme(ThemeData theme) => capsuleControlTheme(theme).copyWith(
  dialogTheme: theme.dialogTheme.copyWith(titleTextStyle: TextStyle(
      fontFamily: controlFont, fontSize: 24, fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurface)),
  textTheme: theme.textTheme.apply(fontFamily: controlFont).apply(
    decoration: TextDecoration.none),
  inputDecorationTheme: theme.inputDecorationTheme.copyWith(
    labelStyle: controlTextStyle.copyWith(fontSize: 16, color: theme.colorScheme.onSurfaceVariant),
    hintStyle: controlTextStyle.copyWith(fontSize: 16, color: theme.colorScheme.onSurfaceVariant)),
);
