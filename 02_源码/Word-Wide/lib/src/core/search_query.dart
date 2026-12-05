class SearchQuery {
  const SearchQuery(this.terms, this.categories);
  final List<String> terms, categories;
  factory SearchQuery.parse(String input,
      {Map<String, String> aliases = const {}}) {
    final terms = <String>[], categories = <String>[];
    final tokens = RegExp(r'''#["“][^"”]+["”]|"[^"]+"|#[^\s#]+|[^\s#]+''')
        .allMatches(input);
    for (final match in tokens) {
      final token = match.group(0)!;
      final category = token.startsWith('#');
      final value = (category ? token.substring(1) : token)
          .replaceAll(RegExp(r'^["“]|["”]$'), '')
          .trim()
          .toLowerCase();
      if (value.isNotEmpty) (category ? categories : terms).add(value);
    }
    List<String> expand(String key, Set<String> seen) {
      if (!aliases.containsKey(key) || seen.contains(key)) return [key];
      final target = aliases[key]!;
      final parsed =
          SearchQuery.parse(target.contains('#') ? target : '#$target');
      return parsed.categories
          .expand((c) => expand(c, {...seen, key}))
          .toList();
    }

    return SearchQuery(
        terms, categories.expand((c) => expand(c, {})).toSet().toList());
  }
}
