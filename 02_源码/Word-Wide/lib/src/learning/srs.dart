import 'dart:convert';
import 'dart:math';

/// 间隔重复调度器接口。实现可替换（FSRS / 简单策略）。
abstract class SrsScheduler {
  SrsResult review(SrsState current, String rating, {required bool isNew});

  static const ratings = ['again', 'hard', 'good', 'easy'];
}

class SrsState {
  double intervalDays;
  double ease;
  int repetitions;
  int lapses;

  SrsState({
    this.intervalDays = 0,
    this.ease = 2.5,
    this.repetitions = 0,
    this.lapses = 0,
  });

  Map<String, Object?> toJson() => {
        'interval_days': intervalDays,
        'ease': ease,
        'repetitions': repetitions,
        'lapses': lapses,
      };

  factory SrsState.fromJson(Map<String, Object?> json) => SrsState(
        intervalDays: (json['interval_days'] as num?)?.toDouble() ?? 0,
        ease: (json['ease'] as num?)?.toDouble() ?? 2.5,
        repetitions: (json['repetitions'] as num?)?.toInt() ?? 0,
        lapses: (json['lapses'] as num?)?.toInt() ?? 0,
      );

  String encode() => jsonEncode(toJson());

  static SrsState decode(String? raw) {
    if (raw == null || raw.isEmpty) return SrsState();
    return SrsState.fromJson(jsonDecode(raw) as Map<String, Object?>);
  }
}

class SrsResult {
  final SrsState state;
  final String cardState; // learning | reviewing | mastered
  final int dueAt;

  SrsResult(
      {required this.state, required this.cardState, required this.dueAt});
}

/// 简单可靠的间隔重复策略（SM-2 风格），预留 FSRS 替换接口。
class SimpleSrsScheduler implements SrsScheduler {
  SimpleSrsScheduler({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  static const double minEase = 1.3;
  static const double maxIntervalDays = 365;

  @override
  SrsResult review(SrsState current, String rating, {required bool isNew}) {
    if (!SrsScheduler.ratings.contains(rating)) throw ArgumentError('无效复习评分');
    final s = SrsState(
      intervalDays: current.intervalDays,
      ease: current.ease,
      repetitions: current.repetitions,
      lapses: current.lapses,
    );

    double interval;
    String cardState;
    switch (rating) {
      case 'again':
        s.ease = max(minEase, s.ease - 0.2);
        s.lapses += 1;
        s.repetitions = 0;
        interval = 10 / 1440;
        cardState = 'learning';
        break;
      case 'hard':
        s.ease = max(minEase, s.ease - 0.15);
        s.repetitions += 1;
        interval =
            s.repetitions <= 1 ? 30 / 1440 : max(1.0, s.intervalDays * 1.2);
        cardState = 'reviewing';
        break;
      case 'easy':
        s.ease = min(3.5, s.ease + 0.15);
        s.repetitions += 1;
        interval =
            s.repetitions <= 1 ? 3 : max(3.0, s.intervalDays * s.ease * 1.3);
        cardState = _stateFor(s.repetitions);
        break;
      case 'good':
      default:
        s.repetitions += 1;
        interval = s.repetitions <= 1
            ? 1
            : (s.intervalDays < 1 ? 1 : s.intervalDays * s.ease);
        cardState = _stateFor(s.repetitions);
    }

    s.intervalDays = min(maxIntervalDays, interval);
    final dueAt = _now()
        .add(Duration(minutes: (s.intervalDays * 24 * 60).round()))
        .millisecondsSinceEpoch;
    return SrsResult(state: s, cardState: cardState, dueAt: dueAt);
  }

  String _stateFor(int repetitions) {
    if (repetitions >= 3) return 'mastered';
    if (repetitions >= 1) return 'reviewing';
    return 'learning';
  }
}

/// 学习反馈 -> 中文标签（用于 UI）。
const Map<String, String> ratingLabels = {
  'again': '忘记了',
  'hard': '困难',
  'good': '一般',
  'easy': '简单',
};
