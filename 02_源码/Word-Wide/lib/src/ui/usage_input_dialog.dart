import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class UsageInputDialog extends StatefulWidget {
  const UsageInputDialog({super.key, required this.title});
  final String title;
  @override
  State<UsageInputDialog> createState() => _UsageInputDialogState();
}

class _UsageInputDialogState extends State<UsageInputDialog> {
  final _text = TextEditingController();
  static const _style =
      TextStyle(fontFamily: 'Microsoft YaHei', fontSize: 16, height: 1.6);
  void _submit() {
    if (_text.value.composing.isValid && !_text.value.composing.isCollapsed)
      return;
    if (_text.text.trim().isNotEmpty) Navigator.pop(context, _text.text.trim());
  }

  void _newline() {
    final selection = _text.selection;
    final start = selection.isValid ? selection.start : _text.text.length;
    final end = selection.isValid ? selection.end : _text.text.length;
    _text.value = TextEditingValue(
        text: _text.text.replaceRange(start, end, '\n'),
        selection: TextSelection.collapsed(offset: start + 1));
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter): _submit,
            const SingleActivator(LogicalKeyboardKey.numpadEnter): _submit,
            const SingleActivator(LogicalKeyboardKey.enter, shift: true):
                _newline,
            const SingleActivator(LogicalKeyboardKey.numpadEnter, shift: true):
                _newline,
          },
          child: AlertDialog(
              title: Text(widget.title, style: _style.copyWith(fontSize: 22)),
              content: SizedBox(
                  width: 480,
                  child: TextField(
                      controller: _text,
                      autofocus: true,
                      minLines: 3,
                      maxLines: 8,
                      style: _style,
                      decoration: const InputDecoration(
                          hintStyle: _style,
                          hintText: '输入用法，Enter 添加，Shift＋Enter 换行'))),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消', style: _style)),
                FilledButton(
                    onPressed: _submit, child: const Text('添加', style: _style)),
              ]));
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }
}
