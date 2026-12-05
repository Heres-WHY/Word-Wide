import 'usage_markdown_view.dart';
import '../core/bilingual_span.dart';
import 'equal_height_pair.dart';
import 'ai_pronunciation_button.dart';
import 'word_detail_controls.dart';
import 'word_detail_section.dart';
import 'word_example_list.dart';
import 'example_search_screen.dart';
import '../core/performance_probe.dart';
import 'usage_word_links.dart';
import 'panel_toggle_icon.dart';
import 'navigation_editor.dart';
import 'part_of_speech.dart';
import 'usage_editing_controller.dart';
import '../data/article_events.dart';
import 'theme_colors.dart';
import 'meaning_source.dart';
import 'usage_linked_text.dart';
import '../core/definition_parts.dart';
import 'package:flutter/services.dart';
import 'article_actions.dart';
import 'word_label.dart';
import '../data/family_catalog.dart';
import '../learning/word_mastery.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import 'workspace_page.dart';

import '../core/ids.dart';
import '../core/word_detail_notes.dart';
import '../core/wiki_links.dart';
import '../core/services.dart';
import '../core/windows_speech.dart';
import '../data/models.dart';
import 'add_word_dialog.dart';
import 'markdown_export_action.dart';

/// 单词详情页：查看/编辑释义、管理例句、编辑并自动保存 Markdown 笔记。
class WordDetailScreen extends StatefulWidget {
  final Word word;

  final String? initialUsageId;
  const WordDetailScreen({super.key, required this.word, this.initialUsageId});

  @override
  State<WordDetailScreen> createState() => _WordDetailScreenState();
}

class _WordDetailScreenState extends State<WordDetailScreen> {
  final UsageEditingController _noteController = UsageEditingController();
  final TextEditingController _usageController = TextEditingController();
  final UsageEditingController _familyUsageController =
      UsageEditingController();

  final _wordUsageKey = GlobalKey(), _familyUsageKey = GlobalKey();
  final _wordUsageFocus = FocusNode(), _familyUsageFocus = FocusNode();
  bool _initialUsageLocated = false;
  late String _headword;
  List<Sense> _senses = const [];
  List<Example> _examples = const [];
  List<Tag> _tags = const [];
  List<Pronunciation> _pronunciations = const [];
  List<WordRelation> _relations = const [];
  Map<String, String> _relationHeadwords = const {};
  List<Word> _backlinks = const [];
  WordFamily? _family;
  UsageNote? _familyUsage;
  bool _loading = true;
  bool _preview = false;
  String _noteMode = 'edit';
  bool _lookingUp = false;
  bool _isPersonal = false;
  bool _speaking = false;
  bool _slowSpeech = false;
  Timer? _autosaveTimer;
  Timer? _familyUsageTimer;
  Timer? _usageTimer;
  UsageNote? _wordUsage;
  bool _noteDirty = false;
  bool _familyDirty = false;
  bool _usageDirty = false;
  bool _familyPreview = false;
  StudyCard? _studyCard;
  int _correct = 0;
  int _wrong = 0;
  String _relationSource = 'all';
  String? _mainWordId;
  String? _mainWordName;
  bool _allExamples = false;
  StateSetter? _refreshLexicalDialog;
  StateSetter? _refreshDetailDialog;
  StateSetter? _refreshExamplesDialog;
  bool _allowPop = false, _leaving = false;
  Future<void>? _noteWrite, _usageWrite, _familyWrite;

  Future<void> _leavePage() async {
    if (_leaving) return;
    _leaving = true;
    try {
      await _saveNoteNow();
      await _saveUsageNow();
      await _saveFamilyUsageNow();
      if (!mounted || _noteDirty || _usageDirty || _familyDirty) return;
      setState(() => _allowPop = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
    } finally {
      _leaving = false;
    }
  }

  String? _selfMastery;
  @override
  void initState() {
    super.initState();
    TextSpan format(TextSpan span) => bilingualSpan(span,
      AppServices.interfacePrefs.contentFont('usage'),
      AppServices.interfacePrefs.contentFont('usage', chinese: true));
    _noteController.formatSpan = format;
    _familyUsageController.formatSpan = format;
    _headword = widget.word.headword;
    AppServices.interfacePrefs.addListener(_appearanceChanged);
    articleDataChanges.addListener(_refreshUsageMarkers);
    _load();
  }

  void _appearanceChanged() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    AppServices.interfacePrefs.removeListener(_appearanceChanged);
    articleDataChanges.removeListener(_refreshUsageMarkers);
    _autosaveTimer?.cancel();
    _familyUsageTimer?.cancel();
    _usageTimer?.cancel();
    _saveNoteNow();
    _saveFamilyUsageNow();
    _saveUsageNow();
    _wordUsageFocus.dispose();
    _familyUsageFocus.dispose();
    _noteController.dispose();
    _usageController.dispose();
    _familyUsageController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final cards = await AppServices.db.query('study_card',
        where: 'word_id = ?', whereArgs: [widget.word.id], limit: 1);
    final selfMastery = await AppServices.study.selfMastery(widget.word.id);
    final mastery = (await loadWordMastery(AppServices.db,
            wordId: widget.word.id))[widget.word.id] ??
        const WordMastery();
    final personal = await AppServices.words.isPersonal(widget.word.id);
    final senses = await AppServices.words.sensesOf(widget.word.id);
    final examples = await AppServices.words.examplesOf(widget.word.id);
    final tags = await AppServices.wordbooks.tagsOf(widget.word.id);
    final pronunciations =
        await AppServices.words.pronunciationsOf(widget.word.id);
    final relations = await AppServices.relations.outgoing(widget.word.id);
    final relationHeadwords = <String, String>{};
    for (final r in relations) {
      if (!relationHeadwords.containsKey(r.toWordId)) {
        final w = await AppServices.words.findById(r.toWordId);
        if (w != null) relationHeadwords[r.toWordId] = w.headword;
      }
    }
    final note = await AppServices.words.noteOf(widget.word.id);
    final usage = await AppServices.relations.wordUsage(widget.word.id);
    final backlinks = await AppServices.words.backlinks(_headword);
    final family = await AppServices.relations.familyOf(widget.word.id);
    UsageNote? familyUsage;
    if (family != null) {
      familyUsage = await AppServices.relations.familyUsage(family.id);
    }
    final unified = await AppServices.db.query('user_settings',
        where: 'key = ?', whereArgs: ['word_notes_unified:${widget.word.id}']);
    final mainId = await _resolveMainWord(family);
    final main =
        mainId == null ? null : await AppServices.words.findById(mainId);
    if (!mounted) return;
    setState(() {
      _mainWordId = mainId;
      _mainWordName = main?.headword;
      _senses = senses;
      _studyCard = cards.isEmpty ? null : StudyCard.fromMap(cards.first);
      _selfMastery = selfMastery;
      _correct = mastery.correct;
      _wrong = mastery.wrong;
      _isPersonal = personal;
      _examples = examples;
      _tags = tags;
      _pronunciations = pronunciations;
      _relations = relations;
      _relationHeadwords = relationHeadwords;
      if (!_noteDirty)
        _noteController.text = unified.isNotEmpty
            ? note.markdown
            : combineLegacyWordNotes(note.markdown, usage.markdown);
      _wordUsage = usage;
      if (!_usageDirty) _usageController.text = usage.markdown;
      _backlinks = backlinks;
      _family = family;
      _familyUsage = familyUsage;
      if (!_familyDirty)
        _familyUsageController.text = familyUsage?.markdown ?? '';
      _loading = false;
      _refreshUsageMarkers();
    });
    _refreshDetailDialog?.call(() {});
    PerformanceProbe.content('detail');
    _locateInitialUsage();
  }

  Future<void> _locateInitialUsage() async {
    if (_initialUsageLocated || widget.initialUsageId == null) return;
    _initialUsageLocated = true;
    final rows = await AppServices.db
        .query('usage_item', where: 'id=?', whereArgs: [widget.initialUsageId]);
    if (!mounted || rows.isEmpty) return;
    final u = rows.single, family = u['scope'] == 'family';
    final controller = family ? _familyUsageController : _noteController;
    final start = u['start_pos'] as int, end = u['end_pos'] as int;
    if (u['status'] != 'active' ||
        (family
            ? u['owner_id'] != _family?.id
            : u['owner_id'] != widget.word.id) ||
        start < 0 ||
        end <= start ||
        end > controller.text.length ||
        controller.text.substring(start, end) != u['text']) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('原用法位置已变更，请重新选择链接。')));
      return;
    }
    setState(() {
      _noteMode = 'edit';
      if (family) {
        _familyPreview = false;
      } else {
        _preview = false;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      controller.selection =
          TextSelection(baseOffset: start, extentOffset: end);
      (family ? _familyUsageFocus : _wordUsageFocus).requestFocus();
      final c = (family ? _familyUsageKey : _wordUsageKey).currentContext;
      if (c != null)
        Scrollable.ensureVisible(c,
            alignment: .15, duration: const Duration(milliseconds: 180));
    });
  }

  Future<void> _openUsageOwner(String wordId, String usage) async {
    if (!await _flushForArticle()) return;
    final word = await AppServices.words.findById(wordId);
    if (word == null || word.deleted || !mounted) return;
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) =>
                WordDetailScreen(word: word, initialUsageId: usage)));
    if (mounted) await _load();
  }

  Future<void> _linkSelectionToWord(bool family) async {
    final controller = family ? _familyUsageController : _noteController;
    final text = controller.text, selected = controller.selection;
    if (!selected.isValid || selected.isCollapsed) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先选中一段用法，再点击链接词条。')));
      return;
    }
    if (!await _flushForArticle() || !mounted) return;
    final label = text.substring(selected.start, selected.end);
    final target =
        await pickArticleWord(context, initial: label.length < 50 ? label : '');
    if (target == null || !mounted) return;
    try {
      final usage = await AppServices.articleLinks.registerUsage(widget.word.id,
          family ? 'family' : 'word', selected.start, selected.end, text);
      await AppServices.usageWordLinks.add(target.id, usage, widget.word.id);
      await _refreshUsageMarkers();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  // ---- 笔记自动保存 ----

  void _onNoteChanged() {
    _noteDirty = true;
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 1500), _saveNoteNow);
  }

  Future<void> _saveNoteNow() async {
    final previous = _noteWrite;
    if (previous != null) {
      try {
        await previous;
      } catch (_) {}
    }

    if (!_noteDirty) return;
    _noteDirty = false;
    try {
      final write =
          AppServices.words.saveNote(widget.word.id, _noteController.text);
      _noteWrite = write;
      await write;
      await AppServices.db.rawInsert(
          'INSERT OR REPLACE INTO user_settings (key,value) VALUES (?,?)',
          ['word_notes_unified:${widget.word.id}', '1']);
    } catch (error) {
      _noteDirty = true;
      _showSaveError(error);
    } finally {
      _noteWrite = null;
    }
  }

  void _showSaveError(Object error) {
    if (mounted)
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('自动保存失败：$error')),
      );
  }

  Future<void> _saveUsageNow() async {
    final previous = _usageWrite;
    if (previous != null) {
      try {
        await previous;
      } catch (_) {}
    }

    final usage = _wordUsage;
    if (!_usageDirty || usage == null) return;
    _usageDirty = false;
    try {
      final write =
          AppServices.relations.saveUsage(usage.id, _usageController.text);
      _usageWrite = write;
      await write;
    } catch (error) {
      _usageDirty = true;
      _showSaveError(error);
    } finally {
      _usageWrite = null;
    }
  }

  // ---- 词族 ----

  Future<void> _saveFamilyUsageNow() async {
    final previous = _familyWrite;
    if (previous != null) {
      try {
        await previous;
      } catch (_) {}
    }

    final fu = _familyUsage;
    if (fu != null && _familyDirty) {
      _familyDirty = false;
      try {
        final write =
            AppServices.relations.saveUsage(fu.id, _familyUsageController.text);
        _familyWrite = write;
        await write;
      } catch (error) {
        _familyDirty = true;
        _showSaveError(error);
      } finally {
        _familyWrite = null;
      }
    }
  }

  void _onFamilyUsageChanged() {
    _familyDirty = true;
    _familyUsageTimer?.cancel();
    _familyUsageTimer =
        Timer(const Duration(milliseconds: 1500), _saveFamilyUsageNow);
  }

  Future<void> _reloadFamily() async {
    await _load();
  }

  Future<void> _createFamily() async {
    final ctrl = TextEditingController(text: '${_headword} 词族');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('创建词族'),
        content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: '词族名称')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('创建')),
        ],
      ),
    );
    if (ok != true) return;
    final name = ctrl.text.trim();
    if (name.isEmpty) return;
    final family = await AppServices.relations.createFamily(name);
    await AppServices.relations.addMember(family.id, widget.word.id);
    _reloadFamily();
  }

  Future<void> _renameFamily() async {
    final f = _family;
    if (f == null) return;
    final ctrl = TextEditingController(text: f.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名词族'),
        content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: '词族名称')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存')),
        ],
      ),
    );
    if (ok != true) return;
    final name = ctrl.text.trim();
    if (name.isEmpty) return;
    await AppServices.relations.renameFamily(f.id, name);
    _reloadFamily();
  }

  Future<void> _manageFamily() async {
    final family = _family;
    if (family == null) return;
    final ids = await AppServices.relations.familyMemberIds(family.id);
    final members = (await Future.wait(ids.map(AppServices.words.findById)))
        .whereType<Word>()
        .where((word) => !word.deleted)
        .toList();
    if (!mounted) return;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${family.name} · 成员'),
        content: SingleChildScrollView(
            child: Text(members.map((word) => word.headword).join('\n'))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('关闭')),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('移出当前词并保留词族用法库'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    await _saveFamilyUsageNow();
    if (_familyDirty) return;
    await AppServices.relations.removeMember(family.id, widget.word.id);
    await _reloadFamily();
  }

  Future<void> _copyUsage({required bool toFamily}) async {
    final source = toFamily ? _noteController : _familyUsageController;
    final target = toFamily ? _familyUsageController : _noteController;
    final text = source.text.trim();
    if (_familyUsage == null ||
        _wordUsage == null ||
        text.isEmpty ||
        target.text.trim() == text ||
        target.text.contains(text)) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(toFamily ? '追加到词族用法库？' : '追加到单词用法库？'),
        content: const Text('会复制整段内容到末尾，保留两处已有内容。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('复制')),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    target.text = [target.text.trimRight(), text]
        .where((part) => part.isNotEmpty)
        .join('\n\n');
    if (toFamily) {
      _familyDirty = true;
      await _saveFamilyUsageNow();
    } else {
      _noteDirty = true;
      await _saveNoteNow();
    }
    if (mounted) setState(() {});
  }

  Future<void> _transferFamily() async {
    final source = _family;
    if (source == null) return;
    final all = (await AppServices.relations.allFamilies())
        .where((family) => family.id != source.id)
        .toList();
    final count =
        (await AppServices.relations.familyMemberIds(source.id)).length;
    if (!mounted) return;
    if (all.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先创建目标词族')));
      return;
    }
    var destination = all.first.id;
    var moveAll = false;
    var copyShared = false;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
          builder: (context, refresh) => AlertDialog(
                title: Text('移动「${source.name}」的成员'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  DropdownButtonFormField<String>(
                    initialValue: destination,
                    decoration: const InputDecoration(labelText: '目标词族'),
                    items: [
                      for (final family in all)
                        DropdownMenuItem(
                            value: family.id, child: Text(family.name))
                    ],
                    onChanged: (value) => destination = value!,
                  ),
                  CheckboxListTile(
                      value: moveAll,
                      title: Text('移动全部 $count 个成员'),
                      onChanged: (value) => refresh(() => moveAll = value!)),
                  CheckboxListTile(
                      value: copyShared,
                      title: const Text('同时追加共享用法'),
                      onChanged: (value) => refresh(() => copyShared = value!)),
                  Text('将移动 ${moveAll ? count : 1} 个成员，原词族及其词族用法库保留。'),
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('移动')),
                ],
              )),
    );
    if (!mounted || approved != true) return;
    await _saveFamilyUsageNow();
    if (_familyDirty) return;
    try {
      final moved = await AppServices.relations.moveFamilyMembers(
        sourceId: source.id,
        targetId: destination,
        onlyWordId: moveAll ? null : widget.word.id,
        copySharedUsage: copyShared,
      );
      await _reloadFamily();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已移动 $moved 个词族成员')),
        );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('移动成员失败：$error')),
        );
    }
  }

  Future<void> _joinFamily() async {
    final families = await AppServices.relations.allFamilies();
    if (families.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('还没有词族，请先创建')));
      return;
    }
    if (!mounted) return;
    final picked = await showDialog<WordFamily>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('加入词族'),
        content: SizedBox(
          width: 320,
          height: 300,
          child: ListView(
            children: [
              for (final f in families)
                ListTile(
                    title: Text(f.name), onTap: () => Navigator.pop(ctx, f)),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    await AppServices.relations.addMember(picked.id, widget.word.id);
    _reloadFamily();
  }

  /// 跳转到 [[单词]] 引用的词条。
  Future<void> _openWikilink(String headword, {String? id}) async {
    var word = id == null
        ? await AppServices.words.findByNormalized(normalizeHeadword(headword))
        : await AppServices.words.findById(id);
    if (!mounted) return;
    if (id != null && (word == null || word.deleted)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('链接目标已删除或不可用')));
      return;
    }
    word ??= await showDialog<Word>(
      context: context,
      builder: (_) => AddWordDialog(initialHeadword: headword),
    );
    final target = word;
    if (target == null || !mounted) return;
    await _saveNoteNow();
    await _saveUsageNow();
    await _saveFamilyUsageNow();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => WordDetailScreen(word: target)),
    );
    if (mounted) await _load();
  }

  String _preprocessForLinks(String markdown) =>
      markdown.replaceAllMapped(WikiLinks.pattern, (match) {
        final link = WikiLinks.parse(match[1]!);
        final uri = link.id == null
            ? 'wikilink:${Uri.encodeComponent(link.label)}'
            : 'wikilink-id:${Uri.encodeComponent(link.id!)}';
        return '[${link.label}]($uri)';
      });

  void _followMarkdownLink(String text, String? href, String title) {
    if (href == null) return;
    if (href.startsWith('wikilink-id:')) {
      _openWikilink(text,
          id: Uri.decodeComponent(href.substring('wikilink-id:'.length)));
    } else if (href.startsWith('wikilink:')) {
      _openWikilink(Uri.decodeComponent(href.substring('wikilink:'.length)));
    }
  }

  // ---- 重命名 / 删除 ----

  Future<void> _editWord() async {
    if (!await _flushForArticle() || !mounted) return;
    final word = await AppServices.words.findById(widget.word.id);
    final collections = await AppServices.words.wordCollections(widget.word.id);
    final manual = (await AppServices.words.allSensesOf(widget.word.id))
        .where((s) => s.source == 'manual').toList();
    if (!mounted || word == null) return;
    final updated = await showDialog<Word>(context: context, builder: (_) => AddWordDialog(
      editingWord: word, initialHeadword: _headword, initialMeanings: _senses,
      manualMeanings: manual,
      initialBooks: collections.books, initialScenes: collections.scenes));
    if (updated == null || !mounted) return;
    setState(() => _headword = updated.headword);
    await _load();
    _refreshLexicalDialog?.call(() {});
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除单词'),
        content: Text('确定要删除「$_headword」吗？\n（删除后可在回收站中恢复，见后续版本）'),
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
    await AppServices.words.softDelete(widget.word.id);
    if (!mounted) return;
    Navigator.pop(context);
  }

  // ---- 加入词书 ----

  Future<void> _addToBook() async {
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
                                  .addEntry(book.id, widget.word.id);
                              if (ctx.mounted) Navigator.pop(ctx);
                            })
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('取消'))
                ]));
  }

  // ---- 释义编辑 ----

  Future<void> _deleteSense(Sense sense) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除释义'),
        content: Text('删除释义「${sense.gloss}」？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    await AppServices.words.deleteSense(sense.id);
    _reloadSenses();
  }

  Future<void> _deleteExample(Example example) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除例句'),
        content: Text(example.en, maxLines: 6, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await AppServices.words.deleteExample(example.id);
      final examples = await AppServices.words.examplesOf(widget.word.id);
      if (mounted) {
        setState(() => _examples = examples);
        _refreshExamplesDialog?.call(() {});
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('删除例句失败：$error')));
    }
  }

  Future<void> _editExample([Example? previous]) async {
    var english = previous?.en ?? '';
    var chinese = previous?.zh ?? '';
    var remark = previous?.remark ?? '';
    var inflection = previous?.inflectedForm ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(previous == null ? '添加例句' : '编辑例句'),
        content: SingleChildScrollView(
            child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
                initialValue: english,
                autofocus: true,
                decoration: const InputDecoration(labelText: '英文原句'),
                onChanged: (value) => english = value),
            TextFormField(
                initialValue: chinese,
                decoration: const InputDecoration(labelText: '中文译文'),
                onChanged: (value) => chinese = value),
            TextFormField(
                initialValue: remark,
                decoration: const InputDecoration(labelText: '备注'),
                onChanged: (value) => remark = value),
            TextFormField(
                initialValue: inflection,
                decoration: const InputDecoration(labelText: '原句中的词形（可选）'),
                onChanged: (value) => inflection = value),
          ],
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('保存')),
        ],
      ),
    );
    if (confirmed != true || !mounted || english.trim().isEmpty) return;
    final example = Example(
      id: previous?.id ?? newId(),
      wordId: widget.word.id,
      en: english.trim(),
      zh: chinese.trim(),
      remark: remark.trim(),
      source: previous?.source ?? 'manual',
      addedAt: previous?.addedAt ?? nowMs(),
      favorite: previous?.favorite ?? false,
      sort: previous?.sort ?? 0,
      isPrimary: previous?.isPrimary ?? false,
      inflectedForm: inflection.trim(),
    );
    if (previous == null) {
      await AppServices.words.addExample(example);
    } else {
      await AppServices.words.updateExample(example);
    }
    final updated = await AppServices.words.examplesOf(widget.word.id);
    if (mounted) {
      setState(() => _examples = updated);
      _refreshExamplesDialog?.call(() {});
    }
  }

  Future<void> _changeExampleFlag(Example example, String action) async {
    if (action == 'primary') {
      await AppServices.words.setExamplePrimary(example);
    } else if (action == 'up' || action == 'down') {
      await AppServices.words.moveExample(example, action == 'up' ? -1 : 1);
    } else {
      await AppServices.words.toggleExampleFavorite(example);
    }
    final updated = await AppServices.words.examplesOf(widget.word.id);
    if (mounted) {
      setState(() => _examples = updated);
      _refreshExamplesDialog?.call(() {});
    }
  }

  Widget _highlightExample(Example example) {
    final sentence = example.en;
    final alternatives = {
      _headword,
      if (example.inflectedForm?.isNotEmpty ?? false) example.inflectedForm!
    };
    final pattern = RegExp(
        r'\b(?:' + alternatives.map(RegExp.escape).join('|') + r')\b',
        caseSensitive: false);
    final spans = <TextSpan>[];
    var offset = 0;
    for (final match in pattern.allMatches(sentence)) {
      spans.add(TextSpan(text: sentence.substring(offset, match.start)));
      spans.add(TextSpan(
          text: match[0], style: const TextStyle(fontWeight: FontWeight.bold)));
      offset = match.end;
    }
    spans.add(TextSpan(text: sentence.substring(offset)));
    final prefs = AppServices.interfacePrefs;
    return Text.rich(bilingualSpan(TextSpan(children: spans), prefs.contentFont('example'),
      prefs.contentFont('example', chinese: true)), style: prefs.contentStyle(
        'example', const TextStyle(fontSize: 18, height: 1.8)));
  }

  String _studyDate(int? timestamp) {
    if (timestamp == null) return '暂无';
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp).toLocal();
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  Future<void> _togglePause() async {
    await AppServices.study
        .setPaused(widget.word.id, _studyCard?.state != 'paused');
    final cards = await AppServices.db.query('study_card',
        where: 'word_id = ?', whereArgs: [widget.word.id], limit: 1);
    if (mounted) setState(() => _studyCard = StudyCard.fromMap(cards.single));
  }

  Future<void> _lookupBuiltinMeaning() async {
    final headword = _headword;
    setState(() => _lookingUp = true);
    try {
      final word = await AppServices.words.findById(widget.word.id);
      final fields = word == null
          ? null
          : await AppServices.importer.previewBuiltinSupplement(word);
      if (!mounted || _headword != headword) return;
      if (fields == null || word == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('四六级词表没有可补全的字段')),
        );
        return;
      }
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('四六级资料 · $headword'),
          content: SingleChildScrollView(
              child: Text([
            if (fields.pos.isNotEmpty) '词性：${fields.pos}',
            if (fields.meaning.isNotEmpty) '释义：${fields.meaning}',
            if (fields.ipa.isNotEmpty) '音标：/${fields.ipa}/',
          ].join('\n'))),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('补全空白字段'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted || _headword != headword) return;
      await AppServices.importer.supplementFromBuiltin(word);
      await _reloadSenses();
      await _reloadPronunciations();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('补全四六级资料失败：$error')));
    } finally {
      if (mounted) setState(() => _lookingUp = false);
    }
  }

  Future<void> _reloadSenses() async {
    final senses = await AppServices.words.sensesOf(widget.word.id);
    if (!mounted) return;
    setState(() => _senses = senses);
    _refreshLexicalDialog?.call(() {});
  }

  // ---- 标签 ----

  Future<void> _addTag() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加标签'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: '标签名（如：四级、易混淆）'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('添加')),
        ],
      ),
    );
    if (ok != true) return;
    final name = ctrl.text.trim();
    if (name.isEmpty) return;
    final tag = await AppServices.wordbooks.ensureTag(name);
    await AppServices.wordbooks.tagWord(widget.word.id, tag.id);
    _reloadTags();
  }

  Future<void> _removeTag(Tag tag) async {
    await AppServices.wordbooks.untagWord(widget.word.id, tag.id);
    _reloadTags();
  }

  Future<void> _reloadTags() async {
    final tags = await AppServices.wordbooks.tagsOf(widget.word.id);
    if (!mounted) return;
    setState(() => _tags = tags);
  }

  // ---- 音标 ----

  Future<void> _addPronunciation() async {
    final uk = TextEditingController();
    final us = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加音标'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: uk,
                decoration: const InputDecoration(labelText: '英式音标（UK）')),
            const SizedBox(height: 8),
            TextField(
                controller: us,
                decoration: const InputDecoration(labelText: '美式音标（US）')),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存')),
        ],
      ),
    );
    if (ok != true) return;
    if (uk.text.trim().isNotEmpty) {
      await AppServices.words.addPronunciation(Pronunciation(
          id: newId(),
          wordId: widget.word.id,
          accent: 'uk',
          ipa: uk.text.trim()));
    }
    if (us.text.trim().isNotEmpty) {
      await AppServices.words.addPronunciation(Pronunciation(
          id: newId(),
          wordId: widget.word.id,
          accent: 'us',
          ipa: us.text.trim()));
    }
    _reloadPronunciations();
  }

  Future<void> _reloadPronunciations() async {
    final ps = await AppServices.words.pronunciationsOf(widget.word.id);
    if (!mounted) return;
    setState(() => _pronunciations = ps);
    _refreshLexicalDialog?.call(() {});
  }

  Future<void> _speak(bool british) async {
    setState(() => _speaking = true);
    try {
      final played =
          await speakEnglish(_headword, british: british, slow: _slowSpeech);
      if (!played && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('本机没有可用的${british ? '英式' : '美式'}系统语音'),
        ));
      }
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error')),
        );
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
  }

  // ---- 派生词 / 近义词 ----

  Future<void> _addRelation({String defaultType = 'derivation'}) async {
    final headword = TextEditingController();
    var type = defaultType;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setModalState) {
        final color = Theme.of(ctx).colorScheme.primary;
        final canSave = headword.text.trim().isNotEmpty &&
            headword.text.trim().toLowerCase() != _headword.toLowerCase();
        return AlertDialog(
          key: const ValueKey('relation-dialog'),
          backgroundColor: themeWash(context, .03),
          surfaceTintColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(26),
              side: const BorderSide(color: Color(0xFFDFE8F8))),
          title: Row(children: [
            Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: color.withValues(alpha: .09),
                    borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.hub_outlined, color: color, size: 22)),
            const SizedBox(width: 12),
            const Expanded(
                child: Text('添加关联词',
                    style:
                        TextStyle(fontSize: 21, fontWeight: FontWeight.w700))),
          ]),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('为「$_headword」建立双向链接',
                    style: TextStyle(
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                        height: 1.6)),
                const SizedBox(height: 20),
                SegmentedButton<String>(
                  style: SegmentedButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.surface,
                      selectedBackgroundColor: themeWash(context, .11),
                      selectedForegroundColor: color,
                      side: const BorderSide(color: Color(0xFFD8E3F7)),
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 13)),
                  segments: const [
                    ButtonSegment(value: 'derivation', label: Text('派生词')),
                    ButtonSegment(value: 'synonym', label: Text('近义词')),
                  ],
                  selected: {type},
                  onSelectionChanged: (s) =>
                      setModalState(() => type = s.first),
                ),
                const SizedBox(height: 20),
                TextField(
                    key: const ValueKey('relation-headword'),
                    controller: headword,
                    onChanged: (_) => setModalState(() {}),
                    onSubmitted: (_) {
                      if (canSave) Navigator.pop(ctx, 'save');
                    },
                    decoration: InputDecoration(
                      labelText: '关联单词',
                      hintText: '输入单词',
                      prefixIcon: Icon(Icons.search_rounded, color: color),
                      filled: true,
                      fillColor: Theme.of(context).colorScheme.surface,
                      contentPadding: const EdgeInsets.all(18),
                      enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide:
                              const BorderSide(color: Color(0xFFD8E3F7))),
                      focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide(color: color, width: 1.5)),
                    )),
                const SizedBox(height: 10),
                Text('已有词条会直接关联；新词会加入我的词库。',
                    style: TextStyle(
                        fontSize: 12,
                        height: 1.6,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 8),
                Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                        onPressed: () => Navigator.pop(ctx, 'new'),
                        icon: const Icon(Icons.add_circle_outline, size: 17),
                        label: const Text('新建并完善单词'))),
              ],
            )),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          actions: [
            OutlinedButton(
                onPressed: () => Navigator.pop(ctx, 'cancel'),
                child: const Text('取消')),
            FilledButton.icon(
                onPressed: canSave ? () => Navigator.pop(ctx, 'save') : null,
                icon: const Icon(Icons.link, size: 18),
                label: const Text('建立关联')),
          ],
        );
      }),
    );

    if (action == 'cancel' || action == null) return;

    if (action == 'new') {
      // 直接调用添加新词页面创建，然后自动链接
      final newWord = await showDialog<Word>(
        context: context,
        builder: (_) => const AddWordDialog(),
      );
      if (newWord != null) {
        await AppServices.relations.addRelation(
            fromWordId: widget.word.id, toWordId: newWord.id, type: type);
        _reloadRelations();
      }
      return;
    }

    // action == 'save'：输入已有单词
    final hw = headword.text.trim();
    if (hw.isEmpty) return;
    final target = await AppServices.words.addPersonalWord(hw);
    await AppServices.relations.addRelation(
        fromWordId: widget.word.id, toWordId: target.id, type: type);
    _reloadRelations();
  }

  Future<void> _reloadRelations() async {
    final rs = await AppServices.relations.outgoing(widget.word.id);
    final headwords = <String, String>{};
    for (final r in rs) {
      if (!headwords.containsKey(r.toWordId)) {
        final w = await AppServices.words.findById(r.toWordId);
        if (w != null) headwords[r.toWordId] = w.headword;
      }
    }
    if (!mounted) return;
    setState(() {
      _relations = rs;
      _relationHeadwords = headwords;
    });
  }

  /// 渲染某类型（派生/近义）的关系词标签。
  Future<void> _unlink(WordRelation relation) async {
    final target = _relationHeadwords[relation.toWordId] ?? '这个词';
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('移除与「$target」的关系？'),
        content: const Text('两边的关系会一起移除，词条和词族成员仍保留。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('移除关系')),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    await AppServices.relations.unlink(relation);
    await _reloadRelations();
  }

  Future<void> _editRelation(WordRelation relation) async {
    var type = relation.type;
    var note = relation.note ?? '';
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('编辑与「${_relationHeadwords[relation.toWordId] ?? '词条'}」的关系'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            initialValue: type,
            decoration: const InputDecoration(labelText: '关系类型'),
            items: const [
              DropdownMenuItem(value: 'derivation', child: Text('派生词')),
              DropdownMenuItem(value: 'synonym', child: Text('近义词')),
            ],
            onChanged: (value) => type = value!,
          ),
          TextFormField(
              initialValue: note,
              decoration: const InputDecoration(labelText: '个人说明'),
              onChanged: (value) => note = value),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('保存')),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    try {
      await AppServices.relations.updateRelation(relation, type, note);
      await _reloadRelations();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<String?> _resolveMainWord(WordFamily? family) async {
    List<String> ids;
    if (family != null) {
      return (await FamilyCatalogRepository(AppServices.db)
              .mainWordFor(family.id))
          ?.id;
    } else {
      final edges = await AppServices.relations.derivations();
      final seen = <String>{widget.word.id};
      var changed = true;
      while (changed) {
        changed = false;
        for (final edge in edges) {
          if (seen.contains(edge.fromWordId) || seen.contains(edge.toWordId)) {
            if (seen.add(edge.fromWordId)) changed = true;
            if (seen.add(edge.toWordId)) changed = true;
          }
        }
      }
      ids = seen.toList();
      if (ids.length < 2) return null;
    }
    final live = <String>[];
    for (final id in ids) {
      final word = await AppServices.words.findById(id);
      if (word != null && !word.deleted) live.add(id);
    }
    live.sort();
    return live.isEmpty ? null : AppServices.relations.mainWordOf(live);
  }

  Future<void> _setFamilyMain() async {
    final family = _family;
    if (family == null) return;
    final ids = await AppServices.relations.familyMemberIds(family.id);
    final words = (await Future.wait(ids.map(AppServices.words.findById)))
        .whereType<Word>()
        .where((w) => !w.deleted)
        .toList();
    if (!mounted) return;
    final id = await showDialog<String>(
        context: context,
        builder: (context) =>
            SimpleDialog(title: const Text('设置词族主词'), children: [
              for (final word in words)
                ListTile(
                    title: WordLabel(word.headword, wordId: word.id),
                    leading: Icon(word.id == _mainWordId
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded),
                    onTap: () => Navigator.pop(context, word.id))
            ]));
    if (id == null || !mounted) return;
    await AppServices.db.rawInsert(
        'INSERT OR REPLACE INTO user_settings (key,value) VALUES (?,?)',
        ['family_main:${family.id}', id]);
    if (mounted) await _load();
  }

  Future<void> _toggleFavorite() async {
    final existing = _tags.where((t) => t.name == '收藏').firstOrNull;
    if (existing == null) {
      final tag = await AppServices.wordbooks.ensureTag('收藏');
      await AppServices.wordbooks.tagWord(widget.word.id, tag.id);
    } else {
      await AppServices.wordbooks.untagWord(widget.word.id, existing.id);
    }
    await _reloadTags();
  }

  Future<void> _exportCurrent() async {
    await _saveNoteNow();
    await _saveUsageNow();
    await _saveFamilyUsageNow();
    if (!mounted || _noteDirty || _usageDirty || _familyDirty) return;
    final word = await AppServices.words.findById(widget.word.id);
    if (mounted && word != null) await exportMarkdownToFolder(context, [word]);
  }

  Widget _pair(Widget left, Widget right, {double breakpoint = 780, bool equalHeight = false}) =>
      equalHeight ? EqualHeightPair(left: left, right: right, breakpoint: breakpoint) : LayoutBuilder(
          builder: (context, box) => box.maxWidth >= breakpoint
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: left),
                  const SizedBox(width: 16),
                  Expanded(child: right),
                ])
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                      left,
                      const SizedBox(height: 14),
                      right,
                    ]));

  Widget _panel(String title, IconData icon, Widget child,
          {List<Widget> actions = const [], Color? backgroundColor, Widget? trailing}) =>
      WordDetailSection(title: title, icon: icon, actions: actions,
          backgroundColor: backgroundColor, trailing: trailing, child: child);

  Widget _mainWordChip() {
    final color = Theme.of(context).colorScheme.primary;
    final label = Text('${_mainWordName!} · 主词',
        style: TextStyle(fontWeight: FontWeight.w700, color: color));
    final star = Icon(Icons.star_rounded, size: 17, color: color);
    if (_mainWordId == widget.word.id) {
      return Chip(
          shape: const StadiumBorder(),
          avatar: star,
          label: label,
          backgroundColor: color.withValues(alpha: .10),
          side: BorderSide(color: color.withValues(alpha: .24)));
    }
    return ActionChip(
        shape: const StadiumBorder(),
        avatar: star,
        label: label,
        backgroundColor: color.withValues(alpha: .10),
        side: BorderSide(color: color.withValues(alpha: .24)),
        onPressed: () => _openWikilink(_mainWordName!, id: _mainWordId));
  }

  Widget _relationPanel(String type, {bool expanded = false}) {
    final items = _relations
        .where((r) =>
            r.type == type &&
            _relationHeadwords.containsKey(r.toWordId) &&
            (_relationSource == 'all' || r.source == _relationSource))
        .toList();
    final ids = <String>{};
    items.removeWhere((r) => !ids.add(r.toWordId));
    final main =
        type == 'derivation' && _mainWordId != null && _mainWordName != null;
    return _panel(
        type == 'derivation' ? '派生词' : '近义词',
        type == 'derivation'
            ? Icons.account_tree_outlined
            : Icons.compare_arrows,
        ConstrainedBox(
            constraints: BoxConstraints(maxHeight: expanded ? double.infinity : 140),
            child: SingleChildScrollView(
                child: Wrap(spacing: 6, runSpacing: 6, children: [
              if (main) _mainWordChip(),
              for (final r
                  in items.where((r) => !main || r.toWordId != _mainWordId))
                Tooltip(
                    message: '点击跳转 · 右键编辑关系',
                    child: GestureDetector(
                        onSecondaryTap: () => _editRelation(r),
                        child: InputChip(
                            shape: const StadiumBorder(),
                            label: Text(_relationHeadwords[r.toWordId]!),
                            onPressed: () => _openWikilink(
                                _relationHeadwords[r.toWordId]!,
                                id: r.toWordId),
                            onDeleted: () => _unlink(r)))),
              if (items.isEmpty && !main) const Text('暂无关联词'),
            ]))),
        trailing: expanded ? null : OutlinedButton.icon(
          onPressed: () => _showDetail(type == 'derivation' ? '派生词' : '近义词',
              () => _relationPanel(type, expanded: true)),
          icon: const Icon(Icons.open_in_full_rounded, size: 16),
          label: const Text('放大')),
        actions: [
          IconButton(
              tooltip: type == 'derivation' ? '添加派生词' : '添加近义词',
              onPressed: () => _addRelation(defaultType: type),
              icon: const Icon(Icons.add, size: 19)),
          PopupMenuButton<String>(
              tooltip: '关系来源筛选',
              icon: const Icon(Icons.filter_list, size: 18),
              onSelected: (v) {
                setState(() => _relationSource = v);
                _refreshDetailDialog?.call(() {});
              },
              itemBuilder: (_) => const [
                    PopupMenuItem(value: 'all', child: Text('全部')),
                    PopupMenuItem(value: 'dictionary', child: Text('字典')),
                    PopupMenuItem(value: 'manual', child: Text('我的整理')),
                  ]),
        ]);
  }

  Widget _header() {
    final title = WordLabel(_headword, wordId: widget.word.id,
        style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800));
    final actions = Wrap(spacing: 8, runSpacing: 8, children: [
      if (!_isPersonal) OutlinedButton.icon(onPressed: () async {
        await AppServices.words.addPersonalWord(_headword);
        if (mounted) setState(() => _isPersonal = true);
      }, icon: const Icon(Icons.add, size: 17), label: const Text('添加到词库')),
      OutlinedButton.icon(onPressed: _editWord,
        icon: const Icon(Icons.edit_outlined, size: 17), label: const Text('编辑')),
      OutlinedButton.icon(onPressed: _delete,
        icon: const Icon(Icons.delete_outline, size: 17), label: const Text('删除')),
      OutlinedButton.icon(onPressed: _addToBook,
        icon: const Icon(Icons.library_add_outlined, size: 17), label: const Text('加入词书')),
      OutlinedButton.icon(onPressed: _exportCurrent,
        icon: const Icon(Icons.download_outlined, size: 17), label: const Text('导出')),
    ]);
    final identity = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KeyedSubtree(key: const ValueKey('word-lexical'), child: _headerLexical()),
      const SizedBox(height: 14),
      KeyedSubtree(key: const ValueKey('detail-collection'), child: _collectionPanel()),
    ]);
    final relations = _pair(
      KeyedSubtree(key: const ValueKey('header-derivations'), child: _relationPanel('derivation')),
      KeyedSubtree(key: const ValueKey('header-synonyms'), child: _relationPanel('synonym')),
      breakpoint: 480);
    return Container(key: const ValueKey('detail-header'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Theme.of(context).colorScheme.primary.withValues(alpha: .12)),
        gradient: LinearGradient(colors: [themeWash(context, .06), themeWash(context, .10)])),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LayoutBuilder(builder: (context, box) => box.maxWidth >= 820
          ? Row(children: [Expanded(child: title), const SizedBox(width: 16), actions])
          : Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, const SizedBox(height: 12), actions])),
        const SizedBox(height: 18),
        LayoutBuilder(builder: (context, box) => box.maxWidth >= 1000
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 6, child: identity), const SizedBox(width: 16),
              Expanded(flex: 5, child: relations)])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [identity, const SizedBox(height: 16), relations])),
      ]));
  }

  Widget _statusStrip() {
    final state = switch (_studyCard?.state) {
      'mastered' => '已掌握',
      'reviewing' => '复习中',
      'learning' => '学习中',
      'paused' => '暂停学习',
      _ => '未学习'
    };
    final entries = [
      ('学习状态', state),
      ('最近学习', _studyDate(_studyCard?.lastReviewedAt)),
      ('下次复习', _studyDate(_studyCard?.dueAt)),
      ('答对次数', '$_correct 次'),
      ('答错次数', '$_wrong 次'),
    ];
    final mastery = WordMastery(correct: _correct, wrong: _wrong);
    return _panel(
        '学习状态',
        Icons.track_changes,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<String>(
              key: ValueKey('self-mastery-$_selfMastery'),
              initialValue: _selfMastery ?? '',
              decoration:
                  const InputDecoration(labelText: '自评掌握度',
                      helperText: '仅作个人标记，不影响复习计划或检测正确率',
                      helperMaxLines: 2, isDense: true),
              items: const [
                DropdownMenuItem(value: '', child: Text('未标记')),
                DropdownMenuItem(value: 'unknown', child: Text('未掌握')),
                DropdownMenuItem(value: 'learning', child: Text('学习中')),
                DropdownMenuItem(value: 'mastered', child: Text('已掌握')),
              ],
              onChanged: (value) async {
                await AppServices.study
                    .setSelfMastery(widget.word.id, value == '' ? null : value);
                if (mounted)
                  setState(() => _selfMastery = value == '' ? null : value);
                _refreshDetailDialog?.call(() {});
              }),
          const SizedBox(height: 8),
          Tooltip(
              message: '${mastery.description}\n熟练度 = 1 − 答错次数 ÷ 总答题次数，仅统计检测',
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('熟练度 ${mastery.percentage}',
                      key: const ValueKey('word-mastery'),
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.primary)))),
          const SizedBox(height: 6),
          LayoutBuilder(builder: (context, box) {
            final columns =
                box.maxWidth >= 640 ? 5 : (box.maxWidth >= 390 ? 3 : 2);
            final width = (box.maxWidth - (columns - 1) * 6) / columns;
            return Wrap(spacing: 6, runSpacing: 6, children: [
              for (final item in entries)
                Container(
                    width: width,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surface
                            .withValues(alpha: .78),
                        borderRadius: BorderRadius.circular(12)),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.$1,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant)),
                          const SizedBox(height: 2),
                          Text(item.$2,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700)),
                        ])),
            ]);
          })
        ]),
        backgroundColor: themeWash(context, .08),
        actions: [
          TextButton(
              onPressed: () async { await _togglePause(); _refreshDetailDialog?.call(() {}); },
              child: Text(_studyCard?.state == 'paused' ? '恢复' : '暂停')),
        ]);
  }

  Widget _collectionPanel() => Wrap(spacing: 6, runSpacing: 6, children: [
        _statusButton(),
        WordAttentionButton(wordId: widget.word.id),
        FilterChip(
            shape: const StadiumBorder(),
            avatar: const Icon(Icons.star_outline_rounded, size: 17),
            label: const Text('收藏'),
            selected: _tags.any((t) => t.name == '收藏'),
            onSelected: (_) => _toggleFavorite()),
        for (final tag in _tags.where((t) => t.name != '收藏'))
          InputChip(
              shape: const StadiumBorder(),
              label: Text(tag.name),
              onDeleted: () => _removeTag(tag)),
        ActionChip(
            shape: const StadiumBorder(),
            avatar: const Icon(Icons.add, size: 16),
            label: const Text('标签'),
            onPressed: _addTag),
      ]);

  Widget _utilityRow() => KeyedSubtree(
      key: const ValueKey('word-examples'), child: _examplesPanel());

  Future<void> _showDetail(String title, Widget Function() body) async {
    try {
      await showWordDetailWindow(context, title, (_) => StatefulBuilder(
        builder: (ctx, refresh) {
          _refreshDetailDialog = refresh;
          return body();
        }));
    } finally { _refreshDetailDialog = null; }
  }

  Widget _statusButton() {
    final colors = masteryColors(Theme.of(context).colorScheme, _selfMastery);
    final label = switch (_selfMastery) {
      'mastered' => '掌握较好', 'unknown' => '掌握不足',
      'learning' => '学习中', _ => '未标记',
    };
    return OutlinedButton(
      key: const ValueKey('word-status-button'),
      style: OutlinedButton.styleFrom(backgroundColor: colors.fill,
          foregroundColor: colors.foreground, side: BorderSide(color: colors.border)),
      onPressed: () => _showDetail('学习状态', _statusStrip),
      child: Text('学习状态 · $label ›'));
  }

  Future<void> _showLexicalDetails() async {
    try {
      await showDialog<void>(
          context: context,
          builder: (context) => StatefulBuilder(builder: (context, refresh) {
                _refreshLexicalDialog = refresh;
                return AlertDialog(
                    title: const Text('释义与音标'),
                    content: SizedBox(
                        width: 900,
                        child: SingleChildScrollView(child: _lexicalSummary())),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('关闭'))
                    ]);
              }));
    } finally {
      _refreshLexicalDialog = null;
    }
  }

  Widget _headerLexical() {
    final c = Theme.of(context).colorScheme;
    final meaning = _senses.map(definitionLines).join('\n');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
          decoration: BoxDecoration(
              color: c.surface, borderRadius: BorderRadius.circular(13)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
            const Expanded(child: Text('单词释义',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
            TextButton(onPressed: _selectMeaning, child: const Text('释义来源')),
            IconButton(
                tooltip: '放大释义',
                onPressed: _showLexicalDetails,
                icon: const Icon(Icons.open_in_full_rounded, size: 17)),
            PopupMenuButton<String>(
                tooltip: '释义和音标管理',
                icon: const Icon(Icons.more_horiz, size: 19),
                onSelected: (v) {
                  if (v == 'all') {
                    _showLexicalDetails();

                  } else if (v == 'ipa') {
                    _addPronunciation();
                  } else {
                    _lookupBuiltinMeaning();
                  }
                },
                itemBuilder: (_) => [
                      const PopupMenuItem(value: 'all', child: Text('全部释义与音标')),
                      const PopupMenuItem(value: 'ipa', child: Text('添加音标')),
                      if (_isPersonal)
                        const PopupMenuItem(
                            value: 'builtin', child: Text('从四六级补全空白信息')),
                    ]),
            ]),
            const SizedBox(height: 6),
            DefinitionText(meaning.isEmpty ? '暂无释义，可选择释义来源或手动添加' : meaning,
                maxLines: 5, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, height: 1.65)),
          ])),
      if (_senses.isNotEmpty)
        FutureBuilder<String>(
            future: AppServices.words.senseSourceLabel(_senses.first.source),
            builder: (c, s) => Text('释义来源：${s.data ?? '…'}',
                style: TextStyle(
                    fontSize: 11,
                    color: c == context
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : Theme.of(c).colorScheme.onSurfaceVariant))),
      const SizedBox(height: 5),
      Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final p in _pronunciations.take(2))
              Text('/${p.ipa ?? ''}/',
                  style: TextStyle(fontSize: 13, color: c.onSurfaceVariant)),
            if (_pronunciations.isEmpty)
              Text('暂无音标',
                  style: TextStyle(fontSize: 12, color: c.onSurfaceVariant)),
            if (['uk', 'us'].any((accent) => !_pronunciations.any((p) =>
                p.accent == accent && (p.ipa ?? '').trim().isNotEmpty)))
              AiPronunciationButton(wordId: widget.word.id, headword: _headword,
                onSaved: _reloadPronunciations),
            TextButton.icon(
                onPressed: _speaking ? null : () => _speak(true),
                icon: const Icon(Icons.volume_up_outlined, size: 16),
                label: const Text('英式')),
            TextButton.icon(
                onPressed: _speaking ? null : () => _speak(false),
                icon: const Icon(Icons.volume_up_outlined, size: 16),
                label: const Text('美式')),
            FilterChip(
                shape: const StadiumBorder(),
                label: const Text('慢速'),
                selected: _slowSpeech,
                onSelected:
                    _speaking ? null : (v) => setState(() => _slowSpeech = v)),
          ]),
    ]);
  }

  Widget _examplesPanel({bool expanded = false}) => _panel(
          '例句',
          Icons.format_quote,
          WordExampleList(examples:_examples,expanded:expanded,showAll:_allExamples,
            onTranslationSaved: _reloadExamples,
            onToggle:()=>setState(()=>_allExamples=!_allExamples),renderExample:_highlightExample,
            onMenu:(e,v){if(v=='edit') {_editExample(e);} else if(v=='delete') {_deleteExample(e);}
              else {_changeExampleFlag(e,v);}}),
          actions: [
            TextButton.icon(onPressed:_searchExamples,icon:const Icon(Icons.travel_explore,size:17),label:const Text('名句例句搜索')),

            if (!expanded)
              IconButton(
                  tooltip: '放大例句',
                  onPressed: () => _expandExamples(),
                  icon: const Icon(Icons.open_in_full_rounded, size: 17)),
            TextButton.icon(
                onPressed: _editExample,
                icon: const Icon(Icons.add, size: 17),
                label: const Text('添加例句'))
          ]);

  Future<void> _reloadExamples() async {
    final examples = await AppServices.words.examplesOf(widget.word.id);
    if (mounted) { setState(() => _examples = examples); _refreshExamplesDialog?.call(() {}); }
  }

  Future<void> _searchExamples() async {
    if (!await _flushForArticle() || !mounted) return;
    await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>ExampleSearchScreen(word:widget.word)));
    final examples=await AppServices.words.examplesOf(widget.word.id);
    if(mounted) {setState(()=>_examples=examples);_refreshExamplesDialog?.call((){});}
  }

  Future<void> _expandExamples() async {
    try {
      await showDialog<void>(
          context: context,
          builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) {
                _refreshExamplesDialog = refresh;
                return Dialog(
                    insetPadding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1050),
                        child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(children: [
                              Row(children: [
                                const Expanded(
                                    child: Text('全部例句',
                                        style: TextStyle(
                                            fontSize: 22,
                                            fontWeight: FontWeight.w700))),
                                IconButton(
                                    tooltip: '关闭',
                                    onPressed: () => Navigator.pop(ctx),
                                    icon: const Icon(Icons.close))
                              ]),
                              const SizedBox(height: 12),
                              Expanded(
                                  child: SingleChildScrollView(
                                      child: _examplesPanel(expanded: true))),
                            ]))));
              }));
    } finally {
      _refreshExamplesDialog = null;
    }
  }

  Future<bool> _flushForArticle() async {
    await _saveNoteNow();
    await _saveUsageNow();
    await _saveFamilyUsageNow();
    return mounted && !_noteDirty && !_usageDirty && !_familyDirty;
  }

  int _markerGeneration = 0;
  Future<void> _refreshUsageMarkers() async {
    final generation = ++_markerGeneration;
    for (final family in [false, true]) {
      if (family && _family == null) continue;
      final scope = family ? 'family' : 'word',
          owner = family ? _family!.id : widget.word.id;
      final items = await AppServices.articleLinks.ownerUsages(scope, owner),
          linked = <Map<String, Object?>>[];
      for (final item in items) {
        if (item['status'] == 'active' &&
            ((await AppServices.articleLinks.sources(item['id'] as String))
                    .isNotEmpty ||
                (await AppServices.usageWordLinks.targets(item['id'] as String))
                    .isNotEmpty)) linked.add(item);
      }
      if (!mounted || generation != _markerGeneration) return;
      (family ? _familyUsageController : _noteController).setMarkers(linked);
    }
  }

  void _handleUsageEditorTap(bool family) {
    if (!HardwareKeyboard.instance.isControlPressed) return;
    final controller = family ? _familyUsageController : _noteController;
    final offset = controller.selection.extentOffset;
    final item = controller.markers
        .where((m) =>
            offset >= (m['start_pos'] as int) &&
            offset <= (m['end_pos'] as int))
        .firstOrNull;
    if (item != null) _editUsageLink(item, family);
  }

  Future<void> _editUsageLink(Map<String, Object?> item, bool family) async {
    if (_noteMode != 'edit' ||
        !HardwareKeyboard.instance.isControlPressed ||
        !await _flushForArticle() ||
        !mounted) return;
    final targets =
        await AppServices.usageWordLinks.targets(item['id'] as String);
    final hasSources =
        (await AppServices.articleLinks.sources(item['id'] as String))
            .isNotEmpty;
    if (targets.isNotEmpty && mounted) {
      final selected = await showDialog<String>(
          context: context,
          builder: (c) =>
              SimpleDialog(title: const Text('用法链接到的词条'), children: [
                if (hasSources)
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(c, '_manage_sources'),
                      child: const Text('查看／编辑来源文章')),
                for (final t in targets)
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(c, t['word_id'] as String),
                      child: Text(t['headword'] as String)),
              ]));
      if (selected == null) return;
      if (selected != '_manage_sources') {
        if (mounted) await _openWikilink('', id: selected);
        return;
      }
    }
    await UsageSourcesPanel(
            scope: family ? 'family' : 'word',
            owner: family ? _family!.id : widget.word.id,
            word: widget.word,
            onRepair: (id) => _attachUsage(family, repairId: id))
        .manage(context, item);
    await _refreshUsageMarkers();
  }

  Future<void> _attachUsage(bool family, {String? repairId}) async {
    final controller = family ? _familyUsageController : _noteController;
    final selection = controller.selection, text = controller.text;
    if (!selection.isValid || selection.isCollapsed) {
      _showSaveError('请先在用法库中拖动选中一段用法');
      return;
    }
    try {
      if (family) {
        await _saveFamilyUsageNow();
      } else {
        _noteDirty = true;
        await _saveNoteNow();
      }
      if (!mounted ||
          (family ? _familyDirty : _noteDirty) ||
          controller.text != text) return;
      final id = await AppServices.articleLinks.registerUsage(widget.word.id,
          family ? 'family' : 'word', selection.start, selection.end, text,
          repairId: repairId);
      if (mounted && repairId == null)
        await addUsageSources(context, id, widget.word);
      if (mounted) setState(() {});
    } catch (e) {
      _showSaveError(e);
    }
  }

  Future<void> _expandNotes(bool family) async {
    final controller = family ? _familyUsageController : _noteController;
    var preview = _noteMode != 'edit';
    await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, refresh) => WordDetailControls(child: Dialog.fullscreen(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(),
                    child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(children: [
                          Wrap(
                              spacing: 12,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(family ? '词族用法库' : '单词用法库',
                                    style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w700)),
                                const Text('自动保存',
                                    style: TextStyle(fontSize: 12)),
                                TextButton(
                                    onPressed: () =>
                                        refresh(() => preview = !preview),
                                    child: Text(preview ? '编辑' : '预览')),
                                IconButton(
                                    tooltip: '关闭',
                                    onPressed: () => Navigator.pop(ctx),
                                    icon: const Icon(Icons.close)),
                              ]),
                          const SizedBox(height: 14),
                          Expanded(
                              child: preview
                                  ? SingleChildScrollView(
                                      child: UsageMarkdown(
                                          data: _preprocessForLinks(
                                              controller.text),
                                          onTapLink: _followMarkdownLink))
                                  : TextField(
                                      key: ValueKey(family
                                          ? 'expanded-family-note'
                                          : 'expanded-word-note'),
                                      controller: controller,
                                      contextMenuBuilder: (c, state) =>
                                          usageSelectionMenu(c, state,
                                              () => _attachUsage(family)),
                                      style: AppServices.interfacePrefs.contentStyle('usage', const TextStyle(fontSize: 18, height: 1.8)),
                                      expands: true,
                                      maxLines: null,
                                      minLines: null,
                                      textAlignVertical: TextAlignVertical.top,

                                      onChanged: (_) => family
                                          ? _onFamilyUsageChanged()
                                          : _onNoteChanged(),
                                      decoration: const InputDecoration(
                                          hintText: '支持 Markdown，输入后自动保存…',
                                          border: OutlineInputBorder()))),
                        ])))))));
    if (family) {
      await _saveFamilyUsageNow();
    } else {
      await _saveNoteNow();
    }
    if (mounted) setState(() {});
  }

  Future<void> _selectMeaning() async {
    final choices = await chooseMeaning(context, _headword, widget.word.id,
        onManual: _editWord);
    if (choices == null) return;
    await AppServices.words.storeMeaningChoice(choices);
    await AppServices.words
        .selectMeaningSource(widget.word.id, choices.first.source);
    await _load();
  }

  Widget _noteModes() => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 14),
    child: LayoutBuilder(builder: (context, box) {
      final modes = Wrap(spacing: 8, runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Text('用法笔记', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          for (final entry in const {'pure': '纯净模式', 'link': '链接模式', 'edit': '编辑模式'}.entries)
            ChoiceChip(label: Text(entry.value), selected: _noteMode == entry.key,
              onSelected: (_) async {
                if (!await _flushForArticle()) return;
                if (mounted) setState(() => _noteMode = entry.key);
              })]);
      final links = OutlinedButton.icon(key: const ValueKey('word-usage-links'),
        onPressed: () => _showDetail('词条与用法链接', () => UsageWordLinksPanel(
          word: widget.word, beforeOpen: _flushForArticle, openOwner: _openUsageOwner)),
        icon: const Icon(Icons.add_link, size: 17), label: const Text('链接到其他词条'));
      return box.maxWidth >= 900
        ? Row(children: [Expanded(child: modes), if (_isPersonal) links])
        : Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center,
            children: [modes, if (_isPersonal) links]);
    }));
  Widget _linkedNote(bool family) => UsageLinkedText(
      text: family ? _familyUsageController.text : _noteController.text,
      scope: family ? 'family' : 'word',
      owner: family ? _family!.id : widget.word.id,
      word: widget.word,
      editLinks: _noteMode == 'edit',
      beforeOpen: _flushForArticle,
      preprocess: _preprocessForLinks,
      onOtherLink: _followMarkdownLink,
      onWordLink: (id) => _openWikilink('', id: id));

  Widget _wordNotesPanel() => _panel(
          '单词用法库',
          Icons.edit_note,
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_noteMode == 'link')
              _linkedNote(false)
            else if (_noteMode == 'pure')
              UsageMarkdown(
                  data: _noteController.text.isEmpty
                      ? '（暂无内容）'
                      : _noteController.text)
            else
              _preview
                  ? _linkedNote(false)
                  : TextField(
                      key: const ValueKey('word-note-editor'),
                      controller: _noteController,
                      focusNode: _wordUsageFocus,
                      onTapAlwaysCalled: true,
                      onTap: () => _handleUsageEditorTap(false),
                      contextMenuBuilder: (c, state) => usageSelectionMenu(
                          c, state, () => _attachUsage(false),
                          linkWord: () => _linkSelectionToWord(false)),
                      minLines: 8,
                      maxLines: 32,
                      style: AppServices.interfacePrefs.contentStyle('usage', const TextStyle(fontSize: 18, height: 1.8)),
                      onChanged: (_) => _onNoteChanged(),
                      decoration: const InputDecoration(
                          hintText: '在这里整理这个单词的用法库，支持 Markdown 语法…',
                          border: OutlineInputBorder())),
            if (_noteMode != 'pure')
              UsageTargetsPanel(
                  scope: 'word',
                  owner: widget.word.id,
                  openWord: (id) => _openWikilink('', id: id)),
            if (_noteMode == 'edit')
              UsageSourcesPanel(
                  beforeOpen: _flushForArticle,
                  scope: 'word',
                  owner: widget.word.id,
                  word: widget.word,
                  onRepair: (id) => _attachUsage(false, repairId: id))
          ]),
        trailing: Tooltip(message: '放大单词用法库', child: OutlinedButton.icon(
            onPressed: () => _expandNotes(false),
            icon: const Icon(Icons.open_in_full_rounded, size: 16),
            label: const Text('放大'))),
          actions: [
            if (_noteMode == 'edit')
              TextButton(
                  onPressed: () => _linkSelectionToWord(false),
                  child: const Text('链接用法')),
            if (_noteMode == 'edit')
              TextButton(
                  onPressed: () => _attachUsage(false),
                  child: const Text('添加到文章')),
            TextButton(
                onPressed: () => setState(() => _preview = !_preview),
                child: Text(_preview ? '编辑' : '预览')),
            if (_family != null)
              PopupMenuButton<bool>(
                  tooltip: '复制用法库内容',
                  onSelected: (v) => _copyUsage(toFamily: v),
                  itemBuilder: (_) => const [
                        PopupMenuItem(value: true, child: Text('复制单词用法库到词族')),
                        PopupMenuItem(value: false, child: Text('复制词族用法库到本词')),
                      ]),
          ]);

  Widget _familyNotesPanel({bool expanded = false}) => _panel(
      '词族用法库',
      Icons.groups_outlined,
      _family == null
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 180),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('当前单词尚未加入词族。\n加入后，词族成员共享用法笔记，本词笔记仍独立保存。',
                        style: TextStyle(fontSize: 14, height: 1.7)),
                    const SizedBox(height: 16),
                    Wrap(spacing: 8, children: [
                      OutlinedButton(
                          onPressed: _createFamily, child: const Text('创建词族')),
                      OutlinedButton(
                          onPressed: _joinFamily, child: const Text('加入词族')),
                    ]),
                  ]))
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Align(alignment: Alignment.centerLeft, child: _pill(_family!.name))),
              if (_noteMode == 'link')
                _linkedNote(true)
              else if (_noteMode == 'pure')
                UsageMarkdown(data: _familyUsageController.text)
              else if (_familyPreview)
                _linkedNote(true)
              else
                TextField(
                    key: const ValueKey('family-note-editor'),
                    controller: _familyUsageController,
                    focusNode: _familyUsageFocus,
                    onTapAlwaysCalled: true,
                    onTap: () => _handleUsageEditorTap(true),
                    contextMenuBuilder: (c, state) => usageSelectionMenu(
                        c, state, () => _attachUsage(true),
                        linkWord: () => _linkSelectionToWord(true)),
                    minLines: 8,
                    maxLines: 32,
                    style: AppServices.interfacePrefs.contentStyle('usage', const TextStyle(fontSize: 18, height: 1.8)),
                    onChanged: (_) => _onFamilyUsageChanged(),
                    decoration: const InputDecoration(
                        hintText: '整理词族用法库，所有词族成员共享（自动保存）…',
                        border: OutlineInputBorder())),
              if (_noteMode != 'pure')
                UsageTargetsPanel(
                    scope: 'family',
                    owner: _family!.id,
                    openWord: (id) => _openWikilink('', id: id)),
              if (_noteMode == 'edit')
                UsageSourcesPanel(
                    beforeOpen: _flushForArticle,
                    scope: 'family',
                    owner: _family!.id,
                    word: widget.word,
                    onRepair: (id) => _attachUsage(true, repairId: id)),
            ]),
        trailing: expanded ? null : Tooltip(message: '放大词族用法库', child: OutlinedButton.icon(
            onPressed: () => _family == null
                ? _showDetail('词族用法库', () => _familyNotesPanel(expanded: true))
                : _expandNotes(true),
            icon: const Icon(Icons.open_in_full_rounded, size: 16),
            label: const Text('放大'))),
      actions: _family == null
          ? []
          : [
              if (_noteMode == 'edit')
                TextButton(
                    onPressed: () => _linkSelectionToWord(true),
                    child: const Text('链接用法')),
              if (_noteMode == 'edit')
                TextButton(
                    onPressed: () => _attachUsage(true),
                    child: const Text('添加到文章')),
              TextButton(
                  onPressed: () =>
                      setState(() => _familyPreview = !_familyPreview),
                  child: Text(_familyPreview ? '编辑' : '预览')),
              PopupMenuButton<String>(
                  tooltip: '词族管理',
                  onSelected: (v) {
                    if (v == 'rename') {
                      _renameFamily();
                    } else if (v == 'members') {
                      _manageFamily();
                    } else if (v == 'main') {
                      _setFamilyMain();
                    } else {
                      _transferFamily();
                    }
                  },
                  itemBuilder: (_) => const [
                        PopupMenuItem(value: 'rename', child: Text('重命名词族')),
                        PopupMenuItem(value: 'members', child: Text('成员管理')),
                        PopupMenuItem(value: 'main', child: Text('设置词族主词')),
                        PopupMenuItem(value: 'move', child: Text('移动成员')),
                      ]),
            ]);

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
      bindings: AppServices.interfacePrefs.bindings({
        'word_usage': () {
          if (_noteMode == 'edit' && ModalRoute.of(context)?.isCurrent != false)
            _attachUsage(false);
        },
        'family_usage': () {
          if (_noteMode == 'edit' && ModalRoute.of(context)?.isCurrent != false)
            _attachUsage(true);
        }
      }),
      child: PopScope<void>(
          canPop: _allowPop,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) _leavePage();
          },
          child: WorkspaceResume(
              onResume: _load,
              child: WordDetailControls(child: Scaffold(
                  drawer: const WorkspaceDrawer(),
                  body: SafeArea(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : ListView(
                            cacheExtent: 1600,
                            padding: const EdgeInsets.all(16),
                            children: [
                                if (MediaQuery.sizeOf(context).width < 920)
                                  Row(children: [
                                    Builder(
                                        builder: (c) => IconButton(
                                            tooltip: '展开导航',
                                            onPressed: () =>
                                                Scaffold.of(c).openDrawer(),
                                            icon: const PanelToggleIcon())),
                                    const BackButton(),
                                  ]),
                                _header(),
                                const SizedBox(height: 16),
                                _utilityRow(),
                                const SizedBox(height: 16),
                                _noteModes(),
                                _pair(
                                    KeyedSubtree(
                                        key: const ValueKey('word-notes-panel'),
                                        child: KeyedSubtree(
                                            key: _wordUsageKey,
                                            child: _wordNotesPanel())),
                                    KeyedSubtree(
                                        key: const ValueKey(
                                            'family-notes-panel'),
                                        child: KeyedSubtree(
                                            key: _familyUsageKey,
                                            child: _familyNotesPanel())), equalHeight: true),
                                if (_backlinks.isNotEmpty) ...[
                                  const SizedBox(height: 16),
                                  _panel(
                                      '反向链接',
                                      Icons.link,
                                      Wrap(
                                          spacing: 8,
                                          runSpacing: 8,
                                          children: [
                                            for (final word in _backlinks)
                                              ActionChip(
                                                  shape: const StadiumBorder(),
                                                  label: WordLabel(
                                                      word.headword,
                                                      wordId: word.id),
                                                  onPressed: () =>
                                                      _openWikilink(
                                                          word.headword,
                                                          id: word.id)),
                                          ])),
                                ],
                                const SizedBox(height: 20),
                              ]),
                  ))))));

  Widget _pill(String text, {bool muted = false}) {
    final colors = Theme.of(context).colorScheme;
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: muted ? .035 : .075),
            borderRadius: BorderRadius.circular(999)),
        child: Text(text,
            style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: muted ? colors.onSurfaceVariant : colors.primary)));
  }

  Widget _lexicalSummary() {
    final colors = Theme.of(context).colorScheme;
    return Card(
        color: Theme.of(context).colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: colors.outlineVariant)),
        child: Padding(
            padding: const EdgeInsets.all(14),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _pill('释义 · 音标'),
                    TextButton(
                        onPressed: _selectMeaning, child: const Text('选择释义来源')),
                    TextButton(
                        onPressed: () async {
                          await AppServices.words
                              .selectMeaningSource(widget.word.id, null);
                          await _load();
                        },
                        child: const Text('跟随默认顺序')),
                    for (final p in _pronunciations)
                      Text(
                          '${switch (p.accent) {
                            'uk' => '英',
                            'us' => '美',
                            _ => '通用'
                          }} /${p.ipa ?? ''}/',
                          style: TextStyle(
                              fontSize: 14, color: colors.onSurfaceVariant)),
                    if (_pronunciations.isEmpty)
                      Text('暂无音标',
                          style: TextStyle(
                              fontSize: 12, color: colors.onSurfaceVariant)),
                    TextButton.icon(
                        onPressed: _speaking ? null : () => _speak(true),
                        icon: const Icon(Icons.volume_up_outlined, size: 16),
                        label: const Text('英式')),
                    TextButton.icon(
                        onPressed: _speaking ? null : () => _speak(false),
                        icon: const Icon(Icons.volume_up_outlined, size: 16),
                        label: const Text('美式')),
                    FilterChip(
                        shape: const StadiumBorder(),
                        label: const Text('慢速'),
                        selected: _slowSpeech,
                        onSelected: _speaking
                            ? null
                            : (v) => setState(() => _slowSpeech = v)),
                    PopupMenuButton<String>(
                        tooltip: '释义和音标管理',
                        icon: const Icon(Icons.more_horiz),
                        onSelected: (v) {
                          if (v == 'ipa') {
                            _addPronunciation();
                          } else {
                            _lookupBuiltinMeaning();
                          }
                        },
                        itemBuilder: (_) => [
                              const PopupMenuItem(
                                  value: 'ipa', child: Text('添加音标')),
                              if (_isPersonal)
                                const PopupMenuItem(
                                    value: 'builtin',
                                    child: Text('从四六级补全空白信息')),
                            ]),
                  ]),
              if (_senses.isEmpty)
                const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('暂无释义，请使用页面右上角的编辑按钮补充。')),
              for (final sense in _senses)
                Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                              child: Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: DefinitionText(definitionLines(sense),
                                      style: const TextStyle(
                                          fontSize: 15, height: 1.65)))),
                          Padding(
                              padding: const EdgeInsets.only(top: 5, left: 6),
                              child: FutureBuilder<String>(
                                  future: AppServices.words
                                      .senseSourceLabel(sense.source),
                                  builder: (c, s) =>
                                      _pill(s.data ?? '来源…', muted: true))),
                          PopupMenuButton<String>(
                              tooltip: '编辑释义',
                              icon: const Icon(Icons.more_horiz, size: 18),
                              onSelected: (v) {
                                if (v == 'edit') {
                                  _editWord();
                                } else {
                                  _deleteSense(sense);
                                }
                              },
                              itemBuilder: (_) => const [
                                    PopupMenuItem(
                                        value: 'edit', child: Text('编辑释义')),
                                    PopupMenuItem(
                                        value: 'delete', child: Text('删除释义'))
                                  ]),
                        ])),
            ])));
  }
}
