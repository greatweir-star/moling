import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/models/session_state.dart';
import 'package:moling_app/core/state_machine/ink_bounds.dart';
import 'package:moling_app/core/state_machine/session_state_machine.dart';

const _b = InkBounds(left: 0, top: 0, right: 100, bottom: 50);

/// 按真实状态图把状态机驱动到 [target]。
///
/// 每条路径只发送最小事件序列；中间步骤产生的命令被丢弃——
/// 转移表用例只校验最终事件 [SessionStateMachine.send] 的输出。
void enter(SessionStateMachine sm, SessionState target) {
  switch (target) {
    case SessionState.listening:
      break;
    case SessionState.drinking:
      sm.send(const IdleTimeout(inkBounds: _b));
    case SessionState.thinking:
      enter(sm, SessionState.drinking);
      sm.send(const DrinkStageDone());
    case SessionState.replying:
      enter(sm, SessionState.thinking);
      sm.send(const InkReceived('x')); // 进入 replying，_pendingSentences = 1
    case SessionState.lingering:
      enter(sm, SessionState.replying);
      sm.send(const SentenceWriteDone()); // pending 1 -> 0
      sm.send(const StreamDone()); // 无待写句 -> lingering
    case SessionState.fadingReply:
      enter(sm, SessionState.lingering);
      sm.send(const LingerTimeout(inkBounds: _b));
    case SessionState.help:
      sm.send(const HelpTap());
    case SessionState.conjuring:
      enter(sm, SessionState.thinking);
      sm.send(const MemoryHintResolved('m'));
    case SessionState.memoryShown:
      enter(sm, SessionState.conjuring);
      sm.send(const MemoryConjureDone());
  }
}

void main() {
  group('SessionStateMachine 100% 转移表覆盖', () {
    final cases = [
      // listening
      (
        'listening + PenContact -> listening, CancelIdleTimer',
        SessionState.listening,
        const PenContact(),
        SessionState.listening,
        [isA<CancelIdleTimer>()],
      ),
      (
        'listening + PenLift -> listening, StartIdleTimer',
        SessionState.listening,
        const PenLift(),
        SessionState.listening,
        [isA<StartIdleTimer>()],
      ),
      (
        'listening + EraserContact -> listening, 无命令',
        SessionState.listening,
        const EraserContact(),
        SessionState.listening,
        <Matcher>[],
      ),
      (
        'listening + IdleTimeout empty -> listening',
        SessionState.listening,
        const IdleTimeout(pageEmpty: true),
        SessionState.listening,
        <Matcher>[],
      ),
      (
        'listening + IdleTimeout erased -> listening, SavePageSnapshot',
        SessionState.listening,
        const IdleTimeout(pageErased: true),
        SessionState.listening,
        [isA<SavePageSnapshot>()],
      ),
      (
        'listening + HelpTap -> help, ShowHelpPanel + StartIdleTimer',
        SessionState.listening,
        const HelpTap(),
        SessionState.help,
        [isA<ShowHelpPanel>(), isA<StartIdleTimer>()],
      ),
      (
        'listening + IdleTimeout help -> help',
        SessionState.listening,
        const IdleTimeout(isHelp: true),
        SessionState.help,
        [isA<ShowHelpPanel>(), isA<StartIdleTimer>()],
      ),
      (
        'listening + IdleTimeout normal -> drinking',
        SessionState.listening,
        const IdleTimeout(inkBounds: _b),
        SessionState.drinking,
        [
          isA<SavePageSnapshot>(),
          isA<RasterPage>(),
          isA<StartDrinkAnimation>(),
          isA<StartIdleTimer>(),
        ],
      ),

      // drinking
      (
        'drinking + PageRasterReady -> drinking, AskOracle',
        SessionState.drinking,
        const PageRasterReady('png'),
        SessionState.drinking,
        [isA<AskOracle>()],
      ),
      (
        'drinking + DrinkStageDone -> thinking',
        SessionState.drinking,
        const DrinkStageDone(),
        SessionState.thinking,
        [isA<CancelIdleTimer>(), isA<StartThinkAnimation>()],
      ),
      (
        'drinking + IdleTimeout -> thinking',
        SessionState.drinking,
        const IdleTimeout(),
        SessionState.thinking,
        [isA<CancelIdleTimer>(), isA<StartThinkAnimation>()],
      ),
      (
        'drinking + PenContact -> listening, CancelDrink',
        SessionState.drinking,
        const PenContact(),
        SessionState.listening,
        [
          isA<CancelDrinkAnimation>(),
          isA<RestorePageSnapshot>(),
          isA<StartIdleTimer>(),
        ],
      ),

      // thinking
      (
        'thinking + InkReceived -> replying, StartReplyAnimation',
        SessionState.thinking,
        const InkReceived('hello'),
        SessionState.replying,
        [isA<StartReplyAnimation>()],
      ),
      (
        'thinking + MemoryHintReceived -> thinking, ResolveMemoryHint',
        SessionState.thinking,
        const MemoryHintReceived('garden'),
        SessionState.thinking,
        [isA<ResolveMemoryHint>()],
      ),
      (
        'thinking + MemoryHintResolved -> conjuring, ShowMemoryPage',
        SessionState.thinking,
        const MemoryHintResolved('p1'),
        SessionState.conjuring,
        [isA<SavePageSnapshot>(), isA<ShowMemoryPage>()],
      ),
      (
        'thinking + TranscriptReceived -> thinking, 无命令',
        SessionState.thinking,
        const TranscriptReceived('t'),
        SessionState.thinking,
        <Matcher>[],
      ),
      (
        'thinking + StreamDone no reply -> listening',
        SessionState.thinking,
        const StreamDone(),
        SessionState.listening,
        [isA<StartIdleTimer>()],
      ),
      (
        'thinking + StreamError -> replying, EmitExcuse',
        SessionState.thinking,
        const StreamError('bad'),
        SessionState.replying,
        [isA<EmitExcuse>()],
      ),
      (
        'thinking + StreamTimeout -> replying, EmitExcuse',
        SessionState.thinking,
        const StreamTimeout(),
        SessionState.replying,
        [isA<EmitExcuse>()],
      ),
      (
        'thinking + OracleUnavailable -> replying, EmitExcuse',
        SessionState.thinking,
        const OracleUnavailable(),
        SessionState.replying,
        [isA<EmitExcuse>()],
      ),

      // replying
      (
        'replying + InkReceived -> replying, AppendReplySentence',
        SessionState.replying,
        const InkReceived('world'),
        SessionState.replying,
        [isA<AppendReplySentence>()],
      ),
      (
        'replying + TranscriptReceived -> replying, 无命令',
        SessionState.replying,
        const TranscriptReceived('t'),
        SessionState.replying,
        <Matcher>[],
      ),
      (
        'replying + SentenceWriteDone -> replying, FinishReplyAnimation',
        SessionState.replying,
        const SentenceWriteDone(),
        SessionState.replying,
        [isA<FinishReplyAnimation>()],
      ),
      (
        'replying + StreamDone no pending -> lingering, ArchiveTurn',
        SessionState.replying,
        const StreamDone(),
        SessionState.lingering,
        [isA<ArchiveTurn>(), isA<StartIdleTimer>()],
      ),
      (
        'replying + PenContact -> replying, StopAfterCurrent',
        SessionState.replying,
        const PenContact(),
        SessionState.replying,
        [isA<StopAfterCurrentSentence>()],
      ),
      (
        'replying + StreamError -> lingering, '
            'AppendReplySentence + ArchiveTurn',
        SessionState.replying,
        const StreamError('bad'),
        SessionState.lingering,
        [isA<AppendReplySentence>(), isA<ArchiveTurn>(), isA<StartIdleTimer>()],
      ),

      // lingering
      (
        'lingering + LingerTimeout -> fadingReply',
        SessionState.lingering,
        const LingerTimeout(inkBounds: _b),
        SessionState.fadingReply,
        [isA<StartFadeReplyAnimation>()],
      ),
      (
        'lingering + PenContact -> fadingReply',
        SessionState.lingering,
        const PenContact(inkBounds: _b),
        SessionState.fadingReply,
        [isA<StartFadeReplyAnimation>()],
      ),
      (
        'lingering + HelpTap -> help',
        SessionState.lingering,
        const HelpTap(),
        SessionState.help,
        [isA<ShowHelpPanel>(), isA<StartIdleTimer>()],
      ),

      // fadingReply
      (
        'fadingReply + ReplyFadeDone -> listening',
        SessionState.fadingReply,
        const ReplyFadeDone(),
        SessionState.listening,
        [isA<RestorePageSnapshot>(), isA<StartIdleTimer>()],
      ),
      (
        'fadingReply + PenContact -> fadingReply',
        SessionState.fadingReply,
        const PenContact(),
        SessionState.fadingReply,
        <Matcher>[],
      ),

      // help
      (
        'help + HelpTap -> listening',
        SessionState.help,
        const HelpTap(),
        SessionState.listening,
        [isA<HideHelpPanel>(), isA<StartIdleTimer>()],
      ),
      (
        'help + PenContact -> help',
        SessionState.help,
        const PenContact(),
        SessionState.help,
        <Matcher>[],
      ),
      (
        'help + IdleTimeout -> listening',
        SessionState.help,
        const IdleTimeout(),
        SessionState.listening,
        [isA<HideHelpPanel>(), isA<StartIdleTimer>()],
      ),

      // conjuring
      (
        'conjuring + MemoryConjureDone -> memoryShown',
        SessionState.conjuring,
        const MemoryConjureDone(),
        SessionState.memoryShown,
        [isA<StartIdleTimer>()],
      ),
      (
        'conjuring + PenContact -> memoryShown',
        SessionState.conjuring,
        const PenContact(),
        SessionState.memoryShown,
        [isA<StartIdleTimer>()],
      ),

      // memoryShown
      (
        'memoryShown + MemoryDismissed -> listening',
        SessionState.memoryShown,
        const MemoryDismissed(),
        SessionState.listening,
        [
          isA<HideMemoryPage>(),
          isA<RestorePageSnapshot>(),
          isA<StartIdleTimer>(),
        ],
      ),
      (
        'memoryShown + PenContact -> memoryShown',
        SessionState.memoryShown,
        const PenContact(),
        SessionState.memoryShown,
        <Matcher>[],
      ),
      (
        'memoryShown + IdleTimeout -> listening',
        SessionState.memoryShown,
        const IdleTimeout(),
        SessionState.listening,
        [
          isA<HideMemoryPage>(),
          isA<RestorePageSnapshot>(),
          isA<StartIdleTimer>(),
        ],
      ),
    ];

    for (final (
          name,
          startState,
          event,
          expectedState,
          matchers,
        ) in cases) {
      test(name, () {
        final sm = SessionStateMachine();
        // 按真实状态图进入起始状态。
        enter(sm, startState);
        // 转移表中 replying + StreamDone 指「无待写句」分支：
        // 标准进入留下 _pendingSentences=1，需先排空到 0 再发 StreamDone。
        if (startState == SessionState.replying && event is StreamDone) {
          sm.send(const SentenceWriteDone());
        }
        final cmds = sm.send(event);
        expect(sm.state, expectedState);
        expect(cmds.length, matchers.length);
        for (var i = 0; i < matchers.length; i++) {
          expect(cmds[i], matchers[i]);
        }
      });
    }
  });

  group('状态机序列场景', () {
    test('replying 中落笔打断：当前句写完后 fade', () {
      final sm = SessionStateMachine();
      sm.send(const IdleTimeout(inkBounds: _b));
      sm.send(const DrinkStageDone());
      sm.send(const InkReceived('first'));
      expect(sm.state, SessionState.replying);

      sm.send(const PenContact());
      expect(sm.state, SessionState.replying);
      final stop = sm.send(const SentenceWriteDone());
      expect(sm.state, SessionState.fadingReply);
      expect(stop, [isA<ArchiveTurn>(), isA<StartFadeReplyAnimation>()]);
    });

    test('drinking 中落笔取消，回到 listening', () {
      final sm = SessionStateMachine();
      sm.send(const IdleTimeout(inkBounds: _b));
      expect(sm.state, SessionState.drinking);
      final cmds = sm.send(const PenContact());
      expect(sm.state, SessionState.listening);
      expect(
        cmds,
        [
          isA<CancelDrinkAnimation>(),
          isA<RestorePageSnapshot>(),
          isA<StartIdleTimer>(),
        ],
      );
    });

    test('memory_hint 完整链路', () {
      final sm = SessionStateMachine();
      sm.send(const IdleTimeout(inkBounds: _b));
      sm.send(const DrinkStageDone());
      final cmds1 = sm.send(const MemoryHintReceived('garden'));
      expect(cmds1, [isA<ResolveMemoryHint>()]);
      expect(sm.state, SessionState.thinking);

      final cmds2 = sm.send(const MemoryHintResolved('p1'));
      expect(sm.state, SessionState.conjuring);
      expect(cmds2, [isA<SavePageSnapshot>(), isA<ShowMemoryPage>()]);
    });

    test('thinking 中 StreamDone 带 reply -> lingering 归档', () {
      // 完整一轮：thinking 收到首句 -> replying；该句写完(pending->0) ->
      // 流结束 -> 归档 lingering。（pending>0 时停留 replying，见下一条用例。）
      final sm = SessionStateMachine();
      sm.send(const IdleTimeout(inkBounds: _b));
      sm.send(const DrinkStageDone());
      sm.send(const InkReceived('hi')); // -> replying, _pendingSentences=1
      sm.send(const SentenceWriteDone()); // pending 1 -> 0，FinishReplyAnimation
      sm.send(const StreamDone()); // 无待写句 -> lingering，ArchiveTurn
      expect(sm.state, SessionState.lingering);
    });

    test('reset 回到 listening', () {
      final sm = SessionStateMachine();
      sm.send(const IdleTimeout(inkBounds: _b));
      sm.reset();
      expect(sm.state, SessionState.listening);
      expect(sm.send(const PenLift()), [isA<StartIdleTimer>()]);
    });
  });

  group('状态机内部标志子分支（转移表边界补全）', () {
    test('replying 落笔打断：stopAfterCurrent 后再写完当前句才 fade', () {
      final sm = SessionStateMachine();
      sm.send(const IdleTimeout(inkBounds: _b));
      sm.send(const DrinkStageDone());
      sm.send(const InkReceived('first'));
      sm.send(const PenContact()); // 置 stopAfterCurrent
      final cmds = sm.send(const SentenceWriteDone());
      expect(sm.state, SessionState.fadingReply);
      expect(cmds, [isA<ArchiveTurn>(), isA<StartFadeReplyAnimation>()]);
    });

    test('replying 中 StreamDone 但仍有未写句子：停留 replying，无命令', () {
      final sm = SessionStateMachine();
      sm.send(const IdleTimeout(inkBounds: _b));
      sm.send(const DrinkStageDone());
      sm.send(const InkReceived('a')); // pending=1
      final cmds = sm.send(const StreamDone());
      expect(sm.state, SessionState.replying);
      expect(cmds, isEmpty);
    });

    test('replying 中写完一句但还有后续：停留 replying，不提前 Finish', () {
      final sm = SessionStateMachine();
      sm.send(const IdleTimeout(inkBounds: _b));
      sm.send(const DrinkStageDone());
      sm.send(const InkReceived('a')); // pending=1
      sm.send(const InkReceived('b')); // pending=2
      final cmds = sm.send(const SentenceWriteDone());
      expect(sm.state, SessionState.replying);
      expect(cmds, isEmpty);
    });

    test('replying 置 stop 后到达的后续句子被忽略', () {
      final sm = SessionStateMachine();
      sm.send(const IdleTimeout(inkBounds: _b));
      sm.send(const DrinkStageDone());
      sm.send(const InkReceived('a'));
      sm.send(const PenContact()); // 置 stopAfterCurrent
      final cmds = sm.send(const InkReceived('b'));
      expect(sm.state, SessionState.replying);
      expect(cmds, isEmpty);
    });
  });

  group('纯 Dart 边界', () {
    test('状态机只用 InkBounds（非 dart:ui Rect），可在无 Flutter 环境实例化', () {
      final sm = SessionStateMachine();
      const b = InkBounds(left: 1, top: 2, right: 3, bottom: 4);
      expect(b.width, 2);
      expect(b.height, 2);

      sm.send(const IdleTimeout(inkBounds: b));
      expect(sm.state, SessionState.drinking);
      // 打断进入 fade，命令携带的边界是 InkBounds 而非 Rect。
      sm.send(const DrinkStageDone());
      sm.send(const InkReceived('x'));
      sm.send(const PenContact());
      final fadeCmds = sm.send(const SentenceWriteDone());
      final fade = fadeCmds.whereType<StartFadeReplyAnimation>().single;
      expect(fade.bounds, isA<InkBounds>());
    });
  });
}
