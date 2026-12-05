import 'word_label.dart';
import 'workspace_page.dart';
import '../data/repositories/word_repository.dart';
import 'package:flutter/material.dart';
import '../core/services.dart';
import '../data/models.dart';
import 'word_detail_screen.dart';

class RecentWordsScreen extends StatefulWidget {
  const RecentWordsScreen({super.key, required this.studied});
  final bool studied;
  @override
  State<RecentWordsScreen> createState() => _RecentWordsScreenState();
}

class _RecentWordsScreenState extends State<RecentWordsScreen> {
  late final Future<List<Word>> _words = _load();
  String _query = '';
  Future<List<Word>> _load() async {
    final rows = await AppServices.db.rawQuery(widget.studied
        ? "SELECT w.* FROM word w JOIN (SELECT word_id,MAX(reviewed_at) AS last_review FROM review_event WHERE mode != 'quiz' GROUP BY word_id) r ON r.word_id=w.id WHERE w.deleted=0 ORDER BY r.last_review DESC,w.id"
        : "SELECT w.* FROM word w WHERE w.deleted=0 AND ${WordRepository.personalWordPredicate} ORDER BY w.created_at DESC,w.id");
    return rows.map(Word.fromMap).toList();
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
      area: WorkspaceArea.vocabulary,
      compactHeader: true,
      subtitle: '按最近时间查看所有单词',
      title: Text(widget.studied ? '最近学习 · 全部记录' : '最近添加 · 全部记录'),
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
                onChanged: (v) => setState(() => _query = v.toLowerCase()),
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search), hintText: '搜索单词'))),
        Expanded(
            child: FutureBuilder<List<Word>>(
                future: _words,
                builder: (c, s) {
                  if (s.hasError) return Center(child: Text('加载失败：${s.error}'));
                  if (!s.hasData)
                    return const Center(child: CircularProgressIndicator());
                  final words = s.data!
                      .where((w) => w.headword.toLowerCase().contains(_query))
                      .toList();
                  return ListView.builder(
                      itemCount: words.length,
                      itemBuilder: (c, i) => ListTile(
                          title:
                              WordLabel(words[i].headword, wordId: words[i].id),
                          leading: Text('${i + 1}'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) =>
                                      WordDetailScreen(word: words[i])))));
                }))
      ]));
}
