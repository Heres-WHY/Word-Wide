import 'package:sqflite/sqflite.dart';

/// Mastery is the share of correct submitted quiz answers.
class WordMastery {
  const WordMastery({this.correct = 0, this.wrong = 0});
  final int correct;
  final int wrong;
  int get total => correct + wrong;
  double? get errorRate => total == 0 ? null : wrong / total;
  double? get rate => total == 0 ? null : correct / total;
  String get percentage =>
      rate == null ? '暂无记录' : '${(rate! * 100).toStringAsFixed(1)}%';
  String get band => rate == null
      ? 'unseen'
      : rate! >= .8
          ? 'familiar'
          : rate! >= .5
              ? 'practice'
              : 'focus';
  String get description =>
      total == 0 ? '尚未答题' : '答对 $correct / 已答 $total · 越高越熟练';
}

/// Quiz events include legacy answers; attempts are not added again because
/// each modern attempt already writes one quiz review event atomically.
Future<Map<String, WordMastery>> loadWordMastery(Database db,
    {String? wordId}) async {
  final rows = await db.rawQuery('''
    SELECT word_id,
      SUM(CASE WHEN rating = 'good' THEN 1 ELSE 0 END) AS correct,
      SUM(CASE WHEN rating = 'again' THEN 1 ELSE 0 END) AS wrong
    FROM review_event WHERE mode = 'quiz' AND rating IN ('good', 'again')
    ${wordId == null ? '' : 'AND word_id = ?'} GROUP BY word_id
  ''', wordId == null ? [] : [wordId]);
  return {
    for (final r in rows)
      r['word_id'] as String:
          WordMastery(correct: r['correct'] as int, wrong: r['wrong'] as int)
  };
}
