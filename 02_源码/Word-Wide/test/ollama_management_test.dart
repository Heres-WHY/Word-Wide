import 'package:english_vocab/src/ui/workspace_frame.dart';
import 'package:english_vocab/src/ui/wordbooks_screen.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/reading_screen.dart';
import 'articles_ui_test.dart' show settle;

void main() {
  late Directory dir;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('ollama-management-');
    await AppServices.init(dataDirectory: dir.path);
    await AppServices.dailyBackupStatus;
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await dir.delete(recursive: true);
  });
  testWidgets('management detects local models and saves the shared default',
      (t) async {
    final client = MockClient((request) async => http.Response(
        jsonEncode({
          'models': [
            {'name': 'local-chat'}
          ]
        }),
        200));
    await t
        .pumpWidget(MaterialApp(home: AiManagementScreen(client: client)));
    await settle(t);
    await t.tap(find.text('检测连接'));
    await settle(t);
    expect(find.text('local-chat'), findsOneWidget);
    await t.ensureVisible(find.text('local-chat'));
    await settle(t);
    await t.tap(find.text('local-chat'));
    await settle(t);
    expect(AppServices.interfacePrefs.text('ollama_context_model', ''),
        'local-chat');
    expect(find.text('当前默认'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
    client.close();
  });
  testWidgets(
      'catalog header omits duplicate search and remains usable at different text scales',
      (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    for (final scale in [1.0, 1.3]) {
      final nav = WorkspaceNavigation(), key = GlobalKey<NavigatorState>();
      await t.pumpWidget(MaterialApp(
          key: ValueKey(scale),
          navigatorKey: key,
          navigatorObservers: [nav],
          initialRoute: '/wordbooks',
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: WorkspaceFrame(
                  navigation: nav, navigatorKey: key, child: child!)),
          routes: {
            '/': (_) => const Scaffold(),
            '/wordbooks': (_) => const WordbooksScreen()
          }));
      await settle(t);
      final left = t
          .getCenter(find.byKey(const ValueKey('workspace-header-divider')))
          .dy;
      final catalog =
          t.getCenter(find.byKey(const ValueKey('catalog-header-divider'))).dy;
      expect(catalog, lessThan(left));
      expect(find.text('搜索词条'), findsOneWidget);
      expect(find.byKey(const ValueKey('catalog-count-book')), findsOneWidget);
      expect(find.byKey(const ValueKey('catalog-count-scene')), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    }
  });
}
