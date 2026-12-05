import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:english_vocab/src/sync/transports/webdav_transport.dart';

void main() {
  test('WebDAVTransport：PROPFIND 列文件并解析 href', () async {
    final mock = MockClient((req) async {
      expect(req.method, 'PROPFIND');
      expect(req.headers['Depth'], '1');
      expect(req.headers['Authorization'],
          'Basic ${base64Encode(utf8.encode('u:p'))}');
      return http.Response(
        '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'
        '<d:response><d:href>/dav/x/ops_devA.json</d:href></d:response>'
        '<d:response><d:href>/dav/x/ops_devB.json</d:href></d:response>'
        '</d:multistatus>',
        207,
      );
    });
    final t = WebDAVTransport(
        baseUrl: 'https://example.com/dav/x/',
        username: 'u',
        password: 'p',
        client: mock);
    final files = await t.listFiles();
    expect(files.toSet(), {'ops_devA.json', 'ops_devB.json'});
    t.dispose();
  });

  test('WebDAVTransport：写入 PUT / 读取 GET / 删除 DELETE', () async {
    final calls = <String>[];
    final mock = MockClient((req) async {
      calls.add(req.method);
      if (req.method == 'PUT') {
        expect(req.body, 'content');
        return http.Response('', 201);
      }
      if (req.method == 'GET') return http.Response('content', 200);
      if (req.method == 'DELETE') return http.Response('', 204);
      return http.Response('', 200);
    });
    final t = WebDAVTransport(
        baseUrl: 'https://example.com/dav/x/',
        username: 'u',
        password: 'p',
        client: mock);
    await t.write('ops_a.json', 'content');
    expect(await t.read('ops_a.json'), 'content');
    await t.delete('ops_a.json');
    expect(calls, ['PUT', 'GET', 'DELETE']);
    t.dispose();
  });
}
