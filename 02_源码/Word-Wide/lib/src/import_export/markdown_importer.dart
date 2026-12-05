import '../core/ids.dart';
import '../data/models.dart';
import '../data/repositories/word_repository.dart';
import '../data/repositories/wordbook_repository.dart';

class MarkdownDocument {
  const MarkdownDocument(
      {required this.filename,
      required this.word,
      required this.markdown,
      this.meaning = '',
      this.pos = '',
      this.tags = const []});
  final String filename, word, markdown, meaning, pos;
  final List<String> tags;

  /// Retains the complete source. Supports simple YAML scalars and tag lists;
  /// unfamiliar metadata remains visible in the imported Markdown.
  static MarkdownDocument parse(String filename, String source) {
    final text = source.replaceFirst(RegExp(r'^\uFEFF'), '');
    final metadata = <String, String>{};
    final tagList = <String>[];
    final front =
        RegExp(r'^---\r?\n([\s\S]*?)\r?\n---(?:\r?\n|$)').firstMatch(text);
    if (front != null) {
      var tags = false;
      for (final line in front[1]!.split('\n')) {
        final field =
            RegExp(r'^([\w-]+):\s*(.*)$').firstMatch(line.trimRight());
        if (field != null) {
          final key = field[1]!.toLowerCase();
          metadata[key] =
              field[2]!.trim().replaceAll(RegExp(r"""^['"]|['"]$"""), '');
          tags = key == 'tags';
        } else if (tags && line.trimLeft().startsWith('- ')) {
          tagList.add(line
              .trim()
              .substring(2)
              .trim()
              .replaceAll(RegExp(r"""^['"]|['"]$"""), ''));
        }
      }
      tagList.addAll((metadata['tags'] ?? '')
          .replaceAll(RegExp(r"""[\[\]'"]"""), '')
          .split(RegExp(r'[,;，；]'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty));
    }
    final body = front == null ? text : text.substring(front.end);
    final stem = filename
        .replaceAll('\\', '/')
        .split('/')
        .last
        .replaceFirst(RegExp(r'\.md$', caseSensitive: false), '');
    final title =
        RegExp(r'^#\s+(.+)$', multiLine: true).firstMatch(body)?[1]?.trim();
    final word = metadata['word'] ?? metadata['headword'] ?? title ?? stem;
    if (word.trim().isEmpty || text.trim().isEmpty) {
      throw const FormatException('空白文件或缺少单词名称');
    }
    return MarkdownDocument(
        filename: filename,
        word: word.trim(),
        markdown: text.trim(),
        meaning: metadata['meaning'] ?? metadata['gloss'] ?? '',
        pos: metadata['pos'] ?? metadata['part_of_speech'] ?? '',
        tags: tagList.toSet().toList());
  }
}

class MarkdownImportResult {
  int added = 0, existing = 0, skipped = 0;
  final errors = <String>[];
}

class MarkdownImporter {
  MarkdownImporter(this.words, this.books);
  final WordRepository words;
  final WordbookRepository books;

  Future<MarkdownImportResult> import(List<MarkdownDocument> documents) async {
    final result = MarkdownImportResult();
    for (final doc in documents) {
      try {
        final existing =
            await words.findByNormalized(normalizeHeadword(doc.word));
        final word = await words.addPersonalWord(doc.word);
        final note = await words.noteOf(word.id);
        var changed = false;
        if (!note.markdown.contains(doc.markdown)) {
          await words.saveNote(
              word.id,
              note.markdown.trim().isEmpty
                  ? doc.markdown
                  : '${note.markdown}\n\n---\n\n${doc.markdown}');
          changed = true;
        }
        if (doc.meaning.isNotEmpty &&
            !(await words.sensesOf(word.id))
                .any((s) => s.gloss == doc.meaning && s.pos == doc.pos)) {
          await words.addSense(Sense(
              id: newId(),
              wordId: word.id,
              pos: doc.pos,
              gloss: doc.meaning,
              source: 'manual'));
          changed = true;
        }
        for (final name in doc.tags) {
          final tag = await books.ensureTag(name);
          await books.tagWord(word.id, tag.id);
        }
        if (existing == null) {
          result.added++;
        } else if (changed) {
          result.existing++;
        } else {
          result.skipped++;
        }
      } catch (error) {
        result.errors.add('${doc.filename}: $error');
      }
    }
    return result;
  }
}
