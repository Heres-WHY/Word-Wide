import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/interface_preferences.dart';
import 'package:english_vocab/src/data/repositories/article_repository.dart';
import 'package:english_vocab/src/data/repositories/article_formatting_repository.dart';
import 'package:english_vocab/src/ui/article_typography.dart';
import 'test_db.dart';

void main() {
  test(
      'preferences persist, disable bindings, reject conflicts, preserve theme and panel widths',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final p = InterfacePreferences(db);
    expect(
        p.validate(
            'add_word', const KeyChord(LogicalKeyboardKey.keyB, control: true)),
        contains('加粗'));
    expect(p.validate('add_word', const KeyChord(LogicalKeyboardKey.keyD)),
        isNotNull);
    await p.assign(
        'add_word', const KeyChord(LogicalKeyboardKey.keyJ, control: true));
    await p.assign('italic', null);
    await p.set('theme_seed', 0xFF008577);
    await p.set('article_list_width', 264.0);
    await p.set('sidebar_collapsed', true);
    await p.set('global_family', 'Segoe UI');
    await p.set('reading_family', 'Times New Roman');
    await p.set('word_family', 'Custom Serif');
    final q = InterfacePreferences(db);
    await q.load();
    expect(q.keyLabel('add_word'), 'Ctrl+J');
    expect(q.chord('italic'), isNull);
    expect(q.themeSeed, 0xFF008577);
    expect(q.sidebarCollapsed, isTrue);
    expect(q.globalFont, 'Segoe UI');
    expect(q.readingFont, 'Times New Roman');
    expect(q.wordFont, 'Custom Serif');
    expect(q.number('article_list_width', 210, 160, 420), 264);
    await q.resetShortcuts();
    expect(q.keyLabel('add_word'), 'Ctrl+D');
  });
  test(
      'local styles toggle, split, rebase, persist independently of original text',
      () async {
    final db = await newTestDb();
    addTearDown(db.close);
    final articles = ArticleRepository(db),
        formats = ArticleFormattingRepository(db);
    var a = await articles.create('Reading', 'alpha beta\n\ngamma');
    await formats.apply(a.id, a.revision, 0, 10, 'alpha beta', 'bold');
    await formats.apply(a.id, a.revision, 6, 10, 'beta', 'bold');
    expect((await formats.list(a.id)).single['text'], 'alpha ');
    await formats.apply(a.id, a.revision, 6, 10, 'beta', 'highlight');
    await formats.apply(a.id, a.revision, 6, 10, 'beta', 'font',
        value: 'Times New Roman');
    expect((await articles.get(a.id))!.body, a.body);
    a = await articles.save(a, a.title, 'New: ${a.body}');
    final rows = await formats.list(a.id);
    expect(rows, hasLength(3));
    expect(rows.where((r) => r['kind'] == 'highlight').single['start_pos'], 11);
    await expectLater(
        formats.apply(a.id, 1, 0, 5, 'alpha', 'italic'), throwsStateError);
    expect((await articles.get(a.id))!.body, 'New: alpha beta\n\ngamma');
  });
  testWidgets('paragraph numbers and rich styles keep exact UTF16 source text',
      (t) async {
    const body = '  α😀\r\n\r\nSecond paragraph\nThird';
    expect(articleParagraphStarts(body), [2, 9, 26]);
    final c = ArticleTextController()..text = body;
    c.setFormats([
      {
        'start_pos': 9,
        'end_pos': 15,
        'text': 'Second',
        'status': 'active',
        'kind': 'bold'
      }
    ]);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => ParagraphNumberGutter(
                    body: body,
                    style: const TextStyle(fontSize: 18),
                    child: TextField(controller: c, maxLines: null))))));
    final context = t.element(find.byType(TextField));
    final span = c.buildTextSpan(context: context, withComposing: false);
    expect(span.toPlainText(), body);
    expect(c.text, body);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    c.dispose();
  });
}
