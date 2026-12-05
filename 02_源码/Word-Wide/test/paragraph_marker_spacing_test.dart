import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/ui/article_typography.dart';

void main() {
  testWidgets(
      'comment markers and multi-digit numbers do not overlap at large text sizes',
      (t) async {
    t.view.physicalSize = const Size(1000, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    for (final font in [18.0, 36.0]) {
      await t.pumpWidget(MaterialApp(
          home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(1.3)),
              child: Scaffold(
                  body: SingleChildScrollView(
                      child: ParagraphNumberGutter(
                          body: List.filled(30, 'Paragraph text.').join('\n'),
                          style:
                              TextStyle(fontSize: font, fontFamily: 'Georgia'),
                          onParagraphMenu: (_, __) {},
                          accessoryBuilder: (i) => SizedBox(
                              key: ValueKey('marker-$i'),
                              width: 22,
                              height: 18),
                          child: SelectableText(
                              List.filled(30, 'Paragraph text.').join('\n'),
                              style: TextStyle(
                                  fontSize: font, fontFamily: 'Georgia'))))))));
      await t.pumpAndSettle();
      for (final index in [0, 9, 28, 29]) {
        final marker = t.getRect(find.byKey(ValueKey('marker-$index')));
        final number = t.getRect(find.text('${index + 1}.'));
        expect(marker.right + 4, lessThanOrEqualTo(number.left));
      }
      expect(t.takeException(), isNull);
    }
  });
}
