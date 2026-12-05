import '../core/interface_preferences.dart' show systemFontFamily;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

import '../data/text_ranges.dart';

List<InlineSpan> articleSpans(
  BuildContext context,
  String body,
  List<Map<String, Object?>> formats, {
  List<Map<String, Object?>> anchors = const [],
  TextSelection? highlight,
  TapGestureRecognizer Function(Map<String, Object?>)? recognizerFor,
}) {
  final validFormats = formats
      .where(
        (a) =>
            a['status'] == 'active' &&
            (a['start_pos'] as int) >= 0 &&
            (a['end_pos'] as int) <= body.length &&
            body.substring(a['start_pos'] as int, a['end_pos'] as int) ==
                a['text'],
      )
      .toList();
  final links = anchors
      .where(
        (a) =>
            a['status'] == 'active' &&
            a['word_deleted'] != 1 &&
            (a['start_pos'] as int) >= 0 &&
            (a['end_pos'] as int) <= body.length &&
            body.substring(a['start_pos'] as int, a['end_pos'] as int) ==
                a['text'],
      )
      .toList();
  final cuts = <int>{0, body.length};
  for (final row in [...validFormats, ...links]) {
    cuts.add(row['start_pos'] as int);
    cuts.add(row['end_pos'] as int);
  }
  final h = highlight;
  if (h != null && h.isValid && h.end <= body.length) {
    cuts.add(h.start);
    cuts.add(h.end);
  }
  final points = cuts.toList()..sort();
  final primary = Theme.of(context).colorScheme.primary;
  return [
    for (var i = 0; i < points.length - 1; i++)
      _span(
        body,
        points[i],
        points[i + 1],
        validFormats,
        links,
        primary,
        Theme.of(context).colorScheme.onSurface,
        h,
        recognizerFor,
      ),
  ];
}

TextSpan _span(
  String body,
  int start,
  int end,
  List<Map<String, Object?>> formats,
  List<Map<String, Object?>> links,
  Color primary,
  Color foreground,
  TextSelection? highlight,
  TapGestureRecognizer Function(Map<String, Object?>)? recognizerFor,
) {
  final styles = formats
          .where(
            (f) =>
                (f['start_pos'] as int) <= start &&
                (f['end_pos'] as int) >= end,
          )
          .toList(),
      link = links
          .where(
            (a) =>
                (a['start_pos'] as int) <= start &&
                (a['end_pos'] as int) >= end,
          )
          .firstOrNull;
  bool has(String kind) =>
      styles.where((s) => s['kind'] == kind).lastOrNull?['value'] != '0' &&
      styles.any((s) => s['kind'] == kind);
  bool off(String kind) =>
      styles.where((s) => s['kind'] == kind).lastOrNull?['value'] == '0';
  return TextSpan(
    text: body.substring(start, end),
    recognizer: link == null ? null : recognizerFor?.call(link),
    style: TextStyle(
      color: has('paragraph-number')
          ? primary.withValues(alpha: .8)
          : has('highlight') ? primary : off('highlight') ? foreground : null,
      fontSize: has('paragraph-number')
          ? 16
          : double.tryParse(
              styles.where((s) => s['kind'] == 'size').lastOrNull?['value']
                      as String? ??
                  '',
            ),
      fontWeight: has('bold')
          ? FontWeight.bold
          : off('bold')
              ? FontWeight.normal
              : null,
      fontStyle: has('italic')
          ? FontStyle.italic
          : off('italic')
              ? FontStyle.normal
              : null,
      fontFamily: has('paragraph-number')
          ? 'Georgia'
          : systemFontFamily(styles
              .where((s) => s['kind'] == 'font')
              .lastOrNull?['value'] as String?),
      decoration: has('underline') ||
              has('strike') ||
              link != null ||
              off('underline')
          ? TextDecoration.combine([
              if (has('underline') || link != null) TextDecoration.underline,
              if (has('strike')) TextDecoration.lineThrough,
            ])
          : null,
      decorationColor: primary.withValues(alpha: .55),
      backgroundColor: highlight != null &&
              highlight.isValid &&
              start >= highlight.start &&
              end <= highlight.end
          ? primary.withValues(alpha: .2)
          : null,
    ),
  );
}

class ArticleEditSnapshot {
  ArticleEditSnapshot(this.value, this.formats);
  final TextEditingValue value;
  final List<Map<String, Object?>> formats;
}

class ArticleTextController extends TextEditingController {
  List<Map<String, Object?>> _formats = [];
  final _undo = <ArticleEditSnapshot>[], _redo = <ArticleEditSnapshot>[];
  bool _restoring = false;
  List<Map<String, Object?>> get formats => [
        for (final r in _formats) Map.of(r),
      ];
  ArticleEditSnapshot get snapshot => ArticleEditSnapshot(value, formats);
  void resetHistory() {
    _undo.clear();
    _redo.clear();
  }

  void recordFormats(List<Map<String, Object?>> rows) {
    _remember();
    setFormats(rows);
  }

  void _remember() {
    _undo.add(snapshot);
    if (_undo.length > 150) _undo.removeAt(0);
    _redo.clear();
  }

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  bool restoreHistory({bool redo = false}) {
    final from = redo ? _redo : _undo, to = redo ? _undo : _redo;
    if (from.isEmpty) return false;
    to.add(snapshot);
    final next = from.removeLast();
    _restoring = true;
    _formats = next.formats;
    super.value = next.value;
    _restoring = false;
    return true;
  }

  void setFormats(List<Map<String, Object?>> rows) {
    _formats = rows;
    notifyListeners();
  }

  @override
  set value(TextEditingValue newValue) {
    final oldText = text;
    if (!_restoring && newValue.text != oldText) _remember();
    if (newValue.text != oldText && _formats.isNotEmpty) {
      _formats = [
        for (final row in _formats) _move(row, oldText, newValue.text),
      ];
    }
    super.value = newValue;
  }

  Map<String, Object?> _move(
    Map<String, Object?> row,
    String oldText,
    String newText,
  ) {
    if (row['status'] != 'active') return row;
    final m = moveTextRange(
      oldText,
      newText,
      row['start_pos'] as int,
      row['end_pos'] as int,
      editable: true,
    );
    return {
      ...row,
      'start_pos': m.start,
      'end_pos': m.end,
      'status': m.status,
      if (m.status == 'active') 'text': newText.substring(m.start, m.end),
    };
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final extra = withComposing &&
            value.composing.isValid &&
            !value.composing.isCollapsed &&
            value.composing.end <= text.length
        ? [
            <String, Object?>{
              'start_pos': value.composing.start,
              'end_pos': value.composing.end,
              'text': text.substring(
                value.composing.start,
                value.composing.end,
              ),
              'status': 'active',
              'kind': 'underline',
            },
          ]
        : <Map<String, Object?>>[];
    return TextSpan(
      style: style,
      children: articleSpans(context, text, [..._formats, ...extra]),
    );
  }
}

List<int> articleParagraphStarts(String body) => [
      for (final m in RegExp(r'[^\r\n]+').allMatches(body))
        if (m.group(0)!.trim().isNotEmpty)
          m.start + m.group(0)!.indexOf(RegExp(r'\S')),
    ];

/// Numbers are painted in a gutter, never inserted into selectable text.
class ParagraphNumberGutter extends StatefulWidget {
  const ParagraphNumberGutter({
    super.key,
    required this.body,
    required this.style,
    required this.child,
    this.enabled = true,
    this.onParagraphMenu,
    this.accessoryBuilder,
    this.displayOffset,
  });
  final String body;
  final TextStyle style;
  final Widget child;
  final bool enabled;
  final void Function(int, Offset)? onParagraphMenu;
  final Widget? Function(int)? accessoryBuilder;
  final int Function(int)? displayOffset;
  @override
  State<ParagraphNumberGutter> createState() => _ParagraphNumberGutterState();
}

class _ParagraphNumberGutterState extends State<ParagraphNumberGutter> {
  final _outer = GlobalKey(), _content = GlobalKey();
  List<TextPainter> _labels = [];
  String _signature = '';
  List<Rect> _targets = [];
  bool _measurePending = false;
  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final starts = articleParagraphStarts(widget.body),
        primary = Theme.of(context).colorScheme.primary,
        font = widget.style.fontSize ?? 18;
    final signature =
        '${starts.length}:${primary.toARGB32()}:$font:${widget.style.fontFamily}:${MediaQuery.textScalerOf(context).scale(font)}';
    if (signature != _signature) {
      for (final p in _labels) p.dispose();
      _labels = [
        for (var i = 0; i < starts.length; i++)
          TextPainter(
            text: TextSpan(
              text: '${i + 1}.',
              style: widget.style.copyWith(
                fontSize: font * .84,
                fontFamily: 'Georgia',
                color: primary.withValues(alpha: .75),
              ),
            ),
            textDirection: TextDirection.ltr,
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(),
      ];
      _signature = signature;
    }
    final interactive = widget.onParagraphMenu != null;
    final numberWidth = _labels.fold<double>(
        0, (width, label) => label.width > width ? label.width : width);
    final hasAccessory = interactive &&
        widget.accessoryBuilder != null &&
        List.generate(starts.length, (i) => i)
            .any((i) => widget.accessoryBuilder!(i) != null);
    final measuredWidth = numberWidth + 9 + (hasAccessory ? 28 : 0);
    final width = measuredWidth < 32 ? 32.0 : measuredWidth;
    if (interactive && !_measurePending) {
      _measurePending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _measurePending = false;
        if (!mounted) return;
        EditableTextState? editor;
        void visit(Element e) {
          if (e is StatefulElement && e.state is EditableTextState)
            editor = e.state as EditableTextState;
          else
            e.visitChildren(visit);
        }

        _content.currentContext?.visitChildElements(visit);
        final outer = _outer.currentContext?.findRenderObject() as RenderBox?;
        if (editor == null || outer == null) return;
        final render = editor!.renderEditable;
        final next = [
          for (final start in starts)
            Rect.fromLTWH(
              0,
              outer
                  .globalToLocal(
                    render.localToGlobal(
                      render
                          .getLocalRectForCaret(TextPosition(
                              offset:
                                  widget.displayOffset?.call(start) ?? start))
                          .topLeft,
                    ),
                  )
                  .dy,
              width,
              render
                  .getLocalRectForCaret(TextPosition(
                      offset: widget.displayOffset?.call(start) ?? start))
                  .height
                  .clamp(26.0, 100.0),
            ),
        ];
        if (next.length != _targets.length ||
            List.generate(
              next.length,
              (i) => i,
            ).any((i) => next[i] != _targets[i])) {
          setState(() => _targets = next);
        }
      });
    }
    return Stack(
      key: _outer,
      children: [
        Padding(
          padding: EdgeInsets.only(left: width),
          child: KeyedSubtree(key: _content, child: widget.child),
        ),
        if (!interactive)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _NumbersPainter(
                  _outer,
                  _content,
                  starts,
                  _labels,
                  width,
                ),
              ),
            ),
          ),
        if (interactive)
          for (var i = 0; i < _targets.length && i < starts.length; i++)
            Positioned.fromRect(
              rect: _targets[i],
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(
                    child: GestureDetector(
                        key: ValueKey('paragraph-number-$i'),
                        behavior: HitTestBehavior.opaque,
                        onSecondaryTapUp: (event) =>
                            widget.onParagraphMenu!(i, event.globalPosition),
                        child: Padding(
                            padding: const EdgeInsets.only(right: 9),
                            child: Align(
                                alignment: Alignment.centerRight,
                                child: Text('${i + 1}.',
                                    style: widget.style.copyWith(
                                        fontFamily: 'Georgia',
                                        fontSize: font * .84,
                                        color: primary.withValues(
                                            alpha: .75))))))),
                if (widget.accessoryBuilder?.call(i)
                    case final Widget accessory)
                  Positioned(
                      left: 0,
                      width: 22,
                      top: 0,
                      bottom: 0,
                      child:
                          FittedBox(fit: BoxFit.scaleDown, child: accessory)),
              ]),
            ),
      ],
    );
  }

  @override
  void dispose() {
    for (final p in _labels) p.dispose();
    super.dispose();
  }
}

class _NumbersPainter extends CustomPainter {
  _NumbersPainter(
    this.outer,
    this.content,
    this.starts,
    this.labels,
    this.width,
  );
  final GlobalKey outer, content;
  final List<int> starts;
  final List<TextPainter> labels;
  final double width;
  @override
  void paint(Canvas canvas, Size size) {
    final box = outer.currentContext?.findRenderObject();
    if (box is! RenderBox) return;
    EditableTextState? editable;
    void visit(Element e) {
      if (e is StatefulElement && e.state is EditableTextState)
        editable = e.state as EditableTextState;
      else
        e.visitChildren(visit);
    }

    content.currentContext?.visitChildElements(visit);
    if (editable == null) return;
    final render = editable!.renderEditable;
    if (!render.hasSize) return;
    final origin = render.localToGlobal(Offset.zero, ancestor: box);
    for (var i = 0; i < starts.length; i++) {
      final caret = render.getLocalRectForCaret(
        TextPosition(offset: starts[i]),
      );
      labels[i].paint(
        canvas,
        Offset(
          width - labels[i].width - 9,
          origin.dy + caret.top + (caret.height - labels[i].height) / 2,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_NumbersPainter old) => true;
}

/// Maps optional display-only comment spacing back to unchanged source offsets.
/// Paragraph numbers remain outside the selectable text.
class ArticleDisplay {
  ArticleDisplay(this.source,
      {bool numbers = true, Set<int> breaks = const {}, int breakLines = 1})
      : breaks = [
          for (final offset in breaks) ...List.filled(breakLines, offset)
        ]..sort();
  final String source;
  final List<int> breaks;
  late final String text = _buildText();
  String _buildText() {
    if (breaks.isEmpty) return source;
    final out = StringBuffer();
    var cursor = 0;
    for (final offset in breaks) {
      out
        ..write(source.substring(cursor, offset))
        ..write('\n');
      cursor = offset;
    }
    out.write(source.substring(cursor));
    return out.toString();
  }

  final prefixes = <Map<String, Object?>>[];
  int displayEnd(int offset) => offset + breaks.where((b) => b < offset).length;
  int displayOffset(int offset) =>
      offset + breaks.where((b) => b <= offset).length;
  int sourceOffset(int offset) {
    var result = offset;
    for (var i = 0; i < breaks.length; i++) {
      if (breaks[i] + i < offset) result--;
    }
    return result.clamp(0, source.length);
  }

  TextSelection selection(TextSelection value) => value.isValid
      ? TextSelection(
          baseOffset: sourceOffset(value.baseOffset),
          extentOffset: sourceOffset(value.extentOffset))
      : value;
  Map<String, Object?> range(Map<String, Object?> row) => {
        ...row,
        'start_pos': displayOffset(row['start_pos'] as int),
        'end_pos': displayEnd(row['end_pos'] as int),
        'text': text.substring(displayOffset(row['start_pos'] as int),
            displayEnd(row['end_pos'] as int)),
      };
}
