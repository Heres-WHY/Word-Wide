import 'word_label.dart';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'workspace_page.dart';

import '../core/services.dart';

class QuizHistoryScreen extends StatefulWidget {
  const QuizHistoryScreen({super.key});

  @override
  State<QuizHistoryScreen> createState() => _QuizHistoryScreenState();
}

class _QuizHistoryScreenState extends State<QuizHistoryScreen> {
  late final _sessions = AppServices.db.query(
    'quiz_session',
    where: 'total > 0',
    orderBy: 'started_at DESC',
    limit: 100,
  );

  String _option(Object? json, Object? id) {
    if (json is! String) return '—';
    try {
      final options = jsonDecode(json);
      if (options is List) {
        for (final option in options.whereType<Map>()) {
          if (option['id'] == id) return option['text']?.toString() ?? '—';
        }
      }
    } on FormatException {
      return '—';
    }
    return '—';
  }

  Future<void> _open(String sessionId) async {
    final rows = await AppServices.db.rawQuery('''
      SELECT a.*, w.headword FROM quiz_attempt a LEFT JOIN word w ON w.id = a.word_id
      WHERE a.session_id = ? ORDER BY a.answered_at ASC
    ''', [sessionId]);
    if (!mounted) return;
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (context) => WorkspacePage(
                  area: WorkspaceArea.study,
                  subtitle: '逐题查看作答和正确答案',
                  title: const Text('答题明细'),
                  body: ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      final chosen =
                          _option(row['options_json'], row['selected_id']);
                      final correct =
                          _option(row['options_json'], row['correct_id']);
                      return workspaceRow(ListTile(
                        leading: Icon(
                            row['is_correct'] == 1 ? Icons.check : Icons.close),
                        title: WordLabel(row['headword']?.toString() ?? '已删除词条',
                            wordId: row['word_id'] as String),
                        subtitle: Text('所选：$chosen\n答案：$correct'),
                      ));
                    },
                  ),
                )));
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
        area: WorkspaceArea.study,
        subtitle: '回顾以往的检测结果',
        title: const Text('检测历史'),
        body: FutureBuilder(
          future: _sessions,
          builder: (context, snapshot) {
            if (snapshot.hasError)
              return Center(child: Text('读取检测历史失败：${snapshot.error}'));
            final rows = snapshot.data;
            if (rows == null)
              return const Center(child: CircularProgressIndicator());
            if (rows.isEmpty) return const Center(child: Text('暂无可查看明细的检测记录'));
            return ListView.builder(
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                final timestamp = DateTime.fromMillisecondsSinceEpoch(
                    row['started_at'] as int);
                return workspaceRow(ListTile(
                  title: Text(timestamp.toLocal().toString().split('.').first),
                  subtitle: Text('答对 ${row['correct']}/${row['total']} · '
                      '${row['finished_at'] == null ? '未完成' : '已完成'}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(row['id'] as String),
                ));
              },
            );
          },
        ),
      );
}
