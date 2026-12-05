import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/services.dart';
import '../data/models.dart';

Future<void> exportMarkdownToFolder(
    BuildContext context, List<Word> words) async {
  if (words.isEmpty) return;
  try {
    final zip = kIsWeb
        ? true
        : await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('导出 Markdown'),
              content: Text('导出 ${words.length} 个词条。'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消')),
                TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('ZIP 压缩包')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('文件夹')),
              ],
            ),
          );
    if (zip == null || !context.mounted) return;
    if (zip) {
      final files = await AppServices.markdown.exportBatch(words);
      final archive = Archive();
      for (final file in files.entries) {
        final data = utf8.encode(file.value);
        archive.addFile(ArchiveFile(file.key, data.length, data));
      }
      final compressed = ZipEncoder().encode(archive);
      if (compressed == null) throw StateError('生成 ZIP 失败');
      final uri = await FilePicker.saveFile(
        fileName: 'english_vocab_${DateTime.now().millisecondsSinceEpoch}.zip',
        bytes: Uint8List.fromList(compressed),
        mimeType: 'application/zip',
        dialogTitle: '保存 Markdown ZIP',
      );
      if ((kIsWeb || uri != null) && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(kIsWeb ? '已发起 Markdown 压缩包下载' : '已导出到：$uri')));
      }
      return;
    }
    final folder =
        await FilePicker.getDirectoryPath(dialogTitle: '选择 Markdown 导出文件夹');
    if (folder == null || !context.mounted) return;
    final files = await AppServices.markdown.exportBatch(words);
    final output = Directory(p.join(folder,
        'english_vocab_export_${DateTime.now().microsecondsSinceEpoch}'));
    await output.create();
    for (final file in files.entries) {
      await File(p.join(output.path, file.key)).writeAsString(file.value);
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('已导出 ${files.length} 个 Markdown 文件到：${output.path}'),
      ));
    }
  } catch (error) {
    if (context.mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Markdown 导出失败：$error')),
      );
  }
}
