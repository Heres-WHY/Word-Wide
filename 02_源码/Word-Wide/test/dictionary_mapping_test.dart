import 'package:english_vocab/src/import_export/wordbook_importer.dart';
import 'package:english_vocab/src/ui/dictionary_mapping_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('字段映射识别中文表头并允许跳过例句', (tester) async {
    List<ImportRow>? mapped;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return TextButton(
            onPressed: () async {
              mapped = await chooseImportFields(
                  context,
                  [
                    const ImportRow({
                      '词条': 'apple',
                      '中文释义': '苹果',
                      '英文例句': 'An apple fell.',
                    }),
                  ],
                  dictionary: true);
            },
            child: const Text('打开'),
          );
        }),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final exampleField = find.byKey(const ValueKey('import-field-example'));
    await tester.ensureVisible(exampleField);
    await tester.tap(exampleField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('不导入').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('预览匹配'));
    await tester.pumpAndSettle();
    expect(mapped!.single.fields, {'word': 'apple', 'meaning': '苹果'});
  });
}
