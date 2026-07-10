import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';

/// 返回永不发射数据也不关闭的流，用于触发读取超时。
class _IdleStreamClient extends http.BaseClient {
  int calls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest _) async {
    calls += 1;
    final controller = StreamController<List<int>>();
    // 不添加任何字节、不关闭 -> resp.stream.timeout 触发 TimeoutException。
    return http.StreamedResponse(controller.stream, 200);
  }

  @override
  void close() {}
}

const _config = OracleConfig(
  baseUrl: 'https://example.com',
  apiKey: 'test',
  model: 'm',
  retryBaseDelay: Duration.zero,
  connectTimeout: Duration(milliseconds: 50),
  readTimeout: Duration(milliseconds: 50),
);

Future<List<OracleEvent>> _commit(ProxyOracleClient client) =>
    client.commit(pngBase64: '', recentPages: [], catalog: []).toList();

void main() {
  group('ProxyOracleClient 错误与重试', () {
    test('401 直接失败且不重试', () async {
      var calls = 0;
      final client = ProxyOracleClient(
        config: _config,
        client: MockClient((_) async {
          calls += 1;
          return http.Response('', 401);
        }),
      );
      final events = await _commit(client);
      expect(calls, 1);
      expect(events, hasLength(1));
      expect(events.first, isA<ErrorEvent>());
      expect((events.first as ErrorEvent).code, 'auth');
    });

    test('403 同样不重试', () async {
      var calls = 0;
      final client = ProxyOracleClient(
        config: _config,
        client: MockClient((_) async {
          calls += 1;
          return http.Response('', 403);
        }),
      );
      final events = await _commit(client);
      expect(calls, 1);
      expect((events.first as ErrorEvent).code, 'auth');
    });

    test('5xx 重试到上限后 ErrorEvent', () async {
      var calls = 0;
      final client = ProxyOracleClient(
        config: _config,
        client: MockClient((_) async {
          calls += 1;
          return http.Response('', 503);
        }),
      );
      final events = await _commit(client);
      // 1 次首试 + 3 次重试 = 4 次请求。
      expect(calls, 4);
      expect(events, hasLength(1));
      expect((events.first as ErrorEvent).code, 'upstream');
    });

    test('读取超时 -> ErrorEvent(timeout)', () async {
      final client = _IdleStreamClient();
      final proxy = ProxyOracleClient(config: _config, client: client);
      final events = await _commit(proxy);
      expect(client.calls, 1); // 超时不在重试循环内
      expect(events, hasLength(1));
      expect((events.first as ErrorEvent).code, 'timeout');
    });

    test('200 且 SSE 正常 -> 透传事件', () async {
      const sse = 'event: ink\ndata: {"text":"好","lang":"zh"}\n\n'
          'event: done\ndata: {"usage":{"pages_left":9}}\n\n';
      final client = ProxyOracleClient(
        config: _config,
        client: MockClient(
          (_) async => http.Response.bytes(utf8.encode(sse), 200),
        ),
      );
      final events = await _commit(client);
      expect(events, hasLength(2));
      expect(events.first, const InkEvent(text: '好', lang: 'zh'));
      expect((events.last as DoneEvent).pagesLeft, 9);
    });
  });
}
