/// Oracle 客户端：与服务端流式通信。
library;

import 'dart:async';

/// Oracle 事件。
sealed class OracleEvent {
  /// 创建事件。
  const OracleEvent();
}

/// 需要书写的一句话。
class InkEvent extends OracleEvent {
  /// 创建事件。
  const InkEvent({required this.text, required this.lang});

  /// 文本内容。
  final String text;

  /// 语言标签。
  final String lang;
}

/// 上游结束。
class DoneEvent extends OracleEvent {
  /// 创建事件。
  const DoneEvent();
}

/// Oracle 客户端。
class OracleClient {
  /// 创建客户端。
  const OracleClient();

  /// 提交一页并返回事件流。
  Stream<OracleEvent> commit({
    required String pngBase64,
    required List<Map<String, dynamic>> recentPages,
  }) async* {
    // M1 阶段先用 mock 流占位。
    yield const InkEvent(text: '我听见你了。', lang: 'zh');
    yield const DoneEvent();
  }
}
