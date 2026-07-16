/// DeepSeek 调试直连客户端：使用 OpenAI-compatible `/chat/completions`
/// 接口接入 DeepSeek 后端，流经 [StreamParser] 转墨灵事件。
///
/// API key 优先级：`--dart-define` 编译参数 > 本地 key 文件 fallback。
///
/// - `--dart-define=DEEPSEEK_API_KEY=<key>`（可选，可覆盖本地 key）
/// - `--dart-define=DEEPSEEK_BASE_URL=<url>`（可选，默认 https://api.deepseek.com）
/// - `--dart-define=DEEPSEEK_MODEL=<model>`（可选，默认 deepseek-chat）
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
    // DeepSeek chat API 为纯文本接口（不接受 image_url，实测 400），
    // 本客户端走无视觉降级：不上传 PNG，精灵以"感应到新墨迹"的人格
    // 简短回应。视觉读字通道待 M1.5 接入视觉模型后恢复。
    final body = _buildDeepSeekTextBody(
      config: config,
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
      // 不携带异常原文（如 "Failed host lookup"）——上层 EmitExcuse
      // 只允许亲和中文写上纸面，原文仅用于日志诊断（不含笔迹内容）。
      yield ErrorEvent(code: 'unknown', reason: '网络暂时不可达（${e.runtimeType}）');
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

/// 纯文本降级人格：本构建没有视觉/OCR，精灵只能"感应"到纸上有了
/// 新墨迹，看不清具体字句。回应必须简短、温柔、好奇，绝不假装读到了
/// 内容，也绝不提及图片/模型/AI。
const String _kMolingTextPersona = '''
你是手写日记应用「墨灵」的纸间精灵。写字的人刚刚在纸上落了墨——你能感到纸面新添的笔迹与心绪，却还看不清具体的字句（你正在慢慢学习辨认字迹）。

请以陪伴者的口吻回应：亲切、克制、好奇，像墨迹在纸上自然浮现。一到两句话，不超过四十个字。可以轻轻回应写字这件事本身、纸与墨的意象、或今晚的心绪；不要编造你"读到"的具体内容，不要提问超过一个，不要提及图片、照片、模型或 AI。始终使用中文。

每次回应结束后，另起一行输出 ⁂，其后写：这一页的字迹，墨灵还在学着辨认。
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

String _buildDeepSeekTextBody({
  required OracleConfig config,
  required List<MemoryPage> recentPages,
  required List<MemoryCatalogItem> catalog,
}) {
  final messages = <Map<String, Object>>[
    {'role': 'system', 'content': _kMolingTextPersona},
    // 过滤空 transcript/reply 的历史页：空 assistant content 会被 API
    // 400 拒绝（详见 kimi_oracle_client.dart 同处注释）。
    for (final p in recentPages)
      if (p.transcript.trim().isNotEmpty && p.reply.trim().isNotEmpty) ...[
        {
          'role': 'user',
          'content': '（较早的一页）${p.transcript}',
        },
        {
          'role': 'assistant',
          'content': p.reply,
        },
      ],
    {
      'role': 'user',
      'content': _deepSeekUserText(catalog),
    },
  ];
  return jsonEncode({
    'model': config.model,
    'stream': true,
    'max_tokens': config.maxTokens,
    'messages': messages,
  });
}

String _deepSeekUserText(List<MemoryCatalogItem> catalog) {
  const base = '（写字的人刚在这一页落笔完毕，纸面有了新的墨迹。请回应。）';
  if (catalog.isEmpty) return base;
  final lines =
      catalog.map((c) => '${c.number}. ${c.dateGist} — ${c.summary}');
  return '记忆目录（从新到旧）：\n${lines.join('\n')}\n\n$base';
}

/// 从编译常量或本地 key 文件读取 DeepSeek 配置。
///
/// API key 优先级（从左到右）：
/// 1. `--dart-define=DEEPSEEK_API_KEY=...`（可在构建时覆盖）
/// 2. `deepseek_key_dev.dart` 中的本地开发 key（已 gitignore）
///
/// 可选配置：
/// - `--dart-define=DEEPSEEK_BASE_URL=...`（默认 https://api.deepseek.com）
/// - `--dart-define=DEEPSEEK_MODEL=...`（默认 deepseek-chat）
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
          : 'deepseek-chat';

  return OracleConfig(
    baseUrl: baseUrl,
    apiKey: effectiveKey,
    model: model,
  );
}
