import 'usage_markdown_view.dart';
import '../core/usage_markdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/services.dart';
import '../data/article_events.dart';
import '../data/models.dart';
import 'article_actions.dart';

/// Ranges refer to canonical Markdown, never to visible string matches.
class UsageLinkedText extends StatefulWidget {
  const UsageLinkedText(
      {super.key,
      required this.text,
      required this.scope,
      required this.owner,
      required this.word,
      required this.editLinks,
      required this.beforeOpen,
      this.preprocess,
      this.onOtherLink,
      this.onWordLink});
  final Future<void> Function(String)? onWordLink;
  final String text, scope, owner;
  final Word word;
  final bool editLinks;
  final Future<bool> Function() beforeOpen;
  final String Function(String)? preprocess;
  final void Function(String, String?, String)? onOtherLink;
  @override
  State<UsageLinkedText> createState() => _UsageLinkedTextState();
}

class _UsageLinkedTextState extends State<UsageLinkedText> {
  Future<List<Map<String, Object?>>> _items() async {
    final items =
        await AppServices.articleLinks.ownerUsages(widget.scope, widget.owner);
    final linked = <Map<String, Object?>>[];
    for (final item in items) {
      final sources =
          await AppServices.articleLinks.sources(item['id'] as String);
      final targets =
          await AppServices.usageWordLinks.targets(item['id'] as String);
      if ((sources.isNotEmpty || targets.isNotEmpty) &&
          item['status'] == 'active')
        linked.add({...item, 'sources': sources, 'targets': targets});
    }
    return linked;
  }

  Future<void> _tap(Map<String, Object?> item) async {
    final targets = (item['targets'] as List<Map<String, Object?>>?) ?? [];
    final hasSources = ((item['sources'] as List?) ?? []).isNotEmpty;
    if (targets.isNotEmpty &&
        (!HardwareKeyboard.instance.isControlPressed || !hasSources)) {
      String? id = targets.singleOrNull?['word_id'] as String?;
      if (targets.length > 1 && mounted)
        id = await showDialog<String>(
            context: context,
            builder: (c) => SimpleDialog(title: const Text('选择词条'), children: [
                  for (final t in targets)
                    SimpleDialogOption(
                        onPressed: () =>
                            Navigator.pop(c, t['word_id'] as String),
                        child: Text(t['headword'] as String))
                ]));
      if (id != null && await widget.beforeOpen() && mounted)
        await widget.onWordLink?.call(id);
      return;
    }
    if (!HardwareKeyboard.instance.isControlPressed) return;
    if (!await widget.beforeOpen() || !mounted) return;
    if (widget.editLinks) {
      await UsageSourcesPanel(
              scope: widget.scope,
              owner: widget.owner,
              word: widget.word,
              onRepair: (_) async {})
          .manage(context, item);
    } else {
      final sources = (item['sources'] as List<Map<String, Object?>>);
      Map<String, Object?>? source;
      if (sources.length == 1) {
        source = sources.single;
      } else {
        source = await showDialog<Map<String, Object?>>(
            context: context,
            builder: (c) =>
                SimpleDialog(title: const Text('选择来源文章'), children: [
                  for (final s in sources)
                    SimpleDialogOption(
                        onPressed: () => Navigator.pop(c, s),
                        child: Text(s['title'] as String))
                ]));
      }
      if (source != null && mounted) await openSourceArticle(context, source);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
      valueListenable: articleDataChanges,
      builder: (c, _, __) => FutureBuilder(
          future: _items(),
          builder: (c, s) {
            final items = s.data ?? <Map<String, Object?>>[];
            return UsageMarkdown(
                data: widget.preprocess
                        ?.call(usageLinkedMarkdown(widget.text, items)) ??
                    usageLinkedMarkdown(widget.text, items),
                selectable: true,
                onTapLink: (label, href, title) {
                  if (href == null) return;
                  if (!href.startsWith('wordwide-usage:')) {
                    if (HardwareKeyboard.instance.isControlPressed)
                      widget.onOtherLink?.call(label, href, title);
                    return;
                  }
                  final id = Uri.decodeComponent(
                      href.substring('wordwide-usage:'.length));
                  final item = items.where((m) => m['id'] == id).firstOrNull;
                  if (item != null) _tap(item);
                });
          }));
}
