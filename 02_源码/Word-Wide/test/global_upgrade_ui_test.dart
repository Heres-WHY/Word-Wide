import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/app.dart';
import 'package:english_vocab/src/core/services.dart';
import 'package:english_vocab/src/ui/stats_screen.dart';
import 'package:english_vocab/src/ui/interface_settings.dart';
import 'articles_ui_test.dart' show settle;

void main() {
  late Directory data;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    data = await Directory.systemTemp.createTemp('global-theme-upgrade-');
    await AppServices.init(dataDirectory: data.path);
    await AppServices.dailyBackupStatus;
    await AppServices.db
        .insert('user_settings', {'key': 'home_setup_seen', 'value': '1'});
  });
  tearDownAll(() async {
    await AppServices.db.close();
    await data.delete(recursive: true);
  });
  testWidgets(
      'six global appearance presets reach statistics and retain two learning sections',
      (t) async {
    t.view.physicalSize = const Size(1500, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const VocabApp());
    await settle(t);
    final navigator = t.state<NavigatorState>(find.byType(Navigator).first);
    navigator.pushNamed('/settings');
    await settle(t);
    expect(find.byType(InterfaceSettingsPanel), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('appearance-settings')));
    await t.tap(find.byKey(const ValueKey('appearance-settings')));
    await settle(t);
    for (final id in ['cream', 'white', 'sage', 'rose', 'day', 'night']) {
      expect(find.byKey(ValueKey('global-appearance-$id')), findsOneWidget);
    }
    final night = t.widget<ChoiceChip>(
        find.byKey(const ValueKey('global-appearance-night')));
    await t.runAsync(() async {
      night.onSelected!(true);
      await AppServices.interfacePrefs.save();
    });
    await settle(t);
    navigator.pushNamed('/stats');
    await settle(t);
    expect(Theme.of(t.element(find.byType(StatsScreen))).brightness,
        Brightness.dark);
    expect(find.text('单词学习'), findsOneWidget);
    await t.tap(find.text('阅读'));
    await settle(t);
    expect(find.text('阅读学习'), findsOneWidget);
    expect(find.text('阅读热力图'), findsOneWidget);
    expect(find.text('阅读打卡日历'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await settle(t);
  });
}
