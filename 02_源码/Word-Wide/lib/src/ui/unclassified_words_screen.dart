import 'package:flutter/material.dart';
import '../core/services.dart';
import '../data/models.dart';
import 'workspace_page.dart';
import 'word_detail_screen.dart';
import 'word_table.dart';

class UnclassifiedWordsScreen extends StatefulWidget {
  const UnclassifiedWordsScreen({super.key});
  @override
  State<UnclassifiedWordsScreen> createState() =>
      _UnclassifiedWordsScreenState();
}

class _UnclassifiedWordsScreenState extends State<UnclassifiedWordsScreen> {
  List<Word> _words = [];
  Map<String, WordListInfo> _info = {};
  bool _personalOnly = false, _showMeanings = true, _loading = true;
  String _query = '';
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_generation;
    final words = await AppServices.words
        .search(_query, personalOnly: _personalOnly, unclassifiedOnly: true);
    final info = await loadWordListInfo(words);
    if (mounted && request == _generation)
      setState(() {
        _words = words;
        _info = info;
        _loading = false;
      });
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
      area: WorkspaceArea.families,
      compactHeader: true,
      title: const Text('未归类词'),
      subtitle: '尚未加入任何词族的单词',
      onResume: _load,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              itemCount: _words.length + 2,
              itemBuilder: (context, i) {
                if (i == 0)
                  return Padding(
                      padding: const EdgeInsets.all(16),
                      child: LayoutBuilder(
                          builder: (context, box) => Wrap(
                                  spacing: 12,
                                  runSpacing: 12,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text('未归类 · ${_words.length} 词',
                                        style: const TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w700)),
                                    SegmentedButton<bool>(
                                        showSelectedIcon: false,
                                        segments: const [
                                          ButtonSegment(
                                              value: false,
                                              label: Text('全部词条')),
                                          ButtonSegment(
                                              value: true, label: Text('我的词库'))
                                        ],
                                        selected: {_personalOnly},
                                        onSelectionChanged: (s) {
                                          setState(
                                              () => _personalOnly = s.first);
                                          _load();
                                        }),
                                    SizedBox(
                                        width: box.maxWidth
                                            .clamp(0, 300)
                                            .toDouble(),
                                        child: TextField(
                                            key: const ValueKey(
                                                'unclassified-search'),
                                            decoration: const InputDecoration(
                                                hintText: '搜索未归类词',
                                                prefixIcon: Icon(Icons.search)),
                                            onChanged: (v) {
                                              _query = v;
                                              _load();
                                            })),
                                    MeaningVisibilityButton(
                                        visible: _showMeanings,
                                        onChanged: (v) =>
                                            setState(() => _showMeanings = v)),
                                  ])));
                if (i == 1)
                  return _words.isEmpty
                      ? const WorkspaceEmpty(
                          icon: Icons.check_circle_outline,
                          title: '没有未归类词',
                          description: '当前范围的单词均已加入词族，或没有符合搜索条件的单词。')
                      : WordTableHeading(showMeanings: _showMeanings);
                final word = _words[i - 2];
                return WordTableRow(
                    key: ValueKey('unclassified-${word.id}'),
                    word: word,
                    index: i - 2,
                    info: _info[word.id] ?? const WordListInfo(),
                    showMeanings: _showMeanings,
                    onTap: () async {
                      await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                              builder: (_) => WordDetailScreen(word: word)));
                      if (mounted) _load();
                    });
              }));
}
