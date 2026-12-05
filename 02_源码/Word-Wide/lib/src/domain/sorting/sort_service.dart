import '../../data/models.dart';

/// 排序视图定义。字典序是视图排序，不改变存储关系；自定义方案独立保存。
class SortCriterion {
  final String field; // created_at; other values use normalized. Advanced sorts belong to the vocabulary view.
  final bool descending;

  const SortCriterion(this.field, {this.descending = false});

  factory SortCriterion.lexical({bool descending = false}) =>
      SortCriterion('normalized', descending: descending);
}

class SortService {
  /// 纯函数排序：默认不区分大小写字典序。
  static List<Word> sort(Iterable<Word> words,
      {SortCriterion criterion = const SortCriterion('normalized')}) {
    final list = words.toList();
    if (criterion.field == 'created_at') {
      list.sort(
          (a, b) => _cmp(a.createdAt, b.createdAt, criterion.descending));
    } else {
      list.sort(
          (a, b) => _cmpStr(a.normalized, b.normalized, criterion.descending));
    }
    return list;
  }

  /// 仅显示某字母开头的单词。
  static List<Word> startsWith(Iterable<Word> words, String letter) {
    final l = letter.trim().toLowerCase();
    return words
        .where((w) => w.normalized.startsWith(l))
        .toList()
      ..sort((a, b) => a.normalized.compareTo(b.normalized));
  }

  static int _cmp(int a, int b, bool desc) => desc ? b.compareTo(a) : a.compareTo(b);

  static int _cmpStr(String a, String b, bool desc) =>
      desc ? b.compareTo(a) : a.compareTo(b);
}
