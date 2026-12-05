import 'dart:io';

import 'sync_transport.dart';

/// 目录传输层：将同步文件读写到本地目录。
/// 该目录可以是 Syncthing 同步目录、云盘挂载目录，或本地临时目录用于测试。
class DirectoryTransport extends SyncTransport {
  final Directory dir;
  DirectoryTransport(String path) : dir = Directory(path);

  @override
  Future<List<String>> listFiles() async {
    if (!await dir.exists()) return const [];
    return dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .map((f) => f.uri.pathSegments.last)
        .toList();
  }

  @override
  Future<String> read(String name) async {
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    return f.readAsString();
  }

  @override
  Future<void> write(String name, String content) async {
    await dir.create(recursive: true);
    await File('${dir.path}${Platform.pathSeparator}$name').writeAsString(content);
  }

  @override
  Future<void> delete(String name) async {
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    if (await f.exists()) await f.delete();
  }
}
