import 'word_label.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../learning/srs.dart';
import '../learning/review_projection.dart';
import 'workspace_page.dart';
import 'study_components.dart';
import '../core/services.dart';

Future<void> openReviewPlan(BuildContext context) async {
  try {
    final rows = await AppServices.db.rawQuery(
        "SELECT w.id AS word_id, w.headword, c.due_at, c.srs_data FROM study_card c JOIN word w ON w.id = c.word_id WHERE w.deleted = 0 AND c.state NOT IN ('new', 'paused') AND c.due_at IS NOT NULL ORDER BY c.due_at ASC");
    if (context.mounted)
      await Navigator.push(
          context,
          MaterialPageRoute<void>(
              builder: (_) => ReviewPlanScreen(rows: rows)));
  } catch (error) {
    if (context.mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('读取复习计划失败：$error')));
  }
}

class ReviewPlanScreen extends StatefulWidget {
  const ReviewPlanScreen({super.key, required this.rows});
  final List<Map<String, Object?>> rows;
  @override
  State<ReviewPlanScreen> createState() => _ReviewPlanScreenState();
}

class _ReviewPlanScreenState extends State<ReviewPlanScreen> {
  int _selectedWord = 0;
  DateTime? _selectedDay;
  bool _overdueOnly = false;
  String dateLabel(DateTime date) => '${date.month}/${date.day}';
  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final now = DateTime.now();
    final today = reviewDay(now);
    final c = Theme.of(context).colorScheme;
    final counts = reviewWorkload(rows.map((r) => r['due_at'] as int));
    final overdue = rows
        .where((r) => (r['due_at'] as int) < now.millisecondsSinceEpoch)
        .length;
    final days = List.generate(
        30, (i) => DateTime(today.year, today.month, today.day + i));
    final maxCount =
        math.max(1, days.map((d) => counts[d] ?? 0).fold(0, math.max));
    final visible = rows
        .where((r) => _overdueOnly
            ? (r['due_at'] as int) < now.millisecondsSinceEpoch
            : _selectedDay == null ||
                reviewDay(DateTime.fromMillisecondsSinceEpoch(
                        r['due_at'] as int)) ==
                    _selectedDay)
        .take(500)
        .toList();
    final later = rows
        .where((r) => DateTime.fromMillisecondsSinceEpoch(r['due_at'] as int)
            .isAfter(days.last.add(const Duration(days: 1))))
        .length;
    return WorkspacePage(
        area: WorkspaceArea.study,
        title: const Text('未来复习计划'),
        subtitle: '先密后疏、按反馈调整；每次复习后更新下一次到期日',
        body: rows.isEmpty
            ? const WorkspaceEmpty(
                icon: Icons.event_available,
                title: '还没有复习计划',
                description: '完成一次学习并评分后，这里会显示复习日期与记忆趋势。')
            : ListView(padding: const EdgeInsets.all(16), children: [
                StudyPanel(
                    title: '未来 30 天 · 到期词量',
                    icon: Icons.bar_chart_rounded,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(spacing: 10, runSpacing: 8, children: [
                            ActionChip(
                                label: Text('已到期 $overdue 词'),
                                onPressed: () => setState(() {
                                      _overdueOnly = true;
                                      _selectedDay = null;
                                    })),
                            ActionChip(
                                label: Text('全部计划 ${rows.length} 词'),
                                onPressed: () => setState(() {
                                      _overdueOnly = false;
                                      _selectedDay = null;
                                    })),
                            Text('30 天以后 $later 词',
                                style: TextStyle(color: c.onSurfaceVariant)),
                          ]),
                          const SizedBox(height: 16),
                          const Text('点击日期查看当天单词；横向滚动查看整月。',
                              style: TextStyle(fontSize: 12)),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    for (final day in days)
                                      Semantics(
                                          button: true,
                                          label:
                                              '${dateLabel(day)}，${counts[day] ?? 0} 个到期词',
                                          child: InkWell(
                                              key: ValueKey(
                                                  'review-day-${day.day}'),
                                              onTap: () => setState(() {
                                                    _selectedDay = day;
                                                    _overdueOnly = false;
                                                  }),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              child: Container(
                                                  width: 48,
                                                  padding:
                                                      const EdgeInsets.all(6),
                                                  decoration: BoxDecoration(
                                                      color: _selectedDay == day
                                                          ? c.primary
                                                              .withValues(
                                                                  alpha: .08)
                                                          : null,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              10)),
                                                  child: Column(
                                                      mainAxisAlignment:
                                                          MainAxisAlignment.end,
                                                      children: [
                                                        Text(
                                                            '${counts[day] ?? 0}',
                                                            style:
                                                                const TextStyle(
                                                                    fontSize:
                                                                        11)),
                                                        const SizedBox(
                                                            height: 5),
                                                        SizedBox(
                                                            height: 110,
                                                            child: Align(
                                                                alignment: Alignment
                                                                    .bottomCenter,
                                                                child: Container(
                                                                    height: math.max(
                                                                        3,
                                                                        105 *
                                                                            (counts[day] ??
                                                                                0) /
                                                                            maxCount),
                                                                    width: 22,
                                                                    decoration: BoxDecoration(
                                                                        color: (counts[day] ?? 0) >
                                                                                0
                                                                            ? c
                                                                                .primary
                                                                            : c
                                                                                .outlineVariant,
                                                                        borderRadius:
                                                                            BorderRadius.circular(6))))),
                                                        const SizedBox(
                                                            height: 8),
                                                        Text(
                                                            day == today
                                                                ? '今天'
                                                                : dateLabel(
                                                                    day),
                                                            style:
                                                                const TextStyle(
                                                                    fontSize:
                                                                        10)),
                                                      ]))))
                                  ])),
                        ])),
                const SizedBox(height: 16),
                StudyPanel(
                    title: '记忆保持趋势（示意）',
                    icon: Icons.show_chart_rounded,
                    child: LayoutBuilder(builder: (context, box) {
                      final selected = rows[_selectedWord];
                      final due = DateTime.fromMillisecondsSinceEpoch(
                          selected['due_at'] as int);
                      final state =
                          SrsState.decode(selected['srs_data'] as String?);
                      final dates = projectReviewDates(
                          due.isBefore(now) ? now : due, state);
                      return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            DropdownButtonFormField<int>(
                                initialValue: _selectedWord,
                                isExpanded: true,
                                decoration:
                                    const InputDecoration(labelText: '选择单词'),
                                items: [
                                  for (var i = 0; i < rows.length; i++)
                                    DropdownMenuItem(
                                        value: i,
                                        child: WordLabel(
                                            rows[i]['headword'] as String,
                                            wordId:
                                                rows[i]['word_id'] as String? ??
                                                    ''))
                                ],
                                onChanged: (v) {
                                  if (v != null)
                                    setState(() => _selectedWord = v);
                                }),
                            const SizedBox(height: 16),
                            Wrap(spacing: 16, runSpacing: 6, children: [
                              Text('● 按时复习',
                                  style: TextStyle(color: c.primary)),
                              Text('● 不复习',
                                  style: TextStyle(color: c.onSurfaceVariant)),
                              const Text('纵轴：相对记忆保持；横轴：经过天数',
                                  style: TextStyle(fontSize: 12)),
                            ]),
                            const SizedBox(height: 12),
                            SizedBox(
                                height: 220,
                                child: CustomPaint(
                                    painter: _MemoryCurvePainter(
                                        reviewDays: dates
                                            .map((d) =>
                                                d.difference(now).inMinutes /
                                                1440)
                                            .toList(),
                                        primary: c.primary,
                                        muted: c.onSurfaceVariant,
                                        grid: c.outlineVariant))),
                            const SizedBox(height: 10),
                            Wrap(spacing: 8, runSpacing: 8, children: [
                              Chip(
                                  label: Text(
                                      '下一次：${due.isBefore(now) ? '已到期' : dateLabel(due)}')),
                              for (final date in dates.skip(1))
                                Chip(label: Text('预计 ${dateLabel(date)}')),
                            ]),
                            const SizedBox(height: 10),
                            const Text(
                                '曲线用于说明艾宾浩斯遗忘趋势与间隔复习，不是实际记忆率。下一次日期来自真实计划；后续日期假设每次评分“一般”，遇到困难或忘记会提前安排。已到期词按今天开始推演。',
                                style: TextStyle(fontSize: 12, height: 1.7)),
                          ]);
                    })),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(
                      child: Text(
                          _overdueOnly
                              ? '已到期单词'
                              : _selectedDay == null
                                  ? '按到期时间排列'
                                  : '${dateLabel(_selectedDay!)} 的单词',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w700))),
                  if (_selectedDay != null || _overdueOnly)
                    TextButton(
                        onPressed: () => setState(() {
                              _selectedDay = null;
                              _overdueOnly = false;
                            }),
                        child: const Text('显示全部'))
                ]),
                if (visible.isEmpty)
                  const Padding(
                      padding: EdgeInsets.all(24), child: Text('这一天没有待复习单词。')),
                for (final row in visible)
                  workspaceRow(ListTile(
                      leading: const Icon(Icons.event_note_outlined),
                      title: WordLabel(row['headword'] as String,
                          wordId: row['word_id'] as String? ?? ''),
                      subtitle: Text(
                          '预计 ${DateTime.fromMillisecondsSinceEpoch(row['due_at'] as int).toLocal().toString().split('.').first}'),
                      trailing:
                          (row['due_at'] as int) < now.millisecondsSinceEpoch
                              ? const Chip(label: Text('已到期'))
                              : null)),
                const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('列表最多显示最早的 500 个匹配词。超出每日上限的到期词会保留，不会自动跳过。',
                        style: TextStyle(fontSize: 12))),
              ]));
  }
}

class _MemoryCurvePainter extends CustomPainter {
  const _MemoryCurvePainter(
      {required this.reviewDays,
      required this.primary,
      required this.muted,
      required this.grid});
  final List<double> reviewDays;
  final Color primary, muted, grid;
  void label(Canvas canvas, String text, Offset offset, {Color? color}) {
    final painter = TextPainter(
        text: TextSpan(
            text: text, style: TextStyle(color: color ?? muted, fontSize: 10)),
        textDirection: TextDirection.ltr)
      ..layout();
    painter.paint(canvas, offset);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(32, 12, size.width - 14, size.height - 30);
    final horizon = math.max(7.0, reviewDays.last + 2);
    Offset point(double day, double retention) => Offset(
        rect.left + rect.width * day / horizon,
        rect.bottom - rect.height * retention);
    for (final y in [0.0, .5, 1.0]) {
      canvas.drawLine(point(0, y), point(horizon, y), Paint()..color = grid);
      label(canvas, '${(y * 100).round()}', Offset(0, point(0, y).dy - 7));
    }
    for (var i = 0; i <= 4; i++) {
      final day = horizon * i / 4;
      label(canvas, '${day.round()}天',
          Offset(point(day, 0).dx - 8, rect.bottom + 9));
    }
    final baseline = Path(), spaced = Path()..moveTo(rect.left, rect.top);
    var segment = 0;
    var last = 0.0;
    var strength = math.max(.8, reviewDays.first / .7);
    for (var i = 0; i <= 500; i++) {
      final day = horizon * i / 500;
      final a =
          point(day, math.exp(-day / math.max(.8, reviewDays.first / .7)));
      if (i == 0)
        baseline.moveTo(a.dx, a.dy);
      else
        baseline.lineTo(a.dx, a.dy);
      while (segment < reviewDays.length && day >= reviewDays[segment]) {
        final d = reviewDays[segment];
        final low = point(d, math.exp(-(d - last) / strength));
        spaced.lineTo(low.dx, low.dy);
        spaced.lineTo(point(d, 1).dx, point(d, 1).dy);
        last = d;
        strength *= 1.8;
        segment++;
      }
      final b = point(day, math.exp(-(day - last) / strength));
      if (i == 0 && segment == 0)
        spaced.moveTo(b.dx, b.dy);
      else
        spaced.lineTo(b.dx, b.dy);
    }
    canvas.drawPath(
        baseline,
        Paint()
          ..color = muted.withValues(alpha: .5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    canvas.drawPath(
        spaced,
        Paint()
          ..color = primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5);
    for (final d in reviewDays) {
      canvas.drawCircle(point(d, 1), 3.5, Paint()..color = primary);
    }
  }

  @override
  bool shouldRepaint(_MemoryCurvePainter old) =>
      old.reviewDays != reviewDays || old.primary != primary;
}
