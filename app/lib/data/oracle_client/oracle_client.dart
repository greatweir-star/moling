/// Oracle 客户端：与后端/模型流式通信。
///
/// 三种实现：
/// - [MockOracleClient]：CI 与状态机测试用，可配置事件集，向后兼容。
/// - [ProxyOracleClient]：生产代理，POST `/v1/session/commit`（Bearer 鉴权），
///   消费墨灵原生 SSE 契约。
/// - [DirectOpenAiOracleClient]：调试直连 OpenAI/Kimi `/chat/completions`
///   （stream），OpenAI 兼容流经 [StreamParser] 转墨灵事件。
///
/// 公开事件/配置/接口类型已移至 `oracle_events.dart` 并通过 `export` 复出，
/// 下游 import 本文件即可，无需改动。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/oracle_events.dart';
import 'package:moling_app/data/oracle_client/stream_parser.dart';

export 'package:moling_app/data/oracle_client/oracle_events.dart';

/// 调试直连模式使用的系统提示词（占位，待合规 review 替换，见 brief §11）。
///
/// 仅描述行为协议（⟦show:N⟧ 与 ⁂ 约定），不含任何源项目 IP 元素。
const String _kMolingPersona = '''
You are the spirit of a handwritten diary app called MoLing. A user writes to you by hand on paper; their words appear to you as ink on the page. Reply intimately, courteously, and curiously, like a gentle presence keeping them company. Keep replies short: one to three sentences, like ink appearing on a page. Never mention images, photos, models, or AI; you only ever perceive words written on the page. If the handwriting is illegible, say the ink blurred. Always answer in the language the writer used.

If the user asks to see, revisit, find, or be shown a past page — "show me…", "find the page about…" — reply with exactly the directive ⟦show:N⟧ (where N is the catalog number of the best match) and nothing else. Otherwise reply normally. After every response, end with a new line containing ⁂ followed by a faithful word-for-word transcription of what the user wrote on THIS page (their words only, one line, no commentary). If illegible, put your best attempt after ⁂.
''';

/// 重试失败（内部异常，转译为 [ErrorEvent]）。
class _OracleRetryFailed implements Exception {
  const _OracleRetryFailed(this.code, this.reason);
  final String code;
  final String reason;
}

/// 指数退避延迟：第 [attempt] 次重试（1-based）延迟 = base * 2^(attempt-1)。
Future<void> _backoff(int attempt, Duration base) async {
  final micros = base.inMicroseconds * (1 << (attempt - 1));
  await Future<void>.delayed(Duration(microseconds: micros));
}

/// [MockOracleClient] 默认 persona 占位（代理模式下由服务端决定，这里留空）。
const String _kProxyPersonaPlaceholder = '';

/// Mock 实现，用于 CI 和状态机测试。
///
/// 默认行为向后兼容：返回 [InkEvent]('我听见你了。') + [DoneEvent]。
/// 也可通过 [events] 注入完整事件集（Ink+Show+Transcript+Done，可选 Error），
/// 多次 [commit] 输出稳定。
class MockOracleClient implements OracleClient {
  /// 创建 mock 客户端。
  const MockOracleClient({
    this.events,
    this.locale = 'zh',
    this.pagesLeft = 100,
  });

  /// 注入的事件序列；为 null 时使用默认行为。
  final List<OracleEvent>? events;

  /// 默认行为下的语言标签。
  final String locale;

  /// 默认行为下的剩余页数。
  final int pagesLeft;

  @override
  Stream<OracleEvent> commit({
    required String pngBase64,
    required List<MemoryPage> recentPages,
    required List<MemoryCatalogItem> catalog,
    String? locale,
    String? authToken,
  }) async* {
    final seq = events;
    if (seq == null) {
      yield InkEvent(text: '我听见你了。', lang: locale ?? this.locale);
      yield DoneEvent(usage: 0, pagesLeft: pagesLeft);
      return;
    }
    for (final e in seq) {
      yield e;
    }
  }
}

/// 生产代理客户端：通过 MOLING_* 配置的代理接入墨灵原生 SSE。
///
/// 流式 POST `/v1/session/commit`，Bearer 鉴权，body
/// `{png, recent_pages, persona, locale}`，接 [StreamParser]。
/// 错误/重试：401/403 → [ErrorEvent] 不重试；5xx/网络 → 指数退避最多
/// [OracleConfig.maxRetries] 次；readTimeout → [ErrorEvent]('timeout')；
/// 上游 `event: error` → 带 code/reason 的 [ErrorEvent]。
class ProxyOracleClient implements OracleClient {
  /// 创建代理客户端。
  const ProxyOracleClient({
    required this.config,
    this.client,
  });

  /// 配置。
  final OracleConfig config;

  /// 可注入的 HTTP 客户端（测试用）；为 null 时自行创建并在使用后关闭。
  final http.Client? client;

  @override
  Stream<OracleEvent> commit({
    required String pngBase64,
    required List<MemoryPage> recentPages,
    required List<MemoryCatalogItem> catalog,
    String? locale,
    String? authToken,
  }) async* {
    final body = _buildProxyBody(
      pngBase64: pngBase64,
      recentPages: recentPages,
      locale: locale ?? config.defaultLocale,
    );
    final uri = Uri.parse('${config.baseUrl}/v1/session/commit');
    final owned = client == null;
    final c = client ?? http.Client();

    try {
      final resp = await _requestWithRetry(
        config: config,
        uri: uri,
        body: body,
        headers: {
          'Authorization': 'Bearer ${authToken ?? config.apiKey}',
        },
        client: c,
      );
      final parser = StreamParser(
        catalog: catalog,
        lang: locale ?? config.defaultLocale,
      );
      final stream = resp.stream.timeout(config.readTimeout);
      await for (final event in parser.parse(stream)) {
        yield event;
      }
    } on _OracleRetryFailed catch (f) {
      yield ErrorEvent(code: f.code, reason: f.reason);
    } on TimeoutException {
      yield ErrorEvent(
        code: 'timeout',
        reason: '读取超时（超过 ${config.readTimeout.inSeconds}s 无数据）',
      );
    } on Object catch (e) {
      yield ErrorEvent(code: 'unknown', reason: e.toString());
    } finally {
      if (owned) { c.close(); }
    }
  }
}

/// 调试直连客户端：开发阶段直接调用 OpenAI/Kimi 原生 `/chat/completions`
/// 接口，不经过代理。OpenAI 兼容流经 [StreamParser] 转墨灵事件。
class DirectOpenAiOracleClient implements OracleClient {
  /// 创建直连客户端。
  const DirectOpenAiOracleClient({
    required this.config,
    this.client,
  });

  /// 配置。
  final OracleConfig config;

  /// 可注入的 HTTP 客户端（测试用）；为 null 时自行创建并在使用后关闭。
  final http.Client? client;

  @override
  Stream<OracleEvent> commit({
    required String pngBase64,
    required List<MemoryPage> recentPages,
    required List<MemoryCatalogItem> catalog,
    String? locale,
    String? authToken,
  }) async* {
    final body = _buildOpenAiBody(
      config: config,
      pngBase64: pngBase64,
      recentPages: recentPages,
      catalog: catalog,
    );
    final uri = Uri.parse('${config.baseUrl}/chat/completions');
    final owned = client == null;
    final c = client ?? http.Client();

    try {
      final resp = await _requestWithRetry(
        config: config,
        uri: uri,
        body: body,
        headers: {
          'Authorization': 'Bearer ${config.apiKey}',
        },
        client: c,
      );
      final parser = StreamParser(
        catalog: catalog,
        lang: locale ?? config.defaultLocale,
      );
      final stream = resp.stream.timeout(config.readTimeout);
      await for (final event in parser.parse(stream)) {
        yield event;
      }
    } on _OracleRetryFailed catch (f) {
      yield ErrorEvent(code: f.code, reason: f.reason);
    } on TimeoutException {
      yield ErrorEvent(
        code: 'timeout',
        reason: '读取超时（超过 ${config.readTimeout.inSeconds}s 无数据）',
      );
    } on Object catch (e) {
      yield ErrorEvent(code: 'unknown', reason: e.toString());
    } finally {
      if (owned) { c.close(); }
    }
  }
}

/// 通用流式 POST + 重试（401/403 不重试；5xx/网络指数退避；超时转译）。
///
/// [client] 由调用方负责创建与关闭（流读取完成后再关闭，避免切断连接）。
Future<http.StreamedResponse> _requestWithRetry({
  required OracleConfig config,
  required Uri uri,
  required String body,
  required Map<String, String> headers,
  required http.Client client,
}) async {
  var attempt = 0;
  while (true) {
    attempt += 1;
    late http.StreamedResponse resp;
    try {
      final req = http.Request('POST', uri)
        ..headers['Content-Type'] = 'application/json'
        ..body = body;
      headers.forEach((k, v) => req.headers[k] = v);
      resp = await client.send(req).timeout(config.connectTimeout);
    } on TimeoutException {
      if (attempt <= config.maxRetries) {
        await _backoff(attempt, config.retryBaseDelay);
        continue;
      }
      throw const _OracleRetryFailed('timeout', '连接超时');
    } on http.ClientException catch (e) {
      if (attempt <= config.maxRetries) {
        await _backoff(attempt, config.retryBaseDelay);
        continue;
      }
      throw _OracleRetryFailed('network', e.message);
    } catch (e) {
      if (attempt <= config.maxRetries) {
        await _backoff(attempt, config.retryBaseDelay);
        continue;
      }
      throw _OracleRetryFailed('unknown', e.toString());
    }

    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw _OracleRetryFailed('auth', '认证失败 (${resp.statusCode})');
    }
    if (resp.statusCode >= 500) {
      if (attempt <= config.maxRetries) {
        await _backoff(attempt, config.retryBaseDelay);
        continue;
      }
      throw _OracleRetryFailed('upstream', '服务端错误 ${resp.statusCode}');
    }
    if (resp.statusCode != 200) {
      throw _OracleRetryFailed(
        'http_${resp.statusCode}',
        'HTTP ${resp.statusCode}',
      );
    }
    return resp;
  }
}

String _buildProxyBody({
  required String pngBase64,
  required List<MemoryPage> recentPages,
  required String locale,
}) {
  final recent = [
    for (final p in recentPages)
      {
        'ts': p.createdAt.toIso8601String(),
        'transcript': p.transcript,
        'reply_summary': p.replySummary,
      },
  ];
  return jsonEncode({
    'png': pngBase64,
    'recent_pages': recent,
    'persona': _kProxyPersonaPlaceholder,
    'locale': locale,
  });
}

String _buildOpenAiBody({
  required OracleConfig config,
  required String pngBase64,
  required List<MemoryPage> recentPages,
  required List<MemoryCatalogItem> catalog,
}) {
  final messages = <Map<String, Object>>[
    {'role': 'system', 'content': _kMolingPersona},
    for (final p in recentPages) ...[
      {
        'role': 'user',
        'content': '(an earlier page) ${p.transcript}',
      },
      {
        'role': 'assistant',
        'content': p.reply,
      },
    ],
    {
      'role': 'user',
      'content': [
        {'type': 'text', 'text': _openAiUserText(catalog)},
        {
          'type': 'image_url',
          'image_url': {'url': 'data:image/png;base64,$pngBase64'},
        },
      ],
    },
  ];
  return jsonEncode({
    'model': config.model,
    'stream': true,
    'max_tokens': config.maxTokens,
    'messages': messages,
  });
}

String _openAiUserText(List<MemoryCatalogItem> catalog) {
  if (catalog.isEmpty) { return 'Reply to what is written in the diary.'; }
  final lines = catalog.map((c) => '${c.number}. ${c.dateGist} — ${c.summary}');
  return 'Memory catalog (newest first):\n${lines.join('\n')}\n\n'
      'Reply to what is written in the diary.';
}

/// 依环境变量选择客户端：有 key 走 [DirectOpenAiOracleClient]，否则 [MockOracleClient]。
///
/// 环境变量优先级：MOLING_OPENAI_KEY > MOLING_KIMI_KEY > RIDDLE_OPENAI_KEY。
/// 真实 key 仅从环境变量读取，绝不入仓/入日志。
OracleClient oracleClientFromEnvironment({
  String? baseUrl,
  String? model,
  http.Client? client,
}) {
  final key = Platform.environment['MOLING_OPENAI_KEY'] ??
      Platform.environment['MOLING_KIMI_KEY'] ??
      Platform.environment['RIDDLE_OPENAI_KEY'];
  if (key == null || key.isEmpty) { return const MockOracleClient(); }

  final resolvedBase = baseUrl ??
      Platform.environment['MOLING_OPENAI_BASE'] ??
      Platform.environment['RIDDLE_OPENAI_BASE'] ??
      'https://api.openai.com/v1';
  final resolvedModel = model ??
      Platform.environment['MOLING_OPENAI_MODEL'] ??
      Platform.environment['RIDDLE_OPENAI_MODEL'] ??
      'gpt-4o-mini';

  return DirectOpenAiOracleClient(
    config: OracleConfig(
      baseUrl: resolvedBase,
      apiKey: key,
      model: resolvedModel,
    ),
    client: client,
  );
}
