import 'dart:convert';

import 'package:http/http.dart' as http;

import 'sync_transport.dart';

/// WebDAV 传输层：把同步文件读写到任意支持 WebDAV 的服务（坚果云、自建 NAS 等）。
/// 通过实现 [SyncTransport] 接口，与目录传输层可互换，不绑定具体服务商。
class WebDAVTransport extends SyncTransport {
  final String baseUrl; // 以 / 结尾的目录地址
  final String username;
  final String password;
  final http.Client _client;

  WebDAVTransport({
    required this.baseUrl,
    required this.username,
    required this.password,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> get _headers => {
        'Authorization':
            'Basic ${base64Encode(utf8.encode('$username:$password'))}',
      };

  String _dir() => baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';

  Uri _uri(String name) => Uri.parse('${_dir()}${Uri.encodeComponent(name)}');

  @override
  Future<List<String>> listFiles() async {
    final req = http.Request('PROPFIND', Uri.parse(_dir()));
    req.headers.addAll(_headers);
    req.headers['Depth'] = '1';
    final resp = await http.Response.fromStream(await _client.send(req));
    if (resp.statusCode != 207 && resp.statusCode != 200) {
      throw Exception('WebDAV 列表请求失败（${resp.statusCode}）');
    }
    return _parseFilenames(resp.body);
  }

  @override
  Future<String> read(String name) async {
    final resp = await _client.get(_uri(name), headers: _headers);
    if (resp.statusCode == 200) return resp.body;
    throw Exception('WebDAV 读取失败（${resp.statusCode}）');
  }

  @override
  Future<void> write(String name, String content) async {
    final resp =
        await _client.put(_uri(name), headers: _headers, body: content);
    if (resp.statusCode != 200 &&
        resp.statusCode != 201 &&
        resp.statusCode != 204) {
      throw Exception('WebDAV 写入失败（${resp.statusCode}）');
    }
  }

  @override
  Future<void> delete(String name) async {
    final resp = await _client.delete(_uri(name), headers: _headers);
    if (resp.statusCode != 200 &&
        resp.statusCode != 204 &&
        resp.statusCode != 404) {
      throw Exception('WebDAV 删除失败（${resp.statusCode}）');
    }
  }

  /// 从 PROPFIND 返回的 XML 中提取 .json 文件名。
  List<String> _parseFilenames(String xml) {
    final names = <String>{};
    final hrefRe = RegExp(r'<[^>]*href>([^<]+)</[^>]*href>');
    for (final m in hrefRe.allMatches(xml)) {
      var href = m.group(1)!.trim();
      href = Uri.decodeComponent(href.split('/').last);
      if (href.isNotEmpty && href.endsWith('.json')) {
        names.add(href);
      }
    }
    return names.toList();
  }

  void dispose() => _client.close();
}
