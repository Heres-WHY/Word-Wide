import 'recent_words_screen.dart';
import '../core/performance_probe.dart';
import 'dart:async';
import '../core/reading_position.dart';
import 'word_label.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'workspace_page.dart';

import '../core/services.dart';
import '../data/models.dart';
import '../domain/sorting/sort_service.dart';
import '../domain/sorting/saved_views.dart';
import 'word_detail_screen.dart';
import 'word_table.dart';

/// 词库列表里的一行：单词 + 是否缩进（派生词）+ 是否主词。
class _Row {
  final Word word;
  final bool indent;
  final bool hasMembers; // 是否有派生词（可折叠）
  _Row(this.word, {this.indent = false, this.hasMembers = false});
}

class VocabularyScreen extends StatefulWidget {
  /// 初始视图：true=分类，false=全排序。
  final bool categoryView;

  /// 初始分类类型：scene | wordbook。
  final String categoryType;
  const VocabularyScreen(
      {super.key, this.categoryView = false, this.categoryType = 'scene'});

  @override
  State<VocabularyScreen> createState() => _VocabularyScreenState();
}

class _VocabularyScreenState extends State<VocabularyScreen> {
  static const _orderKey = 'personal_word_order';
  final _scroll = ScrollController();
  double _lastScrollOffset = 0;
  Timer? _positionTimer;
  String? _lastWordId;
  ReadingPositions get _positions => ReadingPositions(AppServices.db);
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  List<Word> _words = const [];
  List<_Row> _rows = const [];
  Map<String, String> _rootOf = const {};
  bool _loading = true;
  bool _showMeanings = true;
  Map<String, WordListInfo> _wordInfo = {};
  bool _supplementing = false;
  bool _addingBatch = false;
  String _prefix = '';
  String _sortBy = 'normalized'; // normalized | created_at
  final Set<String> _collapsed = {};
  late bool _categoryView; // false=全排序, true=分类
  late String _categoryType; // scene | wordbook
  List<Tag> _scenes = const [];
  List<Wordbook> _wordbooks = const [];
  String? _categoryId;
  String? _filterBook;
  String? _filterTag;
  String? _filterState;
  Map<String, Map<String, dynamic>> _savedViews = {};
  int _loadGeneration = 0;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _categoryView = widget.categoryView;
    _categoryType = widget.categoryType;
    _scroll.addListener(_queuePosition);
    _loadInitialView();
  }

  @override
  void dispose() {
    _positionTimer?.cancel();
    _rememberPosition();
    _scroll.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _loadInitialView() async {
    final saved = widget.categoryView
        ? <String, dynamic>{}
        : await _positions.read('vocabulary');
    final views = await SavedVocabularyViews(AppServices.db).load();
    if (!mounted) return;
    setState(() {
      _savedViews = views;
      _searchCtrl.text = saved['query'] as String? ?? '';
      _categoryView = saved['category'] as bool? ?? _categoryView;
      _categoryType = saved['type'] as String? ?? _categoryType;
      _categoryId = saved['categoryId'] as String?;
      _sortBy = saved['sort'] as String? ?? _sortBy;
      _prefix = saved['prefix'] as String? ?? '';
      _filterBook = saved['book'] as String?;
      _filterTag = saved['tag'] as String?;
      _filterState = saved['state'] as String?;
      _collapsed
          .addAll((saved['collapsed'] as List? ?? []).whereType<String>());
      _lastWordId = saved['word'] as String?;
    });
    await _reload();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(((saved['offset'] as num?)?.toDouble() ?? 0)
          .clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  void _queuePosition() {
    if (_scroll.hasClients) _lastScrollOffset = _scroll.offset;
    _positionTimer?.cancel();
    _positionTimer =
        Timer(const Duration(milliseconds: 300), _rememberPosition);
  }

  Future<void> _rememberPosition() async {
    await _positions.write('vocabulary', {
      'query': _searchCtrl.text,
      'category': _categoryView,
      'type': _categoryType,
      'categoryId': _categoryId,
      'sort': _sortBy,
      'prefix': _prefix,
      'book': _filterBook,
      'tag': _filterTag,
      'state': _filterState,
      'collapsed': _collapsed.toList(),
      'word': _lastWordId,
      'offset': _scroll.hasClients ? _scroll.offset : _lastScrollOffset
    });
  }

  Future<void> _saveView() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('保存当前视图'),
                content: TextField(
                    controller: controller,
                    autofocus: true,
                    maxLength: 60,
                    decoration: const InputDecoration(
                        labelText: '视图名称', hintText: '例如：教材重点词')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () =>
                          Navigator.pop(context, controller.text.trim()),
                      child: const Text('保存')),
                ]));
    if (name == null || name.isEmpty || !mounted) return;
    try {
      final rows = await AppServices.db
          .query('user_settings', where: 'key = ?', whereArgs: [_orderKey]);
      final settings = <String, dynamic>{
        'sort': _sortBy,
        'prefix': _prefix,
        'category': _categoryView,
        'categoryType': _categoryType,
        'categoryId': _categoryId,
        'book': _filterBook,
        'tag': _filterTag,
        'state': _filterState,
        'order': rows.firstOrNull?['value'],
      };
      final store = SavedVocabularyViews(AppServices.db);
      if (_savedViews.containsKey(name)) {
        final approved = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
                    title: Text('更新视图“$name”？'),
                    content: const Text('只替换视图设置，不修改词条资料。'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('更新')),
                    ]));
        if (approved != true) return;
      }
      await store.save(name, settings);
      final views = await store.load();
      if (mounted) setState(() => _savedViews = views);
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存视图失败：$error')));
    }
  }

  Future<void> _manageViews() async {
    await showDialog<void>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                    title: const Text('管理已保存视图'),
                    content: SizedBox(
                        width: 440,
                        child: SingleChildScrollView(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: _savedViews.isEmpty
                                    ? [const Text('还没有保存的视图')]
                                    : [
                                        for (final name in _savedViews.keys)
                                          ListTile(
                                              title: Text(name),
                                              trailing: IconButton(
                                                  tooltip: '删除视图配置（不删除单词）',
                                                  icon: const Icon(
                                                      Icons.delete_outline),
                                                  onPressed: () async {
                                                    final store =
                                                        SavedVocabularyViews(
                                                            AppServices.db);
                                                    await store.remove(name);
                                                    final views =
                                                        await store.load();
                                                    if (mounted)
                                                      setState(() =>
                                                          _savedViews = views);
                                                    if (context.mounted)
                                                      refresh(() {});
                                                  })),
                                      ]))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('关闭'))
                    ])));
  }

  Future<void> _applyView(String name) async {
    final view = _savedViews[name];
    if (view == null) return;
    if (view['order'] is String) {
      await AppServices.db.rawInsert(
          'INSERT OR REPLACE INTO user_settings (key,value) VALUES (?,?)',
          [_orderKey, view['order']]);
    }
    if (!mounted) return;
    setState(() {
      _sortBy = [
        'normalized',
        'reverse',
        'created_at',
        'last_reviewed',
        'mastery',
        'custom'
      ].contains(view['sort'])
          ? view['sort'] as String
          : 'normalized';
      _prefix = view['prefix'] as String? ?? '';
      _categoryView = view['category'] == true;
      _categoryType = view['categoryType'] == 'wordbook' ? 'wordbook' : 'scene';
      _categoryId = view['categoryId'] as String?;
      _filterBook = view['book'] as String?;
      _filterTag = view['tag'] as String?;
      _filterState = view['state'] as String?;
      _searchCtrl.clear();
    });
    await _reload();
  }

  Future<void> _reload() async {
    if (!mounted) return;
    try {
      await _loadRows();
    } catch (error) {
      if (mounted)
        setState(() {
          _loading = false;
          _loadError = '读取词库失败：$error';
        });
    }
  }

  Future<void> _loadRows() async {
    final generation = ++_loadGeneration;
    _loadError = null;
    final q = _searchCtrl.text.trim();
    setState(() => _loading = true);
    final list = await AppServices.words.search(
      q,
      personalOnly: true,
      tagId:
          _categoryView && _categoryType == 'scene' ? _categoryId : _filterTag,
      wordbookId: _categoryView && _categoryType == 'wordbook'
          ? _categoryId
          : _filterBook,
      unitId: null,
      studyState: _categoryView ? null : _filterState,
      prefix: _categoryView ? '' : _prefix,
    );
    final criterion = SortCriterion(
      _sortBy,
      descending: _sortBy == 'created_at' || _sortBy == 'reverse',
    );
    final words = switch (_sortBy) {
      'custom' => await _inCustomOrder(list),
      'last_reviewed' ||
      'mastery' =>
        await _sortByStudy(list, _sortBy == 'mastery'),
      _ => SortService.sort(list, criterion: criterion),
    };
    PerformanceProbe.stage('vocabulary:search-sorted');
    final wordInfo = await loadWordListInfo(words);
    PerformanceProbe.stage('vocabulary:meanings');
    final derivations = await AppServices.relations.derivations();
    final rootOf = await _computeRoots(words, derivations);
    final scenes = await AppServices.wordbooks.allTags();
    final wordbooks = await AppServices.wordbooks.wordbooks();
    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      _words = words;
      _wordInfo = wordInfo;
      _rootOf = rootOf;
      _scenes = scenes;
      _wordbooks = wordbooks;
      _rows = ['custom', 'last_reviewed', 'mastery'].contains(_sortBy)
          ? [
              for (final word in words)
                _Row(word, indent: false, hasMembers: false)
            ]
          : _buildRows(words, rootOf);
      _loading = false;
    });
    PerformanceProbe.content('vocabulary');
  }

  Future<List<Word>> _sortByStudy(List<Word> words, bool mastery) async {
    final rows = await AppServices.db
        .query('study_card', columns: ['word_id', 'state', 'last_reviewed_at']);
    final byId = {for (final row in rows) row['word_id']: row};
    const ranks = {
      'mastered': 4,
      'reviewing': 3,
      'learning': 2,
      'new': 1,
      'paused': 0
    };
    int value(Word word) {
      final record = byId[word.id];
      return mastery
          ? ranks[record?['state']] ?? 1
          : record?['last_reviewed_at'] as int? ?? 0;
    }

    return words.toList()
      ..sort((a, b) {
        final difference = value(b).compareTo(value(a));
        return difference != 0
            ? difference
            : a.normalized.compareTo(b.normalized);
      });
  }

  Future<List<Word>> _inCustomOrder(List<Word> words) async {
    final rows = await AppServices.db
        .query('user_settings', where: 'key = ?', whereArgs: [_orderKey]);
    final saved = rows.firstOrNull?['value'];
    if (saved is! String) return words;
    final decoded = jsonDecode(saved);
    if (decoded is! List) return words;
    final byId = {for (final word in words) word.id: word};
    return [
      for (final id in decoded.whereType<String>())
        if (byId.remove(id) case final word?) word,
      ...byId.values,
    ];
  }

  Future<void> _editOrder() async {
    final words =
        await _inCustomOrder(await AppServices.words.list(personalOnly: true));
    if (!mounted || words.isEmpty) return;
    final result = await Navigator.push<List<Word>>(
        context,
        MaterialPageRoute(
          builder: (context) => StatefulBuilder(
            builder: (context, setDialogState) => WorkspacePage(
              onResume: _reload,
              area: WorkspaceArea.vocabulary,
              subtitle: '调整单词在列表中的显示顺序',
              title: const Text('拖动调整顺序'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, words),
                    child: const Text('保存顺序')),
              ],
              body: ReorderableListView.builder(
                itemCount: words.length,
                itemBuilder: (context, index) => ListTile(
                  key: ValueKey(words[index].id),
                  title:
                      WordLabel(words[index].headword, wordId: words[index].id),
                ),
                onReorder: (from, to) => setDialogState(() {
                  if (from < to) to--;
                  words.insert(to, words.removeAt(from));
                }),
              ),
            ),
          ),
        ));
    if (!mounted || result == null) return;
    await AppServices.db.rawInsert(
      'INSERT OR REPLACE INTO user_settings (key, value) VALUES (?, ?)',
      [_orderKey, jsonEncode(result.map((word) => word.id).toList())],
    );
    if (!mounted) return;
    setState(() => _sortBy = 'custom');
    await _reload();
  }

  Future<void> _filters() async {
    var book = _filterBook ?? '';
    var tag = _filterTag ?? '';
    var state = _filterState ?? '';
    if (!mounted) return;
    final applied = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
          builder: (context, refresh) => AlertDialog(
                title: const Text('组合筛选'),
                content: SizedBox(
                    width: 400,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: book,
                        decoration: const InputDecoration(labelText: '词书'),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('全部')),
                          for (final item in _wordbooks)
                            DropdownMenuItem(
                                value: item.id, child: Text(item.name)),
                        ],
                        onChanged: (value) async {
                          final next = value ?? '';
                          if (context.mounted)
                            refresh(() {
                              book = next;
                            });
                        },
                      ),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: tag,
                        decoration: const InputDecoration(labelText: '标签'),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('全部')),
                          for (final item in _scenes)
                            DropdownMenuItem(
                                value: item.id, child: Text(item.name)),
                        ],
                        onChanged: (value) => tag = value ?? '',
                      ),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: state,
                        decoration: const InputDecoration(labelText: '学习状态'),
                        items: const [
                          DropdownMenuItem(value: '', child: Text('全部')),
                          DropdownMenuItem(value: 'new', child: Text('未学习')),
                          DropdownMenuItem(
                              value: 'learning', child: Text('学习中')),
                          DropdownMenuItem(
                              value: 'reviewing', child: Text('复习中')),
                          DropdownMenuItem(
                              value: 'mastered', child: Text('已掌握')),
                          DropdownMenuItem(
                              value: 'paused', child: Text('暂停学习')),
                        ],
                        onChanged: (value) => state = value ?? '',
                      ),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消')),
                  TextButton(
                      onPressed: () {
                        book = '';
                        tag = '';
                        state = '';
                        Navigator.pop(context, true);
                      },
                      child: const Text('清除筛选')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('应用')),
                ],
              )),
    );
    if (!mounted || applied != true) return;
    setState(() {
      _categoryView = false;
      _filterBook = book.isEmpty ? null : book;
      _filterTag = tag.isEmpty ? null : tag;
      _filterState = state.isEmpty ? null : state;
    });
    await _reload();
  }

  /// 计算每个词的主词（词族内最短的动词，否则最早添加）。
  Future<Map<String, String>> _computeRoots(
      List<Word> words, List<WordRelation> derivations) async {
    final validIds = {for (final w in words) w.id};
    final adj = <String, Set<String>>{};
    for (final d in derivations) {
      if (!validIds.contains(d.fromWordId) || !validIds.contains(d.toWordId)) {
        continue;
      }
      adj.putIfAbsent(d.fromWordId, () => <String>{}).add(d.toWordId);
      adj.putIfAbsent(d.toWordId, () => <String>{}).add(d.fromWordId);
    }
    final rootOf = <String, String>{};
    final visited = <String>{};
    for (final w in words) {
      if (visited.contains(w.id)) continue;
      final comp = <String>[];
      final queue = <String>[w.id];
      visited.add(w.id);
      while (queue.isNotEmpty) {
        final id = queue.removeAt(0);
        comp.add(id);
        for (final nb in adj[id] ?? const <String>{}) {
          if (!visited.contains(nb)) {
            visited.add(nb);
            queue.add(nb);
          }
        }
      }
      final root = comp.length == 1
          ? comp.first
          : await AppServices.relations.mainWordOf(comp);
      for (final id in comp) {
        rootOf[id] = root;
      }
    }
    return rootOf;
  }

  /// 根据主词映射生成显示行（主词 + 缩进的派生词）。
  List<_Row> _buildRows(List<Word> words, Map<String, String> rootOf) {
    final members = <String, List<Word>>{};
    for (final w in words) {
      final root = rootOf[w.id] ?? w.id;
      if (root != w.id) {
        members.putIfAbsent(root, () => <Word>[]).add(w);
      }
    }
    final rows = <_Row>[];
    for (final w in words) {
      if ((rootOf[w.id] ?? w.id) != w.id) continue; // 成员在 root 下显示
      final ms = members[w.id] ?? const <Word>[];
      rows.add(_Row(w, hasMembers: ms.isNotEmpty));
      if (!_collapsed.contains(w.id)) {
        for (final m in ms) {
          rows.add(_Row(m, indent: true));
        }
      }
    }
    return rows;
  }

  Future<void> _openDetail(Word word) async {
    final offset = _scroll.hasClients ? _scroll.offset : _lastScrollOffset;
    _lastWordId = word.id;
    await _rememberPosition();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => WordDetailScreen(word: word),
      ),
    );
    await _reload();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients)
        _scroll.jumpTo(offset.clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _onAction(Word w, String action) async {
    if (action == 'delete') {
      await _deleteWord(w);
    } else if (action == 'add') {
      await _addToWordbook(w);
    }
  }

  Future<void> _deleteWord(Word w) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除单词'),
        content: Text('删除「${w.headword}」？\n（可在回收站恢复）'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    await AppServices.words.softDelete(w.id);
    _reload();
    _toast('已删除「${w.headword}」');
  }

  Future<void> _addToWordbook(Word w) async {
    final books = await AppServices.wordbooks.wordbooks();
    if (!mounted) return;
    if (books.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先创建词书')));
      return;
    }
    await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('加入词书'),
                content: SizedBox(
                    width: 360,
                    height: 350,
                    child: ListView(children: [
                      for (final book in books)
                        ListTile(
                            title: Text(book.name),
                            leading: const Icon(Icons.menu_book_outlined),
                            onTap: () async {
                              await AppServices.wordbooks
                                  .addEntry(book.id, w.id);
                              if (ctx.mounted) Navigator.pop(ctx);
                            })
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('取消'))
                ]));
  }

  void _toggleCollapse(String wordId) {
    setState(() {
      if (_collapsed.contains(wordId)) {
        _collapsed.remove(wordId);
      } else {
        _collapsed.add(wordId);
      }
      _rows = _buildRows(_words, _rootOf);
    });
  }

  Future<void> _supplementAll() async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('从四六级词表补全'),
        content: const Text('为「我的词库」中匹配到的词补全空白的词性、释义和音标。已有内容会保留。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('补全全部')),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() => _supplementing = true);
    var updated = 0;
    var failed = 0;
    try {
      final personal = await AppServices.words.list(personalOnly: true);
      for (final word in personal) {
        try {
          if (await AppServices.importer.supplementFromBuiltin(word)) updated++;
        } catch (_) {
          failed++;
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            '已补全 $updated 个词，跳过 ${personal.length - updated - failed} 个，失败 $failed 个'),
      ));
      await _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('补全失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _supplementing = false);
    }
  }

  Future<void> _addBatch() async {
    var input = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('批量添加到我的词库'),
        content: SizedBox(
            width: 460,
            child: TextField(
              minLines: 6,
              maxLines: 12,
              autofocus: true,
              decoration:
                  const InputDecoration(hintText: '每行一个单词或短语，短语中的空格会保留'),
              onChanged: (value) => input = value,
            )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('添加')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final entries = <String, String>{
      for (final line in const LineSplitter().convert(input))
        if (line.trim().isNotEmpty) line.trim().toLowerCase(): line.trim(),
    };
    if (entries.isEmpty) return;
    setState(() => _addingBatch = true);
    var added = 0;
    var failed = 0;
    try {
      final words = AppServices.words;
      for (final entry in entries.entries) {
        try {
          final existing = await words.findByNormalized(entry.key);
          if (existing != null && await words.isPersonal(existing.id)) continue;
          await words.addPersonalWord(entry.value);
          added++;
        } catch (_) {
          failed++;
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            '添加 $added 个，已在词库 ${entries.length - added - failed} 个，失败 $failed 个'),
      ));
      await _reload();
    } finally {
      if (mounted) setState(() => _addingBatch = false);
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
            if (_categoryView) setState(() => _categoryView = false);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _searchFocus.requestFocus();
            });
          },
        },
        child: Focus(autofocus: true, child: _buildPage(context)),
      );

  Widget _buildPage(BuildContext context) {
    return WorkspacePage(
      compactHeader: true,
      area: WorkspaceArea.vocabulary,
      subtitle: '管理自己添加的单词、短语与分类',
      title: const Text('我的词库'),
      actions: [
        PopupMenuButton<String>(
            tooltip: '排序与筛选视图',
            icon: const Icon(Icons.bookmarks_outlined),
            onSelected: (name) {
              if (name == '+manage') {
                _manageViews();
              } else if (name == '+save') {
                _saveView();
              } else {
                _applyView(name);
              }
            },
            itemBuilder: (_) => [
                  const PopupMenuItem(value: '+save', child: Text('保存当前视图…')),
                  const PopupMenuItem(
                      value: '+manage', child: Text('管理已保存视图…')),
                  for (final name in _savedViews.keys)
                    PopupMenuItem(value: name, child: Text(name)),
                ]),
        IconButton(
            onPressed: _loading ? null : _filters,
            icon: const Icon(Icons.filter_alt_outlined),
            tooltip: '组合筛选'),
        TextButton(
            onPressed: _loading || _addingBatch ? null : _addBatch,
            child: Text(_addingBatch ? '添加中…' : '批量添加')),
        TextButton(
            onPressed: _loading ? null : _editOrder,
            child: const Text('自定义顺序')),
        TextButton(
          onPressed: _loading || _supplementing ? null : _supplementAll,
          child: Text(_supplementing ? '补全中…' : '四六级补全'),
        ),
      ],
      body: CustomScrollView(controller: _scroll, slivers: [
        SliverToBoxAdapter(
            child: Card(
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Icon(Icons.auto_stories_outlined,
                                color: Theme.of(context).colorScheme.primary),
                            const SizedBox(width: 10),
                            Expanded(
                                child: Text('个人词库 · ${_words.length} 词',
                                    style: const TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w800))),
                          ]),
                          const SizedBox(height: 10),
                          Wrap(spacing: 10, runSpacing: 8, children: [
                            for (final studied in [true, false])
                              OutlinedButton.icon(
                                  key: ValueKey('vocabulary-recent-$studied'),
                                  onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute<void>(
                                          builder: (_) => RecentWordsScreen(
                                              studied: studied))),
                                  icon: Icon(studied
                                      ? Icons.schedule
                                      : Icons.add_circle_outline),
                                  label: Text(studied ? '最近学习' : '最近添加')),
                          ]),
                          const SizedBox(height: 14),
                          LayoutBuilder(
                              builder: (context, box) => Wrap(
                                      spacing: 12,
                                      runSpacing: 12,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        SegmentedButton<bool>(
                                            showSelectedIcon: false,
                                            segments: const [
                                              ButtonSegment(
                                                  value: false,
                                                  label: Text('全部')),
                                              ButtonSegment(
                                                  value: true,
                                                  label: Text('分类'))
                                            ],
                                            selected: {_categoryView},
                                            onSelectionChanged: (s) {
                                              setState(() {
                                                _categoryView = s.first;
                                                _categoryId = null;
                                              });
                                              _reload();
                                            }),
                                        if (!_categoryView)
                                          SizedBox(
                                              width: 140,
                                              child: DropdownButtonFormField<
                                                      String>(
                                                  isExpanded: true,
                                                  initialValue: _prefix,
                                                  decoration:
                                                      const InputDecoration(
                                                          isDense: true),
                                                  items: [
                                                    const DropdownMenuItem(
                                                        value: '',
                                                        child: Text('全部首字母')),
                                                    for (final code in Iterable<
                                                            int>.generate(
                                                        26, (i) => i + 97))
                                                      DropdownMenuItem(
                                                          value: String
                                                              .fromCharCode(
                                                                  code),
                                                          child: Text(String
                                                              .fromCharCode(
                                                                  code - 32)))
                                                  ],
                                                  onChanged: (v) {
                                                    setState(() =>
                                                        _prefix = v ?? '');
                                                    _reload();
                                                  })),
                                        SizedBox(
                                            width: box.maxWidth
                                                .clamp(0, 330)
                                                .toDouble(),
                                            child: TextField(
                                                controller: _searchCtrl,
                                                focusNode: _searchFocus,
                                                onChanged: (_) => _reload(),
                                                decoration: InputDecoration(
                                                    isDense: true,
                                                    hintText: '搜索单词或释义（Ctrl+F）',
                                                    prefixIcon: const Icon(
                                                        Icons.search,
                                                        size: 20),
                                                    suffixIcon: _searchCtrl
                                                            .text.isEmpty
                                                        ? null
                                                        : IconButton(
                                                            icon: const Icon(
                                                                Icons.clear),
                                                            onPressed: () {
                                                              _searchCtrl
                                                                  .clear();
                                                              _reload();
                                                            })))),
                                        SizedBox(
                                            width: 140,
                                            child: DropdownButtonFormField<
                                                    String>(
                                                isExpanded: true,
                                                initialValue: _sortBy,
                                                decoration:
                                                    const InputDecoration(
                                                        isDense: true),
                                                items: const [
                                                  DropdownMenuItem(
                                                      value: 'normalized',
                                                      child: Text('A–Z')),
                                                  DropdownMenuItem(
                                                      value: 'reverse',
                                                      child: Text('Z–A')),
                                                  DropdownMenuItem(
                                                      value: 'created_at',
                                                      child: Text('最近添加')),
                                                  DropdownMenuItem(
                                                      value: 'last_reviewed',
                                                      child: Text('最近学习')),
                                                  DropdownMenuItem(
                                                      value: 'mastery',
                                                      child: Text('掌握程度')),
                                                  DropdownMenuItem(
                                                      value: 'custom',
                                                      child: Text('自定义'))
                                                ],
                                                onChanged: (v) {
                                                  if (v != null) {
                                                    setState(() => _sortBy = v);
                                                    _reload();
                                                  }
                                                })),
                                        MeaningVisibilityButton(
                                            visible: _showMeanings,
                                            onChanged: (v) => setState(
                                                () => _showMeanings = v)),
                                      ])),
                          if (_categoryView) ...[
                            const SizedBox(height: 14),
                            SegmentedButton<String>(
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(
                                      value: 'scene', label: Text('按场景')),
                                  ButtonSegment(
                                      value: 'wordbook', label: Text('按词书'))
                                ],
                                selected: {_categoryType},
                                onSelectionChanged: (s) {
                                  setState(() {
                                    _categoryType = s.first;
                                    _categoryId = null;
                                  });
                                  _reload();
                                }),
                            const SizedBox(height: 12),
                            Wrap(spacing: 8, runSpacing: 8, children: [
                              ChoiceChip(
                                  label: const Text('全部'),
                                  selected: _categoryId == null,
                                  onSelected: (_) {
                                    setState(() => _categoryId = null);
                                    _reload();
                                  }),
                              for (final t in (_categoryType == 'scene'
                                  ? _scenes
                                  : <Tag>[]))
                                ChoiceChip(
                                    label: Text(t.name),
                                    selected: _categoryId == t.id,
                                    onSelected: (_) {
                                      setState(() => _categoryId = t.id);
                                      _reload();
                                    }),
                              for (final book in (_categoryType == 'wordbook'
                                  ? _wordbooks
                                  : <Wordbook>[]))
                                ChoiceChip(
                                    label: Text(book.name),
                                    selected: _categoryId == book.id,
                                    onSelected: (_) {
                                      setState(() => _categoryId = book.id);
                                      _reload();
                                    }),
                            ]),
                          ],
                        ])))),
        if (_loading)
          const SliverToBoxAdapter(
              child: Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator())))
        else if (_loadError != null)
          SliverToBoxAdapter(
              child: WorkspaceEmpty(
                  icon: Icons.error_outline,
                  title: '暂时无法读取词库',
                  description: _loadError!,
                  action: FilledButton(
                      onPressed: _reload, child: const Text('重试'))))
        else if (_rows.isEmpty)
          const SliverToBoxAdapter(
              child: WorkspaceEmpty(
                  icon: Icons.search_rounded,
                  title: '没有匹配的单词',
                  description: '可以调整搜索和筛选条件，或用“批量添加”收集新词。'))
        else ...[
          SliverToBoxAdapter(
              child: WordTableHeading(showMeanings: _showMeanings)),
          SliverList.builder(
              itemCount: _rows.length,
              itemBuilder: (context, i) => _buildTile(_rows[i], i)),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ]),
    );
  }

  Widget _buildTile(_Row r, int index) {
    final w = r.word;
    return WordTableRow(
      key: ValueKey(w.id),
      word: w,
      index: index,
      info: _wordInfo[w.id] ?? const WordListInfo(),
      showMeanings: _showMeanings,
      indent: r.indent,
      onTap: () => _openDetail(w),
      leading: r.hasMembers
          ? IconButton(
              icon: Icon(_collapsed.contains(w.id)
                  ? Icons.expand_more
                  : Icons.expand_less),
              tooltip: '展开/收起派生词',
              onPressed: () => _toggleCollapse(w.id))
          : null,
      actions: PopupMenuButton<String>(
          tooltip: '操作',
          icon: const Icon(Icons.more_vert, size: 20),
          onSelected: (action) => _onAction(w, action),
          itemBuilder: (_) => const [
                PopupMenuItem(value: 'add', child: Text('加入词书')),
                PopupMenuItem(value: 'delete', child: Text('删除'))
              ]),
    );
  }
}
