import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/ui/article_reading_text.dart';

void main() {
  testWidgets(
    'selection toolbar exposes all real article actions and preserves exact range',
    (t) async {
      t.view.physicalSize = const Size(1400, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      String? action;
      TextSelection? selected;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArticleReadingText(
              body: 'A rich vocabulary helps.',
              font: 18,
              anchors: const [],
              onWord: (_, __) {},
              onSelection: (_) {},
              onAction: (a, s) {
                action = a;
                selected = s;
              },
            ),
          ),
        ),
      );
      await t.tap(find.byType(SelectableText).first);
      await t.pump();
      final state = t.state<EditableTextState>(find.byType(EditableText));
      state.userUpdateTextEditingValue(
        const TextEditingValue(
          text: 'A rich vocabulary helps.',
          selection: TextSelection(baseOffset: 7, extentOffset: 17),
        ),
        SelectionChangedCause.longPress,
      );
      await t.pump();
      state.showToolbar();
      await t.pumpAndSettle();
      expect(find.text('查词'), findsOneWidget);
      expect(find.text('添加／关联单词'), findsOneWidget);
      expect(find.text('关联已有词条'), findsNothing);
      expect(find.text('添加到此处单词用法'), findsNothing);
      expect(find.text('添加到此处词族用法'), findsNothing);
      await t.tap(find.text('添加／关联单词'));
      expect(action, 'new');
      expect(selected, const TextSelection(baseOffset: 7, extentOffset: 17));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );
}
