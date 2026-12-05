import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/app.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/wordbooks_screen.dart';
import 'article_workflow_ui_test.dart' show settle;

void main() {
  late Directory dir;
  late String bookFolder, sceneFolder;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('catalog-sidebar-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
    await AppServices.db.rawInsert(
        "INSERT OR REPLACE INTO user_settings(key,value) VALUES('home_setup_seen','1')");
    final b = await AppServices.wordbooks.createWordbook('Filed Book'),
        s = await AppServices.wordbooks.ensureTag('Filed Scene');
    await AppServices.wordbooks.createWordbook('Loose Book');
    await AppServices.wordbooks.ensureTag('Loose Scene');
    bookFolder = await AppServices.catalogFolders.create('book', 'Book Folder');
    sceneFolder =
        await AppServices.catalogFolders.create('scene', 'Scene Folder');
    await AppServices.catalogFolders.move('book', b.id, bookFolder);
    await AppServices.catalogFolders.move('scene', s.id, sceneFolder);
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await settle(t);
  }

  void size(WidgetTester t, Size size) {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  testWidgets(
      'equal sidebar halves replace app navigation, default includes filed items, headers reset both categories',
      (t) async {
    size(t, const Size(1400, 1050));
    await t.pumpWidget(const VocabApp());
    await settle(t);
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    nav.pushNamed('/wordbooks');
    await settle(t);
    final books = find.byKey(const ValueKey('catalog-sidebar-book')),
        scenes = find.byKey(const ValueKey('catalog-sidebar-scene'));
    expect(t.getSize(books).height, closeTo(t.getSize(scenes).height, .1));
    expect(t.getTopLeft(books).dx, t.getTopLeft(scenes).dx);
    expect(t.getTopLeft(scenes).dy, greaterThan(t.getTopLeft(books).dy));
    expect(find.text('搜索词条'), findsOneWidget);
    final sidebar = find.ancestor(of: books, matching: find.byType(Material)).first;
    expect(find.descendant(of: sidebar, matching: find.text('搜索词条')), findsNothing);
    expect(t.getSize(find.byKey(const ValueKey('catalog-all-book'))).height, greaterThanOrEqualTo(48));
    expect(find.byKey(const ValueKey('catalog-count-book')), findsOneWidget);
    expect(find.byKey(const ValueKey('catalog-count-scene')), findsOneWidget);
    expect(find.text('我的词库'), findsOneWidget);
    expect(find.text('工作台'), findsOneWidget);
    expect(find.text('Filed Book'), findsOneWidget);
    expect(find.text('Loose Book'), findsOneWidget);
    await tap(t, find.byKey(ValueKey('catalog-folder-book-$bookFolder')));
    expect(find.text('Filed Book'), findsOneWidget);
    expect(find.text('Loose Book'), findsNothing);
    expect(find.text('Filed Scene'), findsNothing);
    await tap(t, find.byKey(const ValueKey('catalog-all-book')));
    expect(find.text('Filed Book'), findsOneWidget);
    expect(find.text('Loose Book'), findsOneWidget);
    await tap(t, find.byKey(ValueKey('catalog-folder-scene-$sceneFolder')));
    expect(find.text('Filed Scene'), findsOneWidget);
    expect(find.text('Loose Scene'), findsNothing);
    expect(find.text('Filed Book'), findsNothing);
    await tap(t, find.byKey(const ValueKey('catalog-all-scene')));
    expect(find.text('Filed Scene'), findsOneWidget);
    expect(find.text('Loose Scene'), findsOneWidget);
    await tap(t, find.byKey(const ValueKey('toggle-catalog-folders')));
    expect(find.byKey(const ValueKey('catalog-sidebar-book')), findsNothing);
    await tap(t, find.byKey(const ValueKey('toggle-catalog-folders')));
    expect(find.byKey(const ValueKey('catalog-sidebar-book')), findsOneWidget);
    await tap(t, find.byTooltip('主导航'));
    await tap(t, find.widgetWithText(ListTile, '工作台').last);
    expect(find.text('今日概览'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets('short and narrow windows expose folders in a usable drawer',
      (t) async {
    size(t, const Size(710, 350));
    await t.pumpWidget(const MaterialApp(home: WordbooksScreen()));
    await settle(t);
    expect(find.byKey(const ValueKey('catalog-sidebar-book')), findsNothing);
    await tap(t, find.byKey(const ValueKey('toggle-catalog-folders')));
    expect(find.byKey(const ValueKey('catalog-sidebar-book')), findsOneWidget);
    await tap(t, find.byKey(ValueKey('catalog-folder-scene-$sceneFolder')));
    expect(find.text('Filed Scene'), findsOneWidget);
    expect(find.text('Loose Scene'), findsNothing);
    expect(find.byKey(const ValueKey('catalog-sidebar-book')), findsNothing);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
  testWidgets(
      'shared back and forward controls work from the replacement sidebar',
      (t) async {
    size(t, const Size(1400, 1050));
    await t.pumpWidget(const VocabApp());
    await settle(t);
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    nav.pushNamed('/wordbooks');
    await settle(t);
    await tap(t, find.byTooltip('后退（Alt+←）').first);
    expect(find.text('今日概览'), findsOneWidget);
    await tap(t, find.byTooltip('前进（Alt+→）').first);
    expect(find.byType(WordbooksScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('catalog-sidebar-book')), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
}
