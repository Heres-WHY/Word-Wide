import 'dart:ui' show FrameTiming;
import 'dart:async';
import 'dart:developer';
import 'package:flutter/material.dart';

/// Opt-in diagnostics. Normal builds perform no logging or frame collection.
class PerformanceProbe {
  static const enabled = bool.fromEnvironment('WORD_WIDE_PERF');
  static NavigatorState? navigator;
  static final clock = Stopwatch()..start();
  static String? expected;
  static Completer<void>? ready;
  static int startUs = 0;
  static double? firstPaintMs, contentMs, routeMs;
  static final sql = <Map<String, Object?>>[];
  static final frames = <FrameTiming>[];
  static final milestones = <String, double>{};
  static void begin(String page) {
    if (!enabled) return;
    expected = page;
    ready = Completer<void>();
    startUs = clock.elapsedMicroseconds;
    firstPaintMs = contentMs = routeMs = null;
    sql.clear();
    frames.clear();
    milestones.clear();
    Timeline.instantSync('navigation:$page');
  }

  static double get elapsed => (clock.elapsedMicroseconds - startUs) / 1000;
  static void route(NavigatorState? value) {
    if (!enabled) return;
    navigator = value;
    routeMs ??= elapsed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      firstPaintMs ??= elapsed;
    });
  }

  static void stage(String name) {
    if (enabled) milestones[name] = elapsed;
  }

  static void content(String page) {
    if (!enabled || expected != page || ready?.isCompleted != false) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (expected != page || ready?.isCompleted != false) return;
      contentMs = elapsed;
      ready!.complete();
      Timeline.instantSync('content-painted:$page');
    });
  }

  static void query(String statement, double ms) {
    if (enabled) sql.add({'sql': statement, 'ms': ms});
  }

  static void timings(List<FrameTiming> batch) {
    if (enabled) frames.addAll(batch);
  }
}
