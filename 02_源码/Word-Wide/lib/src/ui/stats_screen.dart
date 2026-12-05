import 'learning_screen.dart' show WrongWordsScreen;
import 'quiz_history_screen.dart';
import 'recent_words_screen.dart';
import '../core/performance_probe.dart';
import 'app_select.dart';
import 'word_label.dart';
import 'package:flutter/material.dart';

import 'workspace_page.dart';
import 'review_plan_screen.dart';

import '../core/services.dart';
import '../core/reading_position.dart';
import '../data/models.dart';
import '../learning/stats_service.dart';

enum StatsRange { week, month, year }

/// 学习统计：概览、趋势图、正确率折线、热力图，支持周/月/年切换。
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  Map<String, int> _readingDays = {};
  DateTime _readingMonth = DateTime(DateTime.now().year, DateTime.now().month);
  StatsRange _range = StatsRange.week;
  bool _loading = true, _readingSection = false;
  List<DailyStat> _daily = const [];
  int _streak = 0;
  int _weeklyNew = 0;
  (int, int) _quiz = (0, 0);
  Map<String, int> _mastery = {};
  ({
    int current,
    int previous,
    int reviews,
    int quizCorrect,
    int quizTotal
  }) _comparison =
      (current: 0, previous: 0, reviews: 0, quizCorrect: 0, quizTotal: 0);
  ({int done, int total}) _tasks = (done: 0, total: 0);
  List<Wordbook> _books = const [];
  String? _book;

  int get _days => switch (_range) {
        StatsRange.week => 7,
        StatsRange.month => 30,
        StatsRange.year => 365,
      };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final stats = StatsService(AppServices.db, wordbookId: _book, unitId: null);
    final daily = await stats.dailyStats(_days);
    final readingDays = await ReadingPositions(AppServices.db).readingDays();
    final streak = await stats.streak();
    final weeklyNew = await stats.weeklyNew();
    final quiz = await stats.quizAccuracy();
    final comparison = await stats.weeklyComparison();
    final tasks = await stats.weeklyTasks();
    final mastery =
        await stats.masteryDistribution(wordbookId: _book, unitId: null);
    final books = await AppServices.wordbooks.wordbooks();
    if (!mounted) return;
    setState(() {
      _readingDays = readingDays;
      _daily = daily;
      _streak = streak;
      _weeklyNew = weeklyNew;
      _quiz = quiz;
      _comparison = comparison;
      _tasks = tasks;
      _mastery = mastery;
      _books = books;
      _loading = false;
    });
    PerformanceProbe.content('stats');
  }

  @override
  Widget build(BuildContext context) {
    return WorkspacePage(
      onResume: _load,
      area: WorkspaceArea.stats,
      subtitle: '查看学习量、正确率与复习趋势',
      title: const Text('学习统计'),
      actions: [
        TextButton.icon(
            onPressed: () => openReviewPlan(context),
            icon: const Icon(Icons.event_note_outlined, size: 18),
            label: const Text('未来复习计划')),
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: SegmentedButton<StatsRange>(
            segments: const [
              ButtonSegment(value: StatsRange.week, label: Text('周')),
              ButtonSegment(value: StatsRange.month, label: Text('月')),
              ButtonSegment(value: StatsRange.year, label: Text('年')),
            ],
            selected: {_range},
            onSelectionChanged: (s) {
              setState(() => _range = s.first);
              _load();
            },
          ),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(spacing: 8, children: [
                      for (final entry in [
                        (value: false, label: '单词'),
                        (value: true, label: '阅读')
                      ])
                        ChoiceChip(
                            label: Text(entry.label),
                            labelStyle: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            selected: _readingSection == entry.value,
                            onSelected: (_) =>
                                setState(() => _readingSection = entry.value)),
                    ])),
                const SizedBox(height: 16),
                if (!_readingSection) ...[
                  Text('单词学习', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Wrap(spacing: 10, runSpacing: 8, children: [
                    OutlinedButton.icon(
                        key: const ValueKey('stats-quiz-history'),
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) => const QuizHistoryScreen())),
                        icon: const Icon(Icons.history),
                        label: const Text('检测历史')),
                    OutlinedButton.icon(
                        key: const ValueKey('stats-wrong-words'),
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) => const WrongWordsScreen())),
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('错题本')),
                    for (final studied in [true, false])
                      OutlinedButton.icon(
                          key: ValueKey('stats-recent-$studied'),
                          onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) =>
                                      RecentWordsScreen(studied: studied))),
                          icon: Icon(studied
                              ? Icons.schedule
                              : Icons.add_circle_outline),
                          label: Text(studied ? '最近学习' : '最近添加')),
                  ]),
                  const SizedBox(height: 12),
                  WorkspaceGrid(minWidth: 300, children: [
                    WorkspaceMetric(
                        label: '连续学习',
                        value: '$_streak 天',
                        icon: Icons.local_fire_department_outlined,
                        color: const Color(0xFFDB8452)),
                    WorkspaceMetric(
                        label: '本周首次学习',
                        value: '$_weeklyNew 个',
                        icon: Icons.auto_stories_outlined,
                        color: const Color(0xFF287CF2)),
                    WorkspaceMetric(
                        label: '累计检测正确率',
                        value: _quiz.$2 == 0
                            ? '—'
                            : '${(_quiz.$1 / _quiz.$2 * 100).round()}%',
                        icon: Icons.track_changes,
                        color: const Color(0xFF149C78)),
                  ]),
                  const SizedBox(height: 18),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('自然周对比',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(
                                            fontWeight: FontWeight.w800)),
                                const SizedBox(height: 12),
                                Wrap(spacing: 24, runSpacing: 12, children: [
                                  Text(
                                      '本周新学 ${_comparison.current} · 上周全周 ${_comparison.previous}'),
                                  Text('本周复习 ${_comparison.reviews} 次'),
                                  Text(_comparison.quizTotal == 0
                                      ? '本周尚未检测'
                                      : '本周检测正确率 ${(_comparison.quizCorrect / _comparison.quizTotal * 100).round()}%'),
                                  Text(_tasks.total == 0
                                      ? '本周暂无任务'
                                      : '本周任务 ${_tasks.done}/${_tasks.total} · ${(_tasks.done / _tasks.total * 100).round()}%'),
                                ]),
                                const SizedBox(height: 8),
                                const Text('按本机日期归属自然周；本周为截至今天的数据，上周为完整一周。',
                                    style: TextStyle(fontSize: 12)),
                              ]))),
                  const SizedBox(height: 18),
                  WorkspaceGrid(children: [
                    _trendCard(),
                    _heatmapCard(),
                    _masteryCard(),
                    _accuracyCard(),
                  ]),
                ] else ...[
                  Text('阅读学习', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  _readingSummary(),
                  const SizedBox(height: 12),
                  WorkspaceGrid(children: [
                    _heatmapCard(reading: true),
                    _readingCalendar()
                  ]),
                ],
              ],
            ),
    );
  }

  Widget _readingSummary() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = today.subtract(Duration(days: _days - 1));
    final records = _readingDays.entries.where((e) {
      final day = DateTime.tryParse(e.key);
      return day != null && !day.isBefore(start) && !day.isAfter(today);
    }).toList();
    final total = records.fold(0, (sum, e) => sum + e.value);
    return WorkspaceGrid(minWidth: 250, children: [
      WorkspaceMetric(
          label: '近$_days天阅读打卡',
          value: '${records.length} 天',
          icon: Icons.calendar_today_outlined,
          color: Theme.of(context).colorScheme.primary),
      WorkspaceMetric(
          label: '近$_days天阅读篇次',
          value: '$total 篇次',
          icon: Icons.menu_book_outlined,
          color: Theme.of(context).colorScheme.primary),
    ]);
  }

  Widget _readingCalendar() {
    final first = _readingMonth;
    final count = DateTime(first.year, first.month + 1, 0).day;
    final offset = first.weekday - 1;
    String key(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final active =
        List.generate(count, (i) => DateTime(first.year, first.month, i + 1))
            .where((d) => (_readingDays[key(d)] ?? 0) > 0)
            .length;
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Row(children: [
                const Expanded(child: Text('阅读打卡日历')),
                IconButton(
                    tooltip: '上个月',
                    onPressed: () => setState(() =>
                        _readingMonth = DateTime(first.year, first.month - 1)),
                    icon: const Icon(Icons.chevron_left)),
                Text('${first.year}/${first.month}'),
                IconButton(
                    tooltip: '下个月',
                    onPressed: () => setState(() =>
                        _readingMonth = DateTime(first.year, first.month + 1)),
                    icon: const Icon(Icons.chevron_right)),
              ]),
              Text('本月 $active 天 · 在文章中手动打卡或标记读完；同篇每天计一次。全文章记录，不受词书筛选影响。',
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              Row(children: [
                for (final day in ['一', '二', '三', '四', '五', '六', '日'])
                  Expanded(child: Center(child: Text(day)))
              ]),
              GridView.count(
                  crossAxisCount: 7,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    for (var index = 0;
                        index < ((offset + count + 6) ~/ 7) * 7;
                        index++)
                      if (index < offset || index >= offset + count)
                        const SizedBox.shrink()
                      else
                        Builder(builder: (context) {
                          final day = index - offset + 1;
                          final total = _readingDays[key(
                                  DateTime(first.year, first.month, day))] ??
                              0;
                          return Tooltip(
                              message: '$day 日：$total 篇',
                              child: Container(
                                  margin: const EdgeInsets.all(3),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                      color: total > 0
                                          ? Theme.of(context)
                                              .colorScheme
                                              .primaryContainer
                                          : null,
                                      borderRadius: BorderRadius.circular(8)),
                                  child: Text('$day${total > 0 ? ' ✓' : ''}')));
                        }),
                  ]),
            ])));
  }

  Widget _masteryCard() {
    const labels = {
      'new': '未学习',
      'learning': '学习中',
      'reviewing': '复习中',
      'mastered': '已掌握',
      'paused': '暂停学习',
    };
    final total = _mastery.values.fold(0, (sum, value) => sum + value);
    return Card(
        child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('掌握分布',
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Theme.of(context).colorScheme.primary)),
        Wrap(spacing: 12, children: [
          SizedBox(
              width: 240,
              child: AppSelect<String>(
                value: _book ?? '',
                label: '统计范围',
                items: [
                  (value: '', label: '全部词书'),
                  for (final b in _books) (value: b.id, label: b.name)
                ],
                onChanged: (value) async {
                  final next = value == null || value.isEmpty ? null : value;
                  if (!mounted) return;
                  setState(() {
                    _book = next;
                  });
                  await _load();
                },
              )),
        ]),
        if (total == 0) const Text('暂无词条'),
        for (final entry in _mastery.entries) ...[
          const SizedBox(height: 8),
          Text('${labels[entry.key] ?? entry.key} · ${entry.value} 词'),
          LinearProgressIndicator(value: entry.value / total),
        ],
      ]),
    ));
  }

  // ---- 概览 ----

  // ---- 趋势图（柱状）----

  Widget _trendCard() {
    final isYear = _range == StatsRange.year;
    final items = isYear ? _monthly() : _daily;
    final maxVal = items.fold<int>(1, (m, s) {
      final v = s.newWords + s.reviews;
      return v > m ? v : m;
    });
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('学习趋势（新词 + 复习）',
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.primary)),
            const SizedBox(height: 16),
            SizedBox(
              height: 150,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final s in items)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: _bar(s, maxVal, isYear),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _legend(Theme.of(context).colorScheme.primary, '新词'),
                const SizedBox(width: 16),
                _legend(
                    Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: .32),
                    '复习'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar(DailyStat s, int maxVal, bool isYear) {
    final total = s.newWords + s.reviews;
    final h = total == 0 ? 4.0 : (total / maxVal * 100).clamp(6.0, 100.0);
    final newH = total == 0 ? 0.0 : (s.newWords / total * h);
    final label = isYear
        ? '${s.day.month}月'
        : (_range == StatsRange.month
            ? (s.day.day % 5 == 0 ? '${s.day.day}' : '')
            : _weekday(s.day.weekday));
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (s.newWords > 0)
          Text('${s.newWords}', style: const TextStyle(fontSize: 9)),
        const SizedBox(height: 2),
        Container(
          height: h,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: .32),
            borderRadius: BorderRadius.circular(2),
          ),
          alignment: Alignment.bottomCenter,
          child: Container(
            height: newH,
            width: double.infinity,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10)),
      ],
    );
  }

  String _weekday(int w) => ['一', '二', '三', '四', '五', '六', '日'][w - 1];

  Widget _legend(Color c, String label) {
    return Row(
      children: [
        Container(width: 10, height: 10, color: c),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  // ---- 正确率折线 ----

  Widget _accuracyCard() {
    final points = _accuracyPoints();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('测试正确率趋势',
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.primary)),
            const SizedBox(height: 4),
            Text('每个点表示该${_range == StatsRange.year ? '月' : '天'}的答对率',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            if (points.isEmpty)
              const SizedBox(
                height: 120,
                child: Center(child: Text('暂无测试记录')),
              )
            else
              SizedBox(
                height: 120,
                child: CustomPaint(
                  size: const Size(double.infinity, 120),
                  painter: _LinePainter(
                      points, Theme.of(context).colorScheme.primary),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<double> _accuracyPoints() {
    if (_range == StatsRange.year) {
      final months = _monthly();
      return months
          .map((m) => m.quizTotal == 0 ? 0.0 : m.quizCorrect / m.quizTotal)
          .toList();
    }
    return _daily
        .map((d) => d.quizTotal == 0 ? 0.0 : d.quizCorrect / d.quizTotal)
        .toList();
  }

  // ---- 热力图 ----

  Widget _heatmapCard({bool reading = false}) {
    final cells = _heatCells(reading: reading);
    final weeks = cells.length ~/ 7;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(reading ? '阅读热力图' : '背单词热力图',
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.primary)),
            const SizedBox(height: 4),
            Text(reading ? '按每日阅读篇数着色；同篇同日只计一次。' : '按新学、复习和检测活动着色，点击查看当天记录。',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Column(
                children: [
                  for (var row = 0; row < 7; row++)
                    Row(
                      children: [
                        for (var col = 0; col < weeks; col++)
                          _heatCellAt(cells, col, row, reading: reading),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text('少',
                    style:
                        TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                const SizedBox(width: 4),
                for (final c in [
                  Theme.of(context).colorScheme.primary.withValues(alpha: .06),
                  Theme.of(context).colorScheme.primary.withValues(alpha: .2),
                  Theme.of(context).colorScheme.primary.withValues(alpha: .4),
                  Theme.of(context).colorScheme.primary.withValues(alpha: .65),
                  Theme.of(context).colorScheme.primary,
                ])
                  Container(
                      width: 12,
                      height: 12,
                      margin: const EdgeInsets.only(right: 2),
                      color: c),
                const SizedBox(width: 4),
                Text('多',
                    style:
                        TextStyle(fontSize: 11, color: Colors.grey.shade600)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 构建热力图单元格列表：从"起始周一"到"今天"，按周对齐。
  List<DailyStat?> _heatCells({bool reading = false}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final first = today.subtract(Duration(days: _days - 1));
    final monday = first.subtract(Duration(days: first.weekday - 1));
    final count = ((today.difference(monday).inDays + 7) ~/ 7) * 7;
    final map = {for (final d in _daily) d.day: d};
    return List.generate(count, (index) {
      final day = monday.add(Duration(days: index));
      if (day.isAfter(today) || day.isBefore(first)) return null;
      final key =
          '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
      return reading
          ? DailyStat(
              day: day,
              newWords: _readingDays[key] ?? 0,
              reviews: 0,
              quizCorrect: 0,
              quizTotal: 0)
          : map[day] ??
              DailyStat(
                  day: day,
                  newWords: 0,
                  reviews: 0,
                  quizCorrect: 0,
                  quizTotal: 0);
    });
  }

  Widget _heatCellAt(List<DailyStat?> cells, int col, int row,
      {bool reading = false}) {
    final index = col * 7 + row;
    final stat = index < cells.length ? cells[index] : null;
    final color = _heatColor(stat?.totalActivity ?? 0);
    return GestureDetector(
      onTap: stat == null
          ? null
          : () {
              if (!reading) {
                _showDay(stat);
                return;
              }
              showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                          title: Text(
                              '${stat.day.year}/${stat.day.month}/${stat.day.day} 阅读'),
                          content: Text('阅读 ${stat.newWords} 篇（同篇同日去重）；来自文章中的手动打卡或标记读完。'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('关闭'))
                          ]));
            },
      child: Container(
        width: 18,
        height: 18,
        margin: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          color: stat == null ? Colors.transparent : color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  Color _heatColor(int activity) {
    if (activity <= 0)
      return Theme.of(context).colorScheme.primary.withValues(alpha: .06);
    if (activity == 1)
      return Theme.of(context).colorScheme.primary.withValues(alpha: .2);
    if (activity <= 3)
      return Theme.of(context).colorScheme.primary.withValues(alpha: .4);
    if (activity <= 9)
      return Theme.of(context).colorScheme.primary.withValues(alpha: .65);
    return Theme.of(context).colorScheme.primary;
  }

  // ---- 按月聚合 ----

  List<DailyStat> _monthly() {
    final map = <(int, int), _MonthAgg>{};
    for (final d in _daily) {
      final key = (d.day.year, d.day.month);
      final m = map.putIfAbsent(key, _MonthAgg.new);
      m.newWords += d.newWords;
      m.reviews += d.reviews;
      m.quizCorrect += d.quizCorrect;
      m.quizTotal += d.quizTotal;
      m.month = d.day.month;
    }
    final keys = map.keys.toList()
      ..sort((a, b) {
        final c = a.$1.compareTo(b.$1);
        return c != 0 ? c : a.$2.compareTo(b.$2);
      });
    return [
      for (final k in keys)
        DailyStat(
          day: DateTime(k.$1, k.$2),
          newWords: map[k]!.newWords,
          reviews: map[k]!.reviews,
          quizCorrect: map[k]!.quizCorrect,
          quizTotal: map[k]!.quizTotal,
        ),
    ];
  }

  // ---- 查看某天记录 ----

  Future<void> _showDay(DailyStat stat) async {
    final records =
        await StatsService(AppServices.db, wordbookId: _book, unitId: null)
            .dayRecords(stat.day);
    if (!mounted) return;
    final date = '${stat.day.month}月${stat.day.day}日';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$date 学习记录'),
        content: SizedBox(
          width: 320,
          height: 360,
          child: records.isEmpty
              ? const Center(child: Text('当天没有学习记录'))
              : ListView.builder(
                  itemCount: records.length,
                  itemBuilder: (context, i) {
                    final r = records[i];
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.check_circle_outline),
                      title: WordLabel(r.headword, wordId: r.wordId),
                      subtitle: Text(_recordLabel(r)),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        ],
      ),
    );
  }

  String _recordLabel(DayRecord r) {
    final mode = switch (r.mode) {
      'learn' => '学习',
      'review' => '复习',
      'quiz' => '测试',
      _ => r.mode,
    };
    final rating = switch (r.rating) {
      'again' => r.mode == 'quiz' ? '答错' : '忘记',
      'hard' => '困难',
      'good' => r.mode == 'quiz' ? '答对' : '一般',
      'easy' => '简单',
      _ => r.rating,
    };
    return '$mode · $rating';
  }
}

class _MonthAgg {
  int month = 1;
  int newWords = 0;
  int reviews = 0;
  int quizCorrect = 0;
  int quizTotal = 0;
}

/// 正确率折线绘制器。
class _LinePainter extends CustomPainter {
  final List<double> points; // 0~1 的正确率
  _LinePainter(this.points, this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final dotPaint = Paint()..color = color;

    final n = points.length;
    final stepX = n <= 1 ? size.width : size.width / (n - 1);
    final offsets = <Offset>[
      for (var i = 0; i < n; i++)
        Offset(i * stepX, size.height - points[i] * size.height),
    ];

    final path = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (var i = 1; i < offsets.length; i++) {
      path.lineTo(offsets[i].dx, offsets[i].dy);
    }
    canvas.drawPath(path, paint);
    for (final o in offsets) {
      canvas.drawCircle(o, 2.5, dotPaint);
    }

    // 100% 参考线
    final gridPaint = Paint()
      ..color = Colors.grey.shade300
      ..strokeWidth = 1;
    canvas.drawLine(
        Offset(0, size.height), Offset(size.width, size.height), gridPaint);
  }

  @override
  bool shouldRepaint(covariant _LinePainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.color != color;
}
