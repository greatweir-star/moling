/// 会话状态枚举。
library;

/// 墨灵 The Loop 的各阶段。
enum SessionState {
  /// 等待用户书写。
  listening,

  /// 用户停笔后饮墨淡出。
  drinking,

  /// 纸面呼吸，等待上游响应。
  thinking,

  /// 精灵逐笔回复。
  replying,

  /// 回复停留供阅读。
  lingering,

  /// 回复淡去。
  fadingReply,

  /// 唤回记忆。
  conjuring,

  /// 展示记忆。
  memoryShown,

  /// 帮助页。
  help,
}
