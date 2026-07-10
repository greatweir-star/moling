/// Oracle 客户端的核心事件、配置与接口定义。
///
/// 拆自 `oracle_client.dart`，目的是让纯 Dart 的 `StreamParser`（位于
/// `stream_parser.dart`）能够引用这些类型而不与客户端实现形成循环依赖。
/// `oracle_client.dart` 通过 `export` 重新导出本文件，下游无需改动 import。
library;

import 'package:meta/meta.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';

/// Oracle 事件。
///
/// 全部子类均为不可变值对象（`final` 字段 + `const` 构造），并实现值相等，
/// 便于测试用 `expect(events, [const InkEvent(...)])` 直接比较。
@immutable
sealed class OracleEvent {
  /// 创建事件。
  const OracleEvent();
}

/// 需要书写的一句话。
class InkEvent extends OracleEvent {
  /// 创建事件。
  const InkEvent({
    required this.text,
    required this.lang,
  });

  /// 文本内容。
  final String text;

  /// 语言标签（如 zh / en）。
  final String lang;

  @override
  bool operator ==(Object other) =>
      other is InkEvent && other.text == text && other.lang == lang;

  @override
  int get hashCode => Object.hash(text, lang);
}

/// 需要唤回记忆的提示。
class ShowEvent extends OracleEvent {
  /// 创建事件。
  const ShowEvent({required this.memoryHint});

  /// 用户意图 hint，由 T1.6 本地解析为 pageId。
  final String memoryHint;

  @override
  bool operator ==(Object other) =>
      other is ShowEvent && other.memoryHint == memoryHint;

  @override
  int get hashCode => memoryHint.hashCode;
}

/// 用户手写转写。
class TranscriptEvent extends OracleEvent {
  /// 创建事件。
  const TranscriptEvent({required this.text});

  /// 当前页用户手写转写。
  final String text;

  @override
  bool operator ==(Object other) =>
      other is TranscriptEvent && other.text == text;

  @override
  int get hashCode => text.hashCode;
}

/// 上游正常结束。
class DoneEvent extends OracleEvent {
  /// 创建事件。
  const DoneEvent({
    this.usage,
    this.pagesLeft,
  });

  /// 本次请求消耗的 token 数（可选）。
  final int? usage;

  /// 剩余可用页数（可选）。
  final int? pagesLeft;

  @override
  bool operator ==(Object other) =>
      other is DoneEvent &&
      other.usage == usage &&
      other.pagesLeft == pagesLeft;

  @override
  int get hashCode => Object.hash(usage, pagesLeft);
}

/// 上游错误。
class ErrorEvent extends OracleEvent {
  /// 创建事件。
  const ErrorEvent({
    required this.code,
    required this.reason,
  });

  /// 错误码。
  final String code;

  /// 人可读原因。
  final String reason;

  @override
  bool operator ==(Object other) =>
      other is ErrorEvent && other.code == code && other.reason == reason;

  @override
  int get hashCode => Object.hash(code, reason);
}

/// Oracle 配置。
class OracleConfig {
  /// 创建配置。
  const OracleConfig({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.maxTokens = 2000,
    this.maxRetries = 3,
    this.connectTimeout = const Duration(seconds: 10),
    this.readTimeout = const Duration(seconds: 120),
    this.retryBaseDelay = const Duration(milliseconds: 500),
    this.defaultLocale = 'zh-CN',
  });

  /// 基础 URL。
  final String baseUrl;

  /// API key（从 MOLING_* 环境变量读取，不可入仓）。
  final String apiKey;

  /// 模型名。
  final String model;

  /// 单次回复 token 上限（仅 OpenAI 直连模式使用）。
  final int maxTokens;

  /// 最大重试次数（5xx / 网络错误的重试次数，不含首次）。
  final int maxRetries;

  /// 连接超时。
  final Duration connectTimeout;

  /// 读取超时：超过该时长无任何数据则视为超时。
  final Duration readTimeout;

  /// 重试指数退避的基线延迟。
  final Duration retryBaseDelay;

  /// 默认 locale。
  final String defaultLocale;
}

/// Oracle 客户端接口。
abstract class OracleClient {
  /// 提交一页并返回事件流。
  Stream<OracleEvent> commit({
    required String pngBase64,
    required List<MemoryPage> recentPages,
    required List<MemoryCatalogItem> catalog,
    String? locale,
    String? authToken,
  });
}
