import '../core/performance_probe.dart';
import 'navigation_editor.dart';
import 'word_label.dart';
import 'recent_words_screen.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/services.dart';
import '../data/models.dart';
import '../data/repositories/word_repository.dart';
import '../learning/stats.dart';
import 'add_word_dialog.dart';
import 'learning_screen.dart';
import 'word_detail_screen.dart';
import 'vocabulary_screen.dart';
import 'dashboard_components.dart';
import 'workspace_frame.dart';
import 'workspace_components.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<_TodaySnapshot> _snapshot;
  static const _labels = {
    'today': '今日任务',
    'recent': '最近活动',
    'backup': '备份状态',
    'actions': '快捷操作',
  };
  List<String> _cards = ['today', 'actions', 'recent', 'backup'];
  Set<String> _hidden = {};

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_homeSearchKey);
    _snapshot = _load();
    _loadLayout();
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerSetup());
  }

  bool _searchOpen = false;

  KeyEventResult _homeSearchKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        !mounted ||
        _searchOpen ||
        ModalRoute.of(context)?.isCurrent != true)
      return KeyEventResult.ignored;
    if (!AppServices.interfacePrefs.matches('search', event))
      return KeyEventResult.ignored;
    _searchOpen = true;
    openWorkspaceSearch(context).whenComplete(() => _searchOpen = false);
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_homeSearchKey);
    super.dispose();
  }

  Future<void> _offerSetup() async {
    final rows = await AppServices.db.rawQuery(
      "SELECT 1 FROM word LIMIT 1",
    );
    if (!mounted || rows.isNotEmpty) return;
    final seen = await AppServices.db.query('user_settings',
        where: 'key = ?', whereArgs: ['home_setup_seen'], limit: 1);
    if (!mounted || seen.isNotEmpty) return;
    final configure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('设置每日学习计划'),
        content: const Text('可以先选每日新词数量、复习上限和默认词书。以后也可在设置中调整。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('跳过')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('设置学习目标')),
        ],
      ),
    );
    if (!mounted) return;
    await AppServices.db.rawInsert(
      'INSERT OR REPLACE INTO user_settings (key, value) VALUES (?, ?)',
      ['home_setup_seen', '1'],
    );
    if (configure == true && mounted) {
      await showDialog<void>(
          context: context, builder: (_) => const LearningSettingsDialog());
    }
  }

  Future<_TodaySnapshot> _load() async {
    final summary = await AppServices.learning.todaySummary();
    final events = await AppServices.db
        .query('review_event', orderBy: 'reviewed_at DESC', limit: 2000);
    final reviewEvents = events.map((e) => _reviewEventFrom(e)).toList();
    final recentWords = await AppServices.db.rawQuery(
      'SELECT w.* FROM word w WHERE w.deleted = 0 AND '
      '${WordRepository.personalWordPredicate} ORDER BY w.created_at DESC LIMIT 5',
    );
    final recentStudy = await AppServices.db.rawQuery(
      "SELECT w.* FROM word w JOIN (SELECT word_id, MAX(reviewed_at) AS last_review FROM review_event WHERE mode != 'quiz' GROUP BY word_id) r ON r.word_id = w.id WHERE w.deleted = 0 ORDER BY r.last_review DESC LIMIT 5",
    );
    PerformanceProbe.content('home');
    return _TodaySnapshot(
      newTotal: summary.newTotal,
      newDone: summary.newDone,
      reviewTotal: summary.reviewTotal,
      reviewDone: summary.reviewDone,
      streak: StudyStats.streak(reviewEvents, DateTime.now()),
      weeklyNew: StudyStats.weeklyNewWords(reviewEvents, DateTime.now()),
      recentWords: recentWords.map(Word.fromMap).toList(),
      recentStudy: recentStudy.map(Word.fromMap).toList(),
    );
  }

  Future<void> _loadLayout() async {
    final rows = await AppServices.db
        .query('user_settings', where: 'key = ?', whereArgs: ['home_layout']);
    final value = rows.firstOrNull?['value'];
    if (value is! String || !mounted) return;
    try {
      final saved = jsonDecode(value) as Map<String, dynamic>;
      final order = (saved['order'] as List)
          .whereType<String>()
          .where(_labels.containsKey);
      final hidden = (saved['hidden'] as List)
          .whereType<String>()
          .where(_labels.containsKey);
      setState(() {
        _cards = {...order, ..._labels.keys}.toList();
        _hidden = hidden.toSet();
      });
    } on FormatException {
      return;
    } on TypeError {
      return;
    }
  }

  Future<void> _editLayout() async {
    final cards = _cards.toList();
    final hidden = _hidden.toSet();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
          builder: (context, refresh) => AlertDialog(
                title: const Text('首页布局'),
                content: SizedBox(
                    width: 390,
                    height: 255,
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      itemCount: cards.length,
                      onReorder: (from, to) => refresh(() {
                        if (to > from) to--;
                        cards.insert(to, cards.removeAt(from));
                      }),
                      itemBuilder: (context, index) {
                        final key = cards[index];
                        return ListTile(
                          key: ValueKey(key),
                          leading: ReorderableDragStartListener(
                              index: index,
                              child: const Icon(Icons.drag_handle)),
                          title: Text(_labels[key]!),
                          trailing: Switch(
                              value: !hidden.contains(key),
                              onChanged: (value) => refresh(() {
                                    if (value) {
                                      hidden.remove(key);
                                    } else {
                                      hidden.add(key);
                                    }
                                  })),
                        );
                      },
                    )),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('保存')),
                ],
              )),
    );
    if (saved != true || !mounted) return;
    await AppServices.db.rawInsert(
        'INSERT OR REPLACE INTO user_settings (key, value) VALUES (?, ?)', [
      'home_layout',
      jsonEncode({'order': cards, 'hidden': hidden.toList()})
    ]);
    if (mounted)
      setState(() {
        _cards = cards;
        _hidden = hidden;
      });
  }

  @override
  Widget build(BuildContext context) => WorkspaceResume(
      onResume: () => setState(() {
            _snapshot = _load();
          }),
      child: CallbackShortcuts(
        bindings: {
          AppServices.interfacePrefs.chord('search')?.activator ??
                  const SingleActivator(LogicalKeyboardKey.f24):
              () => openWorkspaceSearch(context),
          const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
              _showAddDialog(context),
        },
        child: Focus(autofocus: true, child: _buildPage(context)),
      ));

  Widget _buildPage(BuildContext context) {
    return Scaffold(
      drawer: MediaQuery.sizeOf(context).width >= WorkspaceFrame.breakpoint
          ? null
          : WorkspaceDrawer(onResume: () {
              if (mounted) setState(() => _snapshot = _load());
            }),
      appBar: AppBar(title: const Text('工作台'), actions: [
        IconButton(
            onPressed: _editLayout,
            icon: const Icon(Icons.dashboard_customize_outlined),
            tooltip: '首页布局'),
      ]),
      body: FutureBuilder<_TodaySnapshot>(
        future: _snapshot,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('读取今日学习数据失败：${snap.error}'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final s = snap.data!;
          final total = s.newTotal + s.reviewTotal;
          final done = s.newDone + s.reviewDone;
          final percent = total == 0 ? '—' : '${(done / total * 100).round()}%';
          final cards = <String, Widget>{
            'today': DashboardGroup(
              title: '今日概览',
              child: DashboardTiles(tiles: [
                DashboardMetric(
                    label: '新词',
                    value: '${s.newDone}/${s.newTotal}',
                    icon: Icons.auto_awesome_outlined,
                    tint: const Color(0xFF2176E6)),
                DashboardMetric(
                    label: '复习',
                    value: '${s.reviewDone}/${s.reviewTotal}',
                    icon: Icons.refresh,
                    tint: const Color(0xFF17865E)),
                DashboardMetric(
                    label: '完成度',
                    value: percent,
                    icon: Icons.donut_large,
                    tint: const Color(0xFF7253CF)),
                DashboardMetric(
                    label: '连续学习',
                    value: '${s.streak} 天',
                    icon: Icons.local_fire_department_outlined,
                    tint: const Color(0xFFC85D36)),
              ]),
            ),
            'recent': DashboardGroup(
              title: '最近活动',
              action: TextButton(
                onPressed: () => Navigator.pushNamed(context, '/stats'),
                child: const Text('查看统计'),
              ),
              child: LayoutBuilder(builder: (context, constraints) {
                final lists = [
                  _activityList('最近添加', s.recentWords, Icons.add_circle_outline,
                      const Color(0xFF246CDD)),
                  _activityList('最近学习', s.recentStudy, Icons.schedule,
                      const Color(0xFF168362)),
                ];
                if (constraints.maxWidth < 550) {
                  return Column(children: [
                    lists.first,
                    const SizedBox(height: 12),
                    lists.last
                  ]);
                }
                return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: lists.first),
                      const SizedBox(width: 12),
                      Expanded(child: lists.last),
                    ]);
              }),
            ),
            'backup': FutureBuilder<String>(
              future: AppServices.dailyBackupStatus,
              builder: (context, snapshot) => Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: const Text('本地备份'),
                  subtitle: Text(snapshot.data ?? '正在检查自动备份…'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pushNamed(context, '/data'),
                ),
              ),
            ),
            'actions': DashboardGroup(
              title: '开始学习',
              action: TextButton.icon(
                  onPressed: () => _showAddDialog(context),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('添加单词')),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DashboardTiles(tiles: [
                      DashboardFeature(
                          title: '今日学习',
                          caption: '新词与到期复习',
                          icon: Icons.play_circle_outline_rounded,
                          colors: const [Color(0xFF209771), Color(0xFF117151)],
                          onPressed: () => _openSection('/learning')),
                      DashboardFeature(
                          title: '我的词库',
                          caption: '笔记、例句与关系',
                          icon: Icons.auto_stories_rounded,
                          colors: const [Color(0xFF5A71EE), Color(0xFF4246C8)],
                          onPressed: () => _openSection('/vocabulary')),
                      DashboardFeature(
                          title: '词书',
                          caption: '四六级与个人词书',
                          icon: Icons.collections_bookmark_rounded,
                          colors: const [Color(0xFFD9567C), Color(0xFFAE3762)],
                          onPressed: () => _openSection('/wordbooks')),
                      DashboardFeature(
                          title: '阅读提词',
                          caption: '从原文收集生词',
                          icon: Icons.article_rounded,
                          colors: const [Color(0xFF3D91DB), Color(0xFF2461AF)],
                          onPressed: () => _openSection('/reading')),
                    ]),
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 4, children: [
                      OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) => const QuizScreen())),
                          icon: const Icon(Icons.quiz_outlined, size: 17),
                          label: const Text('今日检测')),
                      OutlinedButton.icon(
                          onPressed: s.reviewDone >= s.reviewTotal
                              ? null
                              : () async {
                                  await Navigator.push(
                                      context,
                                      MaterialPageRoute<void>(
                                          builder: (_) =>
                                              const StudySessionScreen(
                                                  kind: 'review')));
                                  if (mounted)
                                    setState(() {
                                      _snapshot = _load();
                                    });
                                },
                          icon: const Icon(Icons.refresh, size: 17),
                          label: const Text('复习到期词')),
                      OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) => const VocabularyScreen(
                                      categoryView: true,
                                      categoryType: 'scene'))),
                          icon: const Icon(Icons.place_outlined, size: 17),
                          label: const Text('场景')),
                      OutlinedButton.icon(
                          onPressed: () => _openSection('/recycle'),
                          icon: const Icon(Icons.delete_outline, size: 17),
                          label: const Text('回收站')),
                    ]),
                  ]),
            ),
          };
          return ListView(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
            children: [
              Padding(
                  padding: const EdgeInsets.only(bottom: 19),
                  child: Text(
                    '本周新学 ${s.weeklyNew} 个词',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                  )),
              for (final key in _cards)
                if (!_hidden.contains(key))
                  Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: cards[key]!),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openSection(String path) async {
    await Navigator.pushNamed(context, path);
    if (mounted)
      setState(() {
        _snapshot = _load();
      });
  }

  Future<void> _openRecent(Word entry) async {
    final word = await AppServices.words.findById(entry.id);
    if (!mounted) return;
    if (word == null || word.deleted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('该词条已删除')));
    } else {
      await Navigator.push(
          context,
          MaterialPageRoute<void>(
              builder: (_) => WordDetailScreen(word: word)));
    }
    if (mounted)
      setState(() {
        _snapshot = _load();
      });
  }

  Widget _activityList(
          String title, List<Word> words, IconData icon, Color tint) =>
      Card(
        margin: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 5),
              child: Row(children: [
                Expanded(
                    child: Text(title,
                        style: const TextStyle(fontWeight: FontWeight.w800))),
                TextButton(
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                            builder: (_) =>
                                RecentWordsScreen(studied: title == '最近学习'))),
                    child: const Text('查看全部'))
              ])),
          if (words.isEmpty) const ListTile(dense: true, title: Text('暂无记录')),
          for (final word in words.take(3))
            ListTile(
              key: ValueKey('recent-$title-${word.id}'),
              dense: true,
              onTap: () => _openRecent(word),
              trailing: const Icon(Icons.chevron_right, size: 18),
              leading: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                    color: tint.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(8)),
                child: Icon(icon, size: 16, color: tint),
              ),
              title: WordLabel(word.headword,
                  wordId: word.id,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
        ]),
      );

  Future<void> _showAddDialog(BuildContext context) async {
    await showDialog<Word>(
      context: context,
      builder: (_) => const AddWordDialog(),
    );
    if (mounted)
      setState(() {
        _snapshot = _load();
      });
  }
}

class _TodaySnapshot {
  final List<Word> recentWords;
  final List<Word> recentStudy;
  final int newTotal;
  final int newDone;
  final int reviewTotal;
  final int reviewDone;
  final int streak;
  final int weeklyNew;

  const _TodaySnapshot({
    required this.newTotal,
    required this.newDone,
    required this.reviewTotal,
    required this.reviewDone,
    required this.streak,
    required this.weeklyNew,
    required this.recentWords,
    required this.recentStudy,
  });
}

ReviewEvent _reviewEventFrom(Map<String, Object?> m) => ReviewEvent(
      id: m['id'] as String,
      wordId: m['word_id'] as String,
      reviewedAt: m['reviewed_at'] as int,
      mode: m['mode'] as String,
      rating: m['rating'] as String,
      isFirstLearning: (m['is_first_learning'] as int? ?? 0) == 1,
      prevState: m['prev_state'] as String?,
      nextState: m['next_state'] as String?,
      nextDueAt: m['next_due_at'] as int?,
    );
