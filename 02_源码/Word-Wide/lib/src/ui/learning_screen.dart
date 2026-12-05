import 'study_reading_context.dart';
import '../core/performance_probe.dart';
import 'part_of_speech.dart';
import 'word_label.dart';
import 'review_plan_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/windows_speech.dart';

import 'workspace_page.dart';
import 'study_components.dart';
import 'quiz_setup_screen.dart';
import 'quiz_components.dart';
import '../learning/stats_service.dart';

import '../core/services.dart';
import 'word_detail_screen.dart';
import 'quiz_history_screen.dart';
import '../data/models.dart';
import '../learning/learning_service.dart';
import '../learning/quiz.dart';
import '../learning/srs.dart';

/// 学习首页：今日任务概览 + 生成任务 + 手动挑词 + 进入背诵/测试。
class LearningScreen extends StatefulWidget {
  const LearningScreen({super.key});

  @override
  State<LearningScreen> createState() => _LearningScreenState();
}

class _LearningScreenState extends State<LearningScreen> {
  bool _loading = true;
  TodaySummary _summary = const TodaySummary();
  int _pendingCount = 0;
  List<TodayStudyItem> _pending = const [];
  String? _hint;
  List<DailyStat> _week = [];
  int _streak = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // 打开页面时自动生成（幂等，保留原有每日自动生成机制）。
    await AppServices.learning.generateTodayTasks();
    await _refresh();
  }

  Future<void> _refresh() async {
    final summary = await AppServices.learning.todaySummary();
    final stats = StatsService(AppServices.db);
    final week = await stats.dailyStats(7);
    final streak = await stats.streak();
    final pending = await AppServices.learning.pendingToday();
    final total = summary.total;
    final done = summary.done;
    String? hint;
    if (pending.isEmpty) {
      if (total == 0) {
        final scope = await AppServices.learning.newWordScope();
        if (scope.total == 0) {
          hint = '${scope.label}没有单词。请添加单词，或在学习设置中更换范围。';
        } else if (scope.available == 0) {
          hint = '${scope.label}没有未学新词。已学单词到期后会进入复习。';
        } else {
          hint = '点击「生成今日任务」开始今天的学习。';
        }
      } else {
        hint = '今日任务已完成 ✓（$done/$total）。学过的单词会在到期时进入复习。';
      }
    }
    if (!mounted) return;
    setState(() {
      _summary = summary;
      _week = week;
      _streak = streak;
      _pendingCount = pending.length;
      _pending = pending;
      _hint = hint;
      _loading = false;
    });
    PerformanceProbe.content('learning');
  }

  Future<void> _removePending(TodayStudyItem item) async {
    final id = item.task?.id;
    if (id == null) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('从今天移除「${item.word.headword}」？'),
        content: const Text('词条和已有学习记录会保留。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('移除')),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    await AppServices.learning.removePendingToday(id);
    if (mounted) await _refresh();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _generate() async {
    final (newAdded, reviewAdded) =
        await AppServices.learning.generateTodayTasks();
    await _refresh();
    if (newAdded == 0 && reviewAdded == 0) {
      final scope = await AppServices.learning.newWordScope();
      if (scope.total == 0) {
        _toast('${scope.label}没有单词，请先添加单词或更换范围');
      } else if (scope.available == 0) {
        _toast('${scope.label}没有未学新词');
      } else {
        _toast('今日任务已生成，无需重复创建');
      }
    } else {
      _toast('已生成 $newAdded 个新词、$reviewAdded 个复习');
    }
  }

  Future<void> _pickWords() async {
    final picked = await showDialog<List<Word>>(
      context: context,
      builder: (_) => const _WordMultiPickerDialog(),
    );
    if (picked == null) return;
    if (picked.isEmpty) {
      _toast('没有可加入的新单词（它们可能都已在今日任务中）');
      return;
    }
    var added = 0;
    for (final w in picked) {
      if (await AppServices.learning.addManualTask(w.id)) added++;
    }
    await _refresh();
    _toast('已加入 $added 个单词到今日任务');
  }

  Future<void> _repeatStudy() async {
    final items = await AppServices.learning.repeatStudyItems();
    if (items.isEmpty) {
      _toast('今天还没有学习过的单词');
      return;
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            StudySessionScreen(words: [for (final i in items) i.word]),
      ),
    );
    _refresh();
  }

  Future<void> _startStudy({String? kind}) async {
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => StudySessionScreen(kind: kind)));
    if (mounted) await _refresh();
  }

  Future<void> _showReviewPlan() => openReviewPlan(context);

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    final ratio = s.total == 0 ? 0.0 : (s.done / s.total).clamp(0.0, 1.0);
    final percent = (ratio * 100).round();
    final colors = Theme.of(context).colorScheme;
    final reviewCount = _pending.where((i) => i.task?.kind == 'review').length;
    return WorkspacePage(
      onResume: _refresh,
      area: WorkspaceArea.study,
      title: const Text('今日学习'),
      actions: [
        TextButton.icon(
            onPressed: _showReviewPlan,
            icon: const Icon(Icons.event_note_outlined, size: 18),
            label: const Text('未来复习计划')),
        TextButton.icon(
            onPressed: _loading ? null : _generate,
            icon: const Icon(Icons.add_task, size: 18),
            label: const Text('生成 / 补充今日任务')),
        TextButton.icon(
            onPressed: _openSettings,
            icon: const Icon(Icons.tune, size: 18),
            label: const Text('学习设置')),
      ],
      subtitle: '专注完成今天的单词学习任务，稳步提升词汇量',
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final cardWidth = wide
                  ? (constraints.maxWidth - 68) / 3
                  : constraints.maxWidth - 32;
              final task = StudyPanel(
                  title: '今日任务',
                  icon: Icons.assignment_outlined,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('今日任务 ${s.total} 个，已完成 ${s.done} 个'),
                        const SizedBox(height: 12),
                        ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: LinearProgressIndicator(
                                value: ratio, minHeight: 14)),
                        const SizedBox(height: 20),
                        Wrap(spacing: 12, runSpacing: 10, children: [
                          FilledButton.icon(
                            style: FilledButton.styleFrom(minimumSize: const Size(180, 48),
                              textStyle: const TextStyle(fontFamily: 'Microsoft YaHei', fontSize: 16,
                                fontWeight: FontWeight.w400, letterSpacing: .5), shape: const StadiumBorder()),
                            onPressed: _pendingCount == 0 ? _generate : () => _startStudy(),
                            icon: const Icon(Icons.play_arrow),
                            label: Text(_pendingCount == 0 ? '生成今日任务' : '开始学习（$_pendingCount 个）',
                              style: const TextStyle(fontFamily: 'Microsoft YaHei', fontSize: 16, fontWeight: FontWeight.w700))),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(130, 48),
                              textStyle: const TextStyle(fontSize: 16, letterSpacing: .5)),
                            onPressed: _repeatStudy, icon: const Icon(Icons.replay),
                            label: const Text('重新学习', style: TextStyle(fontFamily: 'Microsoft YaHei', fontSize: 16))),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(180, 48),
                              textStyle: const TextStyle(fontSize: 16, letterSpacing: .5)),
                            onPressed: _pickWords, icon: const Icon(Icons.layers_outlined),
                            label: const Text('从词库挑选单词', style: TextStyle(fontFamily: 'Microsoft YaHei', fontSize: 16))),
                        ]),
                        const SizedBox(height: 7),
                        Text(
                            '新词 ${s.newTotal} · 复习 ${s.reviewTotal} · 手动 ${s.manualTotal}',
                            style: TextStyle(
                                color: colors.onSurfaceVariant, fontSize: 12)),
                      ]));
              final overview = StudyPanel(
                  title: '学习概览',
                  icon: Icons.bar_chart_rounded,
                  actions: [
                    TextButton.icon(
                        onPressed: () => Navigator.pushNamed(context, '/stats'),
                        icon: const Icon(Icons.bar_chart_outlined, size: 18),
                        label: const Text('学习统计')),
                    TextButton(
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) => const QuizHistoryScreen())),
                        child: const Text('检测历史 ›')),
                    TextButton(
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) => const WrongWordsScreen())),
                        child: const Text('错词本 ›')),
                    IconButton(
                        onPressed: _openSettings,
                        tooltip: '学习设置',
                        icon: const Icon(Icons.tune)),
                  ],
                  child: Wrap(
                      spacing: 24,
                      runSpacing: 18,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('最近七天学习 · 连续 $_streak 天',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 20),
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                for (final day in _week)
                                  Padding(
                                      padding: const EdgeInsets.only(right: 9),
                                      child: Column(children: [
                                        Text([
                                          '一',
                                          '二',
                                          '三',
                                          '四',
                                          '五',
                                          '六',
                                          '日'
                                        ][day.day.weekday - 1]),
                                        const SizedBox(height: 10),
                                        Icon(
                                            day.totalActivity > 0
                                                ? Icons.check_circle
                                                : Icons.circle_outlined,
                                            size: 24,
                                            color: day.totalActivity > 0
                                                ? colors.primary
                                                : colors.outlineVariant),
                                      ])),
                              ]),
                            ]),
                        SizedBox(
                            width: 98,
                            height: 98,
                            child:
                                Stack(alignment: Alignment.center, children: [
                              SizedBox.expand(
                                  child: CircularProgressIndicator(
                                      value: ratio,
                                      strokeWidth: 10,
                                      backgroundColor: colors.primary
                                          .withValues(alpha: .10))),
                              Column(mainAxisSize: MainAxisSize.min, children: [
                                Text('$percent%',
                                    style: const TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800)),
                                const Text('今日进度',
                                    style: TextStyle(fontSize: 12)),
                              ]),
                            ])),
                        Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('✓  ${s.done} 个已完成',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 14),
                              Text('◎  $_pendingCount 个待学习'),
                            ]),
                      ]));
              return ListView(padding: const EdgeInsets.all(16), children: [
                if (wide)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: task),
                    const SizedBox(width: 18),
                    Expanded(child: overview)
                  ])
                else ...[task, const SizedBox(height: 18), overview],
                const SizedBox(height: 22),
                Wrap(spacing: 18, runSpacing: 18, children: [
                  SizedBox(
                      width: cardWidth,
                      child: StudyActionCard(
                          title: '开始学习',
                          description: '学习今天的新单词，掌握释义、例句与用法',
                          label: '立即开始',
                          icon: Icons.auto_stories_rounded,
                          color: const Color(0xFF287CF2),
                          onTap:
                              _pendingCount == 0 ? null : () => _startStudy())),
                  SizedBox(
                      width: cardWidth,
                      child: StudyActionCard(
                          title: '复习巩固',
                          description: '回顾已学单词，强化记忆，提升掌握程度',
                          label: reviewCount == 0 ? '暂无到期词' : '开始复习',
                          icon: Icons.sync_rounded,
                          color: const Color(0xFF139D75),
                          onTap: reviewCount == 0
                              ? null
                              : () => _startStudy(kind: 'review'))),
                  SizedBox(
                      width: cardWidth,
                      child: StudyActionCard(
                          title: '四选一检测',
                          description: '通过四选一题目检测单词掌握情况，查漏补缺',
                          label: '开始检测',
                          icon: Icons.fact_check_outlined,
                          color: const Color(0xFF7958DC),
                          onTap: () async {
                            await Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                    builder: (_) => const QuizSetupScreen()));
                            if (mounted) await _refresh();
                          })),
                ]),
                const SizedBox(height: 22),
                StudyPanel(
                    title: '待学清单（${_pending.length}）',
                    icon: Icons.list_alt,
                    child: _pending.isEmpty
                        ? Text(_hint ?? '暂无待学单词')
                        : LayoutBuilder(builder: (context, box) {
                            final columns = box.maxWidth >= 1050
                                ? 5
                                : box.maxWidth >= 650
                                    ? 3
                                    : box.maxWidth >= 360
                                        ? 2
                                        : 1;
                            return Wrap(spacing: 10, runSpacing: 10, children: [
                              for (final item in _pending)
                                SizedBox(
                                  width: (box.maxWidth - (columns - 1) * 10) /
                                      columns,
                                  child: Material(
                                      color: colors.primary
                                          .withValues(alpha: .055),
                                      borderRadius: BorderRadius.circular(12),
                                      child: ListTile(
                                          dense: true,
                                          contentPadding:
                                              const EdgeInsets.only(left: 12),
                                          title: WordLabel(item.word.headword,
                                              wordId: item.word.id,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w700)),
                                          onTap: () async {
                                            await Navigator.push(
                                                context,
                                                MaterialPageRoute<void>(
                                                    builder: (_) =>
                                                        WordDetailScreen(
                                                            word: item.word)));
                                            if (mounted) await _refresh();
                                          },
                                          trailing: IconButton(
                                              onPressed: () =>
                                                  _removePending(item),
                                              tooltip: '从今日任务移除',
                                              icon: const Icon(
                                                  Icons.remove_circle_outline,
                                                  size: 18)))),
                                ),
                            ]);
                          })),
                const SizedBox(height: 16),
              ]);
            }),
    );
  }

  Future<void> _openSettings() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const LearningSettingsDialog(),
    );
    _refresh();
  }
}

/// 从词库多选单词，手动加入今日任务。
class _WordMultiPickerDialog extends StatefulWidget {
  const _WordMultiPickerDialog();

  @override
  State<_WordMultiPickerDialog> createState() => _WordMultiPickerDialogState();
}

class _WordMultiPickerDialogState extends State<_WordMultiPickerDialog> {
  final TextEditingController _ctrl = TextEditingController();
  List<Word> _results = const [];
  final Set<String> _selected = {};
  Set<String> _inTasks = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final inTasks = await AppServices.learning.todayTaskWordIds();
    final words = await AppServices.words.list(limit: 200, personalOnly: true);
    if (!mounted) return;
    setState(() {
      _inTasks = inTasks;
      _results = words;
    });
  }

  Future<void> _search(String q) async {
    final results = q.trim().isEmpty
        ? await AppServices.words.list(limit: 200, personalOnly: true)
        : await AppServices.words.search(q, personalOnly: true);
    if (!mounted) return;
    setState(() => _results = results);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('挑选单词加入今日任务'),
      content: SizedBox(
        width: 400,
        height: 450,
        child: Column(
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              onChanged: _search,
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
                        final inTask = _inTasks.contains(w.id);
                        return CheckboxListTile(
                          value: inTask || _selected.contains(w.id),
                          title: WordLabel(w.headword, wordId: w.id),
                          subtitle: inTask ? const Text('已在今日任务中') : null,
                          onChanged: inTask
                              ? null // 已加入，不可重复选择
                              : (v) => setState(() {
                                    if (v == true) {
                                      _selected.add(w.id);
                                    } else {
                                      _selected.remove(w.id);
                                    }
                                  }),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            final picked = _results
                .where(
                    (w) => _selected.contains(w.id) && !_inTasks.contains(w.id))
                .toList();
            Navigator.pop(context, picked);
          },
          child: const Text('加入'),
        ),
      ],
    );
  }
}

/// 学习设置：每日新词数量与词书来源。
class LearningSettingsDialog extends StatefulWidget {
  const LearningSettingsDialog({super.key});

  @override
  State<LearningSettingsDialog> createState() => _LearningSettingsDialogState();
}

class _LearningSettingsDialogState extends State<LearningSettingsDialog> {
  final TextEditingController _countCtrl = TextEditingController();
  final TextEditingController _reviewCtrl = TextEditingController();
  bool _newestFirst = false;
  String _displayMode = 'reveal';
  bool _autoPlay = false, _british = false, _slow = false;
  int _resetMinute = 0;
  List<Wordbook> _books = const [];
  String? _bookId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await AppServices.db.query('user_settings');
    final prefs = {for (final row in settings) row['key']: row['value']};
    final count = await AppServices.learning.dailyNewCount();
    final review = await AppServices.learning.dailyReviewLimit();
    final newest = await AppServices.learning.newestFirst();
    final books = await AppServices.wordbooks.wordbooks();
    final bookId = await AppServices.learning.dailyWordbookId();
    if (!mounted) return;
    setState(() {
      _displayMode =
          ['reveal', 'both', 'english'].contains(prefs['study_display'])
              ? prefs['study_display'] as String
              : 'reveal';
      _autoPlay = prefs['study_autoplay'] == '1';
      _british = prefs['study_british'] == '1';
      _slow = prefs['study_slow'] == '1';
      _resetMinute =
          (int.tryParse(prefs['daily_reset_minute']?.toString() ?? '') ?? 0)
              .clamp(0, 1439);
      _countCtrl.text = '$count';
      _reviewCtrl.text = '$review';
      _newestFirst = newest;
      _books = books;
      _bookId = bookId;
    });
  }

  @override
  void dispose() {
    _countCtrl.dispose();
    _reviewCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickBook(String? id) async {
    setState(() => _bookId = id);
  }

  Future<void> _save() async {
    final n = int.tryParse(_countCtrl.text.trim()) ?? 10;
    await AppServices.learning.setDailyNewCount(n.clamp(1, 200));
    await AppServices.learning
        .setDailyReviewLimit(int.tryParse(_reviewCtrl.text.trim()) ?? 100);
    await AppServices.learning.setNewestFirst(_newestFirst);
    await AppServices.learning.setDailyWordbookId(_bookId);
    await AppServices.learning.setDailyUnitId(null);
    for (final entry in {
      'study_display': _displayMode,
      'study_autoplay': _autoPlay ? '1' : '0',
      'study_british': _british ? '1' : '0',
      'study_slow': _slow ? '1' : '0',
      'daily_reset_minute': '$_resetMinute',
    }.entries) {
      await AppServices.db.rawInsert(
          'INSERT OR REPLACE INTO user_settings (key, value) VALUES (?, ?)',
          [entry.key, entry.value]);
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('学习设置'),
      content: SingleChildScrollView(
          child: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _countCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '每日新词数量'),
            ),
            TextField(
                controller: _reviewCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '每日复习上限')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('优先学习最近添加的词'),
              value: _newestFirst,
              onChanged: (value) => setState(() => _newestFirst = value),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
                key: ValueKey(_displayMode),
                initialValue: _displayMode,
                decoration: const InputDecoration(labelText: '学习展示方式'),
                items: const [
                  DropdownMenuItem(value: 'reveal', child: Text('先英文后答案')),
                  DropdownMenuItem(value: 'both', child: Text('英文与释义同时显示')),
                  DropdownMenuItem(
                      value: 'english', child: Text('只显示英文（自行评分）')),
                ],
                onChanged: (v) => setState(() => _displayMode = v!)),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('自动播放系统发音'),
                subtitle: const Text('仅使用本机语音；缺少语音时会明确提示'),
                value: _autoPlay,
                onChanged: (v) => setState(() => _autoPlay = v)),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('默认英式发音（关闭为美式）'),
                value: _british,
                onChanged: (v) => setState(() => _british = v)),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('慢速发音'),
                value: _slow,
                onChanged: (v) => setState(() => _slow = v)),
            ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('每日任务重置时间'),
                subtitle: Text(
                    '当前 ${(_resetMinute ~/ 60).toString().padLeft(2, '0')}:${(_resetMinute % 60).toString().padLeft(2, '0')} · 学习日志仍按自然日统计'),
                onTap: () async {
                  final selected = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                          hour: _resetMinute ~/ 60, minute: _resetMinute % 60));
                  if (selected != null && mounted)
                    setState(() =>
                        _resetMinute = selected.hour * 60 + selected.minute);
                }),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: ValueKey(_bookId),
              initialValue: _bookId,
              decoration: const InputDecoration(labelText: '词书来源'),
              items: [
                const DropdownMenuItem<String?>(
                    value: null, child: Text('我的词库')),
                for (final b in _books)
                  DropdownMenuItem<String?>(value: b.id, child: Text(b.name)),
              ],
              onChanged: _pickBook,
            ),
            const SizedBox(height: 12),
          ],
        ),
      )),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}

/// 滚动背诵：逐词展示，显示释义/例句，评分驱动 SRS。
class StudySessionScreen extends StatefulWidget {
  /// 若提供，则按此列表重复学习（不绑定任务）；否则学习今日待学任务。
  final List<Word>? words;
  final String? kind;
  const StudySessionScreen({super.key, this.words, this.kind});

  @override
  State<StudySessionScreen> createState() => _StudySessionScreenState();
}

class _StudySessionScreenState extends State<StudySessionScreen> {
  List<TodayStudyItem> _items = const [];
  int _index = 0;
  bool _loading = true;
  bool _revealed = false;
  bool _rating = false;
  SrsState _currentSrs = SrsState();
  bool _currentIsNew = true, _preparing = true;
  final _speech = WindowsSpeechController();
  List<Sense> _senses = const [];
  List<Example> _examples = const [];
  List<Pronunciation> _pronunciations = const [];
  String _displayMode = 'reveal';
  bool _autoPlay = false, _british = false, _slow = false, _speaking = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await AppServices.db.query('user_settings');
    final prefs = {for (final row in rows) row['key']: row['value']};
    _displayMode = prefs['study_display']?.toString() ?? 'reveal';
    _autoPlay = prefs['study_autoplay'] == '1';
    _british = prefs['study_british'] == '1';
    _slow = prefs['study_slow'] == '1';
    final items = widget.words != null
        ? [for (final w in widget.words!) TodayStudyItem(null, w)]
        : await AppServices.learning.pendingToday(kind: widget.kind);
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
    await _prepareCurrent();
  }

  Future<void> _prepareCurrent() async {
    if (!mounted || _index >= _items.length) return;
    setState(() => _preparing = true);
    final index = _index;
    final card = await AppServices.study.cardOf(_items[index].word.id);
    if (!mounted || index != _index) return;
    _currentSrs = SrsState.decode(card.srsData);
    _currentIsNew = card.state == 'new';
    final pronunciations =
        await AppServices.words.pronunciationsOf(_items[index].word.id);
    if (!mounted || index != _index) return;
    setState(() { _pronunciations = pronunciations; _preparing = false; });
    if (_displayMode != 'reveal') await _reveal();
    if (_autoPlay && mounted && index == _index) await _speak(_british);
  }

  Future<void> _speak(bool british) async {
    if (_speaking || _index >= _items.length) return;
    setState(() => _speaking = true);
    try {
      final played = await _speech.speak(_items[_index].word.headword,
          british: british, slow: _slow);
      if (!played && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('本机缺少${british ? '英式' : '美式'}系统语音，仍可继续学习。')));
      }
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('发音失败：$error')));
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
  }

  Future<void> _reveal() async {
    final index = _index;
    final item = _items[index];
    final senses = await AppServices.words.sensesOf(item.word.id);
    final examples = await AppServices.words.examplesOf(item.word.id);
    if (!mounted || index != _index) return;
    setState(() {
      _senses = senses;
      _examples = examples;
      _revealed = true;
    });
  }

  Future<void> _rate(String rating) async {
    if (_rating || _preparing) return;
    final item = _items[_index];
    _speech.stop();
    setState(() => _rating = true);
    try {
      await AppServices.learning
          .studyWord(item.word.id, rating, taskId: item.task?.id);
    } catch (error) {
      if (!mounted) return;
      setState(() => _rating = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('无法保存评分：$error')));
      return;
    }
    if (!mounted) return;
    setState(() {
      _index++;
      _rating = false;
      _revealed = false;
      _preparing = true;
      _senses = const [];
      _examples = const [];
      _pronunciations = const [];
    });
    await _prepareCurrent();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_items.isEmpty || _index >= _items.length) {
      return WorkspacePage(
        area: WorkspaceArea.study,
        subtitle: '本轮学习已完成',
        title: const Text('完成'),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.check_circle, size: 64, color: Colors.green),
              const SizedBox(height: 16),
              Text('已完成 ${_items.length} 个单词'),
              const SizedBox(height: 16),
              FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('返回')),
            ],
          ),
        ),
      );
    }
    final item = _items[_index];
    return WorkspacePage(
      area: WorkspaceArea.study,
      subtitle: '回想单词释义，再评价记忆程度',
      title: Text('学习 ${_index + 1}/${_items.length}'),
      actions: [
        if (_revealed)
          TextButton(
            onPressed: () async {
              await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => WordDetailScreen(word: _items[_index].word),
                  ));
              if (mounted) await _reveal();
            },
            child: const Text('笔记与用法'),
          ),
      ],
      body: WorkspaceExercise(children: [
        WordLabel(
          item.word.headword,
          wordId: item.word.id,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.displaySmall,
        ),
        const SizedBox(height: 12),
        Text(
            _pronunciations
                .where((p) => (p.ipa ?? '').isNotEmpty)
                .map((p) => '${p.accent.toUpperCase()} /${p.ipa}/')
                .join('  '),
            textAlign: TextAlign.center),
        if (_pronunciations.every((p) => (p.ipa ?? '').isEmpty))
          const Text('暂无音标 · 发音使用系统语音',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
        Wrap(alignment: WrapAlignment.center, spacing: 12, children: [
          TextButton.icon(
              onPressed: _speaking ? null : () => _speak(true),
              icon: const Icon(Icons.volume_up_outlined),
              label: const Text('英式')),
          TextButton.icon(
              onPressed: _speaking ? null : () => _speak(false),
              icon: const Icon(Icons.volume_up_outlined),
              label: const Text('美式')),
        ]),
        if (item.word.kind == 'phrase')
          Text('（短语）',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 24),
        if (_revealed && _displayMode != "english") ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final s in _senses)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: DefinitionText(
                          [
                            s.pos.isEmpty ? '' : formatPartOfSpeech(s.pos),
                            s.gloss,
                            s.glossEn ?? ''
                          ].where((part) => part.isNotEmpty).join(' '),
                          style: const TextStyle(fontSize: 18)),
                    ),
                  if (_examples.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const Divider(),
                    for (final e in _examples) Text('例：${e.en}'),
                  ],
                  if (_senses.isEmpty && _examples.isEmpty)
                    const Text('（暂无释义）'),
                ],
              ),
            ),
          ),
        ],
        if (_revealed) StudyReadingContext(key: ValueKey(item.word.id), wordId: item.word.id),
        if (!_revealed)
          Align(
              alignment: Alignment.center,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    minimumSize: const Size(190, 50),
                    shape: StadiumBorder()),
                onPressed: _preparing ? null : _reveal,
                icon: const Icon(Icons.visibility),
                label: const Text('显示答案',
                    style: TextStyle(fontFamily: 'Microsoft YaHei')),
              ))
        else
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in SrsScheduler.ratings) SrsRatingButton(rating: r,
                state: _currentSrs, isNew: _currentIsNew,
                scheduler: AppServices.learning.scheduler,
                onPressed: _rating || _preparing ? null : () => _rate(r)),
            ],
          ),
      ]),
    );
  }

  @override
  void dispose() { _speech.dispose(); super.dispose(); }


}

class WrongWordsScreen extends StatefulWidget {
  const WrongWordsScreen({super.key});

  @override
  State<WrongWordsScreen> createState() => _WrongWordsScreenState();
}

class _WrongWordsScreenState extends State<WrongWordsScreen> {
  bool _byFrequency = false;
  late var _records = AppServices.learning.wrongWords();

  @override
  Widget build(BuildContext context) => WorkspacePage(
        area: WorkspaceArea.study,
        subtitle: '回顾检测中答错的单词',
        title: const Text('错词本'),
        actions: [
          SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('最近答错')),
                ButtonSegment(value: true, label: Text('错误次数')),
              ],
              selected: {
                _byFrequency
              },
              onSelectionChanged: (value) {
                setState(() {
                  _byFrequency = value.first;
                  _records = AppServices.learning
                      .wrongWords(byFrequency: _byFrequency);
                });
              }),
        ],
        body: FutureBuilder(
          future: _records,
          builder: (context, snapshot) {
            if (snapshot.hasError)
              return Center(child: Text('读取错词失败：${snapshot.error}'));
            final records = snapshot.data;
            if (records == null)
              return const Center(child: CircularProgressIndicator());
            if (records.isEmpty) return const Center(child: Text('还没有答错的单词'));
            return Column(children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton(
                  onPressed: () async {
                    await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => QuizScreen(
                              words: records.map((item) => item.word).toList()),
                        ));
                    if (mounted)
                      setState(() {
                        _records = AppServices.learning
                            .wrongWords(byFrequency: _byFrequency);
                      });
                  },
                  child: const Text('练习错词'),
                ),
              ),
              Expanded(
                  child: ListView.builder(
                itemCount: records.length,
                itemBuilder: (context, index) {
                  final item = records[index];
                  return ListTile(
                    title: WordLabel(item.word.headword, wordId: item.word.id),
                    subtitle: Text('答错 ${item.wrong} 次 · 答对 ${item.correct} 次'),
                  );
                },
              )),
            ]);
          },
        ),
      );
}

/// 四选一检测：看单词选释义，记录对错。
class QuizScreen extends StatefulWidget {
  final int? questionLimit;
  const QuizScreen({super.key, this.words, this.questionLimit});

  final List<Word>? words;

  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  List<QuizQuestion> _questions = const [];
  final _mistakes = <QuizQuestion, String>{};
  int _index = 0;
  int _correct = 0;
  bool _loading = true;
  String? _selectedId;
  String? _sessionId;
  bool _savingAnswer = false, _submitted = false, _speaking = false;
  int _skipped = 0;
  List<Pronunciation> _pronunciations = const [];

  void _pick(int index) {
    if (_savingAnswer || _submitted || _index >= _questions.length) return;
    _answer(_questions[_index].options[index].id);
  }

  Future<void> _loadPronunciations() async {
    if (!mounted || _index >= _questions.length) return;
    final wordId = _questions[_index].wordId;
    final items = await AppServices.words.pronunciationsOf(wordId);
    if (mounted &&
        _index < _questions.length &&
        _questions[_index].wordId == wordId) {
      setState(() => _pronunciations = items);
    }
  }

  Future<void> _speak(bool british) async {
    if (_speaking) return;
    final word = _questions[_index].headword;
    setState(() => _speaking = true);
    try {
      final played = await speakEnglish(word, british: british);
      if (!played && mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('本机缺少${british ? '英式' : '美式'}系统语音')));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('发音失败：$error')));
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
  }

  Future<void> _skip() async {
    if (_savingAnswer || _submitted) return;
    if (_index + 1 == _questions.length && _sessionId != null) {
      setState(() => _savingAnswer = true);
      try {
        await AppServices.study.finishQuizSession(
            _sessionId!, _correct + _mistakes.length, _correct);
      } catch (error) {
        if (mounted) {
          setState(() => _savingAnswer = false);
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('保存检测进度失败：$error')));
        }
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _skipped++;
      _index++;
      _selectedId = null;
      _pronunciations = const [];
      _savingAnswer = false;
    });
    await _loadPronunciations();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final words = widget.words ?? await AppServices.learning.todayWords();
    final generated = await AppServices.learning.buildQuiz(words);
    generated.shuffle();
    final questions =
        generated.take(widget.questionLimit ?? generated.length).toList();
    if (!mounted) return;
    setState(() {
      _questions = questions;
      _loading = false;
    });
    await _loadPronunciations();
    PerformanceProbe.content('quiz');
  }

  Future<void> _answer(String optionId) async {
    if (_submitted || _savingAnswer) return;
    final q = _questions[_index];
    final correct = q.correct.id == optionId;
    setState(() {
      _selectedId = optionId;
      _savingAnswer = true;
    });
    try {
      final session = _sessionId ??= await AppServices.study.createQuizSession(
        widget.words == null ? 'today' : 'selection',
      );
      await AppServices.learning.recordQuizChoice(
        session,
        q,
        optionId,
        finished: _index + 1 == _questions.length,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _savingAnswer = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('保存答案失败：$error')));
      return;
    }
    if (correct) {
      _correct++;
    } else {
      _mistakes[q] =
          q.options.firstWhere((option) => option.id == optionId).text;
    }
    if (mounted)
      setState(() {
        _savingAnswer = false;
        _submitted = true;
      });
  }

  Future<void> _nextQuestion() async {
    if (_savingAnswer || !_submitted) return;
    setState(() {
      _index++;
      _selectedId = null;
      _submitted = false;
      _pronunciations = const [];
    });
    await _loadPronunciations();
  }

  Future<void> _retry({bool mistakesOnly = false}) async {
    if (mistakesOnly) {
      final ids = _mistakes.keys.map((q) => q.wordId).toSet();
      final words = <Word>[];
      for (final id in ids) {
        final word = await AppServices.words.findById(id);
        if (word != null) words.add(word);
      }
      final generated = await AppServices.learning.buildQuiz(words);
      generated.shuffle();
      final questions =
          generated.take(widget.questionLimit ?? generated.length).toList();
      if (!mounted) return;
      setState(() => _questions = questions);
    } else {
      final words = widget.words ?? await AppServices.learning.todayWords();
      final generated = await AppServices.learning.buildQuiz(words);
      generated.shuffle();
      final questions =
          generated.take(widget.questionLimit ?? generated.length).toList();
      if (!mounted) return;
      setState(() => _questions = questions);
    }
    setState(() {
      _index = 0;
      _correct = 0;
      _selectedId = null;
      _sessionId = null;
      _mistakes.clear();
      _submitted = false;
      _skipped = 0;
      _pronunciations = const [];
    });
    await _loadPronunciations();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_questions.isEmpty || _index >= _questions.length) {
      return WorkspacePage(
        area: WorkspaceArea.study,
        subtitle: '查看本轮检测的答案',
        title: const Text('检测结果'),
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Icon(Icons.emoji_events, size: 64, color: Colors.amber),
            const SizedBox(height: 16),
            for (final mistake in _mistakes.entries)
              ListTile(
                title:
                    WordLabel(mistake.key.headword, wordId: mistake.key.wordId),
                subtitle: Text(
                    '你的答案：${mistake.value}\n正确答案：${mistake.key.correct.text}'),
              ),
            Text(_questions.isEmpty
                ? '暂无可用题目。四选一需要词条释义和三个不同的干扰释义。'
                : '答对 $_correct / 已答 ${_correct + _mistakes.length} · 跳过 $_skipped 题'),
            if (_questions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text((_correct + _mistakes.length == 0
                  ? '尚未作答'
                  : '已答题目正确率 ${(_correct / (_correct + _mistakes.length) * 100).round()}% · 错误 ${_mistakes.length} 题')),
              const SizedBox(height: 16),
              Wrap(spacing: 12, runSpacing: 8, children: [
                FilledButton.icon(
                    onPressed: () => _retry(),
                    icon: const Icon(Icons.replay),
                    label: const Text('再练一次')),
                if (_mistakes.isNotEmpty)
                  OutlinedButton(
                      onPressed: () => _retry(mistakesOnly: true),
                      child: const Text('只练本轮错词')),
              ]),
            ],
            const SizedBox(height: 16),
            FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('返回')),
          ],
        ),
      );
    }

    final q = _questions[_index];
    final colors = Theme.of(context).colorScheme;
    return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.digit1): () => _pick(0),
          const SingleActivator(LogicalKeyboardKey.keyA): () => _pick(0),
          const SingleActivator(LogicalKeyboardKey.keyA, shift: true): () =>
              _pick(0),
          const SingleActivator(LogicalKeyboardKey.keyB): () => _pick(1),
          const SingleActivator(LogicalKeyboardKey.keyB, shift: true): () =>
              _pick(1),
          const SingleActivator(LogicalKeyboardKey.keyC): () => _pick(2),
          const SingleActivator(LogicalKeyboardKey.keyC, shift: true): () =>
              _pick(2),
          const SingleActivator(LogicalKeyboardKey.keyD): () => _pick(3),
          const SingleActivator(LogicalKeyboardKey.keyD, shift: true): () =>
              _pick(3),
          const SingleActivator(LogicalKeyboardKey.digit2): () => _pick(1),
          const SingleActivator(LogicalKeyboardKey.digit3): () => _pick(2),
          const SingleActivator(LogicalKeyboardKey.digit4): () => _pick(3),
          const SingleActivator(LogicalKeyboardKey.numpad1): () => _pick(0),
          const SingleActivator(LogicalKeyboardKey.numpad2): () => _pick(1),
          const SingleActivator(LogicalKeyboardKey.numpad3): () => _pick(2),
          const SingleActivator(LogicalKeyboardKey.numpad4): () => _pick(3),
          const SingleActivator(LogicalKeyboardKey.enter): () {
            if (_submitted) {
              _nextQuestion();
            }
          },
        },
        child: Focus(
            autofocus: true,
            child: QuizStage(
              key: ValueKey('quiz-question-$_index'),
              index: _index + 1,
              total: _questions.length,
              children: [
                const SizedBox(height: 8),
                Text('选择正确的中文释义',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13, color: colors.onSurfaceVariant)),
                const SizedBox(height: 16),
                WordLabel(q.headword,
                    wordId: q.wordId,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 40,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface)),
                const SizedBox(height: 10),
                Text(
                    _pronunciations
                        .where((p) => (p.ipa ?? '').isNotEmpty)
                        .map((p) => '${p.accent.toUpperCase()} /${p.ipa}/')
                        .join('   '),
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(color: colors.onSurfaceVariant, height: 1.5)),
                if (_pronunciations.every((p) => (p.ipa ?? '').isEmpty))
                  Text('暂无音标',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 13, color: colors.onSurfaceVariant)),
                Wrap(alignment: WrapAlignment.center, spacing: 12, children: [
                  TextButton.icon(
                      onPressed: _speaking ? null : () => _speak(true),
                      icon: const Icon(Icons.volume_up_outlined, size: 18),
                      label: const Text('英式', style: TextStyle())),
                  TextButton.icon(
                      onPressed: _speaking ? null : () => _speak(false),
                      icon: const Icon(Icons.volume_up_outlined, size: 18),
                      label: const Text('美式', style: TextStyle())),
                ]),
                const SizedBox(height: 20),
                QuizOptionGrid(options: [
                  for (var i = 0; i < q.options.length; i++)
                    QuizOptionCard(
                        key: ValueKey('quiz-option-$i'),
                        letter: ['A', 'B', 'C', 'D'][i],
                        text: q.options[i].text,
                        selected: _selectedId == q.options[i].id,
                        submitted: _submitted,
                        correct: q.options[i].isCorrect,
                        compact: MediaQuery.sizeOf(context).width < 600,
                        onTap: _submitted || _savingAnswer
                            ? null
                            : () => _pick(i)),
                ]),
                if (_submitted) ...[
                  const SizedBox(height: 4),
                  Text(_selectedId == q.correct.id ? '回答正确' : '回答错误',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: _selectedId == q.correct.id
                              ? const Color(0xFF198659)
                              : const Color(0xFFCB4545))),
                  const SizedBox(height: 6),
                  Text('正确释义：${q.correct.text}',
                      style: const TextStyle(fontSize: 16, height: 1.6)),
                  Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                          onPressed: () async {
                            final word =
                                await AppServices.words.findById(q.wordId);
                            if (mounted && word != null) {
                              await Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                      builder: (_) =>
                                          WordDetailScreen(word: word)));
                            }
                          },
                          child: const Text('查看单词详情', style: TextStyle()))),
                ],
                const SizedBox(height: 14),
                Row(children: [
                  TextButton(
                      onPressed: _submitted || _savingAnswer ? null : _skip,
                      child: const Text('跳过', style: TextStyle())),
                  const Spacer(),
                  if (_submitted)
                    FilledButton(
                        onPressed: _savingAnswer ? null : _nextQuestion,
                        child: Text(
                            _index + 1 == _questions.length ? '查看结果' : '下一题',
                            style:
                                const TextStyle(fontWeight: FontWeight.w400))),
                  if (_savingAnswer)
                    const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                ]),
                const SizedBox(height: 12),
                Text('点击选项或按 1–4 即提交 · Enter 下一题',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12, color: colors.onSurfaceVariant)),
              ],
            )));
  }
}
