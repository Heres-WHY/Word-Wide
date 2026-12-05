/// Old free notes and word-specific usage are displayed together until the first
/// user edit. The original usage record is retained; nothing is deleted.
String combineLegacyWordNotes(String note, String usage) {
  final extra = usage.trim();
  if (extra.isEmpty || note.contains(extra)) return note;
  if (note.trim().isEmpty) return usage;
  return '${note.trimRight()}\n\n### 单词用法库\n\n$extra';
}
