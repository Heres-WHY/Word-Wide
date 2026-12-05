/// 同步传输层接口。实现可插拔：目录（本地/网盘挂载）、WebDAV、Syncthing 目录等。
/// 传输的是“应用设计的同步数据文件”（操作日志 + 快照），禁止直接同步活动 SQLite 库。
abstract class SyncTransport {
  Future<List<String>> listFiles();
  Future<String> read(String name);
  Future<void> write(String name, String content);
  Future<void> delete(String name);

  /// 释放资源（可选实现，默认空操作）。
  void dispose() {}
}

class SyncFile {
  final String name;
  final String content;
  const SyncFile(this.name, this.content);
}
