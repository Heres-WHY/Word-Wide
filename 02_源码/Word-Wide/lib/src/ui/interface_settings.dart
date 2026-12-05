import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/services.dart';
import 'font_settings.dart';
import 'meaning_source.dart';
import 'search_alias_settings.dart';
import '../core/interface_preferences.dart';

class InterfaceSettingsPanel extends StatelessWidget {
  const InterfaceSettingsPanel({super.key, this.textSize, this.appearance});
  final Widget? textSize, appearance;
  Future<void> _record(BuildContext context, String id) async {
    KeyChord? captured;
    String? error;
    await showDialog<void>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, update) => Focus(
                autofocus: true,
                onKeyEvent: (_, event) {
                  if (event is! KeyDownEvent) return KeyEventResult.handled;
                  if (event.logicalKey == LogicalKeyboardKey.escape) {
                    Navigator.pop(c);
                    return KeyEventResult.handled;
                  }
                  final chord = KeyChord(event.logicalKey,
                      control: HardwareKeyboard.instance.isControlPressed,
                      alt: HardwareKeyboard.instance.isAltPressed,
                      shift: HardwareKeyboard.instance.isShiftPressed,
                      meta: HardwareKeyboard.instance.isMetaPressed);
                  update(() {
                    captured = chord;
                    error = AppServices.interfacePrefs.validate(id, chord);
                  });
                  return KeyEventResult.handled;
                },
                child: AlertDialog(
                    title: const Text('设置快捷键'),
                    content: SizedBox(
                        width: 380,
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('请按下组合键，Esc 取消'),
                              const SizedBox(height: 16),
                              Text(captured?.label ?? '等待按键…',
                                  style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.bold)),
                              if (error != null)
                                Text(error!,
                                    style: TextStyle(
                                        color: Theme.of(c).colorScheme.error))
                            ])),
                    actions: [
                      TextButton(
                          onPressed: () async {
                            await AppServices.interfacePrefs.assign(id, null);
                            if (c.mounted) Navigator.pop(c);
                          },
                          child: const Text('清除')),
                      TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: captured == null || error != null
                              ? null
                              : () async {
                                  await AppServices.interfacePrefs
                                      .assign(id, captured);
                                  if (c.mounted) Navigator.pop(c);
                                },
                          child: const Text('保存'))
                    ]))));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: AppServices.interfacePrefs,
      builder: (context, _) => Theme(
          data: Theme.of(context).copyWith(
              cardTheme: Theme.of(context).cardTheme.copyWith(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4)),
              listTileTheme: Theme.of(context).listTileTheme.copyWith(
                  minTileHeight: 76,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 4)),
              expansionTileTheme: Theme.of(context).expansionTileTheme.copyWith(
                  tilePadding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 8))),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const FontSettingsPanel(),
            if (textSize != null) textSize!,
            Card(
                child: ListTile(
                    leading: const Icon(Icons.color_lens_outlined),
                    title: const Text('主题色'),
                    subtitle: const Text('使用色盘自定义交互、链接和段落编号的颜色'),
                    trailing: InkWell(
                        key: const ValueKey('theme-color-picker'),
                        onTap: () async {
                          final color = await pickThemeColor(context,
                              Color(AppServices.interfacePrefs.themeSeed));
                          if (color != null)
                            await AppServices.interfacePrefs
                                .set('theme_seed', color.toARGB32());
                        },
                        child: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                                color:
                                    Color(AppServices.interfacePrefs.themeSeed),
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .outlineVariant)))))),
            Card(
                child: ExpansionTile(
                    key: const ValueKey('appearance-settings'),
                    leading: const Icon(Icons.palette_outlined),
                    title: const Text('外观',
                        style: TextStyle(fontWeight: FontWeight.normal)),
                    childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                    children: [
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final preset in [
                      for (final p in AppServices.interfacePrefs.paperStyles)
                        (id: p.id, label: p.label),
                      (id: 'day', label: '日间'),
                      (id: 'night', label: '夜间'),
                    ])
                      ChoiceChip(
                          key: ValueKey('global-appearance-${preset.id}'),
                          label: Text(preset.label),
                          selected: AppServices.interfacePrefs
                                  .text('reader_paper', 'cream') ==
                              preset.id,
                          onSelected: (_) async {
                            await AppServices.interfacePrefs.set('reader_mode',
                                preset.id == 'night' ? 'dark' : 'light');
                            await AppServices.interfacePrefs
                                .set('reader_paper', preset.id);
                          }),
                  ]),
                  if (appearance != null)
                    appearance is Card
                        ? (appearance as Card).child!
                        : appearance!,
                ])),
            const MeaningPrioritySettings(),
            const SearchAliasSettings(),
            Card(
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: const Text('快捷键'),
                    subtitle: const Text('点击修改并检查冲突；用法选区快捷键同时支持文章与用法库'),
                    leading: const Icon(Icons.keyboard_outlined),
                    children: [
                      Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                              onPressed: () =>
                                  AppServices.interfacePrefs.resetShortcuts(),
                              child: const Text('恢复默认快捷键'))),
                      for (final spec in shortcutSpecs)
                        ListTile(
                            dense: true,
                            title: Text(spec.label),
                            subtitle: Text(spec.scope),
                            trailing: OutlinedButton(
                                onPressed: () => _record(context, spec.id),
                                child: Text(AppServices.interfacePrefs
                                    .keyLabel(spec.id))))
                    ]))
          ])));
}

Future<Color?> pickThemeColor(BuildContext context, Color current) async {
  var hsv = HSVColor.fromColor(current);
  final hex = TextEditingController(
      text: current.toARGB32().toRadixString(16).substring(2).toUpperCase());
  String? error;
  var managing = false;
  final saved = [...AppServices.interfacePrefs.savedThemeColors];
  final result = await showDialog<Color>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, update) {
            void choose(Color color) {
              update(() {
                hsv = HSVColor.fromColor(color);
                hex.text = color
                    .toARGB32()
                    .toRadixString(16)
                    .substring(2)
                    .toUpperCase();
                error = null;
              });
            }

            return AlertDialog(
                title: const Text('自定义主题色'),
                content: SizedBox(
                    width: 340,
                    child: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      Wrap(spacing: 10, runSpacing: 8, children: [
                        for (final value in saved)
                          Tooltip(message: managing ? '删除此主题色' : '使用此主题色',
                            child: InkWell(key: ValueKey('saved-theme-$value'),
                              onTap: () => managing
                                  ? update(() => saved.remove(value))
                                  : choose(Color(value)),
                              child: CircleAvatar(radius: 16,
                                backgroundColor: Color(value),
                                child: managing ? const Icon(Icons.close,
                                  size: 16, color: Colors.white) : null))),
                        IconButton(key: const ValueKey('add-theme-color'),
                          tooltip: '保存当前颜色', icon: const Icon(Icons.add),
                          onPressed: () {
                            final value = hsv.toColor().toARGB32();
                            update(() { if (!saved.contains(value)) saved.add(value); });
                          }),
                        OutlinedButton(onPressed: () => update(() => managing = !managing),
                          child: Text(managing ? '完成管理' : '管理'))
                      ]),
                      const SizedBox(height: 16),
                      LayoutBuilder(builder: (c, b) {
                        final size = math.min(b.maxWidth, 260.0);
                        return GestureDetector(
                            onPanDown: (e) => choose(
                                _wheelColor(e.localPosition, size, hsv.value)),
                            onPanUpdate: (e) => choose(
                                _wheelColor(e.localPosition, size, hsv.value)),
                            child: CustomPaint(
                                size: Size(size, size),
                                painter: _ColorWheel(hsv)));
                      }),
                      Slider(
                          value: hsv.value,
                          min: 0,
                          max: 1,
                          onChanged: (v) => choose(hsv.withValue(v).toColor())),
                      TextField(
                          controller: hex,
                          decoration: InputDecoration(
                              labelText: '十六进制颜色',
                              prefixText: '#',
                              errorText: error),
                          onChanged: (v) {
                            final parsed =
                                int.tryParse(v.replaceAll('#', ''), radix: 16);
                            if (v.replaceAll('#', '').length == 6 &&
                                parsed != null)
                              update(() => hsv = HSVColor.fromColor(
                                  Color(0xFF000000 | parsed)));
                          },
                          onSubmitted: (_) {
                            final parsed = int.tryParse(
                                hex.text.replaceAll('#', ''),
                                radix: 16);
                            if (hex.text.replaceAll('#', '').length == 6 &&
                                parsed != null)
                              Navigator.pop(c, Color(0xFF000000 | parsed));
                            else
                              update(() => error = '请输入六位颜色值');
                          }),
                      const SizedBox(height: 12),
                      Container(
                          height: 42,
                          decoration: BoxDecoration(
                              color: hsv.toColor(),
                              borderRadius: BorderRadius.circular(12)),
                          alignment: Alignment.center,
                          child: Text('主题色预览',
                              style: TextStyle(
                                  color: hsv.value > .65 && hsv.saturation < .4
                                      ? Colors.black
                                      : Colors.white)))
                    ]))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, hsv.toColor()),
                      child: const Text('应用'))
                ]);
          }));
  // Dialog route animations may still reference the controller until next frame.
  WidgetsBinding.instance.addPostFrameCallback((_) => hex.dispose());
  if (result != null) {
    await AppServices.interfacePrefs.set('saved_theme_colors', saved);
  }
  return result;
}

Color _wheelColor(Offset p, double size, double value) {
  final d = p - Offset(size / 2, size / 2);
  return HSVColor.fromAHSV(
          1,
          (math.atan2(d.dy, d.dx) * 180 / math.pi + 360) % 360,
          (d.distance / (size / 2)).clamp(0, 1),
          value)
      .toColor();
}

class _ColorWheel extends CustomPainter {
  _ColorWheel(this.hsv);
  final HSVColor hsv;
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2, c = Offset(r, r), rect = Offset.zero & size;
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = const SweepGradient(colors: [
            Colors.red,
            Colors.yellow,
            Colors.green,
            Colors.cyan,
            Colors.blue,
            Colors.purple,
            Colors.red
          ]).createShader(rect));
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader =
              const RadialGradient(colors: [Colors.white, Colors.transparent])
                  .createShader(rect));
    canvas.drawCircle(
        c, r, Paint()..color = Colors.black.withValues(alpha: 1 - hsv.value));
    final angle = hsv.hue * math.pi / 180,
        p = c + Offset(math.cos(angle), math.sin(angle)) * r * hsv.saturation;
    canvas.drawCircle(
        p,
        6,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    canvas.drawCircle(
        p,
        8,
        Paint()
          ..color = Colors.black38
          ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_ColorWheel old) => old.hsv != hsv;
}
