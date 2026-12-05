class WikiLinks {
  static final pattern = RegExp(r'\[\[([^\[\]\r\n]+)\]\]');

  static ({String label, String? id}) parse(String raw) {
    final marker = raw.lastIndexOf('|@');
    if (marker > 0) {
      final id = raw.substring(marker + 2).trim();
      if (id.isNotEmpty)
        return (label: raw.substring(0, marker).trim(), id: id);
    }
    return (label: raw.trim(), id: null);
  }

  static String format(String label, String? id) =>
      id == null ? '[[$label]]' : '[[$label|@$id]]';

  static String portable(String markdown) =>
      markdown.replaceAllMapped(pattern, (match) {
        final link = parse(match[1]!);
        return link.id == null ? match[0]! : format(link.label, null);
      });
}
