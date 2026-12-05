import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/ui/workspace_frame.dart';

void main() {
  testWidgets('sidebar visits support back, forward, branching and details',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final navigation = WorkspaceNavigation();
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      navigatorObservers: [navigation],
      builder: (_, child) => WorkspaceFrame(
          navigation: navigation, navigatorKey: key, child: child!),
      home: const Scaffold(body: Text('home-content')),
      routes: {
        '/vocabulary': (_) => const Scaffold(body: Text('vocab-content')),
        '/learning': (_) => const Scaffold(body: Text('learning-content')),
        '/stats': (_) => const Scaffold(body: Text('stats-content')),
      },
    ));
    await tester.pumpAndSettle();
    expect(navigation.canGoBack, isFalse);
    await tester.tap(find.byTooltip('收起导航'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('展开导航'), findsOneWidget);
    expect(find.text('我的词库'), findsNothing);
    await tester.tap(find.byTooltip('展开导航'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的词库'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('今日学习'));
    await tester.pumpAndSettle();
    expect(find.text('learning-content'), findsOneWidget);
    await tester.tap(find.byTooltip('后退（Alt+←）'));
    await tester.pumpAndSettle();
    expect(find.text('vocab-content'), findsOneWidget);
    expect(navigation.canGoForward, isTrue);
    await tester.tap(find.byTooltip('前进（Alt+→）'));
    await tester.pumpAndSettle();
    expect(find.text('learning-content'), findsOneWidget);
    expect(navigation.canGoForward, isFalse);
    key.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('detail-content'))));
    await tester.pumpAndSettle();
    await navigation.back();
    await tester.pumpAndSettle();
    navigation.forward();
    await tester.pumpAndSettle();
    expect(find.text('detail-content'), findsOneWidget);
    await navigation.back();
    await tester.pumpAndSettle();
    await tester.tap(find.text('学习统计'));
    await tester.pumpAndSettle();
    expect(navigation.canGoForward, isFalse);
    expect(find.text('stats-content'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'dialogs never become forward destinations; direct page back works',
      (tester) async {
    final navigation = WorkspaceNavigation();
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      navigatorObservers: [navigation],
      home: const Scaffold(body: Text('home-content')),
      routes: {'/page': (_) => const Scaffold(body: Text('page-content'))},
    ));
    key.currentState!.pushNamed('/page');
    await tester.pumpAndSettle();
    showDialog<void>(
        context: key.currentContext!,
        builder: (_) => const AlertDialog(content: Text('dialog-content')));
    await tester.pumpAndSettle();
    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(navigation.canGoForward, isFalse);
    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(navigation.canGoForward, isTrue);
    navigation.forward();
    await tester.pumpAndSettle();
    expect(find.text('page-content'), findsOneWidget);
  });
}
