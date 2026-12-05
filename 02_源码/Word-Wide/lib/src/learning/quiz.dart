import 'dart:math';

/// 四选一题目。恰好一个正确项，干扰项来自其它词的释义。
class QuizQuestion {
  final String wordId;
  final String headword;
  final List<QuizOption> options;

  QuizQuestion({
    required this.wordId,
    required this.headword,
    required this.options,
  });

  QuizOption get correct => options.firstWhere((o) => o.isCorrect);
}

class QuizOption {
  final String id;
  final String text;
  final bool isCorrect;

  const QuizOption(
      {required this.id, required this.text, required this.isCorrect});
}

class QuizBuilder {
  final Random _rng;

  QuizBuilder([int? seed]) : _rng = Random(seed);

  /// [entries]：题目项（wordId, headword, 正确释义）。
  /// [distractors]：可供选择的其它释义池（不含正确项自身）。
  List<QuizQuestion> build(List<QuizEntry> entries, List<String> distractors,
      {Map<String, List<String>> preferredByWord = const {}}) {
    final unique = distractors
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    final questions = <QuizQuestion>[];
    for (final e in entries) {
      final answer = e.gloss.trim();
      if (answer.isEmpty) continue;
      final pool =
          unique.where((d) => d.toLowerCase() != answer.toLowerCase()).toList();
      final normalized = <String>{};
      pool.removeWhere((d) => !normalized.add(d.toLowerCase()));
      if (pool.length < 3) continue;
      final poolSet = pool.toSet();
      final preferred = (preferredByWord[e.wordId] ?? const <String>[])
          .map((s) => s.trim())
          .where(poolSet.contains)
          .toSet()
          .toList();
      final wrong = _pick(preferred, 3);
      if (wrong.length < 3) {
        wrong.addAll(_pick(
            pool.where((s) => !wrong.contains(s)).toList(), 3 - wrong.length));
      }
      final opts = [
        QuizOption(id: 'c', text: answer, isCorrect: true),
        for (var i = 0; i < wrong.length; i++)
          QuizOption(id: 'd$i', text: wrong[i], isCorrect: false),
      ]..shuffle(_rng);
      questions.add(
          QuizQuestion(wordId: e.wordId, headword: e.headword, options: opts));
    }
    return questions;
  }

  List<String> _pick(List<String> pool, int n) {
    if (pool.length <= n) return [...pool];
    final copy = [...pool]..shuffle(_rng);
    return copy.take(n).toList();
  }
}

class QuizEntry {
  final String wordId;
  final String headword;
  final String gloss;

  const QuizEntry(
      {required this.wordId, required this.headword, required this.gloss});
}
