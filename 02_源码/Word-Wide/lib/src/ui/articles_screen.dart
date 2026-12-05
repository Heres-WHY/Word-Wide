import 'sentence_study_dialog.dart';
import '../core/reading_sentence.dart';
import 'article_word_card.dart';
import 'dart:ui' as ui show BoxHeightStyle, BoxWidthStyle;
import '../core/performance_probe.dart';
import 'selection_menu.dart';
import 'usage_input_dialog.dart';
import '../core/reading_position.dart';
import 'part_of_speech.dart';
import 'workspace_components.dart';

import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../core/services.dart';
import '../data/article_events.dart';
import '../data/models.dart';
import '../data/repositories/article_repository.dart';
import 'article_focus.dart';
import 'article_actions.dart';
import 'article_reading_text.dart';
import 'article_typography.dart';
import 'panel_toggle_icon.dart';
import 'font_settings.dart';
import 'app_select.dart';
import '../core/concise_gloss.dart';
import 'navigation_editor.dart';
import '../core/interface_preferences.dart';
import 'word_label.dart';
import 'word_detail_screen.dart';

class ArticlesScreen extends StatefulWidget {
  const ArticlesScreen({
    super.key,
    this.initialArticleId,
    this.initialSourceId,
  });
  final String? initialArticleId, initialSourceId;
  @override
  State<ArticlesScreen> createState() => _ArticlesScreenState();
}

class _ArticlesScreenState extends State<ArticlesScreen> {
  final _title = TextEditingController(), _search = TextEditingController();
  final _body = ArticleTextController();
  final _bodyFocus = FocusNode();
  final _formatTapGroup = EditableText;
  bool _settingsOpen = false, _vocabularyRequested = false;
  double? _pendingSelectionSize;
  String _observedTitle = '', _observedBody = '';
  List<Map<String, Object?>> _formats = [];
  bool _formatting = false;
  InterfacePreferences get _prefs => AppServices.interfacePrefs;
  final _reader = ScrollController();
  double _lastReaderOffset = 0;
  final _readerKey = GlobalKey(), _viewportKey = GlobalKey();
  final _changes = ValueNotifier(0),
      _selection = ValueNotifier(const TextSelection.collapsed(offset: -1));
  List<ArticleSummary> _items = [];
  List<Map<String, Object?>> _anchors = [], _words = [];
  List<Wordbook> _books = [];
  List<Tag> _scenes = [];
  Set<String> _bookIds = {}, _sceneIds = {};
  Article? _article;
  String? _wordId, _filterBook, _filterScene;
  Timer? _timer, _highlightTimer, _positionTimer;
  Future<bool>? _saving;
  bool _dirty = false,
      _preview = false,
      _focus = false,
      _busy = false,
      _allowPop = false;
  double _font = 18, _contentWidth = 0, _lineHeight = 1.8, _progress = 0;
  bool _completed = false, _restoringPosition = false;
  Map<String, Map<String, dynamic>> _progressByArticle = {};
  String _status = '请选择或新建文章';
  int _openRequest = 0, _linkRequest = 0;
  TextSelection? _highlight;

  get _papers => _prefs.paperStyles;
  String get _paperId => _prefs.text('reader_paper', 'cream');
  bool get _readerDark => _prefs.readerIsDark(Theme.of(context));
  ThemeData get _readerTheme => _prefs.readingTheme(Theme.of(context));

  Widget _paper(Widget child) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: LayoutBuilder(
            builder: (context, box) => Container(
              key: const ValueKey('reader-paper'),
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: box.maxWidth < 500 ? 18 : 44,
                vertical: 36,
              ),
              decoration: BoxDecoration(
                color: _readerTheme.colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _readerTheme.colorScheme.outlineVariant.withValues(
                    alpha: .45,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color:
                        Colors.black.withValues(alpha: _readerDark ? .1 : .035),
                    blurRadius: 22,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: child,
            ),
          ),
        ),
      );

  Widget _readerToolbar({bool focused = false}) => TextFieldTapRegion(
      groupId: _formatTapGroup,
      child: LayoutBuilder(
        builder: (context, box) {
          final colors = _readerTheme.colorScheme;
          return Container(
            key: const ValueKey('reader-appearance-bar'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(
                bottom: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: .5),
                ),
              ),
            ),
            child: Row(
              children: [
                if (box.maxWidth > 540) ...[
                  Icon(
                    Icons.auto_stories_outlined,
                    size: 17,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '阅读时光',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                      letterSpacing: 1.5,
                    ),
                  ),
                ],
                const Spacer(),
                for (final paper in _papers)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Tooltip(
                      message: '${paper.label}背景',
                      child: Semantics(
                        button: true,
                        selected: _paperId == paper.id,
                        label: '${paper.label}背景',
                        child: InkResponse(
                          key: ValueKey('reader-paper-${paper.id}'),
                          radius: 19,
                          onTap: () => _prefs.set('reader_paper', paper.id),
                          child: Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _readerDark ? paper.dark : paper.light,
                              border: Border.all(
                                color: _paperId == paper.id
                                    ? colors.primary
                                    : colors.outlineVariant,
                                width: _paperId == paper.id ? 2 : 1,
                              ),
                            ),
                            child: _paperId == paper.id
                                ? Icon(
                                    Icons.check,
                                    size: 15,
                                    color: colors.onSurface,
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 6),
                IconButton(
                  key: const ValueKey('reader-brightness'),
                  tooltip: _readerDark ? '切换到日间阅读' : '切换到夜间阅读',
                  onPressed: () =>
                      _prefs.set('reader_mode', _readerDark ? 'light' : 'dark'),
                  icon: Icon(
                    _readerDark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    size: 20,
                  ),
                ),
                if (focused)
                  TextButton.icon(
                    onPressed: _toggleFocus,
                    icon: const Icon(Icons.fullscreen_exit, size: 18),
                    label: Text(box.maxWidth < 540 ? '退出' : '退出专注模式（Esc）'),
                  ),
              ],
            ),
          );
        },
      ));
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_handleShortcut);
    _reload();
    _loadFont();
    _reader.addListener(_queuePosition);
    _title.addListener(_changed);
    _body.addListener(_changed);
    _selection.addListener(_selectionChanged);
    articleDataChanges.addListener(_externalChange);
    if (widget.initialArticleId == null) _restoreLastArticle();
    if (widget.initialArticleId != null) {
      _preview = true;
      _open(widget.initialArticleId!).then((_) {
        if (mounted && widget.initialSourceId != null)
          _locateSource(widget.initialSourceId!);
      });
    }
  }

  BuildContext get _readerContext => _viewportKey.currentContext ?? context;

  ReadingPositions get _positions => ReadingPositions(AppServices.db);
  Future<void> _restoreLastArticle() async {
    final saved = await _positions.read('article_last');
    if (mounted && _article == null && saved['id'] is String)
      await _open(saved['id'] as String);
  }

  void _queuePosition() {
    if (_preview &&
        !_busy &&
        !_restoringPosition &&
        _reader.hasClients &&
        _reader.position.maxScrollExtent > 0) {
      final value = (_reader.offset / _reader.position.maxScrollExtent).clamp(
        0.0,
        1.0,
      );
      if (value > _progress) setState(() => _progress = value);
    }
    if (_reader.hasClients) _lastReaderOffset = _reader.offset;
    _positionTimer?.cancel();
    _positionTimer = Timer(const Duration(milliseconds: 300), _rememberArticle);
  }

  Future<void> _rememberArticle() async {
    final id = _article?.id, db = AppServices.db;
    if (id == null || _busy || !db.isOpen) return;
    final progress = _progress, completed = _completed;
    final position = {
      'offset': _reader.hasClients ? _reader.offset : _lastReaderOffset,
      'preview': _preview,
      'word': _wordId,
    };
    try {
      await db.transaction((txn) async {
        final positions = ReadingPositions(txn);
        await positions.write('article:$id', position);
        await positions.saveProgress(id, progress, completed: completed);
        await positions.write('article_last', {'id': id});
      });
      PerformanceProbe.content('articles');
    } catch (error) {
      // A page may be disposed while the application database is shutting down.
      if (!db.isOpen || error.toString().contains('database_closed')) return;
      rethrow;
    }
  }

  KeyEventResult _handleShortcut(KeyEvent event) {
    if (!mounted ||
        event is! KeyDownEvent ||
        ModalRoute.of(context)?.isCurrent != true)
      return KeyEventResult.ignored;
    if (_focus && event.logicalKey == LogicalKeyboardKey.escape) {
      _toggleFocus();
      return KeyEventResult.handled;
    }
    if (!_formatting &&
        HardwareKeyboard.instance.isControlPressed &&
        event.logicalKey == LogicalKeyboardKey.keyZ &&
        (_bodyFocus.hasFocus ||
            FocusManager.instance.primaryFocus?.context
                    ?.findAncestorWidgetOfExactType<TextField>() ==
                null)) {
      _undo(redo: HardwareKeyboard.instance.isShiftPressed);
      return KeyEventResult.handled;
    }
    for (final entry in _shortcuts.entries) {
      if (_prefs.matches(entry.key, event)) {
        entry.value();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _externalChange() {
    _loadLinks();
  }

  void _notifySheets() {
    if (mounted) _changes.value++;
  }

  Future<void> _loadFont() async {
    await ReadingPositions.prepareDifficulty();
    if (mounted) setState(() {});
    final spacing = await _positions.read('article_line_height');
    if (mounted)
      setState(
        () => _lineHeight =
            ((spacing['value'] as num?)?.toDouble() ?? 1.8).clamp(1.2, 2.6),
      );
    final rows = await AppServices.db.query(
      'user_settings',
      where: 'key=?',
      whereArgs: ['article_read_font'],
    );
    if (mounted && rows.isNotEmpty)
      setState(
        () => _font = (double.tryParse(rows.first['value'] as String) ?? 18)
            .clamp(16, 36)
            .toDouble(),
      );
  }

  void _setFont(double value) {
    setState(() => _font = value);
    _notifySheets();
    AppServices.db.insert(
        'user_settings',
        {
          'key': 'article_read_font',
          'value': '$value',
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> _reload() async {
    final query = _search.text,
        filterBook = _filterBook,
        filterScene = _filterScene;
    try {
      final rows = await AppServices.articles.list(
        query,
        filterBook,
        filterScene,
      );
      final progressRows = <String, Map<String, dynamic>>{};
      for (final item in rows) {
        progressRows[item.id] = await _positions.read(
          'article_progress:${item.id}',
        );
      }
      final books = await AppServices.wordbooks.wordbooks(),
          scenes = await AppServices.wordbooks.allTags();
      if (mounted &&
          query == _search.text &&
          filterBook == _filterBook &&
          filterScene == _filterScene) {
        setState(() {
          _items = rows;
          _progressByArticle = progressRows;
          _books = books;
          _scenes = scenes.where((s) => s.name != '收藏').toList();
        });
        _notifySheets();
      }
    } catch (e) {
      _error(e);
    }
  }

  void _changed() {
    final changed =
        _observedTitle != _title.text || _observedBody != _body.text;
    _observedTitle = _title.text;
    _observedBody = _body.text;
    if (_busy || _article == null) return;
    if (!_preview &&
        _body.selection.isValid &&
        (_bodyFocus.hasFocus || changed) &&
        !_formatting) {
      _selection.value = _body.selection;
    }
    if (!changed) return;
    _dirty = true;
    setState(() => _status = '尚未保存');
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 700), () => _save());
  }

  void _deselectOutside(PointerDownEvent event) {
    if (ModalRoute.of(context)?.isCurrent != true || !_hasSelection) return;
    final offset = _selection.value.end.clamp(0, _body.text.length);
    _selection.value = TextSelection.collapsed(offset: offset);
    if (!_preview) _body.selection = TextSelection.collapsed(offset: offset);
    _bodyFocus.unfocus();
  }

  void _selectionChanged() {
    _pendingSelectionSize = null;
    // A drag must never open/close panels or reflow the text under the pointer.
    // Explicitly opened settings can still reflect the selected range.
    _notifySheets();
  }

  Future<void> _undo({bool redo = false}) async {
    if (_formatting ||
        _article == null ||
        !(redo ? _body.canRedo : _body.canUndo)) return;
    _formatting = true;
    var restored = false;
    try {
      if (!await _flush()) return;
      _body.restoreHistory(redo: redo);
      restored = true;
      _timer?.cancel();
      final body = _body.text;
      // Restore text and its formatting in one transaction.
      _article = await AppServices.articles.save(
        _article!,
        _title.text,
        body,
        restoredFormats: _body.formats,
      );
      restored = false;
      _dirty = _body.text != body;
      _status = '已${redo ? '重做' : '撤销'}';
      _selection.value = _body.selection;
      await _loadLinks();
      if (mounted) setState(() {});
    } catch (e) {
      if (restored) _body.restoreHistory(redo: !redo);
      _dirty = _body.text != _article?.body;
      _error(e);
    } finally {
      _formatting = false;
    }
  }

  void _error(Object e) {
    if (mounted) {
      setState(() => _status = '操作失败：$e');
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<bool> _save({bool? draft}) async {
    _timer?.cancel();
    if (_saving != null && !await _saving!) return false;
    if (_article == null || (!_dirty && draft == null)) return true;
    final done = Completer<bool>();
    _saving = done.future;
    final title = _title.text, body = _body.text;
    try {
      _article = await AppServices.articles.save(
        _article!,
        title,
        body,
        draft: draft,
      );
      _dirty = _title.text != title || _body.text != body;
      if (mounted)
        setState(
          () => _status = _dirty
              ? '尚未保存'
              : _article!.draft
                  ? '草稿已保存'
                  : '文章已保存',
        );
      await _reload();
      await _loadLinks();
      done.complete(true);
    } catch (e) {
      if (mounted) setState(() => _status = '保存失败：$e');
      done.complete(false);
    } finally {
      _saving = null;
    }
    return done.future;
  }

  Future<bool> _flush() async {
    do {
      if (!await _save()) return false;
    } while (_dirty);
    return true;
  }

  Future<void> _open(String id) async {
    final request = ++_openRequest;
    await _rememberArticle();
    if (!await _flush() || request != _openRequest) return;
    final a = await AppServices.articles.get(id);
    if (!mounted || a == null || request != _openRequest) return;
    final saved = await _positions.read('article:$id');
    final progress = await _positions.read('article_progress:$id');
    if (!mounted || request != _openRequest) return;
    _busy = true;
    _restoringPosition = true;
    setState(() {
      if (widget.initialArticleId == null) _preview = saved['preview'] == true;
      _article = a;
      _progress = (progress['progress'] as num?)?.toDouble() ?? 0;
      _completed = progress['completed'] == true;
      _title.text = a.title;
      _body.text = a.body;
      _body.resetHistory();
      _body.setFormats([]);
      _dirty = false;
      _wordId = null;

      _highlight = null;
      _anchors = [];
      _words = [];
      _selection.value = const TextSelection.collapsed(offset: -1);
      _status = a.draft ? '草稿已保存' : '文章已保存';
    });
    _busy = false;
    if (_reader.hasClients) _reader.jumpTo(0);
    await _loadLinks();
    await _positions.write('article_last', {'id': id});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _article?.id != id || !_reader.hasClients) return;
      final offset = (saved['offset'] as num?)?.toDouble() ?? 0;
      _reader.jumpTo(offset.clamp(0.0, _reader.position.maxScrollExtent));
      _restoringPosition = false;
    });
  }

  Future<void> _resume() async {
    await _reload();
    final id = _article?.id;
    if (id == null) return;
    if (!_dirty && _saving == null) {
      final latest = await AppServices.articles.get(id);
      if (!mounted || _article?.id != id) return;
      if (latest == null) {
        setState(() => _article = null);
        return;
      }
      if (latest.revision != _article!.revision) {
        _busy = true;
        setState(() {
          _article = latest;
          _title.text = latest.title;
          _body.text = latest.body;
          _body.resetHistory();
        });
        _busy = false;
      }
    }
    await _loadLinks();
  }

  Future<void> _loadLinks() async {
    final id = _article?.id;
    if (id == null) return;
    final request = ++_linkRequest;
    final anchors = await AppServices.articleLinks.anchors(id),
        words = await AppServices.articleLinks.words(id);
    final categories = await AppServices.articleLinks.categories(id);
    final formats = await AppServices.articleFormatting.list(id);
    final books = await AppServices.wordbooks.wordbooks(),
        scenes = await AppServices.wordbooks.allTags();
    if (mounted && _article?.id == id && request == _linkRequest) {
      setState(() {
        _formats = formats;
        if (!_dirty && !_formatting) _body.setFormats(formats);
        _anchors = anchors;
        _words = words;
        _bookIds = categories.books;
        _sceneIds = categories.scenes;
        _books = books;
        _scenes = scenes.where((s) => s.name != '收藏').toList();
        if (!_words.any((w) => w['id'] == _wordId)) _wordId = null;
      });
      _notifySheets();
      PerformanceProbe.content('articles');
    }
  }

  Future<void> _create() async {
    if (!await _flush() || !mounted) return;
    try {
      final a = await AppServices.articles.create('未命名文章', '');
      await _reload();
      await _open(a.id);
      if (mounted) setState(() => _preview = false);
    } catch (e) {
      _error(e);
    }
  }

  Future<void> _delete(ArticleSummary item) async {
    final ok = await showDialog<bool>(
      context: _readerContext,
      builder: (c) => AlertDialog(
        title: const Text('删除文章？'),
        content: Text('删除“${item.title}”，不会删除单词和用法文本。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true || !await _flush()) return;
    try {
      await AppServices.articles.delete(item.id);
      if (_article?.id == item.id && mounted) {
        _busy = true;
        setState(() {
          _article = null;
          _title.clear();
          _body.clear();
          _anchors = [];
          _words = [];
          _wordId = null;
          _dirty = false;
          _status = '请选择或新建文章';
        });
        _busy = false;
      }
      await _reload();
    } catch (e) {
      _error(e);
    }
  }

  Future<void> _categories() async {
    if (_article == null) return;
    final books = Set<String>.from(_bookIds),
        scenes = Set<String>.from(_sceneIds);
    var query = '';
    final ok = await showDialog<bool>(
      context: _readerContext,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('文章所属词书与场景'),
          content: SizedBox(
            width: 500,
            height: 430,
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(hintText: '搜索分类'),
                  onChanged: (v) => update(() => query = v.toLowerCase()),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      _categoryHeading(
                        '词书',
                        Icons.auto_stories_outlined,
                        const Color(0xFF7556D8),
                      ),
                      for (final b in _books.where(
                        (b) => b.name.toLowerCase().contains(query),
                      ))
                        CheckboxListTile(
                          title: Text(b.name),
                          value: books.contains(b.id),
                          onChanged: (v) => update(() {
                            v == true ? books.add(b.id) : books.remove(b.id);
                          }),
                        ),
                      _categoryHeading(
                        '场景',
                        Icons.place_outlined,
                        const Color(0xFF078F86),
                      ),
                      for (final s in _scenes.where(
                        (s) => s.name.toLowerCase().contains(query),
                      ))
                        CheckboxListTile(
                          title: Text(s.name),
                          value: scenes.contains(s.id),
                          onChanged: (v) => update(() {
                            v == true ? scenes.add(s.id) : scenes.remove(s.id);
                          }),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        await AppServices.articleLinks.setCategories(
          _article!.id,
          books,
          scenes,
        );
        await _loadLinks();
      } catch (e) {
        _error(e);
      }
    }
  }

  String _selectedText(TextSelection s) =>
      s.isValid && s.end <= _body.text.length
          ? _body.text.substring(s.start, s.end)
          : '';
  Future<void> _recordReading(bool completed) async {
    final id = _article?.id;
    if (id == null || _body.text.trim().isEmpty) return;
    try {
      if (!await _flush() || !mounted || _article?.id != id) return;
      await _positions.checkIn(id);
      await _positions.saveProgress(
        id,
        completed ? 1 : _progress,
        completed: completed,
      );
      if (!mounted || _article?.id != id) return;
      setState(() {
        if (completed) {
          _completed = true;
          _progress = 1;
        }
      });
      await _reload();
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('阅读已记录，可在统计页查看阅读日历')));
    } catch (e) {
      _error(e);
    }
  }

  Widget _selectionCard(TextSelection selection, VoidCallback close) {
    final text = _selectedText(selection).trim();
    final sentence = readingSentence(
      _body.text,
      selection.start,
      selection.end,
    ).text;
    return ArticleWordCard(
      key: ValueKey(
        '${_article?.id}:${selection.start}:${selection.end}:$text',
      ),
      text: text,
      sentence: sentence,
      selection: selection,
      onClose: close,
      onAction: (action, range) {
        close();
        _action(action, range);
      },
    );
  }

  Future<void> _lookup(TextSelection selection) async {
    final text = _selectedText(selection).trim();
    if (text.isEmpty) return;
    await showDialog<void>(
      context: _readerContext,
      builder: (ctx) => Dialog(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 440,
            maxHeight: MediaQuery.sizeOf(ctx).height * .8,
          ),
          child: Theme(
            data: _readerTheme,
            child: _selectionCard(selection, () => Navigator.pop(ctx)),
          ),
        ),
      ),
    );
  }

  Future<void> _action(String action, TextSelection selection) async {
    final id = _article?.id,
        text = _selectedText(selection),
        snapshot = _body.text;
    if (id == null || text.trim().isEmpty) return;
    if (action == 'analyse' || action == 'speak') {
      if (text.trim().isEmpty || text.length > 2000) {
        _error('请选择不超过 2000 字符的句子'); return;
      }
      await showSentenceStudyDialog(_readerContext, text, analyse: action == 'analyse');
      return;
    }
    if (action == 'lookup') {
      await _lookup(selection);
      return;
    }
    try {
      if (!await _flush() ||
          !mounted ||
          _article?.id != id ||
          _body.text != snapshot) return;
      Word? target;
      final containing = _anchors
          .where(
            (a) =>
                a['status'] == 'active' &&
                (a['start_pos'] as int) <= selection.start &&
                (a['end_pos'] as int) >= selection.end,
          )
          .firstOrNull;
      if (action == 'new') {
        target = await newArticleWord(
          context,
          text,
          books: _bookIds.toSet(),
          scenes: _sceneIds.toSet(),
        );
      } else if (containing != null &&
          (action == 'word' || action == 'family')) {
        target = await AppServices.words.findById(
          containing['word_id'] as String,
        );
      } else {
        target = await pickArticleWord(
          context,
          initial: text.length < 60 &&
                  !RegExp(r'[.!?;\n]').hasMatch(text) &&
                  text.trim().split(RegExp(r'\s+')).length <= 3
              ? text
              : '',
        );
      }
      if (target == null ||
          !mounted ||
          _article?.id != id ||
          _body.text != snapshot) return;
      final example = action == 'new' ? await chooseReadingExample(_readerContext, snapshot, selection) : null;
      if (!mounted || _article?.id != id || _body.text != snapshot) return;
      final a = _article!;
      if (action == 'word' || action == 'family') {
        await AppServices.articleLinks.appendUsage(
          id,
          target.id,
          action,
          selection.start,
          selection.end,
          text,
          a.revision,
        );
      } else if (containing != null &&
          containing['start_pos'] == selection.start &&
          containing['end_pos'] == selection.end) {
        await AppServices.articleLinks.changeAnchor(
          containing['id'] as String,
          target.id, exampleText:example?.text,exampleNote:example?.note,
        );
      } else {
        await AppServices.articleLinks.link(
          id,
          target.id,
          start: selection.start,
          end: selection.end,
          text: text,
          revision: a.revision,exampleText:example?.text,exampleNote:example?.note,
        );
      }
      if (mounted) {
        setState(() => _wordId = target!.id);
        await _loadLinks();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              action == 'word'
                  ? '已追加到此处单词用法'
                  : action == 'family'
                      ? '已追加到此处词族用法'
                      : '已关联词条并添加原文例句',
            ),
          ),
        );
      }
    } catch (e) {
      _error(e);
    }
  }

  Future<void> _selectWord(String word, String anchor) async {
    setState(() {
      _wordId = word;

      final range = _anchors.where((a) => a['id'] == anchor).firstOrNull;
      _selection.value = range == null
          ? const TextSelection.collapsed(offset: -1)
          : TextSelection(
              baseOffset: range['start_pos'] as int,
              extentOffset: range['end_pos'] as int,
            );
    });
    _notifySheets();
    if (_contentWidth < 1100 && mounted) _showVocabulary();
  }

  Future<void> _repair(Map<String, Object?> anchor) async {
    final s = _selection.value, text = _selectedText(s);
    if (text.isEmpty) {
      _error('先在正文中选择正确的位置，再点击“用当前选区修复”');
      return;
    }
    try {
      if (!await _flush()) return;
      await AppServices.articleLinks.repairAnchor(
        anchor['id'] as String,
        s.start,
        s.end,
        text,
        _article!.revision,
      );
      await _loadLinks();
    } catch (e) {
      _error(e);
    }
  }

  Future<void> _manageLinks() async {
    await showDialog<void>(
      context: _readerContext,
      builder: (c) => ValueListenableBuilder<int>(
        valueListenable: articleDataChanges,
        builder: (c, _, __) => AlertDialog(
          title: const Text('管理正文链接'),
          content: SizedBox(
            width: 560,
            height: 430,
            child: FutureBuilder(
              future: AppServices.articleLinks.anchors(_article!.id),
              builder: (c, s) {
                if (!s.hasData)
                  return const Center(child: CircularProgressIndicator());
                return ListView(
                  children: [
                    if (s.data!.isEmpty) const Text('尚未建立正文链接'),
                    for (final a in s.data!)
                      ListTile(
                        title: Text(a['text'] as String),
                        subtitle: Text(
                          '${a['status'] == 'active' ? '原文位置' : '待确认位置'}：${a['start_pos']}',
                        ),
                        onTap: () {
                          Navigator.pop(c);
                          setState(() => _preview = true);
                          _selectWord(
                            a['word_id'] as String,
                            a['id'] as String,
                          );
                        },
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) async {
                            Navigator.pop(c);
                            try {
                              if (v == 'remove') {
                                await AppServices.articleLinks.unlink(
                                  a['id'] as String,
                                );
                              } else if (v == 'change') {
                                final w = await pickArticleWord(context);
                                if (w != null)
                                  await AppServices.articleLinks.changeAnchor(
                                    a['id'] as String,
                                    w.id,
                                  );
                              } else {
                                await _repair(a);
                              }
                              await _loadLinks();
                            } catch (e) {
                              _error(e);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'change',
                              child: Text('修改关联词条'),
                            ),
                            PopupMenuItem(
                              value: 'repair',
                              child: Text('用当前选区修复'),
                            ),
                            PopupMenuItem(
                              value: 'remove',
                              child: Text('取消正文链接'),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('关闭'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _locateSource(String id) async {
    final rows = await AppServices.db.query(
      'usage_article_source',
      where: 'id=? AND article_id=?',
      whereArgs: [id, _article?.id],
    );
    if (!mounted) return;
    if (rows.isEmpty) {
      final anchor = _anchors.where((a) => a['id'] == id &&
          a['status'] == 'active' && a['word_deleted'] != 1).firstOrNull;
      if (anchor == null) return;
      final start = anchor['start_pos'] as int, end = anchor['end_pos'] as int;
      if (start < 0 || end <= start || end > _body.text.length ||
          _body.text.substring(start, end) != anchor['text']) return;
      setState(() => _wordId = anchor['word_id'] as String);
      _jump(TextSelection(baseOffset: start, extentOffset: end));
      return;
    }
    final source = rows.single;
    int? start, end;
    if (source['source_status'] == 'active') {
      start = source['source_start'] as int?;
      end = source['source_end'] as int?;
    } else if (source['source_status'] == 'unresolved') {
      _error('来源原文已修改，原位置待确认');
    }
    if (start == null && source['source_status'] != 'unresolved') {
      final a = _anchors
          .where(
            (a) => a['id'] == source['anchor_id'] && a['status'] == 'active',
          )
          .firstOrNull;
      start = a?['start_pos'] as int?;
      end = a?['end_pos'] as int?;
    }
    setState(() => _wordId = source['word_id'] as String);
    if (start != null && end != null && end <= _body.text.length)
      _jump(TextSelection(baseOffset: start, extentOffset: end));
  }

  void _jump(TextSelection range) {
    _highlightTimer?.cancel();
    setState(() => _highlight = range);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      EditableTextState? editable;
      var localOffset = range.start;
      void visit(Element e) {
        if (e is StatefulElement && e.state is EditableTextState) {
          final state = e.state as EditableTextState;
          final paragraph =
              e.findAncestorWidgetOfExactType<ArticleReadingText>();
          final start = paragraph?.sourceStart ?? 0;
          if (range.start >= start &&
              range.start <= start + state.widget.controller.text.length) {
            editable = state;
            localOffset =
                ArticleReadingText.displayOffsetFor(e, range.start - start);
          }
        }
        e.visitChildren(visit);
      }

      _readerKey.currentContext?.visitChildElements(visit);
      if (editable != null && _reader.hasClients) {
        final caret = editable!.renderEditable.getLocalRectForCaret(
          TextPosition(
            offset: localOffset,
          ),
        );
        final pos = editable!.renderEditable.localToGlobal(caret.topLeft);
        final viewport =
            _viewportKey.currentContext?.findRenderObject() as RenderBox?;
        if (viewport != null) {
          final target = (_reader.offset +
                  pos.dy -
                  viewport.localToGlobal(Offset.zero).dy -
                  65)
              .clamp(0.0, _reader.position.maxScrollExtent);
          _reader.animateTo(
            target,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
      }
    });
    _highlightTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _highlight = null);
    });
  }

  Widget _categoryHeading(String title, IconData icon, Color color) =>
      Container(
        margin: const EdgeInsets.only(top: 16, bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .09),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 8),
            Text(
              title,
              style: TextStyle(color: color, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      );

  TextStyle get _readingStyle => TextStyle(
        fontSize: _font,
        height: _lineHeight,
        fontFamily: _prefs.readingFont,
        fontFamilyFallback: [_prefs.globalFont, 'Microsoft YaHei'],
        fontWeight:
            _prefs.flag('reading_bold') ? FontWeight.bold : FontWeight.normal,
        fontStyle:
            _prefs.flag('reading_italic') ? FontStyle.italic : FontStyle.normal,
        decoration:
            _prefs.flag('reading_underline') ? TextDecoration.underline : null,
        color: _prefs.flag('reading_highlight') ? _readerTheme.colorScheme.primary : _readerTheme.colorScheme.onSurface,
      );
  Widget _readingContent() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _title.text,
            style: _prefs.fontStyle(
              'article_title',
              const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            width: 32,
            height: 2,
            color: _readerTheme.colorScheme.primary.withValues(alpha: .45),
          ),
          const SizedBox(height: 30),
          ArticleReadingText(
            key: _readerKey,
            selection: _focus ? null : _selection,
            articleId: _article?.id,
            body: _body.text,
            font: _font,
            lineHeight: _lineHeight,
            family: _prefs.readingFont,
            fallbackFamily: _prefs.globalFont,
            bold: _prefs.flag('reading_bold'),
            italic: _prefs.flag('reading_italic'),
            underline: _prefs.flag('reading_underline'),
            highlightAll: _prefs.flag('reading_highlight'),
            numberParagraphs: _prefs.flag('paragraph_numbers', fallback: true),
            plain: _focus,
            formats: _formats,
            anchors: _body.text == _article?.body
                ? _anchors
                    .where((a) => a['revision'] == _article?.revision)
                    .toList()
                : [],
            onWord: _selectWord,
            onAction: _action,
            onSelection: (s) => _selection.value = s,
            highlight: _highlight,
          ),
        ],
      );
  Widget _reading() => SingleChildScrollView(
        key: _viewportKey,
        controller: _reader,
        padding: const EdgeInsets.all(24),
        child: _paper(_readingContent()),
      );

  Future<void> _format(String kind, {String? value}) async {
    if (_formatting) return;
    final selection = _selection.value,
        snapshot = _body.text,
        id = _article?.id;
    if (id == null) return;
    if (_selectedText(selection).isEmpty) {
      if (kind == 'font') {
        await _prefs.set('reading_family', value!);
      } else {
        await _prefs.set('reading_$kind', !_prefs.flag('reading_$kind'));
      }
      return;
    }
    _formatting = true;
    try {
      if (!await _flush() || _article?.id != id || snapshot != _body.text)
        return;
      if (['bold', 'italic', 'underline', 'highlight'].contains(kind) &&
          _prefs.flag('reading_$kind')) {
        value = _styleSelected(kind) ? '0' : '1';
      }
      await AppServices.articleFormatting.apply(
        id,
        _article!.revision,
        selection.start,
        selection.end,
        _selectedText(selection),
        kind,
        value: value,
      );
      final rows = await AppServices.articleFormatting.list(id);
      _body.recordFormats(rows);
      _body.selection = selection;
      _selection.value = selection;
      await _loadLinks();
      if (!_preview) _bodyFocus.requestFocus();
      if (mounted) setState(() {});
    } catch (e) {
      _error(e);
    } finally {
      _formatting = false;
    }
  }

  Future<void> _clearFormatting() async {
    if (_formatting || _article == null) return;
    _formatting = true;
    try {
      if (!await _flush()) return;
      await AppServices.articleFormatting.clear(_article!.id);
      _body.recordFormats([]);
      await _loadLinks();
    } catch (e) {
      _error(e);
    } finally {
      _formatting = false;
    }
  }

  Future<void> _togglePreview() async {
    if (!_preview && !await _flush()) return;
    if (mounted) setState(() => _preview = !_preview);
  }

  void _toggleFocus() {
    articleFocus.value = !_focus;
    setState(() => _focus = !_focus);
  }

  bool get _rightPanelVisible =>
      (_settingsOpen && _contentWidth >= 600) ||
      ((_contentWidth >= 1100 || _vocabularyRequested) &&
          !_prefs.flag('article_vocab_collapsed'));
  void _toggleVocabulary() {
    if (_settingsOpen || _rightPanelVisible) {
      setState(() {
        _settingsOpen = false;
        _vocabularyRequested = false;
      });
      _prefs.set('article_vocab_collapsed', true);
    } else if (_contentWidth >= 600) {
      setState(() => _vocabularyRequested = true);
      _prefs.set('article_vocab_collapsed', false);
    } else {
      _showVocabulary();
    }
  }

  void _togglePanel(String name) => _prefs.set(
        'article_${name}_collapsed',
        !_prefs.flag('article_${name}_collapsed'),
      );
  void _toggleControls() {
    _prefs.set(
      'article_controls_pinned',
      !_prefs.flag('article_controls_pinned'),
    );
  }

  Map<String, VoidCallback> get _shortcuts => {
        'article_new': () => _create(),
        'article_save': () => _save(draft: false),
        'article_preview': () => _togglePreview(),
        'article_focus': _toggleFocus,
        'article_list': () => _togglePanel('list'),
        'article_vocabulary': _toggleVocabulary,
        'article_controls': _toggleControls,
        'add_word': () => _action('new', _selection.value),
        'link_word': () => _action('link', _selection.value),
        'word_usage': () => _action('word', _selection.value),
        'family_usage': () => _action('family', _selection.value),
        for (final kind in ['bold', 'italic', 'underline', 'highlight'])
          '$kind': () => _format(kind),
        'font_larger': () => _changeSize(1),
        'font_smaller': () => _changeSize(-1),
      };
  Widget _list() => Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '文章',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: '新建文章',
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _search,
              onChanged: (_) => _reload(),
              decoration: const InputDecoration(
                hintText: '搜索标题或正文',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Column(
              children: [
                AppSelect<String>(
                  value: _filterBook ?? '',
                  label: '所属词书',
                  items: [
                    (value: '', label: '全部词书'),
                    for (final b in _books) (value: b.id, label: b.name),
                  ],
                  onChanged: (v) {
                    setState(() => _filterBook = v.isEmpty ? null : v);
                    _reload();
                  },
                ),
                const SizedBox(height: 6),
                AppSelect<String>(
                  value: _filterScene ?? '',
                  label: '所属场景',
                  items: [
                    (value: '', label: '全部场景'),
                    for (final t in _scenes) (value: t.id, label: t.name),
                  ],
                  onChanged: (v) {
                    setState(() => _filterScene = v.isEmpty ? null : v);
                    _reload();
                  },
                ),
                if (_filterBook != null || _filterScene != null)
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _filterBook = null;
                        _filterScene = null;
                      });
                      _reload();
                    },
                    child: const Text('重置筛选'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: _items.length,
              itemBuilder: (c, i) {
                final a = _items[i];
                return ListTile(
                  selected: a.id == _article?.id,
                  title: Text(
                    a.title,
                    style: _prefs.fontStyle(
                      'article_title',
                      const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${a.draft ? '草稿 · ' : ''}${a.length} 字符 · ${_progressByArticle[a.id]?['completed'] == true ? '已读完' : '${(((a.id == _article?.id ? _progress : _progressByArticle[a.id]?["progress"]) as num? ?? 0) * 100).round()}%'}',
                  ),
                  onTap: () => _open(a.id),
                  trailing: IconButton(
                    tooltip: '删除文章',
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: () => _delete(a),
                  ),
                );
              },
            ),
          ),
        ],
      );
  bool get _hasSelection => _selectedText(_selection.value).isNotEmpty;
  double get _selectionSize {
    final s = _selection.value;
    final row = _formats
        .where(
          (r) =>
              r['status'] == 'active' &&
              r['kind'] == 'size' &&
              (r['start_pos'] as int) <= s.start &&
              (r['end_pos'] as int) >= s.end,
        )
        .lastOrNull;
    return (double.tryParse(row?['value'] as String? ?? '') ?? _font).clamp(
      12,
      72,
    );
  }

  void _changeSize(int delta) {
    if (_hasSelection) {
      _format('size', value: '${(_selectionSize + delta).clamp(12, 72)}');
    } else {
      _setFont((_font + delta).clamp(16, 36));
    }
  }

  bool _styleSelected(String kind) {
    if (!_hasSelection) return _prefs.flag('reading_$kind');
    final s = _selection.value;
    final styles = _formats.where(
      (r) =>
          r['status'] == 'active' &&
          r['kind'] == kind &&
          (r['start_pos'] as int) <= s.start &&
          (r['end_pos'] as int) >= s.end,
    );
    return styles.isEmpty
        ? _prefs.flag('reading_$kind')
        : styles.last['value'] != '0';
  }

  Widget _settings() => TextFieldTapRegion(
        groupId: _formatTapGroup,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('行距 ${_lineHeight.toStringAsFixed(1)}'),
            Slider(
              key: const ValueKey('article-line-height'),
              value: _lineHeight,
              min: 1.2,
              max: 2.6,
              divisions: 14,
              onChanged: (value) {
                setState(() => _lineHeight = value);
                _notifySheets();
                _positions.write('article_line_height', {'value': value});
              },
            ),
            Text(
              _hasSelection
                  ? '选区字号 ${(_pendingSelectionSize ?? _selectionSize).round()}'
                  : '正文字号 ${_font.round()}',
            ),
            Slider(
                key: const ValueKey('article-font-size'),
                value: _hasSelection
                    ? (_pendingSelectionSize ?? _selectionSize)
                    : _font,
                min: _hasSelection ? 12 : 16,
                max: _hasSelection ? 72 : 36,
                divisions: _hasSelection ? 60 : 20,
                onChanged: (value) {
                  if (_hasSelection) {
                    _pendingSelectionSize = value;
                    _notifySheets();
                  } else {
                    _setFont(value);
                  }
                },
                onChangeEnd: (value) {
                  if (_hasSelection) {
                    _pendingSelectionSize = null;
                    _format('size', value: '${value.round()}');
                  }
                }),
            OutlinedButton.icon(
              onPressed: () async {
                final font = await chooseFont(context, _prefs.readingFont);
                if (font != null) _format('font', value: font);
              },
              icon: const Icon(Icons.font_download_outlined, size: 18),
              label: Text(fontLabels[_prefs.readingFont] ?? _prefs.readingFont),
            ),
            const SizedBox(height: 10),
            const Text(
              '选中文字时设置局部格式；无选区时调整全文阅读样式。',
              style: TextStyle(fontSize: 12, color: Colors.blueGrey),
            ),
            Wrap(
              spacing: 2,
              children: [
                for (final item in [
                  ('bold', Icons.format_bold, '加粗'),
                  ('italic', Icons.format_italic, '斜体'),
                  ('underline', Icons.format_underlined, '下划线'),
                  ('highlight', Icons.highlight_outlined, '高亮'),
                ])
                  IconButton(
                    tooltip: '${item.$3}（${_prefs.keyLabel(item.$1)}）',
                    onPressed: () => _format(item.$1),
                    isSelected: _styleSelected(item.$1),
                    icon: Icon(item.$2),
                  ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('显示段落编号'),
              value: _prefs.flag('paragraph_numbers', fallback: true),
              onChanged: (v) => _prefs.set('paragraph_numbers', v),
            ),
            if (_formats.isNotEmpty)
              TextButton(
                onPressed: _clearFormatting,
                child: const Text('清除本文局部格式'),
              ),
            Text(
              '${_body.text.length} 字符 · $_status',
              style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
            ),
          ],
        ),
      );
  Widget _vocabulary() => ListView(
        primary: false, padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '文章词汇 · ${_words.length}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _article == null ? null : _manageLinks,
                      icon: const Icon(Icons.link, size: 17),
                      label: const Text('管理链接'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_words.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Text('在编辑或预览中选中文字，点击“添加／关联单词”或按快捷键，即可加入词库并关联本文。'),
                  ),
                for (var i = 0; i < _words.length; i++)
                  _wordPanel(_words[i], i + 1),
                if (_anchors.any(
                  (a) => a['status'] != 'active' || a['word_deleted'] == 1,
                ))
                  const Padding(
                    padding: EdgeInsets.only(top: 16),
                    child: Text(
                      '有正文链接位置待确认，请打开“管理链接”修复。',
                      style: TextStyle(color: Colors.deepOrange),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
  Widget _wordPanel(Map<String, Object?> row, int index) {
    final word = Word.fromMap(row), selected = word.id == _wordId;
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ExpansionTile(
        key: ValueKey('${word.id}-$selected'),
        initiallyExpanded: selected,
        tilePadding: const EdgeInsets.symmetric(horizontal: 10),
        childrenPadding: EdgeInsets.zero,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        expandedAlignment: Alignment.centerLeft,
        shape: const Border(),
        collapsedShape: const Border(),
        backgroundColor: _readerTheme.colorScheme.surface,
        collapsedBackgroundColor: _readerTheme.colorScheme.surface,
        leading: Text(
          '$index.',
          style: TextStyle(
            color: _readerTheme.colorScheme.primary,
            fontSize: 19,
            fontFamily: 'Georgia',
            fontWeight: FontWeight.w700,
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: WordLabel(
                word.headword,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                wordId: word.id,
                style: TextStyle(
                  color: _readerTheme.colorScheme.primary,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              tooltip: '定位到文章',
              onPressed: () => _locateWord(word.id),
              icon: const Icon(Icons.my_location_rounded, size: 17),
            ),
            TextButton(
              onPressed: () => _openWord(word),
              child: const Text('详情'),
            ),
          ],
        ),
        subtitle: FutureBuilder(
          future: AppServices.words.sensesOf(word.id),
          builder: (c, s) => DefinitionText(
            s.hasData ? conciseGloss(s.data!, separator: '\n') : '加载释义…',
            style: TextStyle(color: _readerTheme.colorScheme.onSurface),
            maxLines: 8,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        onExpansionChanged: (v) {
          if (v) {
            _wordId = word.id;
          }
        },
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FutureBuilder(
                  future: AppServices.words.pronunciationsOf(word.id),
                  builder: (c, s) => Text(
                    (s.data ?? [])
                        .map((p) => '${p.accent} /${p.ipa ?? ''}/')
                        .join('  '),
                  ),
                ),
                Wrap(
                  children: [
                    if (row['first_position'] == null)
                      const Text(
                        '尚未定位原文',
                        style: TextStyle(color: Colors.orange),
                      ),
                  ],
                ),
                FutureBuilder(
                  future: AppServices.articleLinks.articleUsages(
                    _article!.id,
                    word.id,
                  ),
                  builder: (c, s) {
                    if (!s.hasData) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final scope in ['word', 'family']) ...[
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                scope == 'word' ? '此处单词用法' : '此处词族用法',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _addPanelUsage(word, scope),
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('添加用法'),
                              ),
                            ],
                          ),
                          if (!s.data!.any((u) => u['scope'] == scope))
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                '暂无本篇文章的相关用法',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.blueGrey,
                                ),
                              ),
                            ),
                          for (final u in s.data!.where(
                            (u) => u['scope'] == scope,
                          ))
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  MarkdownBody(data: '- ${u['text']}'),
                                ],
                              ),
                            ),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openWord(Word word) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => WordDetailScreen(word: word)),
    );
    await _loadLinks();
  }

  Future<void> _addPanelUsage(Word word, String scope) async {
    final text = await showDialog<String>(
      context: _readerContext,
      builder: (_) => UsageInputDialog(
        title: '添加${scope == 'word' ? '此处单词' : '此处词族'}用法 · ${word.headword}',
      ),
    );
    if (text == null || _article == null) return;
    try {
      await AppServices.articleLinks.appendTypedUsage(
        _article!.id,
        word.id,
        scope,
        text,
      );
      await _loadLinks();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  void _locateWord(String word) {
    final anchor = _anchors
        .where((a) => a['word_id'] == word && a['status'] == 'active')
        .firstOrNull;
    if (anchor == null) {
      _error('这个词尚未定位原文，请在管理链接中选择原文位置');
      return;
    }
    setState(() => _preview = true);
    _jump(
      TextSelection(
        baseOffset: anchor['start_pos'] as int,
        extentOffset: anchor['end_pos'] as int,
      ),
    );
  }

  Widget _live(Widget Function() child) => ValueListenableBuilder<int>(
        valueListenable: _changes,
        builder: (_, __, ___) => child(),
      );
  void _showReadingSettings() {
    final selected = _preview ? _selection.value : _body.selection;
    if (selected.isValid) _selection.value = selected;
    setState(() => _settingsOpen = !_settingsOpen);
    if (!_preview && selected.isValid && !selected.isCollapsed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _preview) return;
        _body.selection = selected;
        _selection.value = selected;
        _bodyFocus.requestFocus();
      });
    }
  }

  Widget _sidePanel() => Column(
        children: [
          if (_settingsOpen) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '格式与阅读',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: '收起格式设置',
                    onPressed: () => setState(() => _settingsOpen = false),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 6,
              child: SingleChildScrollView(
                key: const ValueKey('article-format-sidebar'),
                padding: const EdgeInsets.all(12),
                child: _live(_settings),
              ),
            ),
            const Divider(height: 1),
          ],
          Expanded(flex: 4, child: _vocabulary()),
        ],
      );
  void _showVocabulary() {
    if (_contentWidth >= 1100 && _prefs.flag('article_vocab_collapsed')) {
      _prefs.set('article_vocab_collapsed', false);
      return;
    }
    showModalBottomSheet<void>(
      context: _readerContext,
      isScrollControlled: true,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: _live(_vocabulary),
      ),
    );
  }

  Widget _card(Widget child) => Material(
        color: Color.lerp(
          _readerTheme.colorScheme.surface,
          _readerTheme.scaffoldBackgroundColor,
          .35,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: _readerTheme.colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
  Widget _controls() => Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('编辑')),
                    ButtonSegment(value: true, label: Text('全文预览')),
                  ],
                  selected: {_preview},
                  onSelectionChanged: (v) {
                    if (v.first != _preview) _togglePreview();
                  },
                ),
                IconButton(
                  tooltip: '撤销（Ctrl+Z）',
                  onPressed: _body.canUndo ? () => _undo() : null,
                  icon: const Icon(Icons.undo, size: 19),
                ),
                IconButton(
                  tooltip: '重做（Ctrl+Shift+Z）',
                  onPressed: _body.canRedo ? () => _undo(redo: true) : null,
                  icon: const Icon(Icons.redo, size: 19),
                ),
                OutlinedButton(
                  onPressed: () => _save(draft: true),
                  child: const Text('保存草稿'),
                ),
                OutlinedButton(
                  onPressed: () => _save(draft: false),
                  child: const Text('保存文章'),
                ),
                IconButton(
                  tooltip: '专注模式',
                  onPressed: _toggleFocus,
                  icon: const Icon(Icons.fullscreen),
                ),
                IconButton(
                  tooltip: '管理正文链接',
                  onPressed: _manageLinks,
                  icon: const Icon(Icons.link),
                ),
                ValueListenableBuilder<TextSelection>(
                  valueListenable: _selection,
                  builder: (c, s, _) => OutlinedButton.icon(
                    onPressed: _selectedText(s).trim().isEmpty
                        ? null
                        : () => _lookup(s),
                    icon: const Icon(Icons.search, size: 18),
                    label: const Text('查词'),
                  ),
                ),
                ValueListenableBuilder<TextSelection>(valueListenable: _selection,
                  builder: (c, s, _) => PopupMenuButton<String>(tooltip: '选句学习',
                    enabled: _selectedText(s).trim().isNotEmpty,
                    onSelected: (value) => _action(value, s),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'analyse', child: Text('解析句子')),
                      PopupMenuItem(value: 'speak', child: Text('朗读选句')),
                    ], child: const Padding(padding: EdgeInsets.all(12), child: Text('选句学习')))),
                ValueListenableBuilder<TextSelection>(
                  valueListenable: _selection,
                  builder: (c, s, _) => OutlinedButton.icon(
                    onPressed: _selectedText(s).trim().isEmpty
                        ? null
                        : () => _action('new', s),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('添加／关联单词'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_article != null) ...[
              Tooltip(
                message: ReadingPositions.difficulty(_body.text).reason,
                child: Text(
                  '难度：${ReadingPositions.difficulty(_body.text).label}（综合估计）',
                ),
              ),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    _completed
                        ? '已读完'
                        : '阅读进度 ${(_progress * 100).round()}%（最远滚动位置）',
                  ),
                  TextButton.icon(
                    onPressed: () => _recordReading(false),
                    icon: const Icon(Icons.calendar_today, size: 17),
                    label: const Text('今日阅读打卡'),
                  ),
                  TextButton.icon(
                    onPressed: _body.text.trim().isEmpty
                        ? null
                        : () => _recordReading(true),
                    icon: const Icon(Icons.done_all, size: 17),
                    label: const Text('标记读完'),
                  ),
                ],
              ),
              LinearProgressIndicator(value: _completed ? 1 : _progress),
              const SizedBox(height: 8),
            ],
            Text(
              _status,
              style: TextStyle(
                fontSize: 12,
                color: _status.contains('失败') ? Colors.red : Colors.blueGrey,
              ),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final b in _books.where((b) => _bookIds.contains(b.id)))
                  Chip(
                    backgroundColor: const Color(0xFFF0EBFF),
                    label: Text(
                      '词书 · ${b.name}',
                      style: const TextStyle(color: Color(0xFF7556D8)),
                    ),
                  ),
                for (final s in _scenes.where((s) => _sceneIds.contains(s.id)))
                  Chip(
                    backgroundColor: const Color(0xFFE6F5F1),
                    label: Text(
                      '场景 · ${s.name}',
                      style: const TextStyle(color: Color(0xFF078F86)),
                    ),
                  ),
                TextButton.icon(
                  onPressed: _categories,
                  icon: const Icon(Icons.folder_outlined, size: 17),
                  label: const Text('所属词书与场景'),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _editor() => Column(
        children: [
          TextFieldTapRegion(groupId: _formatTapGroup, child: _paneBar()),
          _readerToolbar(),
          if (_settingsOpen && _contentWidth < 600)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .35,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: _live(_settings),
              ),
            ),
          if (_prefs.flag('article_controls_pinned'))
            ConstrainedBox(
              key: const ValueKey('article-pinned-controls'),
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .38,
              ),
              child: SingleChildScrollView(
                  child: TextFieldTapRegion(
                      groupId: _formatTapGroup, child: _controls())),
            ),
          Expanded(
            child: CustomScrollView(
              key: _viewportKey,
              controller: _reader,
              slivers: [
                if (!_prefs.flag('article_controls_pinned'))
                  SliverToBoxAdapter(
                    child: Padding(
                        padding: EdgeInsets.zero,
                        child: TextFieldTapRegion(
                            groupId: _formatTapGroup, child: _controls())),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 36, 20, 28),
                  sliver: SliverToBoxAdapter(
                    child: _paper(
                      _preview
                          ? TapRegion(
                              groupId: _formatTapGroup,
                              onTapOutside: _deselectOutside,
                              child: _readingContent(),
                            )
                          : Column(
                              children: [
                                TextField(
                                  controller: _title,
                                  style: _prefs.fontStyle(
                                    'article_title',
                                    const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  decoration: const InputDecoration(
                                    labelText: '文章标题',
                                  ),
                                ),
                                const SizedBox(height: 18),
                                ParagraphNumberGutter(
                                  body: _body.text,
                                  style: _readingStyle,
                                  enabled: _prefs.flag(
                                    'paragraph_numbers',
                                    fallback: true,
                                  ),
                                  child: TextField(
                                    key: const ValueKey('article-body-editor'),
                                    selectionHeightStyle:
                                        ui.BoxHeightStyle.tight,
                                    selectionWidthStyle: ui.BoxWidthStyle.tight,
                                    controller: _body,
                                    focusNode: _bodyFocus,
                                    groupId: _formatTapGroup,
                                    onTapOutside: _deselectOutside,
                                    maxLines: null,
                                    minLines: 12,
                                    keyboardType: TextInputType.multiline,
                                    style: _readingStyle,
                                    decoration: const InputDecoration(
                                      hintText: '在此粘贴完整文章，保留段落和换行',
                                      border: InputBorder.none,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                    contextMenuBuilder: (c, state) =>
                                        selectionMenu(
                                      context: c,
                                      anchors: state.contextMenuAnchors,
                                      buttonItems: [
                                        ...state.contextMenuButtonItems,
                                        if (!state.textEditingValue.selection
                                            .isCollapsed)
                                          for (final item in [
                                            ('lookup', '查词'),
                                            ('analyse', '解析句子'),
                                            ('speak', '朗读选句'),
                                            ('new', '添加／关联单词'),
                                          ])
                                            ContextMenuButtonItem(
                                              label: item.$2,
                                              onPressed: () {
                                                final s = state
                                                    .textEditingValue.selection;
                                                state.hideToolbar();
                                                _action(item.$1, s);
                                              },
                                            ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
  Widget _paneBar() => Row(
        children: [
          if (MediaQuery.sizeOf(context).width < 920)
            Builder(
              builder: (c) => IconButton(
                tooltip: '展开导航',
                onPressed: () => Scaffold.of(c).openDrawer(),
                icon: const PanelToggleIcon(),
              ),
            ),
          IconButton(
            tooltip:
                _contentWidth < 820 || _prefs.flag('article_list_collapsed')
                    ? '展开文章列表'
                    : '收起文章列表',
            onPressed: () {
              if (_contentWidth >= 820)
                _togglePanel('list');
              else
                _showList();
            },
            icon: const PanelToggleIcon(),
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: '新建文章',
                  onPressed: _create,
                  icon: const Icon(Icons.add, size: 19),
                ),
                IconButton(
                  tooltip: '阅读设置',
                  onPressed: _showReadingSettings,
                  icon: const Icon(Icons.tune_rounded, size: 19),
                ),
                IconButton(
                  tooltip: _prefs.flag('article_controls_pinned')
                      ? '收起文章选项'
                      : '展开文章选项',
                  onPressed: _toggleControls,
                  icon: Icon(
                    _prefs.flag('article_controls_pinned')
                        ? Icons.expand_less
                        : Icons.expand_more,
                    size: 19,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _rightPanelVisible || _settingsOpen ? '收起词汇栏' : '展开词汇栏',
            onPressed: _toggleVocabulary,
            icon: const PanelToggleIcon(right: true),
          ),
        ],
      );
  void _showList() {
    if (_contentWidth >= 820) {
      _prefs.set('article_list_collapsed', false);
      return;
    }
    showModalBottomSheet<void>(
      context: _readerContext,
      isScrollControlled: true,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: _live(_list),
      ),
    );
  }

  Widget _handle(String name, double width, bool left) => MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: GestureDetector(
          key: ValueKey('resize-$name'),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) => _prefs.set(
            'article_${name}_width',
            (width + (left ? d.delta.dx : -d.delta.dx)).clamp(
              left ? 160.0 : 180.0,
              double.infinity,
            ),
            persist: false,
          ),
          onHorizontalDragEnd: (_) => _prefs.save(),
          child: const SizedBox(
            width: 10,
            child: Center(
              child:
                  Icon(Icons.drag_indicator, size: 10, color: Colors.blueGrey),
            ),
          ),
        ),
      );
  Widget _layout(BoxConstraints box) {
    _contentWidth = box.maxWidth;
    final list = box.maxWidth >= 820 && !_prefs.flag('article_list_collapsed'),
        vocab = ((box.maxWidth >= 1100 || _vocabularyRequested) &&
                !_prefs.flag('article_vocab_collapsed')) ||
            (_settingsOpen && box.maxWidth >= 600);
    final available = box.maxWidth - 24;
    final lw = _prefs
        .number('article_list_width', 210, 160, double.infinity)
        .clamp(
          160.0,
          (available - 270 - (vocab ? 190 : 0)).clamp(160.0, double.infinity),
        );
    final vw =
        _prefs.number('article_vocab_width', 280, 180, double.infinity).clamp(
              180.0,
              (available - (list ? lw + 10 : 0) - 250).clamp(
                180.0,
                double.infinity,
              ),
            );
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (list) ...[
            SizedBox(width: lw, child: _card(_list())),
            _handle('list', lw, true),
          ],
          Expanded(
            child: _card(
              _article == null
                  ? Column(
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  icon: const Icon(
                                    Icons.view_sidebar_outlined,
                                    size: 18,
                                  ),
                                  onPressed: _showList,
                                  label: const Text('文章列表'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _create,
                                  icon: const Icon(Icons.add, size: 18),
                                  label: const Text('新建文章'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _showVocabulary,
                                  icon: const Icon(
                                    Icons.menu_book_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('文章词汇'),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Expanded(
                          child: Center(child: Text('新建文章，粘贴正文后开始阅读')),
                        ),
                      ],
                    )
                  : _editor(),
            ),
          ),
          if (vocab) ...[
            _handle('vocab', vw, false),
            SizedBox(width: vw, child: _card(_sidePanel())),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _prefs,
        builder: (context, _) => Theme(
          data: _readerTheme,
          child: CallbackShortcuts(
            bindings: _prefs.bindings({
              for (final e in _shortcuts.entries)
                e.key: () {
                  if (ModalRoute.of(context)?.isCurrent != false) e.value();
                },
            }),
            child: PopScope(
              canPop: _allowPop || (!_dirty && _saving == null),
              onPopInvokedWithResult: (didPop, result) async {
                if (!didPop && await _flush() && mounted) {
                  setState(() => _allowPop = true);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) Navigator.pop(context);
                  });
                }
              },
              child: WorkspaceResume(
                onResume: _resume,
                child: Scaffold(
                  backgroundColor: _readerTheme.scaffoldBackgroundColor,
                  drawer: const WorkspaceDrawer(),
                  body: SafeArea(
                    child: ReaderSelectionPopover(selection:_selection,scrollController:_reader,
                      cardBuilder:_selectionCard,enabled:!_focus,
                      child: _focus
                        ? Column(
                            children: [
                              _readerToolbar(focused: true),
                              Expanded(child: _reading()),
                            ],
                          )
                        : LayoutBuilder(builder: (c, b) => _layout(b))),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_handleShortcut);
    articleDataChanges.removeListener(_externalChange);
    _positionTimer?.cancel();
    _rememberArticle();
    _timer?.cancel();
    _highlightTimer?.cancel();
    _reader.dispose();
    _title.dispose();
    _bodyFocus.dispose();
    _selection.removeListener(_selectionChanged);
    _selection.dispose();
    _changes.dispose();
    _body.dispose();
    _search.dispose();
    if (articleFocus.value)
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => articleFocus.value = false,
      );
    super.dispose();
  }
}
