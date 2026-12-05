import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/learning/srs.dart';

void main() {
  test('新词评价 simple/easy 后进入复习状态且生成到期时间', () {
    final scheduler = SimpleSrsScheduler();
    final result = scheduler.review(SrsState(), 'good', isNew: true);
    expect(result.cardState, 'reviewing');
    expect(result.dueAt, greaterThan(DateTime.now().millisecondsSinceEpoch));
  });

  test('忘记(again)重置间隔并增加 lapse', () {
    final scheduler = SimpleSrsScheduler();
    final current =
        SrsState(intervalDays: 10, ease: 2.5, repetitions: 3, lapses: 1);
    final result = scheduler.review(current, 'again', isNew: false);
    expect(result.state.intervalDays, closeTo(10 / 1440, .000001));
    expect(result.state.lapses, 2);
    expect(result.state.repetitions, 0);
    expect(result.cardState, 'learning');
  });

  test('掌握度阈值：连续 good 三次进入 mastered', () {
    final scheduler = SimpleSrsScheduler();
    var s = SrsState();
    s = scheduler.review(s, 'good', isNew: true).state;
    s = scheduler.review(s, 'good', isNew: false).state;
    final result = scheduler.review(s, 'good', isNew: false);
    expect(result.cardState, 'mastered');
  });
}
