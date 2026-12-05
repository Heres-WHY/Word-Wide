import 'dart:ui' show FrameTiming;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../lib/main.dart' as app;
import '../lib/src/core/performance_probe.dart';
import '../lib/src/core/services.dart';
import '../lib/src/ui/word_detail_screen.dart';
import '../lib/src/ui/learning_screen.dart';

Future<void> main(List<String> args) async {
  final output =
      args.firstWhere((a) => a.startsWith('--perf-output=')).substring(14);
  try {
    await runBenchmark(args);
  } catch (e, st) {
    File(output + '.error').writeAsStringSync('$e\n$st');
    exit(1);
  }
}

Future<void> runBenchmark(List<String> args) async {
  if (!PerformanceProbe.enabled ||
      !args.any((a) => a.startsWith('--data-dir='))) {
    throw StateError(
        'Benchmark requires opt-in and an isolated data directory.');
  }
  WidgetsFlutterBinding.ensureInitialized();
  WidgetsBinding.instance.addTimingsCallback(PerformanceProbe.timings);
  final records = <Map<String, Object?>>[];
  Future<void> record(String label, String page, VoidCallback action,
      {bool cached = false}) async {
    PerformanceProbe.begin(page);
    final rss = ProcessInfo.currentRss;
    action();
    if (cached) PerformanceProbe.content(page);
    String? error;
    try {
      await PerformanceProbe.ready!.future.timeout(const Duration(seconds: 25));
    } catch (e) {
      error = e.toString();
    }
    await Future<void>.delayed(const Duration(milliseconds: 650));
    final sql = List<Map<String, Object?>>.of(PerformanceProbe.sql);
    final frames = List<FrameTiming>.of(PerformanceProbe.frames);
    double maxMs(Iterable<Duration> ds) => ds.fold(0.0,
        (a, b) => a > b.inMicroseconds / 1000 ? a : b.inMicroseconds / 1000);
    final data = <String, Object?>{
      'operation': label,
      'mode': kReleaseMode
          ? 'release'
          : kProfileMode
              ? 'profile'
              : 'debug',
      'route_ms': PerformanceProbe.routeMs,
      'first_framework_paint_ms': PerformanceProbe.firstPaintMs,
      'content_painted_ms': PerformanceProbe.contentMs,
      'sql_count': sql.length,
      'sql_ms': sql.fold<double>(0.0, (double a, b) => a + (b['ms'] as num)),
      'sql': sql,
      'ui_max_ms': maxMs(frames.map((f) => f.buildDuration)),
      'raster_max_ms': maxMs(frames.map((f) => f.rasterDuration)),
      'frames': frames
          .map((f) => {
                'ui_ms': f.buildDuration.inMicroseconds / 1000,
                'raster_ms': f.rasterDuration.inMicroseconds / 1000
              })
          .toList(),
      'rss_before': rss,
      'rss_after': ProcessInfo.currentRss,
      'stages': Map.of(PerformanceProbe.milestones),
      if (error != null) 'error': error,
    };
    records.add(data);
    File(args.firstWhere((a) => a.startsWith('--perf-output=')).substring(14))
        .writeAsStringSync(jsonEncode(records));
  }

  PerformanceProbe.begin('home');
  await app.main(args);
  await PerformanceProbe.ready!.future.timeout(const Duration(seconds: 30));
  await Future<void>.delayed(const Duration(milliseconds: 650));
  records.add({
    'operation': 'startup',
    'mode': kReleaseMode ? 'release' : 'profile',
    'first_framework_paint_ms': PerformanceProbe.firstPaintMs,
    'content_painted_ms': PerformanceProbe.contentMs,
    'sql_count': PerformanceProbe.sql.length,
    'sql': List.of(PerformanceProbe.sql),
    'rss_after': ProcessInfo.currentRss
  });
  await AppServices.dailyBackupStatus;
  final nav = PerformanceProbe.navigator!;
  final words = await AppServices.words.search('', personalOnly: true);
  for (var pass = 0; pass < 3; pass++) {
    for (final route in [
      'vocabulary',
      'learning',
      'wordbooks',
      'articles',
      'stats'
    ]) {
      nav.popUntil((r) => r.isFirst);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await record('$pass:home->$route', route, () => nav.pushNamed('/$route'));
      if (route == 'vocabulary' && words.isNotEmpty) {
        await record(
            '$pass:vocabulary->detail',
            'detail',
            () => nav.push(MaterialPageRoute<void>(
                builder: (_) => WordDetailScreen(word: words.first))));
        await record('$pass:detail->vocabulary', 'vocabulary', () => nav.pop(),
            cached: true);
      }
      if (route == 'learning') {
        await record(
            '$pass:learning->quiz',
            'quiz',
            () => nav.push(
                MaterialPageRoute<void>(builder: (_) => const QuizScreen())));
      }
    }
  }
  final output =
      args.firstWhere((a) => a.startsWith('--perf-output=')).substring(14);
  await File(output)
      .writeAsString(const JsonEncoder.withIndent('  ').convert(records));
  exit(0);
}
