import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Selection menus have their own explicit type style, independent of selected text.
Widget selectionMenu({
  required BuildContext context,
  required TextSelectionToolbarAnchors anchors,
  required List<ContextMenuButtonItem> buttonItems,
}) {
  if (defaultTargetPlatform != TargetPlatform.windows &&
      defaultTargetPlatform != TargetPlatform.linux) {
    return AdaptiveTextSelectionToolbar.buttonItems(
        anchors: anchors, buttonItems: buttonItems);
  }
  return AdaptiveTextSelectionToolbar(anchors: anchors, children: [
    for (final item in buttonItems)
      DesktopTextSelectionToolbarButton(
          onPressed: item.onPressed,
          child: Text(
              AdaptiveTextSelectionToolbar.getButtonLabel(context, item),
              style: TextStyle(
                  fontFamily: 'Microsoft YaHei',
                  fontFamilyFallback: const ['微软雅黑', 'Segoe UI'],
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  fontStyle: FontStyle.normal,
                  decoration: TextDecoration.none,
                  color: Theme.of(context).colorScheme.onSurface)))
  ]);
}
