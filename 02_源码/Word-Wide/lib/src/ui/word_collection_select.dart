import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'word_detail_controls.dart';

Future<String?> requestCollectionName(BuildContext context, String label) =>
    showDialog<String>(context: context,
      builder: (_) => _CollectionNameDialog(label: label));

class _CollectionNameDialog extends StatefulWidget {
  const _CollectionNameDialog({required this.label});
  final String label;
  @override
  State<_CollectionNameDialog> createState() => _CollectionNameDialogState();
}

class _CollectionNameDialogState extends State<_CollectionNameDialog> {
  final _text = TextEditingController();
  @override
  void dispose() { _text.dispose(); super.dispose(); }
  void _submit() {
    if (_text.text.trim().isNotEmpty) Navigator.pop(context, _text.text.trim());
  }
  @override
  Widget build(BuildContext context) => WordDetailControls(child: AlertDialog(
    title: Text('新建${widget.label}'),
    content: TextField(controller: _text, autofocus: true,
      decoration: InputDecoration(labelText: '${widget.label}名'),
      onSubmitted: (_) => _submit()),
    actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
      FilledButton(onPressed: _submit, child: const Text('创建'))],
  ));
}

/// Compact multi-selection, opened by either a click or keyboard focus.
class WordCollectionSelect extends StatefulWidget {
  const WordCollectionSelect({super.key, required this.label,
    required this.options, required this.selected, required this.focusNode,
    required this.onChanged, required this.onDone, required this.onCreate});
  final String label;
  final List<({String id, String name})> options;
  final Set<String> selected;
  final FocusNode focusNode;
  final ValueChanged<Set<String>> onChanged;
  final VoidCallback onDone, onCreate;

  @override
  State<WordCollectionSelect> createState() => _WordCollectionSelectState();
}

class _WordCollectionSelectState extends State<WordCollectionSelect> {
  final _menu = MenuController();
  final _noneFocus = FocusNode();
  final _optionFocus = <String, FocusNode>{};
  String? _active;
  bool _keyboardMoved = false;
  DateTime? _closedAt;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_key);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    _noneFocus.dispose();
    for (final focus in _optionFocus.values) { focus.dispose(); }
    super.dispose();
  }

  void _finish() {
    if (_keyboardMoved) {
      widget.onChanged(_active == null ? {} : {...widget.selected, _active!});
    }
    _menu.close();
    widget.onDone();
  }

  KeyEventResult _key(KeyEvent event) {
    if (!_menu.isOpen || event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _finish();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.tab) {
      _menu.close();
      HardwareKeyboard.instance.isShiftPressed
          ? widget.focusNode.previousFocus() : widget.focusNode.nextFocus();
      return KeyEventResult.handled;
    }
    final delta = event.logicalKey == LogicalKeyboardKey.arrowDown ? 1
        : event.logicalKey == LogicalKeyboardKey.arrowUp ? -1 : 0;
    if (delta == 0) return KeyEventResult.ignored;
    final ids = <String?>[null, ...widget.options.map((o) => o.id)];
    final index = (ids.indexOf(_active) + delta) % ids.length;
    _active = ids[index];
    _keyboardMoved = true;
    (_active == null ? _noneFocus : _optionFocus[_active])?.requestFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final names = widget.options.where((o) => widget.selected.contains(o.id))
        .map((o) => o.name).toList();
    final label = names.isEmpty ? '先不分类' : names.join('、');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.label, style: const TextStyle(fontSize: 16)),
      const SizedBox(height: 8),
      Row(children: [
        Flexible(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 330),
          child: MenuAnchor(controller: _menu, childFocusNode: widget.focusNode,
            useRootOverlay: true,
            style: MenuStyle(maximumSize: WidgetStatePropertyAll(
                Size(360, MediaQuery.sizeOf(context).height * .45))),
            onOpen: () { _active = widget.selected.firstOrNull; _keyboardMoved = false; },
            onClose: () => _closedAt = DateTime.now(),
            menuChildren: [
              CheckboxMenuButton(value: widget.selected.isEmpty,
                focusNode: _noneFocus,
                onFocusChange: (focus) { if (focus) _active = null; },
                closeOnActivate: false,
                onChanged: (_) { _keyboardMoved = false; widget.onChanged({}); },
                child: const Text('先不分类')),
              for (final option in widget.options)
                CheckboxMenuButton(value: widget.selected.contains(option.id),
                  focusNode: _optionFocus.putIfAbsent(option.id, FocusNode.new),
                  onFocusChange: (focus) { if (focus) _active = option.id; },
                  closeOnActivate: false,
                  onChanged: (checked) {
                    _keyboardMoved = false;
                    final next = {...widget.selected};
                    checked == true ? next.add(option.id) : next.remove(option.id);
                    widget.onChanged(next);
                  }, child: Text(option.name)),
              MenuItemButton(onPressed: _finish,
                child: Text(widget.label == '词书' ? '完成，选择场景' : '完成并保存')),
            ],
            builder: (context, menu, _) => OutlinedButton(
              key: ValueKey('select-${widget.label}'),
              focusNode: widget.focusNode,
              onFocusChange: (focused) {
                if (focused) WidgetsBinding.instance.addPostFrameCallback((_) {
                  final justClosed = _closedAt != null &&
                      DateTime.now().difference(_closedAt!).inMilliseconds < 150;
                  if (mounted && widget.focusNode.hasFocus && !menu.isOpen && !justClosed) menu.open();
                });
              },
              onPressed: menu.open,
              child: SizedBox(width: double.infinity, child: Row(children: [
                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                const Icon(Icons.keyboard_arrow_down, size: 19),
              ])),
            ),
          ),
        )),
        const SizedBox(width: 8),
        IconButton(tooltip: '新建${widget.label}', onPressed: widget.onCreate,
            icon: const Icon(Icons.add, size: 19)),
      ]),
    ]);
  }
}
