import 'dart:ui' as ui show BoxHeightStyle, BoxWidthStyle;
import '../core/services.dart';
import '../core/ids.dart';
import 'selection_menu.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'article_typography.dart';

class ArticleReadingText extends StatefulWidget {
  const ArticleReadingText({
    super.key,
    required this.body,
    required this.font,
    required this.anchors,
    required this.onWord,
    required this.onAction,
    required this.onSelection,
    this.highlight,
    this.selection,
    this.articleId,
    this.trailingComment,
    this.sourceStart = 0,
    this.formats = const [],
    this.family = 'Georgia',
    this.fallbackFamily = 'Microsoft YaHei',
    this.lineHeight = 1.8,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.highlightAll = false,
    this.numberParagraphs = true,
    this.plain = false,
  });
  static int displayOffsetFor(BuildContext context, int offset) =>
      context
          .findAncestorStateOfType<_ArticleReadingTextState>()
          ?._display
          .displayOffset(offset) ??
      offset;
  final ValueNotifier<TextSelection>? selection;
  final Widget? trailingComment;
  final String? articleId;
  final int sourceStart;
  final String body, family, fallbackFamily;
  final double font, lineHeight;
  final List<Map<String, Object?>> anchors, formats;
  final void Function(String, String) onWord;
  final void Function(String, TextSelection) onAction;
  final ValueChanged<TextSelection> onSelection;
  final TextSelection? highlight;
  final bool bold, italic, underline, highlightAll, numberParagraphs, plain;
  @override
  State<ArticleReadingText> createState() => _ArticleReadingTextState();
}

class _ArticleReadingTextState extends State<ArticleReadingText> {
  List<Map<String, Object?>> _comments = [];
  final _expanded = <int>{};
  final _forcedBreaks = <int>{};
  String _layoutSignature = "";
  ArticleDisplay _display = ArticleDisplay('');
  final _textKey = GlobalKey();
  final _readerFocus = FocusNode();
  bool _selectionRestorePending = false;
  List<RegExpMatch> get _paragraphMatches => RegExp(r'[^\r\n]+')
      .allMatches(widget.body)
      .where((m) => m.group(0)!.trim().isNotEmpty)
      .toList();

  void _restoreSelection() {
    if (_selectionRestorePending) return;
    _selectionRestorePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _selectionRestorePending = false;
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      final sourceSelection = widget.selection?.value ?? _viewSelection;
      final selected = sourceSelection.isValid
          ? TextSelection(
              baseOffset: _display.displayOffset(sourceSelection.baseOffset),
              extentOffset:
                  _display.displayOffset(sourceSelection.extentOffset))
          : sourceSelection;
      if (!selected.isValid ||
          selected.isCollapsed ||
          selected.end > _display.text.length) return;
      EditableTextState? editor;
      void visit(Element element) {
        if (element is StatefulElement && element.state is EditableTextState)
          editor = element.state as EditableTextState;
        else
          element.visitChildren(visit);
      }

      _textKey.currentContext?.visitChildElements(visit);
      if (editor == null) return;
      if (editor!.widget.controller.selection != selected)
        editor!.widget.controller.selection = selected;
      if (widget.selection != null && !_readerFocus.hasFocus)
        _readerFocus.requestFocus();
    });
  }

  Future<void> _paragraphMenu(int index, Offset position) async {
    final paragraph = _paragraphMatches[index];
    final overlay = Navigator.of(
      context,
      rootNavigator: true,
    ).overlay!.context.findRenderObject() as RenderBox;
    final point = overlay.globalToLocal(position);
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(point.dx, point.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: const [
        PopupMenuItem(
          value: 'add',
          child: Text('添加批注', style: TextStyle(fontFamily: 'Microsoft YaHei')),
        ),
      ],
    );
    if (action == 'add' && mounted)
      await _addComment(paragraph.start, paragraph.end);
  }

  Widget? _commentBadge(int index) {
    final paragraph = _paragraphMatches[index];
    final count = _comments
        .where(
          (r) =>
              r['status'] == 'active' &&
              r['start_pos'] == paragraph.start &&
              r['end_pos'] == paragraph.end &&
              r['text'] == paragraph.group(0),
        )
        .length;
    if (count == 0) return null;
    return Tooltip(
      message: '第${index + 1}段批注',
      child: InkWell(
        key: ValueKey('paragraph-comments-$index'),
        onTap: () => _showComments(paragraph.start),
        child: SizedBox(
            width: 56,
            height: 32,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 14,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 2),
                Text('$count', style: const TextStyle(fontSize: 12)),
              ],
            )),
      ),
    );
  }

  Future<void> _showComments(int start) async {
    setState(() {
      _expanded
        ..clear()
        ..add(start);
      _refreshCommentDialog = () {};
    });
    await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) {
              _refreshCommentDialog = () {
                if (ctx.mounted) refresh(() {});
              };
              return AlertDialog(
                  title: const Text('段落批注'),
                  content: SizedBox(
                      width: 620,
                      child: SingleChildScrollView(child: _commentPanels(ctx))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('关闭'))
                  ]);
            }));
    _refreshCommentDialog = null;
    if (mounted) setState(() => _expanded.clear());
  }

  VoidCallback? _refreshCommentDialog;

  Future<void> _loadComments() async {
    if (widget.articleId == null) return;
    final rows = await AppServices.db.query(
      'article_comment',
      where: 'article_id=?',
      whereArgs: [widget.articleId],
      orderBy: 'created_at,id',
    );
    if (mounted) {
      setState(() => _comments = rows);
      _refreshCommentDialog?.call();
    }
  }

  Future<void> _addComment(
    int start,
    int end, {
    Map<String, Object?>? existing,
  }) async {
    final c = TextEditingController(
      text: existing?['content'] as String? ?? '',
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? '添加段落批注' : '编辑批注'),
        content: SizedBox(
          width: 640,
          height: (MediaQuery.sizeOf(ctx).height * .45).clamp(160.0, 360.0),
          child: TextField(
            controller: c,
            autofocus: true,
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            style: const TextStyle(fontFamily: 'Microsoft YaHei'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (c.text.trim().isNotEmpty) Navigator.pop(ctx, c.text.trim());
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (result == null) return;
    if (existing == null) {
      await AppServices.db.insert('article_comment', {
        'id': newId(),
        'article_id': widget.articleId,
        'start_pos': start,
        'end_pos': end,
        'text': widget.body.substring(start, end),
        'content': result,
        'status': 'active',
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
    } else {
      await AppServices.db.update(
        'article_comment',
        {'content': result},
        where: 'id=?',
        whereArgs: [existing['id']],
      );
    }
    _expanded.add(start);
    await _loadComments();
  }

  final _recognizers = <String, TapGestureRecognizer>{};
  TextSelection _viewSelection = const TextSelection.collapsed(offset: -1);
  @override
  void initState() {
    super.initState();
    _loadComments();
    widget.selection?.addListener(_restoreSelection);
    FocusManager.instance.addEarlyKeyEventHandler(_copyKey);
  }

  KeyEventResult _copyKey(KeyEvent e) {
    if (e is! KeyDownEvent ||
        e.logicalKey != LogicalKeyboardKey.keyC ||
        !HardwareKeyboard.instance.isControlPressed ||
        FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<ArticleReadingText>() !=
            widget) return KeyEventResult.ignored;
    final selection = _viewSelection;
    if (!selection.isValid || selection.isCollapsed)
      return KeyEventResult.ignored;
    Clipboard.setData(
      ClipboardData(
        text: widget.body.substring(selection.start, selection.end),
      ),
    );
    return KeyEventResult.handled;
  }

  bool validRange(Map<String, Object?> r) {
    final start = r['start_pos'] as int, end = r['end_pos'] as int;
    return start >= 0 &&
        end > start &&
        end <= widget.body.length &&
        widget.body.substring(start, end) == r['text'];
  }

  @override
  Widget build(BuildContext context) {
    final text = _continuousText(context);
    if (widget.articleId == null || widget.plain) return text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        text,
        if (_refreshCommentDialog == null) _commentPanels(context)
      ],
    );
  }

  Widget _continuousText(BuildContext context) => ParagraphNumberGutter(
        body: widget.body,
        style: _textStyle(context),
        enabled: widget.numberParagraphs,
        displayOffset: (offset) => _display.displayOffset(offset),
        onParagraphMenu:
            widget.articleId != null && !widget.plain ? _paragraphMenu : null,
        child: LayoutBuilder(
            builder: (context, box) => _layoutText(context, box.maxWidth)),
      );

  TextStyle _textStyle(BuildContext context) => TextStyle(
        fontSize: widget.font,
        height: widget.lineHeight,
        fontFamily: widget.family,
        fontFamilyFallback: [widget.fallbackFamily, 'Microsoft YaHei'],
        fontWeight: widget.bold ? FontWeight.bold : FontWeight.normal,
        fontStyle: widget.italic ? FontStyle.italic : FontStyle.normal,
        decoration:
            widget.underline && !widget.plain ? TextDecoration.underline : null,
        color: widget.highlightAll && !widget.plain
            ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface,
      );
  Widget _layoutText(BuildContext context, double width) {
    _restoreSelection();
    final style = _textStyle(context);
    List<InlineSpan> spans(ArticleDisplay display) => articleSpans(
          context,
          display.text,
          widget.plain
              ? []
              : widget.formats
                  .where((r) => r['status'] == 'active' && validRange(r))
                  .map(display.range)
                  .toList(),
          anchors: widget.plain
              ? []
              : widget.anchors.where(validRange).map(display.range).toList(),
        );
    final badges = <int, Widget>{};
    if (!widget.plain && widget.articleId != null) {
      for (var i = 0; i < _paragraphMatches.length; i++) {
        final badge = _commentBadge(i);
        if (badge != null) badges[_paragraphMatches[i].end] = badge;
      }
    }
    final signature =
        '$width:$style:${MediaQuery.textScalerOf(context).scale(widget.font)}:${widget.body}';
    if (_layoutSignature != signature) {
      _forcedBreaks.clear();
      _layoutSignature = signature;
    }
    var minimumFont = widget.font;
    for (final row in widget.formats.where((r) =>
        r['kind'] == 'size' && r['status'] == 'active' && validRange(r))) {
      final size = double.tryParse(row['value'].toString());
      if (size != null && size > 0 && size < minimumFont) minimumFont = size;
    }
    final minimumLine =
        MediaQuery.textScalerOf(context).scale(minimumFont) * widget.lineHeight;
    final breaks = <int>{..._forcedBreaks};
    final original = ArticleDisplay(widget.body);
    final painter = TextPainter(
        text: TextSpan(
            style: DefaultTextStyle.of(context).style.merge(style),
            children: spans(original)),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context))
      ..layout(maxWidth: width);
    for (final end in badges.keys) {
      final caret =
          painter.getOffsetForCaret(TextPosition(offset: end), Rect.zero);
      if (caret.dx + 8 + 56 > width || minimumLine < 32) breaks.add(end);
    }
    painter.dispose();
    final display = ArticleDisplay(widget.body,
        breaks: breaks, breakLines: (32 / minimumLine).ceil().clamp(1, 16));
    _display = display;
    final text = SelectableText.rich(
      TextSpan(
        children: articleSpans(
          context,
          display.text,
          [
            ...display.prefixes,
            if (!widget.plain)
              ...widget.formats
                  .where((r) => r['status'] == 'active' && validRange(r))
                  .map(display.range),
          ],
          anchors: widget.plain
              ? []
              : widget.anchors.where(validRange).map(display.range).toList(),
          highlight: widget.highlight == null
              ? null
              : TextSelection(
                  baseOffset: display.displayOffset(widget.highlight!.start),
                  extentOffset: display.displayOffset(widget.highlight!.end),
                ),
          recognizerFor: (anchor) => _recognizers.putIfAbsent(
            anchor['id'] as String,
            () => TapGestureRecognizer(),
          )..onTap = () => widget.onWord(
                anchor['word_id'] as String,
                anchor['id'] as String,
              ),
        ),
      ),
      selectionHeightStyle: ui.BoxHeightStyle.tight,
      selectionWidthStyle: ui.BoxWidthStyle.tight,
      key: _textKey,
      focusNode: _readerFocus,
      style: style,
      onSelectionChanged: (s, cause) {
        _viewSelection = display.selection(s);
        if (!widget.plain && (!s.isCollapsed || cause != null))
          widget.onSelection(display.selection(s));
      },
      contextMenuBuilder: (context, state) => selectionMenu(
        context: context,
        anchors: state.contextMenuAnchors,
        buttonItems: [
          for (final item in state.contextMenuButtonItems)
            if (item.type == ContextMenuButtonType.copy)
              ContextMenuButtonItem(
                type: ContextMenuButtonType.copy,
                onPressed: () {
                  final s = display.selection(state.textEditingValue.selection);
                  if (s.isValid)
                    Clipboard.setData(
                      ClipboardData(
                        text: widget.body.substring(s.start, s.end),
                      ),
                    );
                  state.hideToolbar();
                },
              )
            else
              item,
          if (!widget.plain && !state.textEditingValue.selection.isCollapsed)
            for (final action in const [
              ('lookup', '查词'),
              ('analyse', '解析句子'),
              ('speak', '朗读选句'),
              ('new', '添加／关联单词'),
            ])
              ContextMenuButtonItem(
                label: action.$2,
                onPressed: () {
                  final selection = display.selection(
                    state.textEditingValue.selection,
                  );
                  state.hideToolbar();
                  widget.onAction(action.$1, selection);
                },
              ),
        ],
      ),
    );
    if (widget.trailingComment != null)
      badges[widget.body.length] = widget.trailingComment!;
    return _InlineCommentTails(
        text: text,
        onOverflow: (end) {
          final source = display.sourceOffset(end);
          if (!_forcedBreaks.contains(source))
            setState(() => _forcedBreaks.add(source));
        },
        badges: {
          for (final entry in badges.entries)
            (breaks.contains(entry.key)
                ? display.displayEnd(entry.key) + 1
                : display.displayOffset(entry.key)): entry.value,
        });
  }

  Widget _commentPanels(BuildContext context) {
    final paragraphs = _paragraphMatches;
    bool attached(Map<String, Object?> row) =>
        row['status'] == 'active' &&
        paragraphs.any(
          (p) =>
              row['start_pos'] == p.start &&
              row['end_pos'] == p.end &&
              row['text'] == p.group(0),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < paragraphs.length; i++)
          if (_expanded.contains(paragraphs[i].start))
            Builder(
              builder: (context) {
                final paragraph = paragraphs[i];
                final comments = _comments
                    .where(
                      (r) => attached(r) && r['start_pos'] == paragraph.start,
                    )
                    .toList();
                return Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '第${i + 1}段批注',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final row in comments)
                        Container(
                          key: ValueKey('comment-card-${row['id']}'),
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: .06),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              row['content'] as String,
                              style: const TextStyle(
                                fontFamily: 'Microsoft YaHei',
                              ),
                            ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (value) async {
                                if (value == 'edit') {
                                  await _addComment(
                                    paragraph.start,
                                    paragraph.end,
                                    existing: row,
                                  );
                                } else {
                                  await AppServices.db.delete(
                                    'article_comment',
                                    where: 'id=?',
                                    whereArgs: [row['id']],
                                  );
                                  await _loadComments();
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'edit', child: Text('编辑')),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('删除'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (comments.isEmpty) const Text('暂无批注'),
                      TextButton.icon(
                        onPressed: () =>
                            _addComment(paragraph.start, paragraph.end),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('添加批注'),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          key: ValueKey('collapse-comments-$i'),
                          onPressed: () {
                            if (_refreshCommentDialog != null)
                              Navigator.pop(context);
                            else
                              setState(() => _expanded.remove(paragraph.start));
                          },
                          icon: const Icon(
                            Icons.keyboard_arrow_up_rounded,
                            size: 18,
                          ),
                          label: const Text('收起批注'),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        if (_comments.any((r) => !attached(r)))
          ExpansionTile(
            title: const Text('位置已失效的批注'),
            children: [
              for (final row in _comments.where((r) => !attached(r)))
                ListTile(
                  title: Text(row['content'] as String),
                  subtitle: const Text('原段落已修改，请核对正文。'),
                ),
            ],
          ),
      ],
    );
  }

  @override
  void didUpdateWidget(ArticleReadingText old) {
    super.didUpdateWidget(old);
    if (old.selection != widget.selection) {
      old.selection?.removeListener(_restoreSelection);
      widget.selection?.addListener(_restoreSelection);
    }
    _restoreSelection();
    if (old.articleId != widget.articleId || old.body != widget.body) {
      _expanded.clear();
      _loadComments();
    }
    final ids = widget.anchors.map((a) => a['id']).toSet();
    for (final id in _recognizers.keys.toList()) {
      if (!ids.contains(id)) _recognizers.remove(id)!.dispose();
    }
  }

  @override
  void dispose() {
    widget.selection?.removeListener(_restoreSelection);
    _readerFocus.dispose();
    FocusManager.instance.removeEarlyKeyEventHandler(_copyKey);
    for (final r in _recognizers.values) r.dispose();
    super.dispose();
  }
}

/// Positions full-sized, clickable badges in reserved paragraph-end space.
class _InlineCommentTails extends StatefulWidget {
  const _InlineCommentTails(
      {required this.text, required this.badges, required this.onOverflow});
  final ValueChanged<int> onOverflow;
  final SelectableText text;
  final Map<int, Widget> badges;
  @override
  State<_InlineCommentTails> createState() => _InlineCommentTailsState();
}

class _InlineCommentTailsState extends State<_InlineCommentTails> {
  final _outer = GlobalKey(), _text = GlobalKey();
  Map<int, Rect> _rects = {};
  double _extra = 0;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          EditableTextState? editor;
          void visit(Element e) {
            if (e is StatefulElement && e.state is EditableTextState)
              editor = e.state as EditableTextState;
            else
              e.visitChildren(visit);
          }

          _text.currentContext?.visitChildElements(visit);
          final outer = _outer.currentContext?.findRenderObject() as RenderBox?;
          if (editor == null || outer == null) return;
          final render = editor!.renderEditable;
          final next = <int, Rect>{};
          var extra = 0.0;
          for (final end in widget.badges.keys) {
            final caret =
                render.getLocalRectForCaret(TextPosition(offset: end));
            final point =
                outer.globalToLocal(render.localToGlobal(caret.topRight));
            final fits = point.dx + 8 + 56 <= box.maxWidth;
            if (!fits) {
              widget.onOverflow(end);
              continue;
            }
            final top = point.dy;
            final rect = Rect.fromLTWH(
                (box.maxWidth - 56).clamp(0, double.infinity),
                top.clamp(0, double.infinity),
                56,
                32);
            next[end] = rect;
            final bottom = (rect.bottom - render.size.height).clamp(0.0, 100.0);
            if (bottom > extra) extra = bottom;
          }
          if (next.length != _rects.length ||
              next.entries.any((e) => _rects[e.key] != e.value) ||
              extra != _extra) {
            setState(() {
              _rects = next;
              _extra = extra;
            });
          }
        });
        return Stack(key: _outer, children: [
          Padding(
              padding: EdgeInsets.only(bottom: _extra),
              child: SizedBox(
                  key: _text, width: box.maxWidth, child: widget.text)),
          for (final entry in widget.badges.entries)
            if (_rects[entry.key] case final Rect rect)
              Positioned.fromRect(rect: rect, child: entry.value),
        ]);
      });
}
