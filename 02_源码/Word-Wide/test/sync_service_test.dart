import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/sync/sync_service.dart';
import 'package:english_vocab/src/sync/transports/sync_transport.dart';

import 'test_db.dart';

/// 内存版传输层，可注入一次性失败。
class _FakeTransport extends SyncTransport {
  final Map<String, String> files = {};
  bool failOnce = false;

  void _maybeFail() {
    if (failOnce) {
      failOnce = false;
      throw Exception('network error');
    }
  }

  @override
  Future<List<String>> listFiles() async {
    _maybeFail();
    return files.keys.toList();
  }

  @override
  Future<String> read(String name) async {
    _maybeFail();
    return files[name]!;
  }

  @override
  Future<void> write(String name, String content) async {
    _maybeFail();
    files[name] = content;
  }

  @override
  Future<void> delete(String name) async {
    files.remove(name);
  }
}

void main() {
  test('SyncService：未配置时状态为 notConfigured', () async {
    final db = await newTestDb();
    final service = SyncService(db: db, deviceId: 'devA');
    await service.sync();
    expect(service.status, SyncStatus.notConfigured);
  });

  test('SyncService：配置后同步成功并记录时间', () async {
    final db = await newTestDb();
    final transport = _FakeTransport();
    final service = SyncService(
        db: db,
        deviceId: 'devA',
        transportFactory: (url, user, pass) => transport);
    await service.saveConfig('https://x/dav/', 'u', 'p');
    await service.sync();
    expect(service.status, SyncStatus.success);
    expect(service.lastSyncAt, isNotNull);
  });

  test('SyncService：凭据保存后可正确还原（密码混淆）', () async {
    final db = await newTestDb();
    final service = SyncService(db: db, deviceId: 'devA');
    await service.saveConfig('https://x/dav/', 'user@example.com', 'secret123');
    final cfg = await service.loadConfig();
    expect(cfg, isNotNull);
    expect(cfg!.$1, 'https://x/dav/');
    expect(cfg.$2, 'user@example.com');
    expect(cfg.$3, 'secret123'); // 密码正确还原
  });

  test('SyncService：首次失败自动重试后成功', () async {
    final db = await newTestDb();
    final transport = _FakeTransport()..failOnce = true;
    final service = SyncService(
        db: db,
        deviceId: 'devA',
        transportFactory: (url, user, pass) => transport);
    await service.saveConfig('https://x/dav/', 'u', 'p');
    await service.sync();
    expect(service.status, SyncStatus.success);
  });
}
