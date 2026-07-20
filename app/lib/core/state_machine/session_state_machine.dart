/// 会话状态机：驱动 The Loop 的状态转移与命令输出。
///
/// 纯 Dart，不依赖 Flutter；所有副作用通过 [Cmd] 对象交给外部执行。
library;

import 'dart:async';

import 'package:moling_app/core/models/session_state.dart';
import 'package:moling_app/core/state_machine/ink_bounds.dart';

const _idleDuration = Duration(milliseconds: 2800);
// 饮墨仪式的兜底超时——UI 层的三幕回吸动画（唤醒/吸饮/归寂）正常应在
// 此之前通过 DrinkStageDone 主动收尾；此值只是"UI 层没能按时收尾"时的
// 安全网上限，留够三幕演完的余量（2026-07-20 视觉重设计，此前 1500ms
// 短促到三幕根本来不及展开，见 paper_screen.dart 的 _drinkAnim 注释）。
const _drinkTimeout = Duration(milliseconds: 2400);
const _helpDuration = Duration(seconds: 45);
const _lingerDuration = Duration(seconds: 8);
const _memoryShownDuration = Duration(seconds: 120);

/// 状态机事件。
sealed class SessionEvent {
  /// 创建事件。
  const SessionEvent();
}

/// 用户落笔/触屏。
class PenContact extends SessionEvent {
  /// 创建事件。
  const PenContact({this.inkBounds});

  /// 用户墨迹边界（可选）。
  final InkBounds? inkBounds;
}

/// 用户抬笔/离屏。
class PenLift extends SessionEvent {
  /// 创建事件。
  const PenLift();
}

/// 橡皮擦接触。
class EraserContact extends SessionEvent {
  /// 创建事件。
  const EraserContact();
}

/// 点击帮助按钮。
class HelpTap extends SessionEvent {
  /// 创建事件。
  const HelpTap();
}

/// 用户停笔超时。
class IdleTimeout extends SessionEvent {
  /// 创建事件。
  const IdleTimeout({
    this.inkBounds = InkBounds.zero,
    this.pageEmpty = false,
    this.pageErased = false,
    this.isHelp = false,
  });

  /// 墨迹边界。
  final InkBounds inkBounds;

  /// 页面是否为空。
  final bool pageEmpty;

  /// 页面是否被全部擦除。
  final bool pageErased;

  /// 用户是否写了 "?" 寻求帮助。
  final bool isHelp;
}

/// 停留超时。
class LingerTimeout extends SessionEvent {
  /// 创建事件。
  const LingerTimeout({this.inkBounds});

  /// 墨迹边界（可选）。
  final InkBounds? inkBounds;
}

/// 饮墨动画阶段完成。
class DrinkStageDone extends SessionEvent {
  /// 创建事件。
  const DrinkStageDone();
}

/// 回复淡出完成。
class ReplyFadeDone extends SessionEvent {
  /// 创建事件。
  const ReplyFadeDone();
}

/// 记忆唤回动画完成。
class MemoryConjureDone extends SessionEvent {
  /// 创建事件。
  const MemoryConjureDone();
}

/// 当前句子写完。
class SentenceWriteDone extends SessionEvent {
  /// 创建事件。
  const SentenceWriteDone();
}

/// 页面 PNG 已准备好。
class PageRasterReady extends SessionEvent {
  /// 创建事件。
  const PageRasterReady(this.pngBase64);

  /// PNG base64。
  final String pngBase64;
}

/// 上游发来一句回复。
class InkReceived extends SessionEvent {
  /// 创建事件。
  const InkReceived(this.text, {this.lang});

  /// 回复文本。
  final String text;

  /// 语言标签。
  final String? lang;
}

/// 上游提示需要唤回记忆。
class MemoryHintReceived extends SessionEvent {
  /// 创建事件。
  const MemoryHintReceived(this.hint);

  /// 用户意图 hint。
  final String hint;
}

/// 上游发来当前页用户转写。
class TranscriptReceived extends SessionEvent {
  /// 创建事件。
  const TranscriptReceived(this.text);

  /// 用户转写文本。
  final String text;
}

/// 上游流正常结束。
class StreamDone extends SessionEvent {
  /// 创建事件。
  const StreamDone();
}

/// 上游流错误。
class StreamError extends SessionEvent {
  /// 创建事件。
  const StreamError(this.reason);

  /// 错误原因。
  final String reason;
}

/// 上游流超时。
class StreamTimeout extends SessionEvent {
  /// 创建事件。
  const StreamTimeout();
}

/// 上游不可用。
class OracleUnavailable extends SessionEvent {
  /// 创建事件。
  const OracleUnavailable();
}

/// presentation 层解析出记忆 pageId。
class MemoryHintResolved extends SessionEvent {
  /// 创建事件。
  const MemoryHintResolved(this.pageId);

  /// 记忆页 id。
  final String pageId;
}

/// 用户关闭展示的记忆。
class MemoryDismissed extends SessionEvent {
  /// 创建事件。
  const MemoryDismissed();
}

/// 命令。
sealed class Cmd {
  /// 创建命令。
  const Cmd();
}

/// 启动 idle 计时器。
class StartIdleTimer extends Cmd {
  /// 创建命令。
  const StartIdleTimer(this.duration);

  /// 计时长度。
  final Duration duration;
}

/// 取消 idle 计时器。
class CancelIdleTimer extends Cmd {
  /// 创建命令。
  const CancelIdleTimer();
}

/// 栅格化当前页面。
class RasterPage extends Cmd {
  /// 创建命令。
  const RasterPage();
}

/// 提交给 oracle。
class AskOracle extends Cmd {
  /// 创建命令。
  const AskOracle(this.pngBase64);

  /// PNG base64。
  final String pngBase64;
}

/// 开始饮墨动画。
class StartDrinkAnimation extends Cmd {
  /// 创建命令。
  const StartDrinkAnimation(this.bounds);

  /// 用户墨迹边界。
  final InkBounds bounds;
}

/// 取消饮墨动画。
class CancelDrinkAnimation extends Cmd {
  /// 创建命令。
  const CancelDrinkAnimation();
}

/// 开始思考动画。
class StartThinkAnimation extends Cmd {
  /// 创建命令。
  const StartThinkAnimation();
}

/// 开始写一句回复。
class StartReplyAnimation extends Cmd {
  /// 创建命令。
  const StartReplyAnimation(this.text);

  /// 回复文本。
  final String text;
}

/// 追加一句回复。
class AppendReplySentence extends Cmd {
  /// 创建命令。
  const AppendReplySentence(this.text);

  /// 回复文本。
  final String text;
}

/// 完成回复动画。
class FinishReplyAnimation extends Cmd {
  /// 创建命令。
  const FinishReplyAnimation();
}

/// 当前句写完后停止接受后续句子。
class StopAfterCurrentSentence extends Cmd {
  /// 创建命令。
  const StopAfterCurrentSentence();
}

/// 开始回复淡出。
class StartFadeReplyAnimation extends Cmd {
  /// 创建命令。
  const StartFadeReplyAnimation(this.bounds);

  /// 回复墨迹边界（占位，由 presentation 层修正）。
  final InkBounds bounds;
}

/// 归档本轮。
class ArchiveTurn extends Cmd {
  /// 创建命令。
  const ArchiveTurn(this.transcript, this.reply);

  /// 用户转写。
  final String transcript;

  /// 精灵回复。
  final String reply;
}

/// 请求解析 memory hint。
class ResolveMemoryHint extends Cmd {
  /// 创建命令。
  const ResolveMemoryHint(this.hint);

  /// 用户意图 hint。
  final String hint;
}

/// 展示记忆页。
class ShowMemoryPage extends Cmd {
  /// 创建命令。
  const ShowMemoryPage(this.pageId);

  /// 记忆页 id。
  final String pageId;
}

/// 隐藏记忆页。
class HideMemoryPage extends Cmd {
  /// 创建命令。
  const HideMemoryPage();
}

/// 展示帮助面板。
class ShowHelpPanel extends Cmd {
  /// 创建命令。
  const ShowHelpPanel();
}

/// 隐藏帮助面板。
class HideHelpPanel extends Cmd {
  /// 创建命令。
  const HideHelpPanel();
}

/// 输出一句致歉/提示。
class EmitExcuse extends Cmd {
  /// 创建命令。
  const EmitExcuse(this.reason);

  /// 原因。
  final String reason;
}

/// 保存当前页面快照。
class SavePageSnapshot extends Cmd {
  /// 创建命令。
  const SavePageSnapshot();
}

/// 恢复页面快照。
class RestorePageSnapshot extends Cmd {
  /// 创建命令。
  const RestorePageSnapshot();
}

/// 会话状态机。
class SessionStateMachine {
  /// 创建状态机。
  SessionStateMachine()
    : _controller = StreamController<SessionState>.broadcast();

  final StreamController<SessionState> _controller;

  SessionState _state = SessionState.listening;
  String _transcript = '';
  String _reply = '';
  int _pendingSentences = 0;
  bool _stopAfterCurrent = false;
  InkBounds _lastInkBounds = InkBounds.zero;

  /// 当前状态。
  SessionState get state => _state;

  /// 状态流。
  Stream<SessionState> get stateStream => _controller.stream;

  /// 发送事件，触发状态转移。
  ///
  /// 返回需要执行的 [Cmd] 列表。外部调用方负责执行命令后再把结果事件
  /// 回灌状态机（如 `PageRasterReady`、`MemoryHintResolved`）。
  List<Cmd> send(SessionEvent event) {
    final cmds = <Cmd>[];
    switch ((_state, event)) {
      // listening
      case (SessionState.listening, PenContact()):
        cmds.add(const CancelIdleTimer());
      case (SessionState.listening, PenLift()):
        cmds.add(const StartIdleTimer(_idleDuration));
      case (SessionState.listening, EraserContact()):
        break;
      case (SessionState.listening, IdleTimeout(pageEmpty: true)):
        break;
      case (SessionState.listening, IdleTimeout(pageErased: true)):
        cmds.add(const SavePageSnapshot());
      case (SessionState.listening, HelpTap()):
        _state = SessionState.help;
        cmds.add(const ShowHelpPanel());
        cmds.add(const StartIdleTimer(_helpDuration));
      case (SessionState.listening, IdleTimeout(isHelp: true)):
        _state = SessionState.help;
        cmds.add(const ShowHelpPanel());
        cmds.add(const StartIdleTimer(_helpDuration));
      case (SessionState.listening, IdleTimeout(inkBounds: final b)):
        _state = SessionState.drinking;
        _lastInkBounds = b;
        cmds.add(const SavePageSnapshot());
        cmds.add(const RasterPage());
        cmds.add(StartDrinkAnimation(b));
        cmds.add(const StartIdleTimer(_drinkTimeout));

      // drinking
      case (SessionState.drinking, PageRasterReady(pngBase64: final png)):
        cmds.add(AskOracle(png));
      case (SessionState.drinking, DrinkStageDone()):
        _state = SessionState.thinking;
        cmds.add(const CancelIdleTimer());
        cmds.add(const StartThinkAnimation());
      case (SessionState.drinking, IdleTimeout()):
        _state = SessionState.thinking;
        cmds.add(const CancelIdleTimer());
        cmds.add(const StartThinkAnimation());
      case (SessionState.drinking, PenContact()):
        _state = SessionState.listening;
        cmds.add(const CancelDrinkAnimation());
        cmds.add(const RestorePageSnapshot());
        cmds.add(const StartIdleTimer(_idleDuration));

      // thinking
      case (SessionState.thinking, InkReceived(text: final t)):
        _state = SessionState.replying;
        _reply = t;
        _pendingSentences = 1;
        cmds.add(StartReplyAnimation(t));
      case (SessionState.thinking, MemoryHintReceived(hint: final h)):
        cmds.add(ResolveMemoryHint(h));
      case (SessionState.thinking, MemoryHintResolved(pageId: final id)):
        _state = SessionState.conjuring;
        cmds.add(const SavePageSnapshot());
        cmds.add(ShowMemoryPage(id));
      case (SessionState.thinking, TranscriptReceived(text: final t)):
        _transcript = t;
      case (SessionState.thinking, StreamDone()) when _reply.isEmpty:
        _state = SessionState.listening;
        _transcript = '';
        cmds.add(const StartIdleTimer(_idleDuration));
      case (SessionState.thinking, StreamDone()) when _reply.isNotEmpty:
        _state = SessionState.lingering;
        cmds.add(ArchiveTurn(_transcript, _reply));
        cmds.add(const StartIdleTimer(_lingerDuration));
      case (SessionState.thinking, StreamError(reason: final r)):
        _state = SessionState.replying;
        _reply = '';
        _pendingSentences = 1;
        _stopAfterCurrent = true;
        cmds.add(EmitExcuse(r));
      case (SessionState.thinking, StreamTimeout()):
      case (SessionState.thinking, OracleUnavailable()):
        _state = SessionState.replying;
        _reply = '';
        _pendingSentences = 1;
        _stopAfterCurrent = true;
        cmds.add(const EmitExcuse('timed out'));

      // replying
      case (SessionState.replying, InkReceived(text: final t))
          when !_stopAfterCurrent:
        _pendingSentences++;
        cmds.add(AppendReplySentence(t));
      case (SessionState.replying, InkReceived()):
        // 已触发打断，忽略后续句子。
        break;
      case (SessionState.replying, TranscriptReceived(text: final t)):
        _transcript = t;
      case (SessionState.replying, SentenceWriteDone()) when _stopAfterCurrent:
        _pendingSentences--;
        _state = SessionState.fadingReply;
        // E03：回复中落笔打断，当前句写完后必须归档本页，避免数据丢失；
        // 后续尚未开始的句子已由控制器取消，不会进入归档或淡出层。
        cmds.add(ArchiveTurn(_transcript, _reply));
        cmds.add(StartFadeReplyAnimation(_lastInkBounds));
      case (SessionState.replying, SentenceWriteDone()):
        _pendingSentences--;
        if (_pendingSentences == 0) {
          cmds.add(const FinishReplyAnimation());
        }
      case (SessionState.replying, StreamDone()) when _pendingSentences == 0:
        _state = SessionState.lingering;
        cmds.add(ArchiveTurn(_transcript, _reply));
        cmds.add(const StartIdleTimer(_lingerDuration));
      case (SessionState.replying, StreamDone()):
        // 仍有句子在写，保持 replying。
        break;
      case (SessionState.replying, PenContact()):
        _stopAfterCurrent = true;
        cmds.add(const StopAfterCurrentSentence());
      case (SessionState.replying, StreamError()):
        _stopAfterCurrent = true;
        cmds.add(const AppendReplySentence('…'));
        _state = SessionState.lingering;
        cmds.add(ArchiveTurn(_transcript, _reply));
        cmds.add(const StartIdleTimer(_lingerDuration));

      // lingering
      case (SessionState.lingering, LingerTimeout(inkBounds: final b)):
        _state = SessionState.fadingReply;
        cmds.add(StartFadeReplyAnimation(b ?? _lastInkBounds));
      case (SessionState.lingering, PenContact(inkBounds: final b)):
        _state = SessionState.fadingReply;
        cmds.add(StartFadeReplyAnimation(b ?? _lastInkBounds));
      case (SessionState.lingering, HelpTap()):
        _state = SessionState.help;
        cmds.add(const ShowHelpPanel());
        cmds.add(const StartIdleTimer(_helpDuration));

      // fadingReply
      case (SessionState.fadingReply, ReplyFadeDone()):
        _state = SessionState.listening;
        _resetTurn();
        cmds.add(const RestorePageSnapshot());
        cmds.add(const StartIdleTimer(_idleDuration));
      case (SessionState.fadingReply, PenContact()):
        break;

      // help
      case (SessionState.help, HelpTap()):
        _state = SessionState.listening;
        cmds.add(const HideHelpPanel());
        cmds.add(const StartIdleTimer(_idleDuration));
      case (SessionState.help, PenContact()):
        break;
      case (SessionState.help, IdleTimeout()):
        _state = SessionState.listening;
        cmds.add(const HideHelpPanel());
        cmds.add(const StartIdleTimer(_idleDuration));

      // conjuring
      case (SessionState.conjuring, MemoryConjureDone()):
        _state = SessionState.memoryShown;
        cmds.add(const StartIdleTimer(_memoryShownDuration));
      case (SessionState.conjuring, PenContact()):
        _state = SessionState.memoryShown;
        cmds.add(const StartIdleTimer(_memoryShownDuration));

      // memoryShown
      case (SessionState.memoryShown, MemoryDismissed()):
        _state = SessionState.listening;
        cmds.add(const HideMemoryPage());
        cmds.add(const RestorePageSnapshot());
        cmds.add(const StartIdleTimer(_idleDuration));
      case (SessionState.memoryShown, PenContact()):
        break;
      case (SessionState.memoryShown, IdleTimeout()):
        _state = SessionState.listening;
        cmds.add(const HideMemoryPage());
        cmds.add(const RestorePageSnapshot());
        cmds.add(const StartIdleTimer(_idleDuration));

      // 未列出的组合：保持当前状态，不输出命令。
      default:
        break;
    }
    _controller.add(_state);
    return cmds;
  }

  /// 重置状态机。
  void reset() {
    _state = SessionState.listening;
    _resetTurn();
    _controller.add(_state);
  }

  void _resetTurn() {
    _transcript = '';
    _reply = '';
    _pendingSentences = 0;
    _stopAfterCurrent = false;
    _lastInkBounds = InkBounds.zero;
  }
}
