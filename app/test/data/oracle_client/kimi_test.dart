/// KimiOracleClient 测试。
///
/// 验证请求头、视觉请求体（image_url 必须在场）、SSE 解析（含
/// thinking-only 模型的 reasoning_content 不得泄漏进回复）、错误/重试/
/// 超时、配置默认值与 di 优先级。全部测试使用 mock HTTP 客户端。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/kimi_oracle_client.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';
import 'package:moling_app/data/oracle_client/oracle_events.dart';
import 'package:moling_app/di.dart';

/// 默认配置（测试用，含假 key）。
const _config = OracleConfig(
  baseUrl: 'https://api.kimi.com/coding',
  apiKey: 'test-kimi-key',
  model: 'kimi-for-coding-highspeed',
  retryBaseDelay: Duration.zero,
  connectTimeout: Duration(milliseconds: 100),
  readTimeout: Duration(milliseconds: 100),
);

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

Future<List<OracleEvent>> _commit(KimiOracleClient client) => client
    .commit(
      pngBase64: 'fake-base64',
      recentPages: const <MemoryPage>[],
      catalog: const <MemoryCatalogItem>[],
    )
    .toList();

void main() {
  group('KimiOracleClient 请求契约', () {
    test('请求头含 Authorization Bearer，目标 /v1/chat/completions', () async {
      var authHeader = '';
      Uri? capturedUri;
      final client = KimiOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          authHeader = req.headers['Authorization'] ??
              req.headers['authorization'] ??
              '';
          capturedUri = req.url;
        }),
      );
      await _commit(client);
      expect(authHeader, 'Bearer test-kimi-key');
      expect(capturedUri?.host, 'api.kimi.com');
      expect(capturedUri?.path, '/coding/v1/chat/completions');
    });

    test('视觉请求体：user 消息含 image_url base64 数据（读字通道）', () async {
      Map<String, dynamic>? body;
      final client = KimiOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          if (req is http.Request) {
            body = jsonDecode(req.body) as Map<String, dynamic>;
          }
        }),
      );
      await _commit(client);
      expect(body!['model'] as String, 'kimi-for-coding-highspeed');
      expect(body!['stream'] as bool, true);
      final messages = body!['messages'] as List<dynamic>;
      expect(
          (messages.first as Map<String, dynamic>)['role'] as String, 'system');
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

    test('系统人格含 ⁂ 转写与 ⟦show:N⟧ 协议且为视觉口径', () async {
      Map<String, dynamic>? body;
      final client = KimiOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          if (req is http.Request) {
            body = jsonDecode(req.body) as Map<String, dynamic>;
          }
        }),
      );
      await _commit(client);
      final system = ((body!['messages'] as List<dynamic>).first
          as Map<String, dynamic>)['content'] as String;
      expect(system, contains('⁂'));
      expect(system, contains('⟦show:N⟧'));
      expect(system, contains('墨迹晕开'));
    });

    test('含 recentPages 时 messages 含历史', () async {
      Map<String, dynamic>? body;
      final client = KimiOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          if (req is http.Request) {
            body = jsonDecode(req.body) as Map<String, dynamic>;
          }
        }),
      );
      final now = DateTime(2026, 7, 15);
      await client
          .commit(
            pngBase64: 'b64',
            recentPages: <MemoryPage>[
              MemoryPage(
                id: 'p1',
                createdAt: now,
                transcript: '今天下雨',
                reply: '是啊，下雨了。',
                strokes: const [],
                spirit: const [],
              ),
            ],
            catalog: const <MemoryCatalogItem>[],
          )
          .toList();
      final messages = body!['messages'] as List<dynamic>;
      expect(
        (messages[1] as Map<String, dynamic>)['content'] as String,
        contains('今天下雨'),
      );
      expect(
        (messages[2] as Map<String, dynamic>)['content'] as String,
        '是啊，下雨了。',
      );
    });

    test('空 transcript/reply 的历史页被过滤：绝不发送空 assistant content', () async {
      // 自我中毒回归：致歉轮归档 reply='' 的页若进入 messages，
      // API 会 400（"assistant must not be empty"），且之后每轮都带毒。
      Map<String, dynamic>? body;
      final client = KimiOracleClient(
        config: _config,
        client: _RequestCatcher((req) {
          if (req is http.Request) {
            body = jsonDecode(req.body) as Map<String, dynamic>;
          }
        }),
      );
      final now = DateTime(2026, 7, 16);
      await client
          .commit(
            pngBase64: 'b64',
            recentPages: <MemoryPage>[
              // 毒页 1：致歉轮（reply 空）。
              MemoryPage(
                id: 'poison-1',
                createdAt: now,
                transcript: '写了些字',
                reply: '',
                strokes: const [],
                spirit: const [],
              ),
              // 毒页 2：transcript 空。
              MemoryPage(
                id: 'poison-2',
                createdAt: now,
                transcript: '   ',
                reply: '有回复',
                strokes: const [],
                spirit: const [],
              ),
              // 好页：完整对话。
              MemoryPage(
                id: 'good',
                createdAt: now,
                transcript: '今天下雨',
                reply: '是啊，下雨了。',
                strokes: const [],
                spirit: const [],
              ),
            ],
            catalog: const <MemoryCatalogItem>[],
          )
          .toList();
      final messages = (body!['messages'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      // 只保留 system + 好页两条 + 当前 user = 4 条。
      expect(messages, hasLength(4));
      for (final m in messages) {
        final content = m['content'];
        if (content is String) {
          expect(content.trim(), isNotEmpty,
              reason: '任何消息都不得为空（role=${m['role']}）');
        }
      }
      expect(messages[1]['content'] as String, contains('今天下雨'));
      expect(messages[2]['content'] as String, '是啊，下雨了。');
    });
  });

  group('KimiOracleClient SSE 解析（thinking-only 模型）', () {
    test('reasoning_content 流式段不得泄漏进回复', () async {
      // kimi-for-coding 系列先流出 reasoning_content 再流出 content；
      // 解析器只认 "content" 字段（带前引号，不会误配 reasoning_content）。
      const sse =
          'data: {"choices":[{"delta":{"role":"assistant","content":""}}]}\n\n'
          'data: {"choices":[{"delta":{"reasoning_content":"We need"}}]}\n\n'
          'data: {"choices":[{"delta":{"reasoning_content":" answer."}}]}\n\n'
          'data: {"choices":[{"delta":{"content":"我听见你了。"}}]}\n\n'
          'data: [DONE]\n\n';
      final client = KimiOracleClient(
        config: _config,
        client: MockClient(
            (_) async => http.Response.bytes(utf8.encode(sse), 200)),
      );
      final events = await _commit(client);
      expect(events, hasLength(2));
      expect(events[0], const InkEvent(text: '我听见你了。', lang: 'zh-CN'));
      expect(events[1], isA<DoneEvent>());
    });

    test('⁂ 转写协议解析为 TranscriptEvent', () async {
      const sse =
          'data: {"choices":[{"delta":{"content":"谢谢你愿意被听见。\\n⁂我听见你了"}}]}\n\n'
          'data: [DONE]\n\n';
      final client = KimiOracleClient(
        config: _config,
        client: MockClient(
            (_) async => http.Response.bytes(utf8.encode(sse), 200)),
      );
      final events = await _commit(client);
      expect(events.whereType<InkEvent>().single.text, contains('谢谢你'));
      expect(
        events.whereType<TranscriptEvent>().single.text,
        contains('我听见你了'),
      );
      expect(events.last, isA<DoneEvent>());
    });

    test('401 直接失败为 ErrorEvent(auth) 且不重试', () async {
      var calls = 0;
      final client = KimiOracleClient(
        config: _config,
        client: MockClient((_) async {
          calls += 1;
          return http.Response('', 401);
        }),
      );
      final events = await _commit(client);
      expect(calls, 1);
      expect((events.single as ErrorEvent).code, 'auth');
    });

    test('5xx 重试到上限后返回 ErrorEvent(upstream)', () async {
      var calls = 0;
      final client = KimiOracleClient(
        config: _config,
        client: MockClient((_) async {
          calls += 1;
          return http.Response('', 503);
        }),
      );
      final events = await _commit(client);
      expect(calls, 4);
      expect((events.single as ErrorEvent).code, 'upstream');
    });

    test('连接超时返回 ErrorEvent(timeout)', () async {
      final client = KimiOracleClient(
        config: _config,
        client: MockClient((_) async {
          await Future<void>.delayed(const Duration(seconds: 10));
          return http.Response('', 200);
        }),
      );
      final events = await _commit(client);
      expect((events.single as ErrorEvent).code, 'timeout');
    }, timeout: const Timeout(Duration(seconds: 5)));
  });

  group('kimiConfigFromDefine 与 di 优先级', () {
    test('默认返回 kimi-for-coding-highspeed / api.kimi.com/coding', () {
      final config = kimiConfigFromDefine();
      expect(config, isNotNull);
      expect(config!.model, 'kimi-for-coding-highspeed');
      expect(config.baseUrl, 'https://api.kimi.com/coding');
      expect(config.apiKey, isNotEmpty);
    });

    test('本地 Kimi key 存在时 provider 优先 KimiOracleClient（视觉直连）', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final client = container.read(oracleClientProvider);
      expect(client, isA<KimiOracleClient>());
    });
  });
}
