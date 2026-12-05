import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/word_detail_notes.dart';

void main() {
  test(
      'legacy notes and usage are presented without deleting or duplicating text',
      () {
    expect(
        combineLegacyWordNotes('note', 'usage'), 'note\n\n### 单词用法库\n\nusage');
    expect(combineLegacyWordNotes('', 'usage'), 'usage');
    expect(combineLegacyWordNotes('note\nusage', 'usage'), 'note\nusage');
    expect(combineLegacyWordNotes('note', ''), 'note');
  });
}
