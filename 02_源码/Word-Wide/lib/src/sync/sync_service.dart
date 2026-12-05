import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'sync_engine.dart';
import 'transports/sync_transport.dart';
import 'transports/webdav_transport.dart';

/// 同步状态。
enum SyncStatus { idle, syncing, success, error, notConfigured }

/// 传输层工厂：根据配置创建传输层（便于测试注入假实现）。
typedef SyncTransportFactory = SyncTransport Function(
    String url, String user, String pass);

/// 同步服务：管理 WebDAV 凭据（存本地库、密码混淆）、执行同步（自动重试）、记录状态。
class SyncService extends ChangeNotifier {
  final Database db;
  final String deviceId;
  final SyncTransportFactory? _transportFactory;

  SyncService({
    required this.db,
    required this.deviceId,
    SyncTransportFactory? transportFactory,
  }) : _transportFactory = transportFactory;

  SyncStatus status = SyncStatus.idle;
  DateTime? lastSyncAt;
  String? lastError;

  static const _kUrl = 'sync_webdav_url';
  static const _kUser = 'sync_webdav_user';
  static const _kPass = 'sync_webdav_pass';

  // ---- 凭据存取（URL/账号明文存库，密码用设备 ID 混淆）----

  String _xor(String s, String key) {
    final kb = utf8.encode(key);
    final sb = utf8.encode(s);
    final out =
        List<int>.generate(sb.length, (i) => sb[i] ^ kb[i % kb.length]);
    return base64Encode(out);
  }

  String _unxor(String encoded, String key) {
    final bytes = base64Decode(encoded);
    final kb = utf8.encode(key);
    final out =
        List<int>.generate(bytes.length, (i) => bytes[i] ^ kb[i % kb.length]);
    return utf8.decode(out);
  }

  Future<String?> _get(String key) async {
    final rows = await db.query('user_settings',
        where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> _set(String key, String value) => db.insert('user_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> _del(String key) =>
      db.delete('user_settings', where: 'key = ?', whereArgs: [key]);

  Future<bool> isConfigured() async {
    final url = await _get(_kUrl);
    return url != null && url.isNotEmpty;
  }

  Future<(String, String, String)?> loadConfig() async {
    final url = await _get(_kUrl);
    final user = await _get(_kUser);
    final passEnc = await _get(_kPass);
    if (url == null || url.isEmpty || user == null || passEnc == null) {
      return null;
    }
    return (url, user, _unxor(passEnc, deviceId));
  }

  Future<void> saveConfig(String url, String user, String pass) async {
    await _set(_kUrl, url.trim());
    await _set(_kUser, user.trim());
    await _set(_kPass, _xor(pass, deviceId));
    notifyListeners();
  }

  Future<void> clearConfig() async {
    await _del(_kUrl);
    await _del(_kUser);
    await _del(_kPass);
    notifyListeners();
  }

  String get lastSyncText => lastSyncAt == null ? '' : _fmt(lastSyncAt!);

  static String _fmt(DateTime t) =>
      '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}';

  static String _two(int n) => n.toString().padLeft(2, '0');

  // ---- 同步 ----

  /// 执行一次完整同步（先拉取远端、再推送本地），失败自动重试。
  Future<void> sync() async {
    final cfg = await loadConfig();
    if (cfg == null) {
      status = SyncStatus.notConfigured;
      lastError = '尚未配置 WebDAV';
      notifyListeners();
      return;
    }
    final (url, user, pass) = cfg;
    status = SyncStatus.syncing;
    lastError = null;
    notifyListeners();

    final transport = _transportFactory != null
        ? _transportFactory!(url, user, pass)
        : WebDAVTransport(baseUrl: url, username: user, password: pass);
    final engine =
        SyncEngine(db: db, deviceId: deviceId, transport: transport);

    Object? lastErr;
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          await engine.pull(); // 拉取远端改动并合并
          await engine.push(); // 推送本地改动
          status = SyncStatus.success;
          lastSyncAt = DateTime.now();
          lastError = null;
          notifyListeners();
          return;
        } catch (e) {
          lastErr = e;
          if (attempt < 2) {
            await Future.delayed(Duration(seconds: 2 * (attempt + 1)));
          }
        }
      }
      status = SyncStatus.error;
      lastError = '同步失败：$lastErr';
      notifyListeners();
    } finally {
      transport.dispose();
    }
  }
}
