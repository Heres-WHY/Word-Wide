import 'word_label.dart';
import 'package:flutter/material.dart';

import 'workspace_page.dart';

import '../core/services.dart';
import '../data/models.dart';

/// 回收站：查看、恢复、彻底删除误删的单词。
class RecycleBinScreen extends StatefulWidget {
  const RecycleBinScreen({super.key});

  @override
  State<RecycleBinScreen> createState() => _RecycleBinScreenState();
}

class _RecycleBinScreenState extends State<RecycleBinScreen> {
  List<Word> _words = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final words = await AppServices.words.deletedWords();
    if (!mounted) return;
    setState(() {
      _words = words;
      _loading = false;
    });
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _restore(Word w) async {
    await AppServices.words.restoreWord(w.id);
    _toast('已恢复「${w.headword}」');
    _load();
  }

  Future<void> _permanentDelete(Word w) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('彻底删除'),
        content: Text('彻底删除「${w.headword}」？此操作不可恢复。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('彻底删除')),
        ],
      ),
    );
    if (ok != true) return;
    await AppServices.words.permanentlyDeleteWord(w.id);
    _toast('已彻底删除「${w.headword}」');
    _load();
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空回收站'),
        content: const Text('将彻底删除回收站里的所有单词，此操作不可恢复。确定吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('清空')),
        ],
      ),
    );
    if (ok != true) return;
    await AppServices.words.clearRecycleBin();
    _toast('已清空回收站');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return WorkspacePage(
      onResume: _load,
      area: WorkspaceArea.recycle,
      subtitle: '查看、恢复或永久删除已移除的单词',
      title: const Text('回收站'),
      actions: [
        if (_words.isNotEmpty)
          TextButton(
            onPressed: _clearAll,
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('清空回收站'),
          ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _words.isEmpty
              ? const WorkspaceEmpty(
                  icon: Icons.delete_outline,
                  title: '回收站是空的',
                  description: '删除的单词会暂存在这里，可以恢复词条及其已有资料。')
              : ListView.builder(
                  itemCount: _words.length,
                  itemBuilder: (context, i) {
                    final w = _words[i];
                    return workspaceRow(ListTile(
                      leading: const Icon(Icons.restore_from_trash),
                      title: WordLabel(w.headword, wordId: w.id),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                              onPressed: () => _restore(w),
                              child: const Text('恢复')),
                          TextButton(
                            onPressed: () => _permanentDelete(w),
                            child: const Text('彻底删除',
                                style: TextStyle(color: Colors.red)),
                          ),
                        ],
                      ),
                    ));
                  },
                ),
    );
  }
}
