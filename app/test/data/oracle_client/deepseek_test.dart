/// DeepSeekOracleClient 测试。
///
/// 验证请求头、请求体、SSE 解析、错误/重试/超时、无 key 降级。
/// 全部测试使用 mock HTTP 客户端，不访问真实网络。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moling_app/core/models/spirit_stroke.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/deepseek_oracle_client.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';
import 'package:moling_app/data/oracle_client/oracle_events.dart';
import 'package:moling_app/di.dart';

/// 默认配置（测试用，含假 key）。
const _config = OracleConfig(
  baseUrl: 'https://api.deepseek.com',
  apiKey: 'test-deepseek-key',
  model: 'deepseek-v4-pro',
  retryBaseDelay: Duration.zero,
  connectTimeout: Duration(milliseconds: 100),
  readTimeout: Duration(milliseconds: 100),
);

/// 永不发射数据也不关闭的流，用于触发读取超时。
class _IdleStreamClient extends http.BaseClient {
  int calls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest _) async {
    calls += 1;
    final controller = StreamController<List<int>>();
    return http.StreamedResponse(controller.stream, 200);
  }

  @override
  void close() {}
}

/// 请求捕获器：拦截请求供断言。
class _RequestCatcher extends http.BaseClient {
  _RequestCatcher(this.handler);

  final void Function(http.BaseRequest) handler;
  int calls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls += 1;
    handler(request);
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode('data: [DONE]\n\n')),
      200,
    );
  }

  @override
  void close() {}
}

Future<List<OracleEvent>> _commit(DeepSeekOracleClient client) =>
    client
        .commit(
          pngBase64: 'fake-base64',
          recentPages: const <MemoryPage>[],
          catalog: const <MemoryCatalogItem>[],
        )
        .toList();

void main() {
  group('DeepSeekOracleClient', () {
    test('请求头含 Authorization Bearer', () async {
      var authHeader = '';
      final client = DeepSeekOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          authHeader = req.headers['Authorization'] ??
              req.headers['authorization'] ??
              '';
        }),
      );
      await _commit(client);
      expect(authHeader, 'Bearer test-deepseek-key');
    });

    test('请求头 Content-Type 为 application/json', () async {
      var contentType = '';
      final client = DeepSeekOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          contentType =
              req.headers['Content-Type'] ?? req.headers['content-type'] ?? '';
        }),
      );
      await _commit(client);
      expect(contentType, 'application/json');
    });

    test('POST 目标为 /v1/chat/completions', () async {
      Uri? capturedUri;
      final client = DeepSeekOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          capturedUri = req.url;
        }),
      );
      await _commit(client);
      expect(capturedUri?.path, '/v1/chat/completions');
      expect(capturedUri?.host, 'api.deepseek.com');
    });

    test('请求体包含 model, stream, messages', () async {
      Map<String, dynamic>? body;
      final client = DeepSeekOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          if (req is http.Request) {
            body = jsonDecode(req.body) as Map<String, dynamic>;
          }
        }),
      );
      await _commit(client);
      expect(body, isNotNull);
      expect(body!['model'] as String, 'deepseek-v4-pro');
      expect(body!['stream'] as bool, true);
      expect(body!['messages'] as List<dynamic>, isA<List<dynamic>>());
    });

    test('请求体 messages 含 system 提示词与 user 消息', () async {
      Map<String, dynamic>? body;
      final client = DeepSeekOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          if (req is http.Request) {
            body = jsonDecode(req.body) as Map<String, dynamic>;
          }
        }),
      );
      await _commit(client);
      final messages = body!['messages'] as List<dynamic>;
      expect(
          (messages.first as Map<String, dynamic>)['role'] as String, 'system');
      expect(
          (messages.last as Map<String, dynamic>)['role'] as String, 'user');
      expect(
          (messages.last as Map<String, dynamic>)['content'] as List<dynamic>,
          isA<List<dynamic>>());
    });

    test('请求体 user 消息含图片 base64 数据', () async {
      Map<String, dynamic>? body;
      final client = DeepSeekOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          if (req is http.Request) {
            body = jsonDecode(req.body) as Map<String, dynamic>;
          }
        }),
      );
      await _commit(client);
      final messages = body!['messages'] as List<dynamic>;
      final userContent =
          (messages.last as Map<String, dynamic>)['content'] as List<dynamic>;
      final imagePart = userContent.firstWhere(
        (p) => (p as Map<String, dynamic>)['type'] == 'image_url',
      ) as Map<String, dynamic>;
      expect(
        (imagePart['image_url'] as Map<String, dynamic>)['url'] as String,
        startsWith('data:image/png;base64,fake-base64'),
      );
    });

    test('请求体含 max_tokens 参数', () async {
      Map<String, dynamic>? body;
      final client = DeepSeekOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          if (req is http.Request) {
            body = jsonDecode(req.body) as Map<String, dynamic>;
          }
        }),
      );
      await _commit(client);
      expect(body!['max_tokens'] as int, 2000);
    });

    test('SSE [DONE] 正常解析为 DoneEvent', () async {
      const sse = 'data: {"choices":[{"delta":{"content":"今天天气很好。"}}]}\n\n'
          'data: [DONE]\n\n';
      final client = DeepSeekOracleClient(
        config: _config,
        client: MockClient(
            (_) async => http.Response.bytes(utf8.encode(sse), 200)),
      );
      final events = await _commit(client);
      expect(events, hasLength(2));
      expect(events[0], const InkEvent(text: '今天天气很好。', lang: 'zh-CN'));
      expect(events[1], isA<DoneEvent>());
    });

    test('SSE 多句累积 + [DONE] 正确切分', () async {
      // 句间须有空白才能触发 _sentenceCut 切分
      // 末句在 [DONE] flush 时被完整消费
      const sse =
          'data: {"choices":[{"delta":{"content":"今天天气很好。 明天也会"}}]}\n\n'
          'data: {"choices":[{"delta":{"content":"好"}}]}\n\n'
          'data: [DONE]\n\n';
      final client = DeepSeekOracleClient(
        config: _config,
        client: MockClient(
            (_) async => http.Response.bytes(utf8.encode(sse), 200)),
      );
      final events = await _commit(client);
      expect(events, hasLength(3));
      expect(events[0], const InkEvent(text: '今天天气很好。', lang: 'zh-CN'));
      expect(events[1], const InkEvent(text: '明天也会好', lang: 'zh-CN'));
      expect(events[2], isA<DoneEvent>());
    });

    test('401 直接失败为 ErrorEvent 且不重试', () async {
      var calls = 0;
      final client = DeepSeekOracleClient(
        config: _config,
        client: MockClient((_) async {
          calls += 1;
          return http.Response('', 401);
        }),
      );
      final events = await _commit(client);
      expect(calls, 1);
      expect(events, hasLength(1));
      expect((events.first as ErrorEvent).code, 'auth');
    });

    test('403 同样不重试', () async {
      var calls = 0;
      final client = DeepSeekOracleClient(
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

    test('5xx 重试到上限后返回 ErrorEvent', () async {
      var calls = 0;
      final client = DeepSeekOracleClient(
        config: _config,
        client: MockClient((_) async {
          calls += 1;
          return http.Response('', 503);
        }),
      );
      final events = await _commit(client);
      expect(calls, 4);
      expect(events, hasLength(1));
      expect((events.first as ErrorEvent).code, 'upstream');
    });

    test('读取超时返回 ErrorEvent(timeout)', () async {
      final idleClient = _IdleStreamClient();
      final client = DeepSeekOracleClient(
        config: _config,
        client: idleClient,
      );
      final events = await _commit(client);
      expect(idleClient.calls, 1);
      expect(events, hasLength(1));
      expect((events.first as ErrorEvent).code, 'timeout');
    });

    test('连接超时返回 ErrorEvent(timeout)', () async {
      const timeoutConfig = OracleConfig(
        baseUrl: 'https://api.deepseek.com',
        apiKey: 'test-key',
        model: 'deepseek-v4-pro',
        connectTimeout: Duration(milliseconds: 1),
        retryBaseDelay: Duration.zero,
      );
      final client = DeepSeekOracleClient(
        config: timeoutConfig,
        client: MockClient((_) async {
          await Future<void>.delayed(const Duration(seconds: 10));
          return http.Response('', 200);
        }),
      );
      final events = await _commit(client);
      expect(events, hasLength(1));
      expect((events.first as ErrorEvent).code, 'timeout');
    }, timeout: const Timeout(Duration(seconds: 5)));

    test('可配置 baseUrl', () async {
      const customConfig = OracleConfig(
        baseUrl: 'https://custom.deepseek.example.com',
        apiKey: 'key',
        model: 'deepseek-v4-pro',
        retryBaseDelay: Duration.zero,
      );
      Uri? capturedUri;
      final client = DeepSeekOracleClient(
        config: customConfig,
        client: _RequestCatcher((req) {
          capturedUri = req.url;
        }),
      );
      await _commit(client);
      expect(capturedUri?.host, 'custom.deepseek.example.com');
    });

    test('可配置 model', () async {
      const customConfig = OracleConfig(
        baseUrl: 'https://api.deepseek.com',
        apiKey: 'key',
        model: 'deepseek-reasoner',
        retryBaseDelay: Duration.zero,
      );
      Map<String, dynamic>? body;
      final client = DeepSeekOracleClient(
        config: customConfig,
        client: _RequestCatcher((req) {
          if (req is http.Request) {
            body = jsonDecode(req.body) as Map<String, dynamic>;
          }
        }),
      );
      await _commit(client);
      expect(body!['model'] as String, 'deepseek-reasoner');
    });

    test('含 recentPages 时 messages 含历史', () async {
      Map<String, dynamic>? body;
      final client = DeepSeekOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          if (req is http.Request) {
            body = jsonDecode(req.body) as Map<String, dynamic>;
          }
        }),
      );
      final now = DateTime(2026, 7, 13);
      await client
          .commit(
            pngBase64: 'b64',
            recentPages: <MemoryPage>[
              MemoryPage(
                id: 'p1',
                createdAt: now,
                transcript: '今天下雨',
                reply: '是啊，下雨了。',
                strokes: const <Stroke>[],
                spirit: const <SpiritStroke>[],
              ),
            ],
            catalog: const <MemoryCatalogItem>[
              MemoryCatalogItem(
                number: 1,
                dateGist: '2026-07-13',
                summary: '下雨',
                pageId: 'p1',
              ),
            ],
          )
          .toList();
      final messages = body!['messages'] as List<dynamic>;
      expect(
        (messages[1] as Map<String, dynamic>)['role'] as String,
        'user',
      );
      expect(
        (messages[1] as Map<String, dynamic>)['content'] as String,
        contains('今天下雨'),
      );
      expect(
        (messages[2] as Map<String, dynamic>)['role'] as String,
        'assistant',
      );
      expect(
        (messages[2] as Map<String, dynamic>)['content'] as String,
        '是啊，下雨了。',
      );
    });
  });

  group('deepSeekConfigFromDefine', () {
    test('默认返回 deepseek-v4-pro', () {
      // 本地 key 文件提供 key 时，返回有效配置
      final config = deepSeekConfigFromDefine();
      expect(config, isNotNull);
      expect(config!.model, 'deepseek-v4-pro');
      expect(config.baseUrl, 'https://api.deepseek.com');
    });

    test('默认 key 不为空', () {
      final config = deepSeekConfigFromDefine();
      expect(config, isNotNull);
      expect(config!.apiKey, isNotEmpty);
    });
  });

  group('oracleClientProvider 默认行为', () {
    test('本地 key 存在时 provider 使用 DeepSeekOracleClient', () {
      // 本地 deepseek_key_dev.dart 有 key 时，
      // oracleClientProvider 应产出 DeepSeekOracleClient。
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final client = container.read(oracleClientProvider);
      expect(client, isA<DeepSeekOracleClient>());
    });
  });
}
