import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/app.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/stats_screen.dart';
import 'package:english_vocab/src/ui/workspace_frame.dart';

import 'articles_ui_test.dart' show settle;

void main() {
  late Directory data;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    data = await Directory.systemTemp.createTemp('instant-navigation-');
    await AppServices.init(dataDirectory: data.path);
    await AppServices.dailyBackupStatus;
    await AppServices.db.rawInsert(
      "INSERT OR REPLACE INTO user_settings(key,value) VALUES ('home_setup_seen','1')",
    );
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await data.delete(recursive: true);
  });

  testWidgets(
    'named and direct routes are immediate in light and dark themes',
    (t) async {
      t.view.physicalSize = const Size(1500, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(const VocabApp());
      await settle(t);
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      for (final mode in ['light', 'dark']) {
        await t.runAsync(
          () => AppServices.interfacePrefs.set('reader_mode', mode),
        );
        await t.pump();
        nav.pushNamed('/stats');
        await t.pump();
        final route =
            ModalRoute.of(t.element(find.byType(StatsScreen)))! as PageRoute;
        expect(route.transitionDuration, Duration.zero);
        expect(route.reverseTransitionDuration, Duration.zero);
        expect(route.animation!.status, AnimationStatus.completed);
        final theme = Theme.of(t.element(find.byType(StatsScreen)));
        final child = Container();
        for (final platform in TargetPlatform.values) {
          final builder = theme.pageTransitionsTheme.builders[platform]!;
          expect(builder.transitionDuration, Duration.zero);
          expect(builder.reverseTransitionDuration, Duration.zero);
          expect(
            identical(
              builder.buildTransitions(
                route,
                t.element(find.byType(StatsScreen)),
                const AlwaysStoppedAnimation<double>(0),
                const AlwaysStoppedAnimation<double>(0),
                child,
              ),
              child,
            ),
            isTrue,
          );
        }
        await settle(t);
        nav.pop();
        await t.pump();
        final direct = MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/instant-detail'),
          builder: (_) => const Scaffold(body: Text('instant-detail-content')),
        );
        nav.push(direct);
        await t.pump();
        expect(find.text('instant-detail-content'), findsOneWidget);
        expect(direct.transitionDuration, Duration.zero);
        expect(direct.reverseTransitionDuration, Duration.zero);
        expect(direct.animation!.status, AnimationStatus.completed);
        nav.pop();
        await t.pump();
        expect(find.text('instant-detail-content'), findsNothing);
        await settle(t);
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await settle(t);
    },
  );

  testWidgets('rapid back forward and branching do not wait for a transition', (
    t,
  ) async {
    t.view.physicalSize = const Size(1500, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const VocabApp());
    await settle(t);
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    final history = t
        .widget<WorkspaceFrame>(find.byType(WorkspaceFrame))
        .navigation;
    MaterialPageRoute<void> page(String name) => MaterialPageRoute<void>(
      settings: RouteSettings(name: name),
      builder: (_) => Scaffold(body: Text(name)),
    );
    nav.push(page('/fast-a'));
    await t.pump();
    nav.push(page('/fast-b'));
    await t.pump();
    for (var i = 0; i < 5; i++) {
      await history.back();
      await t.pump();
      expect(find.text('/fast-a'), findsOneWidget);
      expect(find.text('/fast-b'), findsNothing);
      expect(history.canGoForward, isTrue);
      history.forward();
      await t.pump();
      expect(find.text('/fast-b'), findsOneWidget);
      expect(history.canGoForward, isFalse);
    }
    await history.back();
    await t.pump();
    nav.push(page('/new-branch'));
    await t.pump();
    expect(history.canGoForward, isFalse);
    expect(find.text('/new-branch'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
}
