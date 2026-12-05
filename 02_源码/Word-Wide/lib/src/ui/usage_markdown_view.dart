import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;
import '../core/services.dart';

/// Reuses Flutter Markdown's public renderer and native selectable spans. Only
/// the parsed display tree gets font runs; canonical Markdown remains untouched.
class UsageMarkdown extends StatefulWidget {
  const UsageMarkdown({super.key, required this.data, this.selectable = false, this.onTapLink});
  final String data;
  final bool selectable;
  final void Function(String, String?, String)? onTapLink;
  @override
  State<UsageMarkdown> createState() => _UsageMarkdownState();
}
class _UsageMarkdownState extends State<UsageMarkdown> implements MarkdownBuilderDelegate {
  final _recognizers = <GestureRecognizer>[];
  List<Object?>? _signature;
  List<Widget> _children = [];
  @override
  void initState() { super.initState(); AppServices.interfacePrefs.addListener(_changed); }
  void _changed() { if (mounted) setState(() {}); }
  void _clear() { for (final r in _recognizers) { r.dispose(); } _recognizers.clear(); }
  @override
  void dispose() { AppServices.interfacePrefs.removeListener(_changed); _clear(); super.dispose(); }
  @override
  GestureRecognizer createLink(String text, String? href, String title) {
    final r = TapGestureRecognizer()..onTap = () => widget.onTapLink?.call(text, href, title);
    _recognizers.add(r); return r;
  }
  @override
  TextSpan formatText(MarkdownStyleSheet sheet, String code) => TextSpan(style: sheet.code,
      text: code.replaceFirst(RegExp(r'\n$'), ''));
  List<md.Node> _fonts(List<md.Node> nodes) => [for (final n in nodes) ..._fontNode(n)];
  List<md.Node> _fontNode(md.Node node) {
    if (node is md.Text) {
      return [for (final m in RegExp(r'[\u2E80-\u9FFF\uF900-\uFAFF\u3000-\u303F\uFF00-\uFFEF]+|[^\u2E80-\u9FFF\uF900-\uFAFF\u3000-\u303F\uFF00-\uFFEF]+').allMatches(node.text))
        if (RegExp(r'[\u2E80-\u9FFF\uF900-\uFAFF\u3000-\u303F\uFF00-\uFFEF]').hasMatch(m.group(0)!))
          md.Element.text('wordwide-cjk', m.group(0)!) else md.Text(m.group(0)!)];
    }
    if (node is md.Element && node.children != null && node.tag != 'code' && node.tag != 'pre') {
      final replacement = md.Element(node.tag, _fonts(node.children!));
      replacement.attributes.addAll(node.attributes);
      return [replacement];
    }
    return [node];
  }
  @override
  Widget build(BuildContext context) {
    final prefs = AppServices.interfacePrefs;
    final signature = <Object?>[widget.data, widget.selectable, Theme.of(context),
      prefs.contentFont('usage'), prefs.contentFont('usage', chinese: true)];
    if (!listEquals(_signature, signature)) {
      _clear(); _signature = signature;
      final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: prefs.contentStyle('usage', const TextStyle(fontSize: 18, height: 1.8)));
      sheet.styles.updateAll((tag, style) => tag == 'code' ? style : style?.copyWith(
        fontFamily: prefs.contentFont('usage'), fontFamilyFallback: [prefs.contentFont('usage', chinese: true)]));
      sheet.styles['wordwide-cjk'] = TextStyle(fontFamily: prefs.contentFont('usage', chinese: true));
      final ast = md.Document(extensionSet: md.ExtensionSet.gitHubFlavored)
        .parseLines(const LineSplitter().convert(widget.data));
      _children = MarkdownBuilder(delegate: this, selectable: widget.selectable, styleSheet: sheet,
        imageDirectory: null, sizedImageBuilder: null, checkboxBuilder: null, bulletBuilder: null,
        builders: const {}, paddingBuilders: const {}, listItemCrossAxisAlignment: MarkdownListItemCrossAxisAlignment.baseline,
        fitContent: true).build(_fonts(ast));
    }
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: _children);
  }
}
