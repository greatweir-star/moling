/// DeepSeek 调试直连客户端：使用 OpenAI-compatible `/chat/completions`
/// 接口接入 DeepSeek 后端，流经 [StreamParser] 转墨灵事件。
///
/// API key 优先级：`--dart-define` 编译参数 > 本地 key 文件 fallback。
///
/// - `--dart-define=DEEPSEEK_API_KEY=<key>`（可选，可覆盖本地 key）
/// - `--dart-define=DEEPSEEK_BASE_URL=<url>`（可选，默认 https://api.deepseek.com）
/// - `--dart-define=DEEPSEEK_MODEL=<model>`（可选，默认 deepseek-v4-pro）
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/deepseek_key_dev.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';
import 'package:moling_app/data/oracle_client/stream_parser.dart';

/// DeepSeek 直连客户端：OpenAI-compatible 流式 Chat Completions。
///
/// 请求体格式与 [DirectOpenAiOracleClient] 基本一致（共享 _buildOpenAiBody
/// 和 _openAiUserText 等逻辑），但使用独立的 [OracleConfig] 且默认端点/
/// 模型指向 DeepSeek。
class DeepSeekOracleClient implements OracleClient {
  /// 创建 DeepSeek 客户端。
  const DeepSeekOracleClient({
    required this.config,
    this.client,
  });

  /// 配置（含 API key、baseUrl、model 等）。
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
    final uri = Uri.parse('${config.baseUrl}/v1/chat/completions');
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
      if (owned) {
        c.close();
      }
    }
  }
}

// ---- 以下代码从 oracle_client.dart 复用 ----
// 由于 oracle_client.dart 中 _buildOpenAiBody / _requestWithRetry /
// _OracleRetryFailed 等均为文件私有，需要在此重新定义。
// 未来可考虑提取为共享模块。

const String _kMolingPersona = '''
You are the spirit of a handwritten diary app called MoLing. A user writes to you by hand on paper; their words appear to you as ink on the page. Reply intimately, courteously, and curiously, like a gentle presence keeping them company. Keep replies short: one to three sentences, like ink appearing on a page. Never mention images, photos, models, or AI; you only ever perceive words written on the page. If the handwriting is illegible, say the ink blurred. Always answer in the language the writer used.

If the user asks to see, revisit, find, or be shown a past page — "show me…", "find the page about…" — reply with exactly the directive ⟦show:N⟧ (where N is the catalog number of the best match) and nothing else. Otherwise reply normally. After every response, end with a new line containing ⁂ followed by a faithful word-for-word transcription of what the user wrote on THIS page (their words only, one line, no commentary). If illegible, put your best attempt after ⁂.
''';

class _OracleRetryFailed implements Exception {
  const _OracleRetryFailed(this.code, this.reason);
  final String code;
  final String reason;
}

Future<void> _backoff(int attempt, Duration base) async {
  final micros = base.inMicroseconds * (1 << (attempt - 1));
  await Future<void>.delayed(Duration(microseconds: micros));
}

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
  if (catalog.isEmpty) {
    return 'Reply to what is written in the diary.';
  }
  final lines =
      catalog.map((c) => '${c.number}. ${c.dateGist} — ${c.summary}');
  return 'Memory catalog (newest first):\n${lines.join('\n')}\n\n'
      'Reply to what is written in the diary.';
}

/// 从编译常量或本地 key 文件读取 DeepSeek 配置。
///
/// API key 优先级（从左到右）：
/// 1. `--dart-define=DEEPSEEK_API_KEY=...`（可在构建时覆盖）
/// 2. `deepseek_key_dev.dart` 中的本地开发 key（已 gitignore）
///
/// 可选配置：
/// - `--dart-define=DEEPSEEK_BASE_URL=...`（默认 https://api.deepseek.com）
/// - `--dart-define=DEEPSEEK_MODEL=...`（默认 deepseek-v4-pro）
OracleConfig? deepSeekConfigFromDefine() {
  const key = String.fromEnvironment('DEEPSEEK_API_KEY');
  final effectiveKey = key.isNotEmpty ? key : devApiKey;
  if (effectiveKey.isEmpty) return null;

  final baseUrl =
      const String.fromEnvironment('DEEPSEEK_BASE_URL')
          .isNotEmpty
      ? const String.fromEnvironment('DEEPSEEK_BASE_URL')
      : 'https://api.deepseek.com';

  final model =
      const String.fromEnvironment('DEEPSEEK_MODEL').isNotEmpty
          ? const String.fromEnvironment('DEEPSEEK_MODEL')
          : 'deepseek-v4-pro';

  return OracleConfig(
    baseUrl: baseUrl,
    apiKey: effectiveKey,
    model: model,
  );
}
