import 'dart:isolate';

import '../core/definition_parts.dart';

/// A persistent read-only worker keeps 400k dictionary entries off the UI thread.
class DictionaryIndex {
  DictionaryIndex._(this._port, this._worker);
  final SendPort _port;
  final Isolate _worker;
  static Future<DictionaryIndex> create(Map<String, dynamic> entries) async {
    final ready = ReceivePort();
    final worker = await Isolate.spawn(_run, (ready.sendPort, entries));
    final port = await ready.first as SendPort;
    ready.close();
    return DictionaryIndex._(port, worker);
  }

  Future<List<({String word, String gloss})>> search(List<String> terms) async {
    final reply = ReceivePort();
    _port.send((reply.sendPort, terms));
    try {
      return (await reply.first as List).cast<({String word, String gloss})>();
    } finally {
      reply.close();
    }
  }

  void dispose() => _worker.kill(priority: Isolate.immediate);
  static void _run((SendPort, Map<String, dynamic>) input) {
    final rows = [
      for (final entry in input.$2.entries)
        (word: entry.key, gloss: (entry.value as List).first as String),
    ];
    rows.sort((a, b) => a.word.compareTo(b.word));
    final requests = ReceivePort();
    input.$1.send(requests.sendPort);
    requests.listen((message) {
      final (SendPort reply, List<String> terms) = message;
      final exact = <({String word, String gloss})>[];
      final prefix = <({String word, String gloss})>[];
      final translation = <({String word, String gloss})>[];
      final other = <({String word, String gloss})>[];
      final query = terms.join(' ');
      for (final row in rows) {
        final name = row.word.toLowerCase();
        if (name == query) {
          exact.add(row);
          continue;
        }
        if (name.startsWith(query) && terms.every(name.contains)) {
          if (prefix.length < 60) prefix.add(row);
        } else if (terms.every(
          (t) => name.contains(t) || row.gloss.toLowerCase().contains(t),
        )) {
          final exactMeaning = definitionParts('', row.gloss).any(
            (part) => part.gloss
                .split(RegExp(r'[；;，,\n]'))
                .any((m) => m.trim() == query),
          );
          if (exactMeaning && translation.length < 60) {
            translation.add(row);
          } else if (other.length < 60) {
            other.add(row);
          }
        }
      }
      reply.send(
        [...exact, ...prefix, ...translation, ...other].take(60).toList(),
      );
    });
  }
}
