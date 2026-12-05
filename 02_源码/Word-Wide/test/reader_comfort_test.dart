import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:english_vocab/src/core/reading_position.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/core/interface_preferences.dart';
import 'package:english_vocab/src/ui/articles_screen.dart';
import 'articles_ui_test.dart' show settle;

void main() {
  late Directory data;
  late String article;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    data = await Directory.systemTemp.createTemp('reader-comfort-');
    await AppServices.init(dataDirectory: data.path);
    await AppServices.dailyBackupStatus;
    Future<void> font(String family, Future<ByteData> data) async {
      await (FontLoader(family)..addFont(data)).load();
    }

    final georgia = File(
        '${Platform.environment['WINDIR'] ?? 'C:/Windows'}/Fonts/georgia.ttf');
    if (await georgia.exists()) {
      await font('Georgia', georgia.readAsBytes().then(ByteData.sublistView));
    }
    final yahei = File(
        '${Platform.environment['WINDIR'] ?? 'C:/Windows'}/Fonts/msyh.ttc');
    if (await yahei.exists()) {
      await font(
          'Microsoft YaHei', yahei.readAsBytes().then(ByteData.sublistView));
    }
    await font(
        'MaterialIcons', rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    article = (await AppServices.articles.create(
            'Small rituals, better days',
            'We discover small moments of calm in the middle of busy days. A quiet morning, a warm cup of tea, and a few pages of a book can help us begin again.\n\n'
                'Reading is an invitation to slow down. When we give a sentence our full attention, familiar words can reveal something new. We do not need to understand every detail at once.\n\n'
                'A comfortable place makes a difference. Soft light and a little space around the words allow the mind to settle. Learning can be a daily pleasure, rather than another task to finish.\n\n'
                'Keep a word that catches your attention. Return to its original sentence tomorrow. Over time, these small encounters become a language of your own.'))
        .id;
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await data.delete(recursive: true);
  });
  setUp(() async {
    await AppServices.interfacePrefs.set('article_vocab_collapsed', true);
    await AppServices.interfacePrefs.set('article_list_collapsed', true);
    await AppServices.interfacePrefs.set('reader_paper', 'cream');
    await AppServices.interfacePrefs.set('reader_mode', 'light');
    await ReadingPositions(AppServices.db)
        .write('article:$article', {'offset': 0, 'preview': true});
  });

  for (final width in [430.0, 1000.0, 1500.0]) {
    testWidgets(
        'mouse selection keeps editor and preview geometry stable at $width',
        (t) async {
      t.view.physicalSize = Size(width, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(MaterialApp(
          theme: ThemeData(fontFamily: 'Microsoft YaHei'),
          home: ArticlesScreen(initialArticleId: article)));
      await settle(t);
      Future<void> drag(Finder editable) async {
        await t.ensureVisible(editable);
        await settle(t);
        final render = t.state<EditableTextState>(editable).renderEditable;
        final before = render.localToGlobal(Offset.zero);
        final size = render.size;
        Offset caret(int offset) => render.localToGlobal(
            render.getLocalRectForCaret(TextPosition(offset: offset)).center);
        final pointer = await t.startGesture(caret(3),
            kind: PointerDeviceKind.mouse, buttons: kPrimaryMouseButton);
        await pointer.moveTo(caret(8));
        await t.pump();
        await t.pump(); // includes any post-frame panel changes
        expect(render.localToGlobal(Offset.zero), before);
        expect(render.size, size);
        expect(
            find.byKey(const ValueKey('article-format-sidebar')), findsNothing);
        await pointer.moveTo(caret(16));
        await pointer.up();
        await t.pump();
        expect(render.localToGlobal(Offset.zero), before);
        expect(render.size, size);
        final selection = t.widget<EditableText>(editable).controller.selection;
        expect(selection.start, 3);
        expect(selection.end, 16);
      }

      // Use real mouse drag in preview, then in the editable article.
      final preview = find.byType(EditableText).first;
      await drag(preview);
      t
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .jumpTo(0);
      await settle(t);
      await t.tap(find.text('编辑'));
      await settle(t);
      final body = find.descendant(
          of: find.byKey(const ValueKey('article-body-editor')),
          matching: find.byType(EditableText));
      await drag(body);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    });
  }

  testWidgets(
      'paper and night mode persist, preserve source, and render in focus',
      (t) async {
    t.view.physicalSize = const Size(1280, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final shot = GlobalKey();
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Microsoft YaHei'),
        home: RepaintBoundary(
            key: shot, child: ArticlesScreen(initialArticleId: article))));
    await settle(t);
    final original =
        (await t.runAsync(() => AppServices.articles.get(article)))!.body;
    Future<void> screenshot(String name) async {
      await t.runAsync(() async {
        final boundary =
            shot.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('qa').create(recursive: true);
        await File('qa/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await screenshot('reader-warm');
    final paper = find.byKey(const ValueKey('reader-paper'));
    final dayColor = t.widget<Container>(paper).decoration as BoxDecoration;
    await t.tap(find.byKey(const ValueKey('reader-paper-sage')));
    await settle(t);
    expect((t.widget<Container>(paper).decoration as BoxDecoration).color,
        isNot(dayColor.color));
    await t.tap(find.byKey(const ValueKey('reader-brightness')));
    await settle(t);
    expect(Theme.of(t.element(paper)).brightness, Brightness.dark);
    expect(find.byTooltip('切换到日间阅读'), findsOneWidget);
    await screenshot('reader-night');
    final restored = InterfacePreferences(AppServices.db);
    await t.runAsync(restored.load);
    expect(restored.text('reader_paper', ''), 'sage');
    expect(restored.text('reader_mode', ''), 'dark');
    final scroll = t.widget<CustomScrollView>(find.byType(CustomScrollView));
    scroll.controller!.jumpTo(0);
    await settle(t);
    await t.tap(find.byTooltip('专注模式'));
    await settle(t);
    expect(find.byKey(const ValueKey('reader-brightness')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('reader-paper-cream')));
    await settle(t);
    expect(find.byKey(const ValueKey('reader-paper')), findsOneWidget);
    await screenshot('reader-focus');
    expect((await t.runAsync(() => AppServices.articles.get(article)))!.body,
        original);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
}
