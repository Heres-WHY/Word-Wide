import 'control_theme.dart';
import 'ai_credentials.dart';
import 'package:flutter/material.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

String? systemFontFamily(String? family) =>
    family == 'MicrosoftYaHei' ? 'Microsoft YaHei' : family;

class KeyChord {
  const KeyChord(
    this.key, {
    this.control = false,
    this.alt = false,
    this.shift = false,
    this.meta = false,
  });
  final LogicalKeyboardKey key;
  final bool control, alt, shift, meta;
  SingleActivator get activator => SingleActivator(
        key,
        control: control,
        alt: alt,
        shift: shift,
        meta: meta,
      );
  Map<String, Object> toJson() => {
        'key': key.keyId,
        'control': control,
        'alt': alt,
        'shift': shift,
        'meta': meta,
      };
  factory KeyChord.fromJson(Map r) => KeyChord(
        LogicalKeyboardKey(r['key'] as int),
        control: r['control'] == true,
        alt: r['alt'] == true,
        shift: r['shift'] == true,
        meta: r['meta'] == true,
      );
  String get label => [
        if (control) 'Ctrl',
        if (alt) 'Alt',
        if (shift) 'Shift',
        if (meta) 'Win',
        switch (key) {
          LogicalKeyboardKey.arrowLeft => '←',
          LogicalKeyboardKey.arrowRight => '→',
          LogicalKeyboardKey.equal => '=',
          LogicalKeyboardKey.minus => '-',
          LogicalKeyboardKey.comma => ',',
          _ => key.keyLabel.toUpperCase(),
        },
      ].join('+');
  bool matches(KeyEvent event) =>
      event is KeyDownEvent &&
      event.logicalKey == key &&
      HardwareKeyboard.instance.isControlPressed == control &&
      HardwareKeyboard.instance.isAltPressed == alt &&
      HardwareKeyboard.instance.isShiftPressed == shift &&
      HardwareKeyboard.instance.isMetaPressed == meta;
  bool same(KeyChord other) => label == other.label;
}

class ShortcutSpec {
  const ShortcutSpec(this.id, this.label, this.scope, this.defaultChord);
  final String id, label, scope;
  final KeyChord defaultChord;
}

const shortcutSpecs = [
  ShortcutSpec(
    'search',
    '搜索词条',
    '全局',
    KeyChord(LogicalKeyboardKey.keyF, control: true),
  ),
  ShortcutSpec(
    'back',
    '后退',
    '全局',
    KeyChord(LogicalKeyboardKey.arrowLeft, alt: true),
  ),
  ShortcutSpec(
    'forward',
    '前进',
    '全局',
    KeyChord(LogicalKeyboardKey.arrowRight, alt: true),
  ),
  ShortcutSpec(
    'sidebar',
    '折叠／展开导航',
    '全局',
    KeyChord(LogicalKeyboardKey.keyB, control: true, shift: true),
  ),
  ShortcutSpec(
    'settings',
    '打开设置',
    '全局',
    KeyChord(LogicalKeyboardKey.comma, control: true),
  ),
  ShortcutSpec(
    'article_new',
    '新建文章',
    '文章',
    KeyChord(LogicalKeyboardKey.keyN, control: true),
  ),
  ShortcutSpec(
    'article_save',
    '保存文章',
    '文章',
    KeyChord(LogicalKeyboardKey.keyS, control: true),
  ),
  ShortcutSpec(
    'article_preview',
    '编辑／全文预览',
    '文章',
    KeyChord(LogicalKeyboardKey.keyE, control: true),
  ),
  ShortcutSpec('article_focus', '专注模式', '文章', KeyChord(LogicalKeyboardKey.f11)),
  ShortcutSpec(
    'article_list',
    '折叠／展开文章列表',
    '文章',
    KeyChord(LogicalKeyboardKey.keyL, control: true, shift: true),
  ),
  ShortcutSpec(
    'article_vocabulary',
    '折叠／展开词汇面板',
    '文章',
    KeyChord(LogicalKeyboardKey.keyV, control: true, shift: true),
  ),
  ShortcutSpec(
    'article_controls',
    '收起／展开文章操作',
    '文章',
    KeyChord(LogicalKeyboardKey.keyT, control: true, shift: true),
  ),
  ShortcutSpec(
    'add_word',
    '添加选中单词',
    '文章',
    KeyChord(LogicalKeyboardKey.keyD, control: true),
  ),
  ShortcutSpec(
    'link_word',
    '选区关联已有词条',
    '文章',
    KeyChord(LogicalKeyboardKey.keyL, control: true),
  ),
  ShortcutSpec(
    'word_usage',
    '此处单词用法／关联单词用法库选区',
    '文章／用法库',
    KeyChord(LogicalKeyboardKey.keyU, control: true, shift: true),
  ),
  ShortcutSpec(
    'family_usage',
    '此处词族用法／关联词族用法库选区',
    '文章／用法库',
    KeyChord(LogicalKeyboardKey.keyU, control: true, alt: true),
  ),
  ShortcutSpec(
    'bold',
    '加粗选区',
    '文章',
    KeyChord(LogicalKeyboardKey.keyB, control: true),
  ),
  ShortcutSpec(
    'italic',
    '斜体选区',
    '文章',
    KeyChord(LogicalKeyboardKey.keyI, control: true),
  ),
  ShortcutSpec(
    'underline',
    '下划线选区',
    '文章',
    KeyChord(LogicalKeyboardKey.keyU, control: true),
  ),
  ShortcutSpec(
    'highlight',
    '高亮选区',
    '文章',
    KeyChord(LogicalKeyboardKey.keyH, control: true, shift: true),
  ),
  ShortcutSpec(
    'font_larger',
    '增大字号',
    '文章',
    KeyChord(LogicalKeyboardKey.equal, control: true, shift: true),
  ),
  ShortcutSpec(
    'font_smaller',
    '减小字号',
    '文章',
    KeyChord(LogicalKeyboardKey.minus, control: true),
  ),
];
const readingFonts = [
  'Georgia',
  'Times New Roman',
  'Cambria',
  'Segoe UI',
  'Arial',
  'Verdana',
  'Microsoft YaHei',
  'SimHei',
  'SimSun',
  'KaiTi',
  'FangSong',
  'DengXian',
];
const fontLabels = {
  'Georgia': 'Georgia · 衬线',
  'Times New Roman': 'Times New Roman · 衬线',
  'Cambria': 'Cambria · 衬线',
  'Segoe UI': 'Segoe UI · 无衬线',
  'Arial': 'Arial · 无衬线',
  'Verdana': 'Verdana · 无衬线',
  'Microsoft YaHei': '微软雅黑（系统）',
  'SimHei': '黑体',
  'SimSun': '宋体',
  'KaiTi': '楷体',
  'FangSong': '仿宋',
  'DengXian': '等线',
};
bool validFontFamily(String? value) =>
    value != null &&
    value.trim().isNotEmpty &&
    value.length <= 100 &&
    !RegExp(r'[\x00-\x1f/\\]').hasMatch(value);
List<String> fontChoices(String current) =>
    {...readingFonts, if (validFontFamily(current)) current}.toList();

const readingPapers = [
  (
    id: 'cream',
    label: '暖纸',
    light: Color(0xFFFAF3E5),
    dark: Color(0xFF2A2621),
    accent: Color(0xFF946A42),
  ),
  (
    id: 'white',
    label: '素白',
    light: Color(0xFFFCFCF9),
    dark: Color(0xFF242729),
    accent: Color(0xFF607581),
  ),
  (
    id: 'sage',
    label: '主题柔色',
    light: Color(0xFFEDF3E9),
    dark: Color(0xFF222B26),
    accent: Color(0xFF547860),
  ),
  (
    id: 'rose',
    label: '邻近柔色',
    light: Color(0xFFFAEEE8),
    dark: Color(0xFF2D2527),
    accent: Color(0xFF996C67),
  ),
];

class InterfacePreferences extends ChangeNotifier {
  InterfacePreferences([this.db, this.keyStore]);
  final AiKeyStore? keyStore;
  String? aiKeyError;
  String _keyAddress() => text('ai_api_base_url','').trim().replaceFirst(RegExp(r'/+$'),'');
  Future<void> loadAiKey() async {
    try {
      final stored=await keyStore?.read() ?? '';
      if(stored.isEmpty) {aiApiKey='';aiKeyError=null;return;}
      final data=jsonDecode(stored);
      if(data is! Map || data['address']!=_keyAddress() || data['key'] is! String) {
        aiApiKey='';aiKeyError='服务地址已变化，请重新保存密钥。';return;
      }
      aiApiKey=data['key'];aiKeyError=null;
    } catch (_) {aiApiKey='';aiKeyError='本机密钥无法解密，请重新导入。';}
  }
  Future<void> saveAiKey(String value) async {
    await keyStore?.write(jsonEncode({'key':value,'address':_keyAddress()}));
    aiApiKey=value;aiKeyError=null;
  }
  Future<void> clearAiKey() async {
    await keyStore?.clear();aiApiKey='';aiKeyError=null;
  }
  final Database? db;
  // Plaintext stays in memory; keyStore persists only a Windows-encrypted blob.
  String aiApiKey = '';
  Map<String, dynamic> _values = {};
  Future<void> _write = Future.value();
  Future<void> load() async {
    final rows = await db?.query(
      'user_settings',
      where: 'key=?',
      whereArgs: ['interface_preferences'],
    );
    try {
      _values = rows == null || rows.isEmpty
          ? {}
          : Map<String, dynamic>.from(
              jsonDecode(rows.first['value'] as String) as Map,
            );
    } catch (_) {
      _values = {};
    }
    await loadAiKey();
    notifyListeners();
  }

  bool flag(String key, {bool fallback = false}) =>
      _values[key] is bool ? _values[key] as bool : fallback;
  double number(String key, double fallback, double min, double max) {
    final v = _values[key];
    return v is num && v.isFinite ? v.toDouble().clamp(min, max) : fallback;
  }

  String text(String key, String fallback) =>
      _values[key] is String ? _values[key] as String : fallback;
  bool readerIsDark(ThemeData base) => switch (text('reader_mode', 'system')) {
        'dark' => true,
        'light' => false,
        _ => base.brightness == Brightness.dark,
      };
  ThemeData? _cachedReaderTheme, _cachedWorkspaceTheme;
  String? _cachedReaderAppearance;
  List<({String id, String label, Color light, Color dark, Color accent})>
      get paperStyles {
    final seed = Color(themeSeed);
    final secondary = HSVColor.fromColor(seed);
    final complement = secondary.withHue((secondary.hue + 35) % 360).toColor();
    return [
      for (final p in readingPapers)
        p.id == 'sage' || p.id == 'rose'
            ? (
                id: p.id,
                label: p.label,
                light: Color.lerp(const Color(0xFFFCFAF5),
                    p.id == 'sage' ? seed : complement, .09)!,
                dark: Color.lerp(const Color(0xFF202326),
                    p.id == 'sage' ? seed : complement, .12)!,
                accent: p.id == 'sage' ? seed : complement
              )
            : p
    ];
  }

  ThemeData readingTheme(ThemeData base) {
    final paperId = text('reader_paper', 'cream');
    final paper = paperId == 'day' || paperId == 'night'
        ? (
            id: paperId,
            label: paperId == 'day' ? '日间' : '夜间',
            light: Colors.white,
            dark: const Color(0xFF202426),
            accent: const Color(0xFF647477)
          )
        : paperStyles.where((p) => p.id == paperId).firstOrNull ??
            readingPapers.first;
    final dark = readerIsDark(base);
    final background = dark ? paper.dark : paper.light;
    final brightness = dark ? Brightness.dark : Brightness.light;
    final appearance = '$paperId/$dark/${globalFont}/${themeSeed}';
    if (identical(base, _cachedReaderTheme) &&
        appearance == _cachedReaderAppearance) return base;
    if (_cachedReaderTheme != null &&
        identical(base, _cachedWorkspaceTheme) &&
        appearance == _cachedReaderAppearance) return _cachedReaderTheme!;
    final colors = ColorScheme.fromSeed(
      seedColor: paper.accent,
      brightness: brightness,
    ).copyWith(
      primary: base.brightness == brightness
          ? base.colorScheme.primary
          : dark
              ? Color.lerp(base.colorScheme.primary, Colors.white, .35)!
              : Color(themeSeed),
      surface: background,
      primaryContainer: Color.lerp(background, Color(themeSeed), .12),
      onPrimaryContainer:
          dark ? const Color(0xFFE7E1D7) : const Color(0xFF38372F),
      secondaryContainer: Color.lerp(background, Color(themeSeed), .09),
      onSecondaryContainer:
          dark ? const Color(0xFFE7E1D7) : const Color(0xFF38372F),
      onSurface: dark ? const Color(0xFFE7E1D7) : const Color(0xFF38372F),
      onSurfaceVariant:
          dark ? const Color(0xFFBDB5A9) : const Color(0xFF797469),
      outlineVariant: dark
          ? const Color(0xFF48443D)
          : Color.lerp(paper.accent, background, .8),
    );
    final result = capsuleControlTheme(base.copyWith(
      brightness: brightness,
      colorScheme: colors,
      scaffoldBackgroundColor: Color.lerp(
        background,
        dark ? Colors.black : paper.accent,
        dark ? .16 : .09,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: colors.onSurface,
        displayColor: colors.onSurface,
      ),
      iconTheme: base.iconTheme.copyWith(color: colors.onSurfaceVariant),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.primary,
        selectionColor:
            Color.alphaBlend(colors.primary.withValues(alpha: .18), background),
        selectionHandleColor: colors.primary,
      ),
      dividerTheme: DividerThemeData(color: colors.outlineVariant),
      canvasColor: background,
      hintColor: colors.onSurfaceVariant,
      cardTheme: base.cardTheme.copyWith(
          color: background,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: colors.outlineVariant))),
      appBarTheme: base.appBarTheme.copyWith(
          backgroundColor: background,
          foregroundColor: colors.onSurface,
          titleTextStyle: TextStyle(
              fontFamily: globalFont,
              color: colors.onSurface,
              fontSize: 20,
              fontWeight: FontWeight.w800)),
      floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(
          backgroundColor: colors.primaryContainer,
          foregroundColor: colors.primary),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        fillColor: background,
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: colors.outlineVariant)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: colors.primary)),
        labelStyle: TextStyle(color: colors.onSurfaceVariant),
        hintStyle: TextStyle(color: colors.onSurfaceVariant),
      ),
      popupMenuTheme: base.popupMenuTheme.copyWith(
        color: background,
        textStyle: TextStyle(
          fontFamily: globalFont,
          color: colors.onSurface,
          fontSize: 14,
        ),
      ),
      menuTheme: MenuThemeData(
        style: (base.menuTheme.style ?? const MenuStyle()).copyWith(
          backgroundColor: WidgetStatePropertyAll(background),
        ),
      ),
      dialogTheme: base.dialogTheme.copyWith(backgroundColor: background),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
        backgroundColor: background,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style:
            (base.segmentedButtonTheme.style ?? const ButtonStyle()).copyWith(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? Color.lerp(background, colors.primary, .09)
                : background,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? colors.onSurface
                : colors.onSurfaceVariant,
          ),
          side: WidgetStatePropertyAll(
            BorderSide(color: colors.outlineVariant),
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: background,
        selectedColor: colors.primaryContainer,
        labelStyle: TextStyle(color: colors.onSurface),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ));
    _cachedWorkspaceTheme = base;
    _cachedReaderAppearance = appearance;
    return _cachedReaderTheme = result;
  }

  List<int> get savedThemeColors {
    final raw = _values['saved_theme_colors'];
    if (raw is! List) return [0xFF287CF2, 0xFF7556D8, 0xFF078F86,
      0xFF39894C, 0xFFCA4A79, 0xFFC97428];
    return raw.whereType<int>().where((v) => v >= 0 && v <= 0xFFFFFFFF)
        .map((v) => v | 0xFF000000).toSet().toList();
  }

  String contentFont(String scope, {bool chinese = false}) => _font(
      '${scope}_${chinese ? 'zh' : 'en'}_family', chinese ? 'Microsoft YaHei' :
        scope == 'example' ? readingFont : 'Georgia');
  TextStyle contentStyle(String scope, TextStyle base, {bool chinese = false}) =>
    base.copyWith(fontFamily: contentFont(scope, chinese: chinese),
      fontFamilyFallback: [contentFont(scope, chinese: true), 'Microsoft YaHei'],
      fontWeight: flag('${scope}_${chinese ? 'zh' : 'en'}_bold') ? FontWeight.w700 : base.fontWeight,
      fontStyle: flag('${scope}_${chinese ? 'zh' : 'en'}_italic') ? FontStyle.italic : base.fontStyle,
      decoration: flag('${scope}_${chinese ? 'zh' : 'en'}_underline') ? TextDecoration.underline : base.decoration);

  int get themeSeed {
    final v = _values['theme_seed'];
    return v is int && v >= 0 && v <= 0xFFFFFFFF ? v | 0xFF000000 : 0xFF287CF2;
  }

  bool get sidebarCollapsed => flag('sidebar_collapsed');
  String _font(String key, String fallback) {
    final stored = text(key, fallback).trim();
    // Preserve preferences saved before the bundled-font alias was removed.
    final value = systemFontFamily(stored)!;
    return validFontFamily(value) ? value : fallback;
  }

  String get globalFont => _font('global_family', 'Microsoft YaHei');
  String get wordFont => _font('word_family', 'Georgia');
  String get readingFont => _font('reading_family', 'Georgia');

  String get articleTitleFont => _font('article_title_family', globalFont);
  TextStyle fontStyle(String scope, TextStyle base) {
    final family = switch (scope) {
      'reading' => readingFont,
      'word' => wordFont,
      'article_title' => articleTitleFont,
      _ => globalFont,
    };
    final bold = flag(
      '${scope}_bold',
      fallback: scope == 'word' || scope == 'article_title',
    );
    return base.copyWith(
      fontFamily: family,
      fontWeight: bold
          ? FontWeight.w700
          : scope == 'global'
              ? base.fontWeight
              : FontWeight.normal,
      fontStyle: flag('${scope}_italic') ? FontStyle.italic : FontStyle.normal,
      decoration: flag('${scope}_underline')
          ? TextDecoration.underline
          : base.decoration,
    );
  }

  Map<String, String> get searchAliases {
    final raw = _values['search_aliases'];
    return raw is Map
        ? {
            for (final e in raw.entries)
              if (e.value is String) e.key.toString(): e.value as String,
          }
        : {};
  }

  Future<void> set(String key, Object value, {bool persist = true}) async {
    _values[key] = value;
    notifyListeners();
    if (persist) await save();
  }

  Future<void> save() {
    if (db == null) return Future.value();
    final snapshot = jsonEncode(_values);
    final result = _write.catchError((_) {}).then((_) async {
      await db!.insert(
          'user_settings',
          {
            'key': 'interface_preferences',
            'value': snapshot,
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
    _write = result;
    return result;
  }

  KeyChord? chord(String id) {
    final custom = _values['shortcuts'];
    if (custom is Map && custom.containsKey(id)) {
      if (custom[id] == null) return null;
      try {
        return KeyChord.fromJson(custom[id] as Map);
      } catch (_) {}
    }
    return shortcutSpecs.where((s) => s.id == id).firstOrNull?.defaultChord;
  }

  bool matches(String id, KeyEvent event) => chord(id)?.matches(event) ?? false;
  String keyLabel(String id) => chord(id)?.label ?? '未设置';
  Map<ShortcutActivator, VoidCallback> bindings(
    Map<String, VoidCallback> actions,
  ) =>
      {
        for (final e in actions.entries)
          if (chord(e.key) != null) chord(e.key)!.activator: e.value,
      };
  String? validate(String id, KeyChord value) {
    final k = value.key;
    if ([
      LogicalKeyboardKey.escape,
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.controlRight,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.altRight,
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.shiftRight,
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.metaRight,
    ].contains(k)) return '请选择操作键与组合键';
    final function = k.keyId >= LogicalKeyboardKey.f1.keyId &&
        k.keyId <= LogicalKeyboardKey.f24.keyId;
    if (!value.control && !value.alt && !value.meta && !function)
      return '普通按键需搭配 Ctrl 或 Alt，避免影响输入';
    for (final s in shortcutSpecs) {
      if (s.id != id && chord(s.id)?.same(value) == true)
        return '已被“${s.label}”使用';
    }
    return null;
  }

  Future<void> assign(String id, KeyChord? value) async {
    if (!shortcutSpecs.any((s) => s.id == id)) throw ArgumentError('未知操作');
    if (value != null) {
      final error = validate(id, value);
      if (error != null) throw ArgumentError(error);
    }
    final shortcuts = Map<String, dynamic>.from(
      _values['shortcuts'] is Map ? _values['shortcuts'] as Map : {},
    );
    shortcuts[id] = value?.toJson();
    await set('shortcuts', shortcuts);
  }

  Future<void> resetShortcuts() => set('shortcuts', <String, dynamic>{});
}
