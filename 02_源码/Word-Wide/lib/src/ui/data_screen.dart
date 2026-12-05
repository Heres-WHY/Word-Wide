import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'workspace_page.dart';

import '../core/services.dart';
import '../import_export/markdown_importer.dart';
import 'markdown_export_action.dart';

/// 数据与备份：JSON 完整备份 / 恢复、Markdown 导出。
class DataScreen extends StatefulWidget {
  const DataScreen({super.key});

  @override
  State<DataScreen> createState() => _DataScreenState();
}

class _DataScreenState extends State<DataScreen> {
  bool _busy = false;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _openDataDirectory() async {
    try {
      await Process.start('explorer.exe', [p.dirname(AppServices.db.path)]);
    } catch (error) {
      _toast('无法打开数据文件夹：$error');
    }
  }

  Future<void> _chooseBackupFolder() async {
    try {
      final folder = await FilePicker.getDirectoryPath(dialogTitle: '选择备份位置');
      if (folder == null || !mounted) return;
      await AppServices.backup.setBackupParent(folder);
      AppServices.refreshBackupStatus();
      if (mounted) setState(() {});
    } catch (error) {
      _toast('更改备份位置失败：$error');
    }
  }

  Future<void> _configureBackup() async {
    final settings = await AppServices.backup.schedule();
    if (!mounted) return;
    var interval = settings.interval;
    var retention = settings.retention;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('自动备份设置'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<int>(
            initialValue: interval,
            decoration: const InputDecoration(labelText: '启动时检查频率'),
            items: const [
              DropdownMenuItem(value: 1, child: Text('每天')),
              DropdownMenuItem(value: 7, child: Text('每周')),
              DropdownMenuItem(value: 0, child: Text('关闭')),
            ],
            onChanged: (value) => interval = value!,
          ),
          DropdownButtonFormField<int>(
            initialValue: retention,
            decoration: const InputDecoration(labelText: '自动备份保留期'),
            items: [
              for (final days in [14, 30, 90])
                DropdownMenuItem(value: days, child: Text('$days 天')),
            ],
            onChanged: (value) => retention = value!,
          ),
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
    await AppServices.backup.setSchedule(interval, retention);
    AppServices.refreshBackupStatus();
    if (mounted) setState(() {});
  }

  Future<void> _backup() async {
    setState(() => _busy = true);
    try {
      final json = await AppServices.backup.exportJson();
      final bytes = Uint8List.fromList(utf8.encode(json));
      final uri = await FilePicker.saveFile(
        fileName:
            'english_vocab_backup_${DateTime.now().millisecondsSinceEpoch}.json',
        bytes: bytes,
        mimeType: 'application/json',
        dialogTitle: '保存备份文件',
      );
      if (kIsWeb) {
        _toast('已发起备份文件下载');
      } else if (uri == null) {
        _toast('已取消备份');
      } else {
        _toast('已备份到：$uri');
      }
    } catch (e) {
      _toast('备份失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      dialogTitle: '选择备份文件',
    );
    if (result.isEmpty) return;
    final String json;
    try {
      json = utf8.decode(await result.first.readAsBytes());
    } catch (e) {
      _toast('无法读取所选文件：$e');
      return;
    }

    final Map<String, int> preview;
    final ({int version, DateTime? createdAt}) metadata;
    try {
      preview = await AppServices.backup.preview(json);
      metadata = AppServices.backup.metadata(json);
    } catch (e) {
      _toast('不是有效的备份文件：$e');
      return;
    }
    final wordCount = preview['word'] ?? 0;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认恢复'),
        content: Text(
          '备份版本 ${metadata.version} · ${metadata.createdAt?.toLocal().toString().split('.').first ?? '日期未知'}\n'
          '$wordCount 个单词、${preview['review_event'] ?? 0} 条学习记录、${preview['word_family'] ?? 0} 个词族。\n'
          '恢复前会自动保存当前词库的备份。是否继续？',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('恢复')),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _busy = true);
    try {
      final safety =
          await AppServices.backup.writeLocalBackup('before_restore');
      await AppServices.backup.restore(json);
      _toast('已恢复 $wordCount 个单词。恢复前备份：${safety.path}');
    } catch (e) {
      _toast('恢复失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportMarkdown() async {
    final words = await AppServices.words.list();
    if (mounted) await exportMarkdownToFolder(context, words);
  }

  Future<void> _importMarkdownFolder() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final folder =
          await FilePicker.getDirectoryPath(dialogTitle: '选择 Markdown 笔记文件夹');
      if (folder == null || !mounted) return;
      final documents = <MarkdownDocument>[];
      final errors = <String>[];
      await for (final entity
          in Directory(folder).list(recursive: true, followLinks: false)) {
        if (entity is! File || !entity.path.toLowerCase().endsWith('.md'))
          continue;
        if (documents.length + errors.length >= 2000) {
          throw const FormatException('单次最多导入 2000 个文件，请分批选择子文件夹');
        }
        try {
          if (await entity.length() > 2 * 1024 * 1024)
            throw const FormatException('文件超过 2 MB');
          documents.add(MarkdownDocument.parse(
              p.relative(entity.path, from: folder),
              await entity.readAsString()));
        } catch (error) {
          errors.add('${p.basename(entity.path)}: $error');
        }
      }
      if (!mounted) return;
      if (documents.isEmpty) {
        _toast('没有可导入的 Markdown 文件。${errors.take(3).join('；')}');
        return;
      }
      final approved = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: Text('导入 ${documents.length} 篇笔记'),
                  content: SizedBox(
                      width: 520,
                      child: SingleChildScrollView(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            const Text(
                                '将加入“我的词库”。同词笔记追加保留，完全相同的内容跳过；不会覆盖已有笔记。简单 YAML 可识别 word、meaning、pos、tags，其他元数据和双链保留为原文。'),
                            const SizedBox(height: 12),
                            for (final doc in documents.take(20))
                              ListTile(
                                  title: Text(doc.word),
                                  subtitle: Text(
                                      '${doc.filename} · ${doc.markdown.length} 字符')),
                            if (documents.length > 20)
                              Text('另有 ${documents.length - 20} 篇'),
                            if (errors.isNotEmpty)
                              Text('读取时跳过 ${errors.length} 个文件'),
                          ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('确认导入')),
                  ]));
      if (approved != true || !mounted) return;
      final result =
          await MarkdownImporter(AppServices.words, AppServices.wordbooks)
              .import(documents);
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
                  title: const Text('笔记导入结果'),
                  content: SingleChildScrollView(
                      child: SelectableText([
                    '新增 ${result.added}，追加 ${result.existing}，重复跳过 ${result.skipped}，失败 ${result.errors.length + errors.length}',
                    ...errors,
                    ...result.errors,
                  ].join('\n'))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('关闭'))
                  ]));
    } catch (error) {
      _toast('笔记导入失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return WorkspacePage(
      area: WorkspaceArea.data,
      subtitle: '管理本地数据、备份与导出',
      title: const Text('数据与备份'),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (!kIsWeb && Platform.isWindows)
                  _card(
                    icon: Icons.folder_open,
                    title: '本地数据库',
                    desc: AppServices.db.path,
                    button: '打开数据文件夹',
                    onPressed: _openDataDirectory,
                  ),
                if (!kIsWeb)
                  FutureBuilder<String>(
                    future: AppServices.dailyBackupStatus,
                    builder: (context, snapshot) => Card(
                        child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(snapshot.data ?? '正在检查自动备份…',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            SelectableText(
                                AppServices.backup.backupDirectory.path),
                            Wrap(spacing: 12, children: [
                              TextButton.icon(
                                  onPressed: _chooseBackupFolder,
                                  icon: const Icon(Icons.folder_open),
                                  label: const Text('更改位置')),
                              TextButton.icon(
                                  onPressed: _configureBackup,
                                  icon: const Icon(Icons.tune),
                                  label: const Text('自动备份设置')),
                            ]),
                          ]),
                    )),
                  ),
                WorkspaceGrid(children: [
                  _card(
                    icon: Icons.save_alt,
                    title: 'JSON 完整备份',
                    desc: '导出全部数据（单词、笔记、学习记录、标签等）为一个 .json 文件，可随时恢复。',
                    button: '备份数据',
                    onPressed: _backup,
                  ),
                  _card(
                    icon: Icons.restore,
                    title: '恢复备份',
                    desc: kIsWeb
                        ? '请在 Windows 版恢复备份，以便在覆盖数据前保存本地副本。'
                        : '从之前备份的 .json 文件恢复全部数据（会覆盖当前数据）。',
                    button: '恢复数据',
                    onPressed: kIsWeb ? null : _restore,
                  ),
                  if (!kIsWeb)
                    _card(
                      icon: Icons.note_add_outlined,
                      title: 'Markdown 笔记导入',
                      desc: '从文件夹批量收集个人笔记，预览后追加到词库，保留原文和双链。',
                      button: '导入笔记文件夹',
                      onPressed: _importMarkdownFolder,
                    ),
                  _card(
                    icon: Icons.description,
                    title: 'Markdown 导出',
                    desc: kIsWeb
                        ? '下载 ZIP 压缩包，每个单词对应一个 Markdown 文件。'
                        : '把每个单词导出为独立的 Markdown 文件（含释义、笔记、例句、标签）。',
                    button: '导出 Markdown',
                    onPressed: _exportMarkdown,
                  ),
                ]),
              ],
            ),
    );
  }

  Widget _card({
    required IconData icon,
    required String title,
    required String desc,
    required String button,
    required VoidCallback? onPressed,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
            ]),
            const SizedBox(height: 8),
            Text(desc),
            const SizedBox(height: 12),
            FilledButton.icon(
                onPressed: onPressed,
                icon: const Icon(Icons.play_arrow),
                label: Text(button)),
          ],
        ),
      ),
    );
  }
}
