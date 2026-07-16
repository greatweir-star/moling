/// Kimi (for Coding) 视觉直连客户端：OpenAI-compatible
/// `/chat/completions`，**支持图片输入**——精灵能真正"读"到手写页 PNG。
///
/// 端点为 Kimi for Coding 订阅的 `https://api.kimi.com/coding`；
/// 模型 `kimi-for-coding-highspeed`（thinking-only，`reasoning_content`
/// 流式段由 [StreamParser] 的 `"content"` 字段扫描天然跳过，实测首包
/// 约 2s）。流经 [StreamParser] 转墨灵事件（含 ⟦show:N⟧ 与 ⁂ 转写协议）。
///
/// API key 优先级：`--dart-define=KIMI_API_KEY` > 本地 key 文件。
/// 其他可选配置：
/// - `--dart-define=KIMI_BASE_URL=<url>`（默认 https://api.kimi.com/coding）
/// - `--dart-define=KIMI_MODEL=<model>`（默认 kimi-for-coding-highspeed）
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/kimi_key_dev.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';
import 'package:moling_app/data/oracle_client/stream_parser.dart';

/// Kimi 视觉直连客户端。
class KimiOracleClient implements OracleClient {
  /// 创建 Kimi 客户端。
  const KimiOracleClient({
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
    final body = _buildKimiVisionBody(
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
      // 不携带异常原文——上层 EmitExcuse 只允许亲和中文写上纸面。
      yield ErrorEvent(code: 'unknown', reason: '网络暂时不可达（${e.runtimeType}）');
    } finally {
      if (owned) {
        c.close();
      }
    }
  }
}

// ---- 私有请求辅助（与 deepseek_oracle_client.dart 同构，文件私有故复制）----

/// 视觉人格：精灵以图片看到手写页，能真正读到字句。
const String _kMolingVisionPersona = '''
你是手写日记应用「墨灵」的纸间精灵。写字的人在纸上手写，他们的字句以纸页墨迹的样子呈现在你眼前。请以陪伴者的口吻回应：亲切、克制、好奇，像墨迹在纸上自然浮现。一到三句话，不超过六十个字。绝不提及图片、照片、模型或 AI——你所感知的只是写在纸上的字。字迹难以辨认时，就说墨迹晕开了。始终使用写字的人所用的语言回应。

若对方想看、想找、想回到过去的某一页（如「给我看看…」「找找那页…」），只输出指令 ⟦show:N⟧（N 为记忆目录中最匹配一页的编号），不要输出其他内容。否则正常回应。

每次回应结束后，另起一行输出 ⁂，其后逐字转写对方写在**这一页**上的内容（仅对方的字句，一行，不加评注）。无法辨认时，在 ⁂ 后写下你最接近的猜测。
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

String _buildKimiVisionBody({
  required OracleConfig config,
  required String pngBase64,
  required List<MemoryPage> recentPages,
  required List<MemoryCatalogItem> catalog,
}) {
  final messages = <Map<String, Object>>[
    {'role': 'system', 'content': _kMolingVisionPersona},
    // 过滤 transcript/reply 为空的历史页（如致歉轮归档 reply='' 的页）：
    // 空 assistant content 会被 API 以 400 拒绝，且一旦归档过一页空回复，
    // 后续每次询墨都会带上它——形成永远 400 → 永远致歉的自我中毒循环
    // （2026-07-16 真机+模拟器复盘）。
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
      'content': [
        {'type': 'text', 'text': _kimiUserText(catalog)},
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

String _kimiUserText(List<MemoryCatalogItem> catalog) {
  const base = '请回应写在这一页日记上的内容。';
  if (catalog.isEmpty) return base;
  final lines =
      catalog.map((c) => '${c.number}. ${c.dateGist} — ${c.summary}');
  return '记忆目录（从新到旧）：\n${lines.join('\n')}\n\n$base';
}

/// 从编译常量或本地 key 文件读取 Kimi 配置。
///
/// API key 优先级：
/// 1. `--dart-define=KIMI_API_KEY=...`
/// 2. `kimi_key_dev.dart` 中的本地开发 key
OracleConfig? kimiConfigFromDefine() {
  const key = String.fromEnvironment('KIMI_API_KEY');
  final effectiveKey = key.isNotEmpty ? key : devKimiApiKey;
  if (effectiveKey.isEmpty) return null;

  final baseUrl =
      const String.fromEnvironment('KIMI_BASE_URL').isNotEmpty
          ? const String.fromEnvironment('KIMI_BASE_URL')
          : 'https://api.kimi.com/coding';

  final model =
      const String.fromEnvironment('KIMI_MODEL').isNotEmpty
          ? const String.fromEnvironment('KIMI_MODEL')
          : 'kimi-for-coding-highspeed';

  return OracleConfig(
    baseUrl: baseUrl,
    apiKey: effectiveKey,
    model: model,
  );
}
