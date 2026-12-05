import 'dart:async';

import '../core/definition_parts.dart';
import 'part_of_speech.dart';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:http/http.dart' as http;

import '../core/services.dart';
import '../data/repositories/word_repository.dart';
import '../learning/reading_recommender.dart';

/// Inline meaning lookup reuses the word repository and both AI providers.
/// No request is sent to AI before an explicit click.
class ArticleWordCard extends StatefulWidget {
  const ArticleWordCard({
    super.key,
    required this.text,
    required this.sentence,
    required this.selection,
    required this.onAction,
    this.onClose,
    this.repository,
    this.clientFactory,
  });
  final String text, sentence;
  final TextSelection selection;
  final void Function(String, TextSelection) onAction;
  final VoidCallback? onClose;
  final WordRepository? repository;
  final http.Client Function()? clientFactory;
  @override
  State<ArticleWordCard> createState() => _ArticleWordCardState();
}

class _ArticleWordCardState extends State<ArticleWordCard> {
  ({String word, String gloss, String source})? _meaning;
  bool _loading = true, _busy = false, _failed = false;
  String? _error, _general, _context, _reason;
  http.Client? _client;
  final _scroll = ScrollController();
  final _selectionFocus = FocusNode();
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final meaning = await (widget.repository ?? AppServices.words)
          .readingMeaning(widget.text);
      if (mounted)
        setState(() {
          _meaning = meaning;
          _loading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _failed = true;
          _error = '读取释义失败，请重新选词重试。';
        });
    }
  }

  Future<void> _run() async {
    final prefs = AppServices.interfacePrefs;
    final cloud = prefs.text('ai_provider', 'ollama') == 'api';
    final model = prefs.text(
      cloud ? 'ai_api_model' : 'ollama_context_model',
      '',
    );
    final generation = ++_generation;
    _client?.close();
    final client = widget.clientFactory?.call() ?? http.Client();
    _client = client;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (model.isEmpty) throw const AiRequestException('请先在 AI 管理中配置模型。');
      final api = cloud
          ? AiApiConfig(
              baseUrl: prefs.text('ai_api_base_url', ''),
              model: model,
              apiKey: prefs.aiApiKey,
            )
          : null;
      final service = ReadingRecommender(client);
      if (_meaning == null) {
        if (api == null)
          throw const AiRequestException(
            'AI 查词需要联网搜索，请在 AI 管理切换到 DeepSeek 官方云端 API。',
          );
        final result = await service.searchDefinition(
          widget.text,
          widget.sentence,
          api,
        );
        if (!mounted || generation != _generation) return;
        setState(() {
          _general = result.meaning;
          _context = result.contextMeaning;
          _reason = result.explanation;
        });
      } else {
        final result = await service.explainContext(
          model,
          widget.text,
          widget.sentence,
          api: api,
        );
        if (!mounted || generation != _generation) return;
        setState(() {
          _context = definitionTextLines(result.pos, result.meaning);
          _reason = result.reason;
        });
      }
    } on AiRequestException catch (e) {
      if (mounted && generation == _generation)
        setState(() => _error = e.message);
    } on TimeoutException {
      if (mounted && generation == _generation)
        setState(() => _error = '请求超时，请重试。');
    } on FormatException {
      if (mounted && generation == _generation)
        setState(() => _error = 'AI 返回缺少有效词性、释义或检索依据，请重试。');
    } catch (_) {
      if (mounted && generation == _generation)
        setState(() => _error = '请求失败，请检查网络、余额和 AI 管理配置后重试。');
    } finally {
      client.close();
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  void _cancel() {
    _generation++;
    _client?.close();
    setState(() => _busy = false);
  }

  @override
  void dispose() {
    _generation++;
    _client?.close();
    _scroll.dispose();
    _selectionFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const style = TextStyle(
      fontFamily: 'Microsoft YaHei',
      fontSize: 14,
      fontWeight: FontWeight.w400,
    );
    final buttonStyle = OutlinedButton.styleFrom(
      shape: const StadiumBorder(),
      textStyle: style,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    );
    Widget action(String id, String label, IconData icon) =>
        OutlinedButton.icon(
          key: ValueKey('selection-action-$id'),
          style: buttonStyle,
          onPressed: () => widget.onAction(id, widget.selection),
          icon: Icon(icon, size: 16),
          label: Text(label),
        );
    return TextFieldTapRegion(
      child: Material(
        key: const ValueKey('article-word-card'),
        color: colors.surface,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: .16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: SelectionArea(
          focusNode: _selectionFocus,
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _scroll,
              primary: false,
              padding: const EdgeInsets.all(16),
              child: DefaultTextStyle(
                style: style.copyWith(color: colors.onSurface),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            widget.text,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: style.copyWith(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (widget.onClose != null)
                          IconButton(
                            tooltip: '关闭选词卡片',
                            onPressed: widget.onClose,
                            icon: const Icon(Icons.close, size: 18),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                    if (_loading) const LinearProgressIndicator(),
                    if (_meaning != null) ...[
                      if (_meaning!.word.toLowerCase() !=
                          widget.text.toLowerCase())
                        Text('原形 ${_meaning!.word}'),
                      Text(
                        _meaning!.source,
                        style: style.copyWith(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      DefinitionText(
                        definitionTextLines(
                          '',
                          _meaning!.gloss,
                          markUnknown: true,
                        ),
                      ),
                    ] else if (!_loading && !_failed)
                      const Text('我的词库和已导入词书暂无释义，可使用 AI 查词。'),
                    if (_general != null) ...[
                      const SizedBox(height: 12),
                      const Text('本词意思 · AI 搜索'),
                      DefinitionText(
                        definitionTextLines('', _general!, markUnknown: true),
                      ),
                    ],
                    if (_context != null) ...[
                      const SizedBox(height: 12),
                      const Text('情景释义 · AI'),
                      DefinitionText(
                        definitionTextLines('', _context!, markUnknown: true),
                      ),
                      if (_reason?.isNotEmpty == true)
                        Text(_reason!, style: style.copyWith(fontSize: 12)),
                    ],
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _error!,
                          style: style.copyWith(color: colors.error),
                        ),
                      ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('selection-action-ai'),
                          style: buttonStyle,
                          onPressed: _loading || _busy || _failed ? null : _run,
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 16,
                          ),
                          label: Text(
                            _busy
                                ? '生成中…'
                                : _meaning == null
                                ? 'AI 查词'
                                : 'AI 情景释义',
                          ),
                        ),
                        action('analyse', '解析句子', Icons.account_tree_outlined),
                        action('speak', '朗读选句', Icons.volume_up_outlined),
                      ],
                    ),
                    if (_busy) ...[
                      const SizedBox(height: 8),
                      const LinearProgressIndicator(),
                      TextButton(onPressed: _cancel, child: const Text('取消')),
                    ],
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const ValueKey('selection-action-new'),
                      style: FilledButton.styleFrom(
                        shape: const StadiumBorder(),
                        textStyle: style,
                      ),
                      onPressed: () => widget.onAction('new', widget.selection),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('添加／关联单词'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An overlay changes neither the paragraph width nor source selection offsets.
/// It is opened after pointer-up, never during a selection drag.
class ReaderSelectionPopover extends StatefulWidget {
  const ReaderSelectionPopover({
    super.key,
    required this.selection,
    required this.child,
    required this.scrollController,
    required this.cardBuilder,
    this.enabled = true,
  });
  final ValueNotifier<TextSelection> selection;
  final Widget child;
  final ScrollController scrollController;
  final bool enabled;
  final Widget Function(TextSelection, VoidCallback) cardBuilder;
  @override
  State<ReaderSelectionPopover> createState() => _ReaderSelectionPopoverState();
}

class _ReaderSelectionPopoverState extends State<ReaderSelectionPopover>
    with WidgetsBindingObserver {
  OverlayEntry? _entry;
  final _content = GlobalKey();
  bool _dragging = false, _scheduled = false, _secondary = false;
  @override
  void initState() {
    super.initState();
    widget.selection.addListener(_schedule);
    widget.scrollController.addListener(_close);
    WidgetsBinding.instance.addObserver(this);
  }

  void _close() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
  }

  @override
  void didChangeMetrics() {
    _close();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted && !_dragging) _show();
    });
  }

  void _show() {
    final selected = widget.selection.value;
    _close();
    if (!widget.enabled ||
        !selected.isValid ||
        selected.isCollapsed ||
        ModalRoute.of(context)?.isCurrent == false)
      return;
    EditableTextState? editor;
    void visit(Element e) {
      if (e is StatefulElement && e.state is EditableTextState) {
        final candidate = e.state as EditableTextState;
        if (candidate.textEditingValue.selection.isValid &&
            !candidate.textEditingValue.selection.isCollapsed)
          editor = candidate;
      } else {
        e.visitChildren(visit);
      }
    }

    _content.currentContext?.visitChildElements(visit);
    if (editor == null) return;
    editor!.hideToolbar();
    final render = editor!.renderEditable;
    final boxes = render.getBoxesForSelection(
      editor!.textEditingValue.selection,
    );
    if (boxes.isEmpty) return;
    // Last visual line anchors multi-line selections without covering the selection.
    final box = boxes.last.toRect();
    final overlay = Overlay.of(context);
    final overlayBox = overlay.context.findRenderObject() as RenderBox;
    final origin = overlayBox.globalToLocal(render.localToGlobal(box.topLeft));
    final anchor = origin & box.size;
    if (!(Offset.zero & overlayBox.size).overlaps(anchor)) return;
    final theme = Theme.of(context);
    _entry = OverlayEntry(
      builder: (ctx) => CustomSingleChildLayout(
        delegate: _SelectionCardLayout(anchor),
        child: Theme(
          data: theme,
          child: TextFieldTapRegion(
            onTapOutside: (_) => _close(),
            child: widget.cardBuilder(selected, _close),
          ),
        ),
      ),
    );
    overlay.insert(_entry!);
  }

  @override
  void didUpdateWidget(ReaderSelectionPopover old) {
    super.didUpdateWidget(old);
    if (old.selection != widget.selection) {
      old.selection.removeListener(_schedule);
      widget.selection.addListener(_schedule);
      _close();
    }
    if (old.scrollController != widget.scrollController) {
      old.scrollController.removeListener(_close);
      widget.scrollController.addListener(_close);
    }
    if (!widget.enabled) _close();
  }

  @override
  void dispose() {
    _close();
    widget.selection.removeListener(_schedule);
    widget.scrollController.removeListener(_close);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    key: _content,
    onPointerDown: (event) {
      _secondary = event.buttons & kSecondaryMouseButton != 0;
      _dragging = true;
      _close();
    },
    onPointerUp: (_) {
      _dragging = false;
      if (!_secondary) _schedule();
    },
    onPointerCancel: (_) {
      _dragging = false;
      _close();
    },
    child: widget.child,
  );
}

class _SelectionCardLayout extends SingleChildLayoutDelegate {
  _SelectionCardLayout(this.anchor);
  final Rect anchor;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final above = anchor.top - 22;
    final below = constraints.maxHeight - anchor.bottom - 22;
    final room = above > below ? above : below;
    return BoxConstraints(
      maxWidth: (constraints.maxWidth - 24).clamp(0, 440),
      maxHeight: room.clamp(0, constraints.maxHeight),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final below = anchor.bottom + 10;
    final y = below + childSize.height <= size.height - 12
        ? below
        : anchor.top - childSize.height - 10;
    return Offset(
      (anchor.left - 12).clamp(
        12,
        (size.width - childSize.width - 12).clamp(12, double.infinity),
      ),
      y,
    );
  }

  @override
  bool shouldRelayout(_SelectionCardLayout old) => old.anchor != anchor;
}
