/// 会话编排控制器与书写输入层抽象。
///
/// [PaperSessionController] 持有状态机产出的全部 [Cmd] 并逐个执行，把异步
/// 结果以对应 [SessionEvent] 回灌状态机，串起 The Loop 的完整闭环。
///
/// 本文件只依赖 core / data 层与 `dart:async`，并以纯 Dart 可测试等价物
/// [SessionNotifier] 替代 Flutter 的 ChangeNotifier，便于在无 Flutter 绑定
/// 下用假实现单测；动画与绘制放到页面层。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:moling_app/core/divination/fortune_sticks.dart';
import 'package:moling_app/core/models/session_state.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/core/page_raster/page_raster.dart';
import 'package:moling_app/core/script_engine/script_engine.dart';
import 'package:moling_app/core/state_machine/ink_bounds.dart';
import 'package:moling_app/core/state_machine/session_state_machine.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';

/// 书写输入层抽象，供控制器读取 / 快照 / 恢复用户墨迹，不依赖 Flutter。
abstract class InkLayerHandle {
  /// 当前显示的全部已完成笔画（不可修改）。
  List<Stroke> get strokes;

  /// 返回当前已完成笔画的深拷贝快照。
  List<Stroke> snapshot();

  /// 用快照覆盖当前显示（取消饮墨时恢复）。
  void restore(List<Stroke> snapshot);

  /// 清空全部笔画。
  void clear();
}

/// 轻量可监听对象，等效 Flutter 的 ChangeNotifier 的
/// `addListener` / `removeListener` / `notifyListeners`，但不引入
/// `package:flutter`，便于纯 Dart 单测。
class SessionNotifier {
  final List<void Function()> _listeners = <void Function()>[];

  /// 注册状态变化监听者。
  void addListener(void Function() listener) => _listeners.add(listener);

  /// 注销状态变化监听者。
  void removeListener(void Function() listener) => _listeners.remove(listener);

  /// 通知全部监听者。
  void notifyListeners() {
    for (final listener in List<void Function()>.of(_listeners)) {
      listener();
    }
  }
}

/// 会话编排控制器：执行状态机命令、驱动逐笔回复与 Oracle 流缓冲。
class PaperSessionController extends SessionNotifier {
  /// 创建控制器，注入全部依赖以便单测。
  PaperSessionController({
    required this.inkHandle,
    required this.pageRaster,
    required this.glyphRasterizer,
    required this.scriptEngine,
    required this.oracleClient,
    required this.memoryRepository,
  }) : _sm = SessionStateMachine();

  /// 书写输入层句柄，用于读取 / 快照 / 恢复用户墨迹。
  final InkLayerHandle inkHandle;

  /// 页面栅格化器，将用户笔画渲染为上传给 Oracle 的 PNG。
  final PageRaster pageRaster;

  /// 字形栅格化器，供手写合成引擎细化西文字形。
  final GlyphRasterizer glyphRasterizer;

  /// 手写合成引擎，将回复句子合成为 [SpiritStroke] 序列。
  final ScriptEngine scriptEngine;

  /// Oracle 客户端，提交页面 PNG 并流式返回事件。
  final OracleClient oracleClient;

  /// 本地记忆仓库，负责归档与检索历史页。
  final MemoryRepository memoryRepository;

  final ScriptLayoutOptions _replyOptions = _defaultReplyOptions;
  final SessionStateMachine _sm;

  static const ScriptLayoutOptions _defaultReplyOptions = ScriptLayoutOptions(
    // 笔顺主通道 32px 清瘦耐看；fast 让逐笔书写整体提速 30%。
    maxWidth: 360,
    fontSize: 32,
    lineHeight: 46,
    speedProfile: SpeedProfile.fast,
  );

  static const Duration _tick = Duration(milliseconds: 16);
  static const int _fadeDurationMs = 600;

  Timer? _idleTimer;
  StreamSubscription<OracleEvent>? _oracleSub;
  Timer? _writeTimer;
  Timer? _fadeTimer;

  /// 书写/淡出动画的单调时钟（墙钟增量推进，帧率无关）。
  final Stopwatch _writeClock = Stopwatch();
  int _lastWriteClockMs = 0;
  final Stopwatch _fadeClock = Stopwatch();
  int _lastFadeClockMs = 0;
  List<SessionEvent> _buffered = <SessionEvent>[];

  List<Stroke>? _snapshot;

  final List<SpiritStroke> _replyStrokes = <SpiritStroke>[];
  final List<int> _replyDurations = <int>[];
  final List<int> _sentenceEnds = <int>[];
  int _cursor = 0;
  int _elapsedMs = 0;
  double _replyProgress = 0;
  double _replyOpacity = 1;
  int _fadeStart = 0;

  /// 正在进行的合成调用数（用于判断 StreamDone 是否已可安全回灌）。
  int _inflightSyntheses = 0;

  /// StreamDone 已到达但句子尚未画完，延迟回灌标记。
  bool _streamDonePending = false;

  /// 是否已触发"当前句写完后停止"（回复中落笔打断）。
  bool _stopAfterCurrent = false;

  /// 记忆 hint 解析进行中标记（E05：解析未完成时 DoneEvent 必须挂起）。
  bool _memoryResolvePending = false;

  /// 记忆解析期间到达的 DoneEvent 被挂起，待解析完成后再消费。
  bool _deferredDone = false;

  /// 待合成回复句子队列（逐句合成，打断时清空未开始句）。
  final List<String> _replyQueue = <String>[];

  /// 回复合成 worker 是否正在运行，避免重复启动。
  bool _replyWorkerBusy = false;

  /// 本轮回复世代号：每轮新回复递增；合成任务捕获世代号，完成后比对，
  /// 不匹配则丢弃（防止打断后迟到合成污染下一轮）。
  int _replyGeneration = 0;

  /// 是否已完成首句合成（首句 → visible，后续句 → staged）。
  bool _firstSentenceDone = false;

  /// 下一句在回复区的纵向排版起点。每句独立从 (0,0) 合成，进入可见层
  /// 时必须整体下移到上一句之下——否则多句叠写在同一位置
  /// （2026-07-16 真机反馈：两句回应重叠覆盖）。
  double _replyNextTop = 0;

  /// 句与句之间的纵向间距（逻辑像素）。
  static const double _sentenceGap = 10;

  /// 已合成但尚未开始绘制的后续句笔画（不可见，打断时丢弃；
  /// 坐标保持句内原始值，合并进可见层时才按 [_replyNextTop] 平移）。
  final List<SpiritStroke> _stagedStrokes = <SpiritStroke>[];

  /// 已合成但尚未开始绘制的后续句笔画时长。
  final List<int> _stagedDurations = <int>[];

  /// 已合成但尚未开始绘制的后续句边界（相对于 _stagedStrokes）。
  final List<int> _stagedSentenceEnds = <int>[];

  /// staged 中已完成的句子数量（含空句；空句也会产生边界项，不能仅靠
  /// strokes 列表为空判断是否还有待处理的句子）。
  int _stagedJobCount = 0;

  /// 控制器是否已被 dispose；disposed 后所有异步 continuation 应立即退出。
  bool _disposed = false;

  MemoryPage? _memoryPage;
  bool _helpVisible = false;

  /// 回复书写进度回调（0..已写笔画数，含小数）。
  void Function(double)? onReplyProgress;

  /// 回复淡出透明度回调（1 不透明 → 0 全隐）。
  void Function(double)? onReplyOpacity;

  /// 当前状态机状态。
  SessionState get state => _sm.state;

  /// 当前已合成的精灵回复笔画（同一列表实例，逐句追加）。
  List<SpiritStroke> get replyStrokes => _replyStrokes;

  /// 回复书写进度（0..已写笔画数，含小数）。
  double get replyProgress => _replyProgress;

  /// 回复整体透明度（淡出时下降）。
  double get replyOpacity => _replyOpacity;

  /// 正在浮现展示的记忆页（无则为 null）。
  MemoryPage? get memoryPage => _memoryPage;

  /// 是否处于帮助提示态。
  bool get helpVisible => _helpVisible;

  /// 命令循环：发事件给状态机，逐个执行产出的命令。
  List<Cmd> _dispatch(SessionEvent e) {
    final cmds = _sm.send(e);
    for (final c in cmds) {
      unawaited(_execute(c));
    }
    return cmds;
  }

  /// 用户落笔：以当前墨迹包围盒发 [PenContact]。
  void handlePenDown() {
    final bounds = _boundsOf(inkHandle.strokes);
    _dispatch(PenContact(inkBounds: bounds));
  }

  /// 用户抬笔：发 [PenLift]。
  void handlePenUp() => _dispatch(const PenLift());

  /// 用户点击帮助：发 [HelpTap]（帮助态 ↔ 监听态切换）。
  void handleHelpTap() => _dispatch(const HelpTap());

  /// 墨占求签已预约标记：下一次询墨改为本地起卦，不调用 Oracle。
  bool _divinationArmed = false;

  /// 求一签（菜单入口）。
  ///
  /// 纸上有字：立即以当前笔迹起卦（走饮墨 → 出签完整生命周期）；
  /// 纸上无字：预约起卦——用户写下心中所问、停笔后自然触发。
  /// 起卦为确定性算法（见 [FortuneSticks.pick]）：同页同日必得同签。
  void requestDivination() {
    _divinationArmed = true;
    final bounds = _boundsOf(inkHandle.strokes);
    if (bounds != null) {
      _dispatch(IdleTimeout(inkBounds: bounds));
    }
  }

  /// 饮墨动画结束：发 [DrinkStageDone] 并回灌缓冲的 Oracle 事件。
  void onDrinkStageDone() {
    _dispatch(const DrinkStageDone());
    _flushBuffered();
  }

  /// 回复淡出结束：发 [ReplyFadeDone]。
  void onReplyFadeDone() => _dispatch(const ReplyFadeDone());

  /// 记忆唤回动画结束：发 [MemoryConjureDone]。
  void onMemoryConjureDone() => _dispatch(const MemoryConjureDone());

  /// 记忆页被关闭：发 [MemoryDismissed]。
  void onMemoryDismissed() => _dispatch(const MemoryDismissed());

  /// 执行单个状态机命令。
  Future<void> _execute(Cmd cmd) async {
    switch (cmd) {
      case StartIdleTimer(:final duration):
        _startIdleTimer(duration);
      case CancelIdleTimer():
        _cancelIdleTimer();
      case RasterPage():
        await _executeRasterPage();
      case AskOracle(:final pngBase64):
        await _executeAskOracle(pngBase64);
      case StartDrinkAnimation():
        notifyListeners();
      case CancelDrinkAnimation():
        notifyListeners();
      case StartThinkAnimation():
        // 饮墨完成：清空已被"喝掉"的用户墨迹（快照已在饮墨开始时保存，
        // 归档与取消路径都以快照为准）。若不清空，回到 listening 后的
        // idle 超时会把同一页再"饮"一次（测试中表现为 Mock 无限重放）。
        inkHandle.clear();
        _flushBuffered();
        notifyListeners();
      case StartReplyAnimation(:final text):
        // 新回复轮：递增世代号，重置首句标志；迟到合成会被世代检查丢弃。
        _replyGeneration++;
        _firstSentenceDone = false;
        _replyQueue.insert(0, text);
        unawaited(_replyWorker());
      case AppendReplySentence(:final text):
        // 打断后不再接受后续句（冗余防御，状态机已忽略后续 InkReceived）。
        if (_stopAfterCurrent) return;
        _replyQueue.add(text);
        unawaited(_replyWorker());
      case FinishReplyAnimation():
        break;
      case StopAfterCurrentSentence():
        _stopAfterCurrent = true;
        _replyQueue.clear();
        // 清空已合成但尚未开始绘制的后续句；首句不受影响（generation
        // 只由 _resetReply 和 StartReplyAnimation 管理，跨轮保护）。
        _stagedStrokes.clear();
        _stagedDurations.clear();
        _stagedSentenceEnds.clear();
        _stagedJobCount = 0;
      case StartFadeReplyAnimation():
        _startFadeReply();
      case ArchiveTurn(:final transcript, :final reply):
        await _executeArchiveTurn(transcript, reply);
      case ResolveMemoryHint(:final hint):
        unawaited(_executeResolveHint(hint));
      case ShowMemoryPage(:final pageId):
        await _executeShowMemoryPage(pageId);
      case HideMemoryPage():
        _memoryPage = null;
        notifyListeners();
      case ShowHelpPanel():
        _helpVisible = true;
        notifyListeners();
      case HideHelpPanel():
        _helpVisible = false;
        notifyListeners();
      case EmitExcuse(:final reason):
        // 致歉/提示同样走逐句合成队列。
        // 精灵绝不把技术错误原文写在纸上：非白名单的 reason（网络异常、
        // 超时原文等）一律替换为亲和的中文致歉。
        _replyQueue.add(_friendlyExcuse(reason));
        unawaited(_replyWorker());
      case SavePageSnapshot():
        _snapshot = inkHandle.snapshot();
      case RestorePageSnapshot():
        if (_snapshot != null) inkHandle.restore(_snapshot!);
    }
  }

  Future<void> _executeRasterPage() async {
    final strokes = inkHandle.strokes;
    try {
      final result = await pageRaster.rasterize(
        PageRasterRequest(strokes: strokes),
      );
      if (_sm.state == SessionState.thinking) {
        // 栅格化落后于饮墨结束（真机长栅格化/高负载时序）：冻结状态机
        // 只在 drinking 接受 PageRasterReady，直接 dispatch 会被丢弃，
        // AskOracle 永不执行、整轮挂死在 thinking。此处等价执行询墨。
        await _executeAskOracle(result.pngBase64);
      } else {
        _dispatch(PageRasterReady(result.pngBase64));
      }
    } on Object {
      _dispatch(const StreamError('empty page'));
    }
  }

  /// 询墨时携带的记忆目录上限（⟦show:N⟧ 编号即目录序号）。
  static const int _catalogLimit = 30;

  /// 询墨时携带的近期对话页数（对话延续感）。
  static const int _recentDialogueLimit = 4;

  Future<void> _executeAskOracle(String pngBase64) async {
    // 墨占求签：拦截本次询墨，以饮墨前快照的笔迹本地起卦。
    // 事件走 _ingest 原路（饮墨中缓冲、thinking 回灌），生命周期与
    // 真实 Oracle 回应完全一致；不发网络请求。
    if (_divinationArmed) {
      _divinationArmed = false;
      final f = FortuneSticks.pick(
        strokes: _snapshot ?? inkHandle.strokes,
        date: DateTime.now(),
      );
      _ingest(InkReceived('第${f.number}签 · ${f.grade}'));
      for (final line in f.poem) {
        _ingest(InkReceived(line));
      }
      _ingest(InkReceived('解曰：${f.interpretation}'));
      _ingest(const TranscriptReceived('【求签】'));
      _ingest(const StreamDone());
      return;
    }
    unawaited(_oracleSub?.cancel());
    // 携带真实记忆上下文：目录让精灵能用 ⟦show:N⟧ 唤回旧页，
    // 近期对话让回应有延续感。读取失败不阻塞询墨（无上下文也能回应）。
    var catalog = const <MemoryCatalogItem>[];
    var recent = const <MemoryPage>[];
    try {
      catalog = await memoryRepository.catalog(_catalogLimit);
      recent = await memoryRepository.recentDialogue(_recentDialogueLimit);
    } on Object {
      // 忽略：按无记忆上下文继续。
    }
    if (_disposed) return;
    _oracleSub = oracleClient
        .commit(
          pngBase64: pngBase64,
          recentPages: recent,
          catalog: catalog,
          locale: 'zh',
        )
        .listen(_onOracleEvent);
  }

  void _onOracleEvent(OracleEvent event) {
    // debug 构建下输出 oracle 事件轨迹（release 零开销），供真机排障。
    assert(
      () {
        final detail = switch (event) {
          ErrorEvent(:final code, :final reason) => 'ERROR $code: $reason',
          InkEvent(:final text) => 'INK: $text',
          TranscriptEvent(:final text) => 'TRANSCRIPT: $text',
          _ => event.runtimeType.toString(),
        };
        // debug 排障轨迹需要直达 logcat，print 即为目的。
        // ignore: avoid_print
        print('[moling] oracle event: $detail (state=${_sm.state})');
        return true;
      }(),
      'debug 轨迹闭包恒真',
    );
    _ingest(_mapOracleEvent(event));
  }

  /// 回灌一个已映射的 Oracle 事件，按状态机当前态决定立即 dispatch 或缓冲。
  ///
  /// [StreamDone] 特殊处理：若队列/暂存/合成/绘制仍有未完结的句子，
  /// 则推迟回灌，待全部写完再由写笔定时器发回——否则状态机会在
  /// `_pendingSentences != 0` 时把 StreamDone 当作 no-op 吞掉，
  /// 导致回复写完后卡在 replying。
  void _ingest(SessionEvent mapped) {
    if (_sm.state == SessionState.thinking ||
        _sm.state == SessionState.replying) {
      if (mapped is StreamDone &&
          (_replyQueue.isNotEmpty ||
              _stagedJobCount > 0 ||
              _inflightSyntheses > 0 ||
              _cursor < _sentenceEnds.length)) {
        _streamDonePending = true;
        return;
      }
      // E05：记忆 hint 解析未完成时，DoneEvent 必须挂起，不得提前把会话
      // 结束到 listening，否则解析命中结果会被静默丢弃、记忆页不浮现。
      if (mapped is StreamDone && _memoryResolvePending) {
        _deferredDone = true;
        return;
      }
      _dispatch(mapped);
    } else {
      _buffered.add(mapped);
    }
  }

  SessionEvent _mapOracleEvent(OracleEvent e) => switch (e) {
    InkEvent(:final text, :final lang) => InkReceived(text, lang: lang),
    TranscriptEvent(:final text) => TranscriptReceived(text),
    ShowEvent(:final memoryHint) => MemoryHintReceived(memoryHint),
    DoneEvent() => const StreamDone(),
    ErrorEvent(:final reason) => StreamError(reason),
  };

  void _flushBuffered() {
    if (_buffered.isEmpty) return;
    final pending = _buffered;
    _buffered = <SessionEvent>[];
    for (final e in pending) {
      _ingest(e);
    }
  }

  /// 合成单句回复，按首句/后续句分流到 visible 或 staged。
  ///
  /// [generation] 为发起合成时的世代号；完成后按 disposed → generation
  /// → stop 顺序判定：disposed 后直接丢弃，generation 不匹配丢弃，
  /// 后续句在打断后丢弃（但当前句 A 继续完成）。
  Future<void> _synthesizeSentence(String text, int generation) async {
    _inflightSyntheses++;
    final result = await scriptEngine.synthesize(
      text,
      _replyOptions,
      rasterizer: glyphRasterizer,
    );
    // P1-2: disposed 后任何迟到结果都丢弃。
    if (_disposed) {
      return;
    }
    // 跨轮保护：世代不匹配说明本轮已结束，丢弃迟到结果。
    if (generation != _replyGeneration) {
      return;
    }
    // P1-1: 后续句（已标记首句完成）且已触发打断 → 丢弃，不写 staged。
    final isSubsequent = _firstSentenceDone;
    if (isSubsequent && _stopAfterCurrent) {
      _inflightSyntheses--;
      return;
    }
    if (!_firstSentenceDone) {
      // 首句：追加到可见笔画层（正在逐笔绘制）。
      if (result.strokes.isEmpty) {
        _sentenceEnds.add(_replyStrokes.length);
      } else {
        _appendToVisible(result.strokes);
      }
      _firstSentenceDone = true;
      _inflightSyntheses--;
      _ensureWriteTimer();
    } else {
      // 后续句：追加到暂存区（不可见，打断时丢弃）。
      _stagedJobCount++;
      if (result.strokes.isEmpty) {
        _stagedSentenceEnds.add(_stagedStrokes.length);
      } else {
        _stagedStrokes.addAll(result.strokes);
        _stagedDurations.addAll(result.strokes.map((s) => s.durationMs));
        _stagedSentenceEnds.add(_stagedStrokes.length);
      }
      _inflightSyntheses--;
      // 快写慢合成竞态：若可见句已全部画完、写笔定时器已自停，
      // staged 不会再被任何 tick 合并——必须立即合并并重启定时器，
      // 否则回复永远停在已画出的句子上（stuck in replying）。
      if (_writeTimer == null &&
          _cursor >= _sentenceEnds.length &&
          !_stopAfterCurrent) {
        _mergeFirstStagedToVisible();
        _ensureWriteTimer();
      }
    }
  }

  /// 逐句合成 worker：从队列取句子依次合成。
  ///
  /// 每个句子捕获当前世代号；打断后队列和 staged 被清空，worker 退出。
  /// 当前句绘制完成时，若 staged 非空且未打断，合并首条 staged → visible。
  Future<void> _replyWorker() async {
    if (_replyWorkerBusy) return;
    _replyWorkerBusy = true;
    try {
      while (_replyQueue.isNotEmpty && !_stopAfterCurrent) {
        final text = _replyQueue.removeAt(0);
        final gen = _replyGeneration;
        await _synthesizeSentence(text, gen);
      }
    } finally {
      _replyWorkerBusy = false;
    }
  }

  void _ensureWriteTimer() {
    if (_disposed) return;
    if (_writeTimer != null) return;
    _elapsedMs = 0;
    _writeClock
      ..reset()
      ..start();
    _lastWriteClockMs = 0;
    _writeTimer = Timer.periodic(_tick, _onWriteTick);
  }

  void _stopWriteTimer() {
    _writeTimer?.cancel();
    _writeTimer = null;
    _writeClock.stop();
  }

  void _onWriteTick(Timer _) {
    if (_cursor >= _sentenceEnds.length) {
      _stopWriteTimer();
      return;
    }
    // 按单调墙钟增量推进，而非每 tick 固定 +16ms：高负载下 Timer 掉帧
    // 时固定步长会让书写变慢动作（真机「回复太慢」的成因之一，同为
    // T0.4 终审「同基准时钟」教训的延伸）。
    final nowMs = _writeClock.elapsedMilliseconds;
    _elapsedMs += nowMs - _lastWriteClockMs;
    _lastWriteClockMs = nowMs;
    final endIdx = _sentenceEnds[_cursor];
    final startIdx = _cursor == 0 ? 0 : _sentenceEnds[_cursor - 1];
    var prog = startIdx.toDouble();
    var t = 0;
    for (var i = startIdx; i < endIdx; i++) {
      final d = _replyDurations[i];
      if (d <= 0 || _elapsedMs <= t + d) {
        prog += d <= 0 ? 1.0 : (_elapsedMs - t) / d;
        break;
      }
      t += d;
      prog += 1;
    }
    _replyProgress = prog;
    _notifyProgress();
    if (prog >= endIdx) {
      _cursor++;
      _elapsedMs = 0;
      _dispatch(const SentenceWriteDone());

      // 当前句画完，若未打断且有暂存的后续句，合并首句到可见层。
      if (!_stopAfterCurrent && _stagedJobCount > 0) {
        _mergeFirstStagedToVisible();
      }

      // 全部句子画完、无暂存、无在途合成 → 补发挂起的 StreamDone。
      if (_streamDonePending &&
          _inflightSyntheses == 0 &&
          _cursor >= _sentenceEnds.length &&
          _stagedJobCount == 0 &&
          !_stopAfterCurrent) {
        _streamDonePending = false;
        _dispatch(const StreamDone());
      }
    }
  }

  /// 把一句的笔画平移到 [_replyNextTop] 后追加进可见层，
  /// 并把 [_replyNextTop] 推进到该句底部 + 句间距。
  void _appendToVisible(List<SpiritStroke> strokes) {
    final dy = _replyNextTop;
    final translated = dy == 0
        ? strokes
        : strokes
              .map(
                (s) => SpiritStroke(
                  points: s.points
                      .map((p) => SpiritPoint(p.x, p.y + dy))
                      .toList(),
                  width: s.width,
                  durationMs: s.durationMs,
                ),
              )
              .toList();
    _replyStrokes.addAll(translated);
    _replyDurations.addAll(translated.map((s) => s.durationMs));
    _sentenceEnds.add(_replyStrokes.length);

    // 推进纵向起点：取本句自然笔迹（x ≥ 0；测试 marker 用负坐标标记，
    // 不参与排版度量）的最大 y + 句间距。
    var bottom = dy;
    for (final s in translated) {
      for (final p in s.points) {
        if (p.x >= 0 && p.y > bottom) bottom = p.y;
      }
    }
    _replyNextTop = bottom + _sentenceGap;
  }

  /// 将 staged 中首条句子合并到可见笔画列表。
  ///
  /// 合并后更新 [_sentenceEnds] 边界，后续 staged 边界重算。
  /// 空句也可能留有 `_stagedJobCount` 和 `_stagedSentenceEnds` 边界项，
  /// 因此用 job 计数而非 `_stagedStrokes.isEmpty` 判断是否有待处理句子。
  void _mergeFirstStagedToVisible() {
    if (_stagedJobCount == 0) return;
    _stagedJobCount--;
    if (_stagedStrokes.isEmpty) {
      // 空后续句：只消费边界，不合并笔画。
      _sentenceEnds.add(_replyStrokes.length);
      _stagedSentenceEnds.removeAt(0);
      return;
    }
    final consumed = _stagedSentenceEnds.first;
    _appendToVisible(_stagedStrokes.sublist(0, consumed));

    _stagedStrokes.removeRange(0, consumed);
    _stagedDurations.removeRange(0, consumed);
    _stagedSentenceEnds.removeAt(0);
    for (var i = 0; i < _stagedSentenceEnds.length; i++) {
      _stagedSentenceEnds[i] -= consumed;
    }
  }

  void _startFadeReply() {
    _stopWriteTimer();
    _fadeStart = 0;
    _fadeClock
      ..reset()
      ..start();
    _lastFadeClockMs = 0;
    _fadeTimer?.cancel();
    _fadeTimer = Timer.periodic(_tick, _onFadeTick);
  }

  void _onFadeTick(Timer _) {
    // 与书写动画同理：墙钟增量推进，避免高负载下淡出变慢动作。
    final nowMs = _fadeClock.elapsedMilliseconds;
    _fadeStart += nowMs - _lastFadeClockMs;
    _lastFadeClockMs = nowMs;
    final frac = (_fadeStart / _fadeDurationMs).clamp(0.0, 1.0);
    _replyOpacity = 1 - frac;
    _notifyOpacity();
    if (frac >= 1) {
      _fadeTimer?.cancel();
      _fadeTimer = null;
      _resetReply();
      _dispatch(const ReplyFadeDone());
    }
  }

  void _resetReply() {
    _inflightSyntheses = 0;
    _streamDonePending = false;
    _stopAfterCurrent = false;
    _memoryResolvePending = false;
    _deferredDone = false;
    _firstSentenceDone = false;
    _replyQueue.clear();
    _replyWorkerBusy = false;
    _replyGeneration++; // 使任何在途的迟到合成失效
    _replyStrokes.clear();
    _replyDurations.clear();
    _sentenceEnds.clear();
    _replyNextTop = 0;
    _stagedStrokes.clear();
    _stagedDurations.clear();
    _stagedSentenceEnds.clear();
    _stagedJobCount = 0;
    _cursor = 0;
    _elapsedMs = 0;
    _replyProgress = 0;
    _replyOpacity = 1;
    _notifyProgress();
    _notifyOpacity();
    notifyListeners();
  }

  void _notifyProgress() => onReplyProgress?.call(_replyProgress);

  void _notifyOpacity() => onReplyOpacity?.call(_replyOpacity);

  /// 已是亲和中文、允许原样写在纸上的致歉文案。
  static const Set<String> _friendlyExcuses = {
    '没能保存这一页',
    '暂时没有找到相关的记忆',
  };

  /// 把技术性错误缘由映射为可写在纸上的致歉。
  ///
  /// 状态机的 `EmitExcuse` 会携带 StreamError 的原始 reason（可能是
  /// 异常原文如 "Failed host lookup"），精灵绝不把这类文本写出来。
  String _friendlyExcuse(String reason) {
    if (_friendlyExcuses.contains(reason)) return reason;
    return '墨迹被风吹散了，请稍后再写给我。';
  }

  Future<void> _executeArchiveTurn(String transcript, String reply) async {
    // 入口处深拷贝可见笔画快照（逐笔复制 points，不可变）。
    final spiritSnapshot = _replyStrokes
        .map(
          (s) => SpiritStroke(
            points: List<SpiritPoint>.from(s.points),
            width: s.width,
            durationMs: s.durationMs,
          ),
        )
        .toList();
    // 用户笔迹以饮墨时保存的快照为准：饮墨动画会清空可见墨迹层，
    // 归档时 inkHandle 可能已为空。
    final userStrokes = _snapshot ?? inkHandle.snapshot();
    try {
      await memoryRepository.append(
        MemoryPage(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          createdAt: DateTime.now(),
          transcript: transcript,
          reply: reply,
          strokes: userStrokes,
          spirit: spiritSnapshot,
        ),
      );
      // 归档成功即翻页：淡出结束后的 RestorePageSnapshot 不再恢复
      // 已被饮下的字迹（取消饮墨的恢复路径不受影响——那条路径不归档）。
      _snapshot = null;
    } on Object {
      unawaited(_execute(const EmitExcuse('没能保存这一页')));
    }
  }

  Future<void> _executeResolveHint(String hint) async {
    _memoryResolvePending = true;
    try {
      final pages = await memoryRepository.search(hint);
      if (pages.isNotEmpty) {
        _dispatch(MemoryHintResolved(pages.first.id));
      } else {
        unawaited(_execute(const EmitExcuse('暂时没有找到相关的记忆')));
      }
    } on Object {
      unawaited(_execute(const EmitExcuse('暂时没有找到相关的记忆')));
    } finally {
      _memoryResolvePending = false;
      _maybeFlushDeferredDone();
    }
  }

  /// 记忆解析完成后，若期间有被挂起的 DoneEvent，按当前状态消费它：
  /// 命中时当前态为 conjuring，StreamDone 为 no-op（记忆页继续展示）；
  /// 未命中时已转致歉回复，StreamDone 在 replying 且有待写句时同样无副作用。
  void _maybeFlushDeferredDone() {
    if (!_deferredDone) return;
    _deferredDone = false;
    _dispatch(const StreamDone());
  }

  Future<void> _executeShowMemoryPage(String pageId) async {
    try {
      final page = await memoryRepository.get(pageId);
      if (page != null) {
        _memoryPage = page;
        notifyListeners();
      } else {
        _dispatch(const MemoryDismissed());
      }
    } on Object {
      _dispatch(const MemoryDismissed());
    }
  }

  void _startIdleTimer(Duration duration) {
    _cancelIdleTimer();
    _idleTimer = Timer(duration, () {
      _idleTimer = null;
      final bounds = _boundsOf(inkHandle.strokes);
      // 空页必须显式标记 pageEmpty：饮墨完成后墨迹层已被清空，
      // 若淡出回 listening 后的 idle 超时仍按非空处理，会"饮"下一张
      // 空页 → RasterPage 抛空页异常 → StreamError 在 drinking 被忽略
      // → 永久卡 thinking（真机"写字无响应"的根因）。
      _dispatch(
        IdleTimeout(
          inkBounds: bounds ?? InkBounds.zero,
          pageEmpty: bounds == null,
        ),
      );
    });
  }

  void _cancelIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  InkBounds? _boundsOf(List<Stroke> strokes) {
    if (strokes.isEmpty) return null;
    var left = double.infinity;
    var top = double.infinity;
    var right = double.negativeInfinity;
    var bottom = double.negativeInfinity;
    for (final s in strokes) {
      for (final p in s.points) {
        left = math.min(left, p.x);
        top = math.min(top, p.y);
        right = math.max(right, p.x);
        bottom = math.max(bottom, p.y);
      }
    }
    return InkBounds(left: left, top: top, right: right, bottom: bottom);
  }

  /// 释放全部定时器与流订阅。
  void dispose() {
    _idleTimer?.cancel();
    _oracleSub?.cancel();
    _writeTimer?.cancel();
    _fadeTimer?.cancel();
    _replyQueue.clear();
    _stagedStrokes.clear();
    _stagedDurations.clear();
    _stagedSentenceEnds.clear();
    _replyStrokes.clear();
    _replyDurations.clear();
    _sentenceEnds.clear();
    _disposed = true;
    _replyGeneration++; // 使任何在途的迟到合成失效
    _listeners.clear();
    onReplyProgress = null;
    onReplyOpacity = null;
  }
}
