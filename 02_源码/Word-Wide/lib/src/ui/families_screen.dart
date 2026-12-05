import 'word_label.dart';
import 'unclassified_words_screen.dart';
import 'app_select.dart';
import 'package:flutter/material.dart';
import '../core/services.dart';
import '../data/models.dart';
import '../data/family_catalog.dart';
import '../learning/word_mastery.dart';
import 'workspace_page.dart';
import 'word_detail_screen.dart';
import 'word_table.dart';

class FamiliesScreen extends StatefulWidget {
  const FamiliesScreen({super.key});
  @override
  State<FamiliesScreen> createState() => _FamiliesScreenState();
}

class _FamiliesScreenState extends State<FamiliesScreen> {
  List<FamilyGroup> _groups = [];
  int _unclassified = 0;
  List<Tag> _scenes = [];
  List<Wordbook> _books = [];
  bool _loading = true;
  String? _error;
  String _query = '', _band = 'all';
  String? _scene, _book;
  Future<void> _load() async {
    try {
      final groups = await FamilyCatalogRepository(AppServices.db).load();
      final count = await AppServices.db.rawQuery(
          'SELECT COUNT(*) AS count FROM word w WHERE w.deleted = 0 AND NOT EXISTS (SELECT 1 FROM word_family_member m JOIN word_family f ON f.id = m.family_id WHERE m.word_id = w.id AND f.deleted = 0)');
      final scenes = await AppServices.wordbooks.allTags();
      final books = await AppServices.wordbooks.wordbooks();
      if (mounted)
        setState(() {
          _groups = groups;
          _unclassified = count.first['count'] as int;
          if (!scenes.any((s) => s.id == _scene)) _scene = null;
          if (!books.any((b) => b.id == _book)) _book = null;
          _scenes = scenes;
          _books = books;
          _loading = false;
          _error = null;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = '$e';
        });
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final visible = _groups
        .where((g) =>
            g.matches(query: _query, scene: _scene, book: _book, band: _band))
        .toList();
    return WorkspacePage(
        area: WorkspaceArea.families,
        title: const Text('词族'),
        subtitle: '把关联词放在一起，按主词的分类与熟练度查找',
        onResume: _load,
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: LayoutBuilder(
                            builder: (context, box) => Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          '全部词族 ${_groups.length} · 当前 ${visible.length}',
                                          style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w700)),
                                      const SizedBox(height: 12),
                                      Wrap(
                                          spacing: 12,
                                          runSpacing: 12,
                                          children: [
                                            SizedBox(
                                                width: box.maxWidth
                                                    .clamp(0, 300)
                                                    .toDouble(),
                                                child: TextField(
                                                    key: const ValueKey(
                                                        'family-search'),
                                                    decoration:
                                                        const InputDecoration(
                                                            hintText:
                                                                '搜索词族、主词或成员',
                                                            prefixIcon: Icon(
                                                                Icons.search)),
                                                    onChanged: (v) => setState(
                                                        () => _query = v))),
                                            SizedBox(
                                                width: box.maxWidth
                                                    .clamp(0, 185)
                                                    .toDouble(),
                                                child: AppSelect<String>(
                                                    key: ValueKey(
                                                        'family-scene-$_scene'),
                                                    value: _scene ?? '',
                                                    label: '主词场景',
                                                    items: [
                                                      (
                                                        value: '',
                                                        label: '全部场景'
                                                      ),
                                                      for (final t in _scenes)
                                                        (
                                                          value: t.id,
                                                          label: t.name
                                                        )
                                                    ],
                                                    onChanged: (v) => setState(
                                                        () => _scene = v.isEmpty
                                                            ? null
                                                            : v))),
                                            SizedBox(
                                                width: box.maxWidth
                                                    .clamp(0, 185)
                                                    .toDouble(),
                                                child: AppSelect<String>(
                                                    key: ValueKey(
                                                        'family-book-$_book'),
                                                    value: _book ?? '',
                                                    label: '主词词书',
                                                    items: [
                                                      (
                                                        value: '',
                                                        label: '全部词书'
                                                      ),
                                                      for (final b in _books)
                                                        (
                                                          value: b.id,
                                                          label: b.name
                                                        )
                                                    ],
                                                    onChanged: (v) => setState(
                                                        () => _book = v.isEmpty
                                                            ? null
                                                            : v))),
                                            SizedBox(
                                                width: box.maxWidth
                                                    .clamp(0, 205)
                                                    .toDouble(),
                                                child: AppSelect<String>(
                                                    key: ValueKey(
                                                        'family-mastery-$_band'),
                                                    value: _band,
                                                    label: '主词熟练度',
                                                    items: const [
                                                      (
                                                        value: 'all',
                                                        label: '全部熟练度'
                                                      ),
                                                      (
                                                        value: 'familiar',
                                                        label: '熟练 · ≥80%'
                                                      ),
                                                      (
                                                        value: 'practice',
                                                        label: '巩固 · 50%–80%'
                                                      ),
                                                      (
                                                        value: 'focus',
                                                        label: '重点 · <50%'
                                                      ),
                                                      (
                                                        value: 'unseen',
                                                        label: '暂无答题记录'
                                                      )
                                                    ],
                                                    onChanged: (v) => setState(
                                                        () => _band = v))),
                                            TextButton.icon(
                                                onPressed: () => setState(() {
                                                      _scene = null;
                                                      _book = null;
                                                      _band = 'all';
                                                    }),
                                                icon: const Icon(
                                                    Icons
                                                        .filter_alt_off_outlined,
                                                    size: 18),
                                                label: const Text('重置筛选')),
                                          ]),
                                      const SizedBox(height: 12),
                                      Text(
                                          '熟练度 = 答对次数 ÷ 总答题次数；比例越高越熟练，未答题不按 0% 处理。',
                                          style: TextStyle(
                                              fontSize: 12,
                                              height: 1.6,
                                              color: c.onSurfaceVariant)),
                                    ])))),
                const SizedBox(height: 16),
                if (_error != null)
                  WorkspaceEmpty(
                      icon: Icons.error_outline,
                      title: '暂时无法读取词族',
                      description: _error!,
                      action: FilledButton(
                          onPressed: _load, child: const Text('重试')))
                else if (visible.isEmpty)
                  WorkspaceEmpty(
                      icon: Icons.hub_outlined,
                      title: _groups.isEmpty ? '还没有词族' : '没有符合条件的词族',
                      description: _groups.isEmpty
                          ? '在单词详情中创建或加入词族，这里会自动显示。'
                          : '调整关键词或主词筛选条件后再试。')
                else
                  LayoutBuilder(builder: (context, box) {
                    final columns = box.maxWidth >= 1100
                        ? 3
                        : box.maxWidth >= 650
                            ? 2
                            : 1;
                    final width = (box.maxWidth - 16 * (columns - 1)) / columns;
                    return Wrap(spacing: 16, runSpacing: 16, children: [
                      for (final group in visible)
                        SizedBox(width: width, child: _familyCard(group))
                    ]);
                  }),
                const SizedBox(height: 18),
                Card(
                    key: const ValueKey('unclassified-capsule'),
                    margin: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                        side: BorderSide(
                            color: c.primary.withValues(alpha: .15))),
                    child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 22, vertical: 12),
                        leading: Icon(Icons.inbox_outlined,
                            color: c.primary, size: 28),
                        title: const Text('未归类词',
                            style: TextStyle(
                                fontSize: 19, fontWeight: FontWeight.w700)),
                        subtitle: Text('$_unclassified 个词尚未加入词族'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) =>
                                      const UnclassifiedWordsScreen()));
                          if (mounted) _load();
                        })),
              ]));
  }

  Widget _familyCard(FamilyGroup group) {
    final c = Theme.of(context).colorScheme;
    return Card(
        key: ValueKey('family-${group.family.id}'),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: c.primary.withValues(alpha: .12))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: () async {
              await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) => _FamilyMembersScreen(group: group)));
              if (mounted) _load();
            },
            child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(Icons.hub_outlined, color: c.primary, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Text(group.family.name,
                                style: const TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700))),
                        const Icon(Icons.chevron_right)
                      ]),
                      const SizedBox(height: 12),
                      Wrap(spacing: 8, runSpacing: 6, children: [
                        Chip(
                            avatar: Icon(Icons.star_rounded,
                                size: 17, color: c.primary),
                            label: WordLabel(
                                '主词 ${group.main?.headword ?? '暂无'}',
                                wordId: group.main?.id ?? '')),
                        Chip(label: Text('${group.members.length} 个成员'))
                      ]),
                      const SizedBox(height: 8),
                      Text('熟练度 ${group.mastery.percentage}',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: c.primary)),
                      const SizedBox(height: 6),
                      Text(group.mastery.description,
                          style: TextStyle(
                              fontSize: 12, color: c.onSurfaceVariant)),
                      const SizedBox(height: 12),
                      Wrap(spacing: 8, runSpacing: 6, children: [
                        for (final word in group.members.take(5))
                          WordLabel(word.headword,
                              wordId: word.id,
                              style: const TextStyle(height: 1.6))
                      ]),
                    ]))));
  }
}

class _FamilyMembersScreen extends StatefulWidget {
  const _FamilyMembersScreen({required this.group});
  final FamilyGroup group;
  @override
  State<_FamilyMembersScreen> createState() => _FamilyMembersScreenState();
}

class _FamilyMembersScreenState extends State<_FamilyMembersScreen> {
  Map<String, WordListInfo> _info = {};
  Map<String, WordMastery> _mastery = {};
  FamilyGroup? _current;
  bool _showMeanings = true;
  Future<void> _load() async {
    final all = await FamilyCatalogRepository(AppServices.db).load();
    final group =
        all.where((g) => g.family.id == widget.group.family.id).firstOrNull;
    final info = await loadWordListInfo(group?.members ?? []);
    final mastery = await loadWordMastery(AppServices.db);
    if (mounted)
      setState(() {
        _current = group;
        _info = info;
        _mastery = mastery;
      });
  }

  @override
  void initState() {
    super.initState();
    _current = widget.group;
    _load();
  }

  Future<void> _open(Word word) async {
    await Navigator.push(context,
        MaterialPageRoute<void>(builder: (_) => WordDetailScreen(word: word)));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final group = _current;
    return WorkspacePage(
        area: WorkspaceArea.families,
        title: Text(group?.family.name ?? '词族'),
        subtitle: '点击成员查看详情；词族用法库在词族成员间同步',
        onResume: _load,
        actions: [
          if (group?.main != null)
            TextButton.icon(
                onPressed: () => _open(group!.main!),
                icon: const Icon(Icons.notes_outlined),
                label: const Text('主词与词族用法库'))
        ],
        body: ColoredBox(color: Theme.of(context).colorScheme.surface, child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(spacing: 10, runSpacing: 8, children: [
                    if (group?.main != null)
                      Chip(
                          label: WordLabel('主词：${group!.main!.headword}',
                              wordId: group.main!.id)),
                    MeaningVisibilityButton(
                        visible: _showMeanings,
                        onChanged: (v) => setState(() => _showMeanings = v)),
                  ])),
              if (group == null || group.members.isEmpty)
                const WorkspaceEmpty(
                    icon: Icons.hub_outlined,
                    title: '词族暂无成员',
                    description: '在单词详情中选择“加入词族”即可添加成员。')
              else ...[
                const SizedBox(height: 12),
                WordTableHeading(showMeanings: _showMeanings),
                for (var i = 0; i < group.members.length; i++) ...[
                  WordTableRow(
                      word: group.members[i],
                      index: i,
                      info: _info[group.members[i].id] ?? const WordListInfo(),
                      showMeanings: _showMeanings,
                      onTap: () => _open(group.members[i])),
                  Padding(
                      padding: const EdgeInsets.fromLTRB(68, 4, 24, 10),
                      child: Text(
                          '${group.members[i].id == group.main?.id ? '★ 主词 · ' : ''}熟练度 ${(_mastery[group.members[i].id] ?? const WordMastery()).percentage}',
                          style: const TextStyle(fontSize: 12))),
                ],
              ],
            ])));
  }
}
