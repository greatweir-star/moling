/// 会话状态机：驱动 The Loop 的状态转移。
library;

import 'package:moling_app/core/models/session_state.dart';

/// 状态机事件。
sealed class SessionEvent {
  /// 创建事件。
  const SessionEvent();
}

/// 用户停笔超过阈值。
class IdleTimeout extends SessionEvent {
  /// 创建事件。
  const IdleTimeout();
}

/// 首句或下一句到达。
class SentenceArrived extends SessionEvent {
  /// 创建事件。
  const SentenceArrived();
}

/// 上游流结束。
class StreamDone extends SessionEvent {
  /// 创建事件。
  const StreamDone();
}

/// 当前会话状态机。
class SessionStateMachine {
  SessionState _state = SessionState.listening;

  /// 当前状态。
  SessionState get state => _state;

  /// 状态流。
  Stream<SessionState> get stateStream async* {
    yield _state;
  }

  /// 发送事件，触发状态转移。
  void send(SessionEvent event) {
    switch ((_state, event)) {
      case (SessionState.listening, IdleTimeout()):
        _state = SessionState.drinking;
      case (SessionState.drinking, IdleTimeout()):
        _state = SessionState.thinking;
      case (SessionState.thinking, SentenceArrived()):
        _state = SessionState.replying;
      case (SessionState.replying, SentenceArrived()):
      // 保持 replying，继续写下一句。
      case (SessionState.replying, StreamDone()):
        _state = SessionState.lingering;
      case (SessionState.lingering, IdleTimeout()):
        _state = SessionState.fadingReply;
      case (SessionState.fadingReply, IdleTimeout()):
        _state = SessionState.listening;
      default:
      // 其余组合不转移。
    }
  }

  /// 重置。
  void reset() => _state = SessionState.listening;
}
