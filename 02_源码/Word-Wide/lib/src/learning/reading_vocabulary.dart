import '../core/ids.dart';
import '../data/models.dart';
import '../data/repositories/word_repository.dart';

class ReadingCandidate {
  const ReadingCandidate(
      this.word, this.occurrences, this.sentence, this.inLibrary);

  final String word;
  final int occurrences;
  final String sentence;
  final bool inLibrary;
}

class ReadingVocabulary {
  const ReadingVocabulary(this.words);

  final WordRepository words;

  static final _sentence = RegExp(r'[^.!?\r\n]+[.!?]*');
  static final _token = RegExp(r"\b[A-Za-z]+(?:['’][A-Za-z]+|-[A-Za-z]+)*\b");

  Future<List<ReadingCandidate>> analyze(String text) async {
    final occurrences = <String, int>{};
    final sentences = <String, String>{};
    for (final match in _sentence.allMatches(text)) {
      final sentence = match.group(0)!.trim();
      for (final match in _token.allMatches(sentence)) {
        final word = normalizeHeadword(match.group(0)!.replaceAll('’', "'"));
        occurrences.update(word, (count) => count + 1, ifAbsent: () => 1);
        sentences.putIfAbsent(word, () => sentence);
      }
    }
    if (occurrences.isEmpty) return [];
    final existing = (await words.list(personalOnly: true))
        .map((word) => word.normalized)
        .toSet();
    final candidates = [
      for (final entry in occurrences.entries)
        ReadingCandidate(entry.key, entry.value, sentences[entry.key]!,
            existing.contains(entry.key)),
    ];
    candidates.sort((a, b) {
      if (a.inLibrary != b.inLibrary) return a.inLibrary ? 1 : -1;
      final byFrequency = b.occurrences.compareTo(a.occurrences);
      return byFrequency != 0 ? byFrequency : a.word.compareTo(b.word);
    });
    return candidates;
  }

  Future<Word> save(ReadingCandidate candidate,
      {required bool keepSentence,
      String? builtinMeaning,
      String? aiMeaning,
      String aiPartOfSpeech = '',
      String? aiSentenceZh}) async {
    final word = await words.addPersonalWord(candidate.word, source: 'reading');
    final suggested = aiMeaning?.trim() ?? '';
    final hasSuggestion = suggested.isNotEmpty;
    final meaning = hasSuggestion ? suggested : builtinMeaning;
    if (meaning != null && (await words.sensesOf(word.id)).isEmpty) {
      await words.addSense(Sense(
        id: newId(),
        wordId: word.id,
        pos: hasSuggestion ? aiPartOfSpeech.trim() : '',
        gloss: meaning,
        source: hasSuggestion ? 'ai' : 'dictionary',
      ));
    }
    if (!keepSentence ||
        (await words.examplesOf(word.id))
            .any((example) => example.en.trim() == candidate.sentence)) {
      return word;
    }
    final translation = aiSentenceZh?.trim() ?? '';
    await words.addExample(Example(
      id: newId(),
      wordId: word.id,
      en: candidate.sentence,
      zh: translation.isEmpty ? null : translation,
      source: translation.isEmpty ? 'reading' : 'reading_ai',
      addedAt: nowMs(),
    ));
    return word;
  }
}
