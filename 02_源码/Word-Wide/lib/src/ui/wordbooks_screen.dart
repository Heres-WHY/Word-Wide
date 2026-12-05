import '../core/performance_probe.dart';
import 'navigation_editor.dart';
import 'panel_toggle_icon.dart';
import 'workspace_frame.dart';
import 'word_label.dart';
import '../data/catalog_preferences.dart';
import 'word_table.dart';
import 'dart:convert';
import 'dart:async';
import '../data/repositories/word_repository.dart';
import '../core/definition_parts.dart';
import 'part_of_speech.dart';
import 'add_word_dialog.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'workspace_page.dart';

import '../core/services.dart';
import '../data/models.dart';
import '../import_export/wordbook_importer.dart';
import 'dictionary_mapping_dialog.dart';
import 'word_detail_screen.dart';
import 'markdown_export_action.dart';

part 'reference_dictionary.dart';

/// 词书与场景目录。
class WordbooksScreen extends StatefulWidget {
  const WordbooksScreen({super.key});

  @override
  State<WordbooksScreen> createState() => _WordbooksScreenState();
}

class _WordbooksScreenState extends State<WordbooksScreen> {
  List<Wordbook> _books = const [];
  List<Tag> _scenes = const [];
  Map<String, int> _sceneCounts = {};
  Map<String, int> _bookCounts = {};
  List<Map<String, Object?>> _bookFolders = [], _sceneFolders = [];
  Map<String, String> _bookAssignments = {}, _sceneAssignments = {};
  String? _bookFolder, _sceneFolder;
  final _catalogScaffold = GlobalKey<ScaffoldState>();
  final _contentScroll = ScrollController();
  final _bookHeading = GlobalKey(), _sceneHeading = GlobalKey();
  bool _foldersHidden = false;
  bool get _allCatalogs => _bookFolder == null && _sceneFolder == null;
  List<Wordbook> get _shownBooks => _books
      .where(
          (b) => _bookFolder == null || _bookAssignments[b.id] == _bookFolder)
      .toList();
  List<Tag> get _shownScenes => _scenes
      .where((b) =>
          _sceneFolder == null || _sceneAssignments[b.id] == _sceneFolder)
      .toList();
  late final _bookPrefs = CatalogPreferences(AppServices.db, 'book');
  late final _scenePrefs = CatalogPreferences(AppServices.db, 'scene');
  bool _importingBuiltin = false;
  bool _importingDictionary = false;
  bool _importingFile = false;
  bool get _importing =>
      _importingBuiltin || _importingDictionary || _importingFile;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    await _bookPrefs.load();
    await _scenePrefs.load();
    final bookCounts = await AppServices.db.rawQuery(
        'SELECT e.wordbook_id,COUNT(DISTINCT e.word_id) AS count FROM wordbook_entry e JOIN word w ON w.id=e.word_id WHERE w.deleted=0 GROUP BY e.wordbook_id');
    final bookMap = {
      for (final row in bookCounts)
        row['wordbook_id'] as String: row['count'] as int
    };
    final books = [...await AppServices.wordbooks.wordbooks(),WordRepository.referenceDictionary];
    bookMap[WordRepository.referenceDictionaryId]=WordRepository.referenceDictionaryCount;
    final scenes = await AppServices.wordbooks.allTags();
    final counts = await AppServices.db.rawQuery(
        'SELECT wt.tag_id, COUNT(*) AS count FROM word_tag wt JOIN word w ON w.id = wt.word_id WHERE w.deleted = 0 GROUP BY wt.tag_id');
    final bookFolders = await AppServices.catalogFolders.list('book'),
        sceneFolders = await AppServices.catalogFolders.list('scene');
    final bookAssignments =
            await AppServices.catalogFolders.assignments('book'),
        sceneAssignments =
            await AppServices.catalogFolders.assignments('scene');
    if (!mounted) return;
    setState(() {
      _bookFolders = bookFolders;
      _sceneFolders = sceneFolders;
      _bookAssignments = bookAssignments;
      _sceneAssignments = sceneAssignments;
      if (!bookFolders.any((f) => f['id'] == _bookFolder)) _bookFolder = null;
      if (!sceneFolders.any((f) => f['id'] == _sceneFolder))
        _sceneFolder = null;
      _bookCounts = bookMap;
      _books = _bookPrefs.arrange(books, (b) => b.id, bookMap);
      _scenes = _scenePrefs.arrange(
          scenes.where((s) => s.name != '收藏').toList(), (t) => t.id, {
        for (final row in counts) row['tag_id'] as String: row['count'] as int
      });
      _sceneCounts = {
        for (final row in counts) row['tag_id'] as String: row['count'] as int
      };
    });
    PerformanceProbe.content('wordbooks');
  }

  Future<void> _folderName(bool scene, {Map<String, Object?>? folder}) async {
    final c = TextEditingController(text: folder?['name'] as String? ?? '');
    final name = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(
                    folder == null ? '新建${scene ? '场景' : '词书'}文件夹' : '重命名文件夹'),
                content: TextField(
                    controller: c,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: '文件夹名称'),
                    onSubmitted: (v) {
                      if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
                    }),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () {
                        if (c.text.trim().isNotEmpty)
                          Navigator.pop(ctx, c.text.trim());
                      },
                      child: const Text('保存'))
                ]));
    if (name == null) return;
    try {
      if (folder == null) {
        await AppServices.catalogFolders.create(scene ? 'scene' : 'book', name);
      } else {
        await AppServices.catalogFolders.rename(folder['id'] as String, name);
      }
      await _reload();
    } catch (e) {
      _toast('无法保存文件夹，请检查名称是否重复。');
    }
  }

  Future<void> _deleteFolder(Map<String, Object?> folder) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: Text('删除文件夹「${folder['name']}」？'),
                content: const Text('其中的词书或场景会移回外层，单词和用法不会删除。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('取消')),
                  TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: Text('删除文件夹',
                          style:
                              TextStyle(color: Theme.of(c).colorScheme.error)))
                ]));
    if (yes == true) {
      await AppServices.catalogFolders.delete(folder['id'] as String);
      await _reload();
    }
  }

  Future<void> _moveToFolder(bool scene, String item) async {
    final folders = scene ? _sceneFolders : _bookFolders;
    final target = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(title: const Text('移入文件夹'), children: [
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, ''),
                  child: const Text('外层（不放入文件夹）')),
              for (final f in folders)
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(c, f['id'] as String),
                    child: Text(f['name'] as String)),
              if (folders.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(16), child: Text('请先新建文件夹。'))
            ]));
    if (target == null) return;
    await AppServices.catalogFolders
        .move(scene ? 'scene' : 'book', item, target.isEmpty ? null : target);
    await _reload();
  }

  void _toggleFolders(bool canEmbed) {
    if (canEmbed) {
      setState(() => _foldersHidden = !_foldersHidden);
    } else {
      _catalogScaffold.currentState?.openDrawer();
    }
  }

  void _chooseFolder(bool scene, String id) {
    setState(() {
      _bookFolder = scene ? null : id;
      _sceneFolder = scene ? id : null;
    });
    if (_contentScroll.hasClients) _contentScroll.jumpTo(0);
    if (_catalogScaffold.currentState?.isDrawerOpen == true)
      _catalogScaffold.currentState!.closeDrawer();
  }

  void _showAll(bool scene) {
    setState(() {
      _bookFolder = null;
      _sceneFolder = null;
    });
    if (_catalogScaffold.currentState?.isDrawerOpen == true)
      _catalogScaffold.currentState!.closeDrawer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_contentScroll.hasClients) return;
      if (!scene) {
        _contentScroll.jumpTo(0);
        return;
      }
      final target = _sceneHeading.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(target,
            alignment: 0, duration: const Duration(milliseconds: 180));
      } else {
        _contentScroll.jumpTo(_contentScroll.position.maxScrollExtent);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final c = _sceneHeading.currentContext;
          if (mounted && c != null)
            Scrollable.ensureVisible(c,
                alignment: 0, duration: const Duration(milliseconds: 180));
        });
      }
    });
  }

  Widget _folderSection(bool scene) {
    final kind = scene ? 'scene' : 'book', label = scene ? '场景' : '词书';
    final folders = scene ? _sceneFolders : _bookFolders,
        active = scene ? _sceneFolder : _bookFolder;
    final total = scene ? _scenes.length : _books.length;
    return Column(
        key: ValueKey('catalog-sidebar-$kind'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: Row(children: [
                Expanded(
                    child: Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                        key: ValueKey('catalog-all-$kind'),
                        onPressed: () => _showAll(scene),
                        icon: Icon(
                            scene
                                ? Icons.place_outlined
                                : Icons.collections_bookmark_outlined,
                            size: 19),
                        label: Text(label,
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w400)),
                        style: TextButton.styleFrom(
                            alignment: Alignment.centerLeft,
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12))))),
                const SizedBox(width: 10),
                Text(scene ? '$total 个' : '$total 本',
                  key: ValueKey('catalog-count-$kind'),
                  style: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(width: 10),
                IconButton(
                    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                    key: ValueKey('new-folder-$kind'),
                    tooltip: '新建$label文件夹',
                    onPressed: () => _folderName(scene),
                    icon:
                        const Icon(Icons.create_new_folder_outlined, size: 19)),
              ])),
          Expanded(
              child: ListView(
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                  children: [
                if (folders.isEmpty)
                  Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text('暂无文件夹，点击上方 + 新建',
                          style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant))),
                for (final f in folders)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: ListTile(
                          key: ValueKey('catalog-folder-$kind-${f['id']}'),
                          dense: false,
                          minVerticalPadding: 8,
                          contentPadding:
                              const EdgeInsets.only(left: 10, right: 0),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          selected: active == f['id'],
                          selectedTileColor: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: .10),
                          leading: Icon(
                              active == f['id']
                                  ? Icons.folder_open_rounded
                                  : Icons.folder_outlined,
                              size: 20),
                          minLeadingWidth: 20,
                          title: Text(f['name'] as String,
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                          onTap: () => _chooseFolder(scene, f['id'] as String),
                          trailing:
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            Text('${f['count']}',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant)),
                            PopupMenuButton<String>(
                                tooltip: '管理文件夹 ${f['name']}',
                                iconSize: 17,
                                padding: EdgeInsets.zero,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                                onSelected: (v) {
                                  if (v == 'rename') {
                                    _folderName(scene, folder: f);
                                  } else {
                                    _deleteFolder(f);
                                  }
                                },
                                itemBuilder: (_) => [
                                      const PopupMenuItem(
                                          value: 'rename', child: Text('重命名')),
                                      const PopupMenuItem(
                                          value: 'delete', child: Text('删除文件夹'))
                                    ]),
                          ]))),
              ])),
        ]);
  }

  Widget _catalogSidebar() {
    return Material(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 4, 4),
              child: SizedBox(
                  height: 48,
                  child: Row(children: [
                    const Expanded(
                        child: Text('分类目录',
                            style: TextStyle(fontWeight: FontWeight.w800))),
                    IconButton(
                        key: const ValueKey('toggle-catalog-folders'),
                        tooltip: '收起文件夹栏',
                        onPressed: () {
                          if (_catalogScaffold.currentState?.isDrawerOpen ==
                              true) {
                            _catalogScaffold.currentState!.closeDrawer();
                          } else {
                            _toggleFolders(true);
                          }
                        },
                        icon: const PanelToggleIcon()),
                    IconButton(
                        tooltip: '主导航',
                        onPressed: () =>
                            _catalogScaffold.currentState?.openEndDrawer(),
                        icon: const Icon(Icons.apps_rounded, size: 21)),
                  ]))),
          const Divider(key: ValueKey('catalog-header-divider'), height: 12),
          Expanded(child: _folderSection(false)),
          const Divider(height: 1, indent: 12, endIndent: 12),
          Expanded(child: _folderSection(true)),
        ])));
  }

  Widget _catalogRail() {
    final history = WorkspaceHistoryScope.maybeOf(context);
    Widget controls() => Row(children: [
          Expanded(
              child: IconButton(
                  tooltip: '后退（Alt+←）',
                  onPressed: history?.canGoBack == true ? history!.back : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                  padding: EdgeInsets.zero)),
          Expanded(
              child: IconButton(
                  tooltip: '前进（Alt+→）',
                  onPressed:
                      history?.canGoForward == true ? history!.forward : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                  padding: EdgeInsets.zero)),
        ]);
    return Material(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
            child: Column(children: [
          IconButton(
              key: const ValueKey('toggle-catalog-folders'),
              tooltip: '展开文件夹栏',
              onPressed: () => _toggleFolders(true),
              icon: const PanelToggleIcon()),
          IconButton(
              tooltip: '主导航',
              onPressed: () => _catalogScaffold.currentState?.openEndDrawer(),
              icon: const Icon(Icons.apps_rounded)),

          if (history != null)
            AnimatedBuilder(
                animation: history.changed, builder: (_, __) => controls()),
        ])));
  }

  Future<void> _flag(CatalogPreferences prefs, String id, bool pin) async {
    final values = pin ? prefs.pins : prefs.stars;
    values.contains(id) ? values.remove(id) : values.add(id);
    await prefs.save();
    await _reload();
  }

  Widget _sortControl(CatalogPreferences prefs) => PopupMenuButton<String>(
      tooltip: '排序方式',
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      onSelected: (v) async {
        prefs.sort = v;
        await prefs.save();
        await _reload();
      },
      itemBuilder: (_) => [
            for (final item in const [
              ('custom', '自定义排序'),
              ('newest', '创建时间：新到旧'),
              ('oldest', '创建时间：旧到新'),
              ('most', '词汇量：多到少'),
              ('least', '词汇量：少到多')
            ])
              CheckedPopupMenuItem(
                  value: item.$1,
                  checked: prefs.sort == item.$1,
                  child: Text(item.$2))
          ],
      child: const Padding(
          padding: EdgeInsets.all(12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.sort, size: 18),
            SizedBox(width: 6),
            Text('排序')
          ])));
  Future<void> _reorder(bool scene) async {
    final prefs = scene ? _scenePrefs : _bookPrefs;
    final ids = scene
        ? _scenes.map((t) => t.id).toList()
        : _books.map((b) => b.id).toList();
    final names = scene
        ? {for (final t in _scenes) t.id: t.name}
        : {for (final b in _books) b.id: b.name};
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, update) => AlertDialog(
                    title: Text('自定义${scene ? '场景' : '词书'}顺序'),
                    content: SizedBox(
                        width: 440,
                        height: 400,
                        child: Column(children: [
                          const Text('拖动调整顺序；置顶项仍优先显示'),
                          Expanded(
                              child: ReorderableListView.builder(
                                  itemCount: ids.length,
                                  onReorder: (from, to) => update(() {
                                        if (to > from) to--;
                                        ids.insert(to, ids.removeAt(from));
                                      }),
                                  itemBuilder: (c, i) => ListTile(
                                      key: ValueKey(ids[i]),
                                      title: Text(names[ids[i]]!),
                                      leading: Text('${i + 1}'))))
                        ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('保存'))
                    ])));
    if (ok == true) {
      prefs.order = ids;
      prefs.sort = 'custom';
      await prefs.save();
      await _reload();
    }
  }

  Future<void> _deleteCategory(String id, String name,
      {required bool scene}) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text('删除${scene ? '场景' : '词书'}「$name」？'),
                content:
                    const Text('仅删除这个分类及其中的归属关系。单词、笔记、词族和学习记录会保留，其他分类不受影响。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消')),
                  FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(ctx).colorScheme.error),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('删除'))
                ]));
    if (ok != true) return;
    if (scene) {
      await AppServices.wordbooks.deleteScene(id);
    } else {
      await AppServices.wordbooks.deleteWordbook(id);
    }
    if (mounted) await _reload();
  }

  Future<void> _createScene() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('新建场景'),
                content: TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: '场景名称')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () {
                        if (controller.text.trim().isNotEmpty)
                          Navigator.pop(ctx, controller.text.trim());
                      },
                      child: const Text('创建'))
                ]));
    if (name == null) return;
    final created = await AppServices.wordbooks.ensureTag(name);
    if (_sceneFolder != null)
      await AppServices.catalogFolders.move('scene', created.id, _sceneFolder);
    if (mounted) await _reload();
  }

  Future<void> _create() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建词书'),
        content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: '词书名称')),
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
    final created = await AppServices.wordbooks.createWordbook(name);
    if (_bookFolder != null)
      await AppServices.catalogFolders.move('book', created.id, _bookFolder);
    _reload();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _importBuiltin(BuiltinWordbook sample) async {
    setState(() => _importingBuiltin = true);
    try {
      final result = await AppServices.importer.importBuiltin(sample);
      if (result.added + result.existed + result.failed == 0) {
        _toast('${sample.title}已导入');
      } else {
        _toast('${sample.title}：新词 ${result.added}，复用 ${result.existed}，'
            '已在词书 ${result.skipped}，失败 ${result.failed}');
      }
    } catch (e) {
      _toast('导入${sample.title}失败：$e');
    } finally {
      if (mounted) setState(() => _importingBuiltin = false);
    }
    await _reload();
  }

  Future<({String name, List<ImportRow> rows})?> _pickImportFile(
      {bool dictionary = false}) async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'json', 'txt', if (!dictionary) 'md'],
      );
      if (result.isEmpty) return null;
      final f = result.first;
      final content = utf8.decode(await f.readAsBytes());
      final lower = f.name.toLowerCase();
      final importer = AppServices.importer;
      final firstLine =
          const LineSplitter().convert(content.trim()).firstOrNull ?? '';
      final rows = switch (lower.split('.').last) {
        'json' => importer.previewJson(content),
        'md' => importer.previewMarkdown(content, f.name),
        'txt'
            when !dictionary &&
                !firstLine.contains(',') &&
                firstLine.trim() != 'word' =>
          importer.previewText(content),
        _ => importer.previewCsv(content, mapping: null),
      };
      if (rows.isEmpty) {
        _toast('未能解析出单词');
        return null;
      }
      return (name: f.name, rows: rows);
    } catch (error) {
      _toast('读取导入文件失败：$error');
      return null;
    }
  }

  Future<void> _importDictionary() async {
    setState(() => _importingDictionary = true);
    try {
      final file = await _pickImportFile(dictionary: true);
      if (file == null || !mounted) return;
      final mapped =
          await chooseImportFields(context, file.rows, dictionary: true);
      if (mapped == null || !mounted) return;
      final importer = AppServices.importer;
      final matched = await importer.previewDictionary(mapped);
      if (!mounted) return;
      if (matched.isEmpty) {
        _toast('没有可补充的词条。请检查词库和文件中的 word、meaning 或 example 字段。');
        return;
      }
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('预览字典导入'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    '匹配 ${matched.length} 行，跳过 ${file.rows.length - matched.length} 行。'),
                const Text('仅给已有单词补充所选字典字段，重复内容会跳过。'),
                const SizedBox(height: 12),
                for (final row in matched.take(5))
                  Text(
                      [
                        row.fields['word'],
                        row.fields['meaning'],
                        row.fields['translation'],
                        row.fields['example'],
                        row.fields['example_zh'],
                      ]
                          .whereType<String>()
                          .where((text) => text.trim().isNotEmpty)
                          .join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('补充到词库'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
      final result = await importer.importDictionary(matched);
      _toast(
          '新增释义 ${result.sensesAdded} 条、音标 ${result.pronunciationsAdded} 条、例句 ${result.examplesAdded} 条，'
          '关系 ${result.relationsAdded} 条、用法 ${result.usageAdded} 条，'
          '跳过 ${file.rows.length - matched.length + result.skipped} 行，'
          '失败 ${result.errors.length} 行');
    } catch (error) {
      _toast('字典导入失败：$error');
    } finally {
      if (mounted) setState(() => _importingDictionary = false);
    }
  }

  Future<void> _importWordbook() async {
    setState(() => _importingFile = true);
    try {
      await _importWordbookFile();
    } catch (error) {
      _toast('词书导入失败：$error');
    } finally {
      if (mounted) setState(() => _importingFile = false);
    }
  }

  Future<void> _importWordbookFile() async {
    final file = await _pickImportFile();
    if (file == null || !mounted) return;
    final mapped =
        await chooseImportFields(context, file.rows, dictionary: false);
    if (mapped == null || !mounted) return;
    final rows = mapped
        .where((row) => (row.fields['word'] ?? '').trim().isNotEmpty)
        .toList();
    if (rows.isEmpty) {
      _toast('选中的单词字段没有有效内容');
      return;
    }
    final ctrl = TextEditingController(text: file.name.split('.').first);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入词书'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('有效 ${rows.length} 行，跳过 ${mapped.length - rows.length} 行。'),
              TextField(
                  controller: ctrl,
                  decoration: const InputDecoration(labelText: '词书名称')),
              const SizedBox(height: 12),
              for (final row in rows.take(5))
                Text(
                  [row.fields['word']!, row.fields['meaning'] ?? '']
                      .where((text) => text.trim().isNotEmpty)
                      .join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('导入')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final name = ctrl.text.trim();
    if (name.isEmpty) return;
    final book = await AppServices.wordbooks.createWordbook(name);
    final res = await AppServices.importer.import(rows, wordbookId: book.id);
    if (!mounted) return;
    final summary =
        '新增 ${res.added}，复用 ${res.existed}，跳过 ${mapped.length - rows.length + res.skipped}，失败 ${res.failed}';
    if (res.errors.isEmpty) {
      _toast('导入完成：$summary');
    } else {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('词书导入结果'),
          content: SingleChildScrollView(
              child: SelectableText(
            [summary, ...res.errors].join('\n'),
          )),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'))
          ],
        ),
      );
    }
    _reload();
  }

  Widget _catalogPage(bool embedded, bool canEmbed) {
    final books = _shownBooks, scenes = _shownScenes;
    return WorkspacePage(
      compactHeader: true,
      onResume: _reload,
      area: WorkspaceArea.books,
      subtitle: _allCatalogs
          ? '全部词书与场景'
          : '文件夹：${[
                ..._bookFolders,
                ..._sceneFolders
              ].where((f) => f['id'] == (_bookFolder ?? _sceneFolder)).firstOrNull?['name'] ?? ''}',
      title: const Text('词书与场景'),
      actions: [
        if (!canEmbed)
          IconButton(
              key: const ValueKey('toggle-catalog-folders'),
              tooltip: embedded ? '收起文件夹栏' : '展开文件夹栏',
              onPressed: () => _toggleFolders(canEmbed),
              icon: const PanelToggleIcon()),
        if (!canEmbed)
          IconButton(
              tooltip: '主导航',
              onPressed: () => _catalogScaffold.currentState?.openEndDrawer(),
              icon: const Icon(Icons.apps_rounded)),
        if (!_allCatalogs)
          TextButton(
              onPressed: () => _showAll(false), child: const Text('显示全部')),
        PopupMenuButton<BuiltinWordbook>(
          enabled: !_importing,
          tooltip: '导入内置词书',
          onSelected: _importBuiltin,
          itemBuilder: (context) => [
            for (final sample in BuiltinWordbook.values)
              PopupMenuItem(value: sample, child: Text(sample.title)),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(_importingBuiltin ? '导入中…' : '内置词书'),
          ),
        ),
        TextButton(
          onPressed: _importing ? null : _importDictionary,
          child: Text(_importingDictionary ? '正在导入字典…' : '导入字典'),
        ),
        IconButton(
          onPressed: _importing ? null : _importWordbook,
          icon: const Icon(Icons.upload_file),
          tooltip: '导入词书（CSV/JSON）',
        ),
      ],
      floatingActionButton: FloatingActionButton(
        onPressed: _sceneFolder != null ? _createScene : _create,
        child: const Icon(Icons.add),
      ),
      body: ListView(
          controller: _contentScroll,
          padding: const EdgeInsets.all(16),
          children: [
            if (_sceneFolder == null) ...[
              Wrap(
                  key: _bookHeading,
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('词书 · ${books.length} 本',
                        style: const TextStyle(
                            fontSize: 21, fontWeight: FontWeight.w800)),
                    TextButton.icon(
                        onPressed: _create,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('新建词书')),
                    _sortControl(_bookPrefs),
                    TextButton(
                        onPressed: () => _reorder(false),
                        child: const Text('调整顺序'))
                  ]),
              const SizedBox(height: 12),
              if (books.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(16), child: Text('还没有词书，可以新建或导入。'))
              else
                WorkspaceGrid(minWidth: 310, children: [
                  for (var i = 0; i < books.length; i++)
                    _CatalogCard(
                        title: books[i].name,
                        readOnly:books[i].id==WordRepository.referenceDictionaryId,
                        description:
                            '${_bookCounts[books[i].id] ?? 0} 个词 · ${books[i].id==WordRepository.referenceDictionaryId?'离线参考词典':'按词书学习'}',
                        starred: _bookPrefs.stars.contains(books[i].id),
                        pinned: _bookPrefs.pins.contains(books[i].id),
                        onStar: () => _flag(_bookPrefs, books[i].id, false),
                        onPin: () => _flag(_bookPrefs, books[i].id, true),
                        label: '打开词书',
                        icon: Icons.menu_book_rounded,
                        color: _catalogColors[i % _catalogColors.length],
                        onDelete: () => _deleteCategory(
                            books[i].id, books[i].name,
                            scene: false),
                        deleteLabel: '删除词书',
                        onMove: () => _moveToFolder(false, books[i].id),
                        onOpen: () async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) => WordbookDetailScreen(
                                      wordbook: books[i])));
                          if (mounted) _reload();
                        }),
                ]),
            ],
            if (_bookFolder == null) ...[
              const SizedBox(height: 20),
              Wrap(
                  key: _sceneHeading,
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('场景 · ${scenes.length} 个',
                        style: const TextStyle(
                            fontSize: 21, fontWeight: FontWeight.w800)),
                    TextButton.icon(
                        onPressed: _createScene,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('新建场景')),
                    _sortControl(_scenePrefs),
                    TextButton(
                        onPressed: () => _reorder(true),
                        child: const Text('调整顺序'))
                  ]),
              const SizedBox(height: 12),
              if (scenes.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('新建场景后，可把已有单词加入其中。单词详情中的标签也会在这里显示。'))
              else
                WorkspaceGrid(minWidth: 310, children: [
                  for (var i = 0; i < scenes.length; i++)
                    _CatalogCard(
                        title: scenes[i].name,
                        starred: _scenePrefs.stars.contains(scenes[i].id),
                        pinned: _scenePrefs.pins.contains(scenes[i].id),
                        onStar: () => _flag(_scenePrefs, scenes[i].id, false),
                        onPin: () => _flag(_scenePrefs, scenes[i].id, true),
                        description:
                            '${_sceneCounts[scenes[i].id] ?? 0} 个词 · 按场景归纳',
                        label: '打开场景',
                        icon: Icons.place_rounded,
                        color: _catalogColors[(i + 2) % _catalogColors.length],
                        onDelete: () => _deleteCategory(
                            scenes[i].id, scenes[i].name,
                            scene: true),
                        deleteLabel: '删除场景',
                        onMove: () => _moveToFolder(true, scenes[i].id),
                        onOpen: () async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) =>
                                      SceneWordsScreen(scene: scenes[i])));
                          if (mounted) _reload();
                        }),
                ]),
            ],
            const SizedBox(height: 80),
          ]),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, box) {
        final canEmbed = box.maxWidth >= 700 && box.maxHeight >= 400;
        final embedded = canEmbed && !_foldersHidden;
        return CallbackShortcuts(
            bindings: AppServices.interfacePrefs
                .bindings({'sidebar': () => _toggleFolders(canEmbed)}),
            child: Focus(
                autofocus: true,
                child: Scaffold(
                    key: _catalogScaffold,
                    drawer: Drawer(child: _catalogSidebar()),
                    endDrawer: WorkspaceDrawer(onResume: _reload),
                    body: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (canEmbed) ...[
                            SizedBox(
                                width: embedded ? 250 : 58,
                                child: embedded
                                    ? _catalogSidebar()
                                    : _catalogRail()),
                            const VerticalDivider(width: 1)
                          ],
                          Expanded(child: _catalogPage(embedded, canEmbed)),
                        ]))));
      });
  @override
  void dispose() {
    _contentScroll.dispose();
    super.dispose();
  }
}

/// 搜索并选择加入分类的单词。
class _WordPickerDialog extends StatefulWidget {
  const _WordPickerDialog();

  @override
  State<_WordPickerDialog> createState() => _WordPickerDialogState();
}

class _WordPickerDialogState extends State<_WordPickerDialog> {
  final TextEditingController _ctrl = TextEditingController();
  List<Word> _results = const [];

  @override
  void initState() {
    super.initState();
    _search('');
  }

  Future<void> _search(String q) async {
    final results = q.trim().isEmpty
        ? await AppServices.words.list(limit: 50)
        : await AppServices.words.search(q);
    if (!mounted) return;
    setState(() => _results = results);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加单词'),
      content: SizedBox(
        width: 360,
        height: 400,
        child: Column(
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              onChanged: _search,
              onSubmitted: (value) async {
                final results = await AppServices.words.search(value.trim());
                final exact = results
                    .where((w) => w.normalized == value.trim().toLowerCase())
                    .firstOrNull;
                final chosen =
                    exact ?? (results.length == 1 ? results.first : null);
                if (mounted && chosen != null) Navigator.pop(context, chosen);
              },
              decoration: const InputDecoration(
                hintText: '搜索单词',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _results.isEmpty
                  ? const Center(child: Text('没有匹配的单词'))
                  : ListView.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, i) {
                        final w = _results[i];
                        return workspaceRow(ListTile(
                          title: WordLabel(w.headword, wordId: w.id),
                          onTap: () => Navigator.pop(context, w),
                        ));
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class SceneWordsScreen extends StatefulWidget {
  const SceneWordsScreen({super.key, required this.scene});
  final Tag scene;
  @override
  State<SceneWordsScreen> createState() => _SceneWordsScreenState();
}

class _SceneWordsScreenState extends State<SceneWordsScreen> {
  List<Word> _words = [];
  Map<String, WordListInfo> _info = {};
  bool _show = true, _loading = true;
  String _query = '';
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_generation;
    final words =
        await AppServices.words.search(_query, tagId: widget.scene.id);
    final info = await loadWordListInfo(words);
    if (mounted && request == _generation)
      setState(() {
        _words = words;
        _info = info;
        _loading = false;
      });
  }

  Future<void> _add() async {
    final word = await showDialog<Word>(
        context: context, builder: (_) => const _WordPickerDialog());
    if (word == null) return;
    await AppServices.wordbooks.tagWord(word.id, widget.scene.id);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
      compactHeader: true,
      area: WorkspaceArea.books,
      title: Text(widget.scene.name),
      subtitle: '场景中的单词',
      onResume: _load,
      actions: [
        TextButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('添加单词'))
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [
              Padding(
                  padding: const EdgeInsets.all(16),
                  child: LayoutBuilder(
                      builder: (context, box) =>
                          Wrap(spacing: 12, runSpacing: 10, children: [
                            SizedBox(
                                width: box.maxWidth.clamp(0, 330).toDouble(),
                                child: TextField(
                                    decoration: const InputDecoration(
                                        hintText: '搜索本场景',
                                        prefixIcon: Icon(Icons.search)),
                                    onChanged: (v) {
                                      _query = v;
                                      _load();
                                    })),
                            MeaningVisibilityButton(
                                visible: _show,
                                onChanged: (v) => setState(() => _show = v)),
                          ]))),
              if (_words.isEmpty)
                const WorkspaceEmpty(
                    icon: Icons.place_outlined,
                    title: '场景中暂无匹配单词',
                    description: '点击“添加单词”选择已有词条，或调整搜索条件。')
              else ...[
                WordTableHeading(showMeanings: _show),
                for (var i = 0; i < _words.length; i++)
                  WordTableRow(
                      word: _words[i],
                      index: i,
                      info: _info[_words[i].id] ?? const WordListInfo(),
                      showMeanings: _show,
                      onTap: () async {
                        await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) =>
                                    WordDetailScreen(word: _words[i])));
                        if (mounted) _load();
                      },
                      actions: IconButton(
                          tooltip: '移出场景',
                          icon:
                              const Icon(Icons.remove_circle_outline, size: 18),
                          onPressed: () async {
                            await AppServices.wordbooks
                                .untagWord(_words[i].id, widget.scene.id);
                            if (mounted) _load();
                          }))
              ],
            ]));
}

const _catalogColors = [
  Color(0xFF287CF2),
  Color(0xFF7958DC),
  Color(0xFF139D75),
  Color(0xFFDB5F8F),
  Color(0xFFDC9450)
];

class _CatalogCard extends StatelessWidget {
  const _CatalogCard(
      {this.readOnly=false, required this.title,
      required this.description,
      required this.label,
      required this.icon,
      required this.color,
      required this.onOpen,
      required this.onDelete,
      required this.deleteLabel,
      required this.starred,
      required this.pinned,
      required this.onStar,
      required this.onPin,
      required this.onMove});
  final String title, description, label, deleteLabel;
  final IconData icon;
  final Color color;
  final bool starred, pinned, readOnly;
  final VoidCallback onOpen, onDelete, onStar, onPin, onMove;
  @override
  Widget build(BuildContext context) => Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: color.withValues(alpha: .15))),
      child: InkWell(
          onTap: onOpen,
          child: Row(children: [
            Container(
                width: 84,
                height: 170,
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          color.withValues(alpha: .09),
                          color.withValues(alpha: .26)
                        ]),
                    borderRadius: const BorderRadius.horizontal(
                        right: Radius.elliptical(35, 85))),
                child: Center(
                    child: Transform.rotate(
                        angle: -.12,
                        child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(15),
                                boxShadow: [
                                  BoxShadow(
                                      color: color.withValues(alpha: .22),
                                      offset: const Offset(4, 6))
                                ]),
                            child: Icon(icon, color: color, size: 34))))),
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 10, 16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                    child: Text(
                                        '${pinned ? "📌 " : ""}$title${starred ? " ★" : ""}',
                                        style: const TextStyle(
                                            fontSize: 19,
                                            fontWeight: FontWeight.w800))),
                                PopupMenuButton<String>(
                                    tooltip: '$title · 操作',
                                    icon:
                                        const Icon(Icons.more_horiz, size: 20),
                                    onSelected: (value) {
                                      if (value == 'star') {
                                        onStar();
                                      } else if (value == 'pin') {
                                        onPin();
                                      } else if (value == 'move') {
                                        onMove();
                                      } else {
                                        onDelete();
                                      }
                                    },
                                    itemBuilder: (_) => [
                                          PopupMenuItem(
                                              value: 'star',
                                              child: Text(
                                                  starred ? '取消星标' : '星标')),
                                          PopupMenuItem(
                                              value: 'pin',
                                              child:
                                                  Text(pinned ? '取消置顶' : '置顶')),
                                          if(!readOnly) const PopupMenuItem(
                                              value: 'move',
                                              child: Text('移入文件夹')),
                                          if(!readOnly) PopupMenuItem(
                                              value: 'delete',
                                              child: Text(deleteLabel,
                                                  style: TextStyle(
                                                      color: Theme.of(context)
                                                          .colorScheme
                                                          .error)))
                                        ])
                              ]),
                          const SizedBox(height: 8),
                          Text(description,
                              style: TextStyle(
                                  fontSize: 12,
                                  height: 1.5,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant)),
                          const SizedBox(height: 14),
                          TextButton.icon(
                              onPressed: onOpen,
                              style: TextButton.styleFrom(
                                  foregroundColor: color,
                                  backgroundColor: color.withValues(alpha: .10),
                                  shape: const StadiumBorder()),
                              icon: const Icon(Icons.arrow_forward, size: 17),
                              label: Text(label)),
                        ]))),
          ])));
}
