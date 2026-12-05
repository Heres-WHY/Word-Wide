import 'package:flutter/material.dart';
import '../core/services.dart';
import '../data/models.dart';
import 'learning_screen.dart';
import 'workspace_page.dart';

class QuizSetupScreen extends StatefulWidget {
  const QuizSetupScreen({super.key});
  @override
  State<QuizSetupScreen> createState() => _QuizSetupScreenState();
}

class _QuizSetupScreenState extends State<QuizSetupScreen> {
  String _scope = 'today';
  String? _book;
  int _count = 20;
  List<Wordbook> _books = [];
  bool _busy = false;
  String? _message;
  @override
  void initState() {
    super.initState();
    _loadBooks();
  }

  Future<void> _loadBooks() async {
    final books = await AppServices.wordbooks.wordbooks();
    if (mounted) setState(() => _books = books);
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final List<Word> words;
      if (_scope == 'today') {
        words = await AppServices.learning.todayWords();
      } else if (_scope == 'new' || _scope == 'review') {
        final ids = (await AppServices.db.rawQuery(
                "SELECT DISTINCT word_id FROM daily_task WHERE date = ? AND kind = ?",
                [await AppServices.learning.todayDate(), _scope]))
            .map((r) => r['word_id'])
            .toSet();
        words = (await AppServices.learning.todayWords())
            .where((w) => ids.contains(w.id))
            .toList();
      } else if (_scope == 'book') {
        if (_book == null) {
          setState(() => _message = '请先选择词书');
          return;
        }
        words = await AppServices.wordbooks.wordsOfWordbook(_book!);
      } else if (_scope == 'wrong') {
        words = [
          for (final item in await AppServices.learning.wrongWords()) item.word
        ];
      } else if (_scope == 'learned') {
        final rows = await AppServices.db.rawQuery(
            'SELECT w.* FROM word w JOIN study_card c ON c.word_id = w.id WHERE w.deleted = 0 AND c.last_reviewed_at IS NOT NULL');
        words = rows.map(Word.fromMap).toList();
      } else {
        words = await AppServices.words.search('', personalOnly: true);
      }
      final questions = await AppServices.learning.buildQuiz(words);
      if (!mounted) return;
      if (questions.isEmpty) {
        setState(() => _message = '该范围暂时没有可检测词条。需要词条释义及至少三个不同的干扰释义。');
        return;
      }
      await Navigator.push(
          context,
          MaterialPageRoute<void>(
              builder: (_) => QuizScreen(words: words, questionLimit: _count)));
    } catch (error) {
      if (mounted) setState(() => _message = '读取检测范围失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
        area: WorkspaceArea.study,
        title: const Text('自由检测'),
        subtitle: '选择范围与题量，按自己的节奏练习',
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Align(alignment: Alignment.topLeft, child: ConstrainedBox(
            key: const ValueKey('free-quiz-form'), constraints: const BoxConstraints(maxWidth: 640), child: Card(
              child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DropdownButtonFormField<String>(
                            initialValue: _scope,
                            decoration:
                                const InputDecoration(labelText: '检测范围'),
                            items: const [
                              DropdownMenuItem(
                                  value: 'today', child: Text('今日全部单词')),
                              DropdownMenuItem(
                                  value: 'new', child: Text('今日新词')),
                              DropdownMenuItem(
                                  value: 'review', child: Text('今日复习词')),
                              DropdownMenuItem(
                                  value: 'personal', child: Text('我的词库')),
                              DropdownMenuItem(
                                  value: 'learned', child: Text('全部已学单词')),
                              DropdownMenuItem(
                                  value: 'wrong', child: Text('错词')),
                              DropdownMenuItem(
                                  value: 'book', child: Text('词书')),
                            ],
                            onChanged: _busy
                                ? null
                                : (v) => setState(() {
                                      _scope = v!;
                                      _message = null;
                                    })),
                        if (_scope == 'book') ...[
                          const SizedBox(height: 16),
                          DropdownButtonFormField<String>(
                              initialValue: _book,
                              decoration:
                                  const InputDecoration(labelText: '词书'),
                              isExpanded: true,
                              items: [
                                for (final b in _books)
                                  DropdownMenuItem(
                                      value: b.id, child: Text(b.name))
                              ],
                              onChanged: _busy
                                  ? null
                                  : (id) => setState(() => _book = id)),
                          const SizedBox(height: 16),
                        ],
                        const SizedBox(height: 16),
                        DropdownButtonFormField<int>(
                            initialValue: _count,
                            decoration: const InputDecoration(
                                labelText: '题目数量（不足时使用全部可用题）'),
                            items: [
                              for (final n in [5, 10, 20, 50, 100])
                                DropdownMenuItem(value: n, child: Text('$n 题'))
                            ],
                            onChanged: _busy
                                ? null
                                : (v) => setState(() => _count = v!)),
                        const SizedBox(height: 20),
                        Align(alignment: Alignment.centerLeft, child: SizedBox(width: 180,
                          child: FilledButton.icon(
                            onPressed: _busy ? null : _start,
                            icon: const Icon(Icons.play_arrow),
                            label: Text(_busy ? '正在准备…' : '开始检测')))),
                        if (_message != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: Text(_message!)),
                      ]))))),
        ]),
      );
}
