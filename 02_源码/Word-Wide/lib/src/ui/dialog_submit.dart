import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Multi-step editors own Enter navigation instead of the generic submit shortcut.
class DialogStepScope extends StatelessWidget {
  const DialogStepScope({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

/// Enter submits the active input dialog; multiline editors keep Enter for
/// newlines and use Ctrl+Enter to submit. Disabled actions remain disabled.
class DialogSubmitScope extends StatefulWidget {
  const DialogSubmitScope({super.key, required this.child});
  final Widget child;
  @override
  State<DialogSubmitScope> createState() => _DialogSubmitScopeState();
}

class _DialogSubmitScopeState extends State<DialogSubmitScope> {
  bool _pending = false;
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_handle);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_handle);
    super.dispose();
  }

  KeyEventResult _handle(KeyEvent event) {
    if (event is! KeyDownEvent ||
        (event.logicalKey != LogicalKeyboardKey.enter &&
            event.logicalKey != LogicalKeyboardKey.numpadEnter))
      return KeyEventResult.ignored;
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus == null) return KeyEventResult.ignored;
    if (focus.findAncestorWidgetOfExactType<DialogStepScope>() != null) {
      return KeyEventResult.ignored;
    }
    final editor = focus.findAncestorWidgetOfExactType<EditableText>();
    final dialog = focus.findAncestorWidgetOfExactType<AlertDialog>();
    if (editor == null ||
        dialog == null ||
        !editor.controller.value.composing.isCollapsed)
      return KeyEventResult.ignored;
    if (editor.maxLines != 1 && !HardwareKeyboard.instance.isControlPressed)
      return KeyEventResult.ignored;
    VoidCallback? submit;
    void findSubmit(Widget widget) {
      if (widget is FilledButton) submit = widget.onPressed;
      if (widget is ElevatedButton) submit = widget.onPressed;
      if (widget is TextButton &&
          submit == null &&
          widget.child is Text &&
          const ['保存', '添加', '确认', '确定', '创建', '导入', '应用', '完成']
              .contains((widget.child as Text).data)) {
        submit = widget.onPressed;
      }
    }

    for (final action in dialog.actions ?? <Widget>[]) {
      findSubmit(action);
    }
    if (submit == null) return KeyEventResult.ignored;
    if (!_pending) {
      _pending = true;
      submit!();
      WidgetsBinding.instance.addPostFrameCallback((_) => _pending = false);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
