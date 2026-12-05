part of 'wordbooks_screen.dart';

/// 词书详情：直接展示全部单词。
class WordbookDetailScreen extends StatefulWidget {
  final Wordbook wordbook;
  const WordbookDetailScreen({super.key, required this.wordbook});

  @override
  State<WordbookDetailScreen> createState() => _WordbookDetailScreenState();
}

class _WordbookDetailScreenState extends State<WordbookDetailScreen> {
  List<Word> _words = const [];
  Map<String, WordListInfo> _wordInfo = {};
  bool _showMeanings = true;
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    if (widget.wordbook.id == WordRepository.referenceDictionaryId) return;
    final words = await AppServices.wordbooks.wordsOfWordbook(
      widget.wordbook.id,
    );
    final info = await loadWordListInfo(words);
    if (!mounted) return;
    setState(() {
      _wordInfo = info;
      _words = words;
      _loading = false;
    });
  }

  Future<void> _addWord() async {
    final picked = await showDialog<Word>(
      context: context,
      builder: (_) => const _WordPickerDialog(),
    );
    if (picked == null) return;
    await AppServices.wordbooks.addEntry(widget.wordbook.id, picked.id);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.wordbook.id == WordRepository.referenceDictionaryId)
      return const _ReferenceDictionaryScreen();
    final visible = _query.isEmpty
        ? _words
        : _words
              .where(
                (word) =>
                    word.normalized.contains(_query) ||
                    (_wordInfo[word.id]?.gloss.contains(_query) ?? false),
              )
              .toList();
    return WorkspacePage(
      compactHeader: true,
      onResume: _reload,
      area: WorkspaceArea.books,
      subtitle: '浏览词书中的全部单词',
      title: Text(widget.wordbook.name),
      actions: [
        IconButton(
          onPressed: _words.isEmpty
              ? null
              : () => exportMarkdownToFolder(context, _words),
          tooltip: '导出 Markdown',
          icon: const Icon(Icons.download),
        ),
      ],
      floatingActionButton: FloatingActionButton(
        onPressed: _addWord,
        child: const Icon(Icons.add),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 80),
              itemCount: visible.length + 2,
              itemBuilder: (context, i) {
                if (i == 0)
                  return Card(
                    margin: const EdgeInsets.all(16),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: LayoutBuilder(
                        builder: (context, box) => Wrap(
                          spacing: 14,
                          runSpacing: 12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '词书 · ${visible.length} / ${_words.length} 词',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(
                              width: box.maxWidth.clamp(0, 330).toDouble(),
                              child: TextField(
                                decoration: const InputDecoration(
                                  hintText: '搜索本词书',
                                  isDense: true,
                                  prefixIcon: Icon(Icons.search),
                                ),
                                onChanged: (value) => setState(
                                  () => _query = value.trim().toLowerCase(),
                                ),
                              ),
                            ),
                            MeaningVisibilityButton(
                              visible: _showMeanings,
                              onChanged: (v) =>
                                  setState(() => _showMeanings = v),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                if (i == 1)
                  return visible.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('本词书没有匹配的单词'),
                        )
                      : WordTableHeading(showMeanings: _showMeanings);
                final word = visible[i - 2];
                return WordTableRow(
                  key: ValueKey(word.id),
                  word: word,
                  index: i - 2,
                  info: _wordInfo[word.id] ?? const WordListInfo(),
                  showMeanings: _showMeanings,
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => WordDetailScreen(word: word),
                      ),
                    );
                    if (mounted) _reload();
                  },
                );
              },
            ),
    );
  }
}

/// A resource-backed reference book shares dictionary lookup and normal add-word UI.
class _ReferenceDictionaryScreen extends StatefulWidget {
  const _ReferenceDictionaryScreen();
  @override
  State<_ReferenceDictionaryScreen> createState() =>
      _ReferenceDictionaryScreenState();
}

class _ReferenceDictionaryScreenState
    extends State<_ReferenceDictionaryScreen> {
  final _query = TextEditingController();
  Timer? _debounce;
  int _offset = 0, _total = 0, _generation = 0;
  bool _loading = true;
  String? _error;
  List<({String word, String gloss})> _entries = [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await AppServices.words.dictionaryPage(
        _query.text,
        offset: _offset,
      );
      if (mounted && token == _generation)
        setState(() {
          _total = page.total;
          _entries = page.entries;
          _loading = false;
        });
    } catch (_) {
      if (mounted && token == _generation)
        setState(() {
          _loading = false;
          _error = '读取词典失败，请重试。';
        });
    }
  }

  Future<void> _add(String word) async {
    final meanings = await AppServices.words.dictionaryMeaningChoice(word);
    if (!mounted) return;
    final added = await showDialog<Word>(
      context: context,
      builder: (_) => AddWordDialog(
        initialHeadword: word,
        initialMeanings: meanings,
        requireMeaning: true,
      ),
    );
    if (added != null && mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存到我的词库')));
  }

  @override
  void dispose() {
    _generation++;
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    compactHeader: true,
    area: WorkspaceArea.books,
    title: const Text(WordRepository.referenceDictionaryName),
    subtitle: '约 40 万词条 · 离线查询 · 不自动加入学习任务',
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: const ValueKey('reference-dictionary-search'),
            controller: _query,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: '输入英文单词（前缀搜索）',
            ),
            onChanged: (_) {
              _debounce?.cancel();
              _offset = 0;
              _debounce = Timer(const Duration(milliseconds: 180), _load);
            },
            onSubmitted: (_) {
              _debounce?.cancel();
              _offset = 0;
              _load();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '匹配 $_total 词 · ${_total == 0 ? 0 : _offset + 1}–${_offset + _entries.length}',
                ),
              ),
              IconButton(
                tooltip: '上一页',
                onPressed: _loading || _offset == 0
                    ? null
                    : () {
                        _offset = (_offset - 50).clamp(0, _total);
                        _load();
                      },
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: '下一页',
                onPressed: _loading || _offset + 50 >= _total
                    ? null
                    : () {
                        _offset += 50;
                        _load();
                      },
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: TextButton(onPressed: _load, child: Text(_error!)),
                )
              : _entries.isEmpty
              ? const Center(child: Text('词典中没有匹配的单词'))
              : ListView.builder(
                  itemCount: _entries.length,
                  itemBuilder: (context, i) {
                    final entry = _entries[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 5,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: WordLabel(
                                    entry.word,
                                    wordId: 'dictionary:${entry.word}',
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () => _add(entry.word),
                                  icon: const Icon(Icons.add, size: 17),
                                  label: const Text('添加到词库'),
                                ),
                              ],
                            ),
                            DefinitionText(
                              definitionTextLines(
                                '',
                                entry.gloss,
                                markUnknown: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    ),
  );
}
