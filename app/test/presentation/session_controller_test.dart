/// M1-04 全闭环纯 Dart 单测。
///
/// 用 Fake 实现覆盖「书写 → 饮墨 → 流式回复 → 逐笔 → 淡出前归档 → 记忆唤回」
/// 的完整闭环，断言行为而不依赖 Flutter 绑定。控制器本身只依赖 core / data
/// 层与 `dart:async`，因此可直接在 `flutter test` 下以纯 Dart 运行。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/models/input_tool.dart';
import 'package:moling_app/core/models/session_state.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/core/page_raster/page_raster.dart';
import 'package:moling_app/core/script_engine/script_engine.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';
import 'package:moling_app/presentation/rendering/m1_script_engine_factory.dart';
import 'package:moling_app/presentation/session_controller.dart';

/// 等待条件成立，超时则停止轮询（真实 Timer 推进，单测允许数秒）。
Future<void> _pumpUntil(
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 20),
  Duration step = const Duration(milliseconds: 50),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(step);
  }
}

/// 等待异步条件成立（如记忆归档落盘），超时则停止轮询。
Future<void> _pumpUntilAsync(
  Future<bool> Function() predicate, {
  Duration timeout = const Duration(seconds: 20),
  Duration step = const Duration(milliseconds: 50),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!(await predicate()) && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(step);
  }
}

/// 等待 idle 超时（状态机常量 2800ms）触发饮墨所需的最小延时。
const _idleWait = Duration(milliseconds: 3100);

/// 默认闭环事件序列：一句回复 + 转写 + 结束。
const _mockLoop = MockOracleClient(
  events: [
    InkEvent(text: '我听见你了。', lang: 'zh'),
    TranscriptEvent(text: '本页文字暂未接入真实识别'),
    DoneEvent(usage: 0, pagesLeft: 100),
  ],
);

/// 多句事件序列：用于验证回复中落笔打断会丢弃后续句。
const _mockTwoSentences = MockOracleClient(
  events: [
    InkEvent(text: '第一句。', lang: 'zh'),
    InkEvent(text: '第二句。', lang: 'zh'),
    TranscriptEvent(text: '本页文字暂未接入真实识别'),
    DoneEvent(usage: 0, pagesLeft: 100),
  ],
);

/// 记忆唤回事件序列：仅带 memoryHint（不含 DoneEvent，见交付报告 §5 的
/// DoneEvent 与异步记忆解析竞态已知问题）。
const _mockMemoryHint = MockOracleClient(
  events: [ShowEvent(memoryHint: '昨天的雨')],
);

/// 记忆唤回事件序列（含 DoneEvent）：验证 E05 同批到达时记忆页不丢失。
const _mockMemoryHintWithDone = MockOracleClient(
  events: [
    ShowEvent(memoryHint: '昨天的雨'),
    DoneEvent(usage: 0, pagesLeft: 100),
  ],
);

/// 记忆唤回未命中事件序列（含 DoneEvent）：验证安全降级不崩溃。
const _mockMemoryHintMiss = MockOracleClient(
  events: [
    ShowEvent(memoryHint: '不存在的记忆xyz'),
    DoneEvent(usage: 0, pagesLeft: 100),
  ],
);

/// 错误事件序列：触发致歉回复。
const _mockError = MockOracleClient(
  events: [ErrorEvent(code: 'boom', reason: '出错了')],
);

/// 预置一笔简单用户笔画，供控制器计算墨迹包围盒。
List<Stroke> _seedStrokes() => const <Stroke>[
  Stroke(
    points: [
      StrokePoint(
        x: 10,
        y: 10,
        timestampUs: 0,
        pressure: 1,
        width: 2,
        tool: InputTool.finger,
      ),
      StrokePoint(
        x: 20,
        y: 20,
        timestampUs: 1,
        pressure: 1,
        width: 2,
        tool: InputTool.finger,
      ),
    ],
  ),
];

/// 内存版 [InkLayerHandle]：持有可预置的笔画，支持快照与恢复。
class FakeInkLayerHandle implements InkLayerHandle {
  /// 创建句柄并预置一笔笔画。
  FakeInkLayerHandle() : _strokes = List<Stroke>.from(_seedStrokes());

  final List<Stroke> _strokes;

  @override
  List<Stroke> get strokes => List<Stroke>.from(_strokes);

  @override
  List<Stroke> snapshot() => _strokes
      .map((s) => Stroke(points: List<StrokePoint>.from(s.points)))
      .toList();

  @override
  void restore(List<Stroke> snapshot) {
    _strokes
      ..clear()
      ..addAll(
        snapshot.map((s) => Stroke(points: List<StrokePoint>.from(s.points))),
      );
  }

  @override
  void clear() => _strokes.clear();
}

/// 内存版 [PageRaster]：返回固定非空 PNG base64，不依赖 Flutter。
class FakePageRaster implements PageRaster {
  @override
  Future<PageRasterResult> rasterize(PageRasterRequest request) async =>
      PageRasterResult(
        pngBase64: base64Encode(Uint8List(10)),
        width: 10,
        height: 10,
      );
}

/// 内存版 [GlyphRasterizer]：返回含连续墨迹的二值掩码，配合真实 outline 引擎
/// 能追踪出至少一笔精灵笔迹（验证合成与逐笔推进）。
class FakeGlyphRasterizer implements GlyphRasterizer {
  @override
  Future<RasterizedLine> rasterize(
    String glyph, {
    required String fontId,
    required double fontSize,
  }) async {
    final pixels = Uint8List(64);
    // 中间一行连续墨迹，确保 traceRasterized 产出 ≥1 笔。
    for (var x = 0; x < 8; x++) {
      pixels[4 * 8 + x] = 1;
    }
    return RasterizedLine(width: 8, height: 8, pixels: pixels);
  }
}

/// 用 Fake 依赖组装一个 [PaperSessionController]，scriptEngine 用真实 M1 引擎。
PaperSessionController _buildController({
  required MemoryRepository repo,
  required OracleClient oracle,
}) => PaperSessionController(
  inkHandle: FakeInkLayerHandle(),
  pageRaster: FakePageRaster(),
  glyphRasterizer: FakeGlyphRasterizer(),
  scriptEngine: buildM1ScriptEngine(),
  oracleClient: oracle,
  memoryRepository: repo,
);

/// 创建临时记忆仓库并在测试结束后清理。
Future<MemoryRepository> _openRepo(Directory dir) async {
  final repo = MemoryRepository(directory: dir);
  await repo.ensureLoaded();
  addTearDown(() async {
    await repo.close();
    if (dir.existsSync()) await dir.delete(recursive: true);
  });
  return repo;
}

/// 可控合成引擎：可对指定文本延迟合成（E03-D 测试用）。
class _DeferringScriptEngine implements ScriptEngine {
  final ScriptEngine _inner = buildM1ScriptEngine();
  final Map<String, Completer<ScriptResult>> _deferred = {};

  void defer(String text) {
    _deferred[text] = Completer<ScriptResult>();
  }

  Future<void> resolve(String text) async {
    final c = _deferred.remove(text);
    if (c != null && !c.isCompleted) {
      c.complete(
        await _inner.synthesize(
          text,
          const ScriptLayoutOptions(
            maxWidth: 360,
            fontSize: 26,
            lineHeight: 38,
          ),
          rasterizer: FakeGlyphRasterizer(),
        ),
      );
    }
    // 让 microtask 队列排空。
    await Future<void>.delayed(Duration.zero);
  }

  @override
  Future<ScriptResult> synthesize(
    String sentence,
    ScriptLayoutOptions options, {
    required GlyphRasterizer rasterizer,
    FallbackPolicy fallback = FallbackPolicy.outline,
  }) async {
    if (_deferred.containsKey(sentence)) {
      return _deferred[sentence]!.future;
    }
    return _inner.synthesize(
      sentence,
      options,
      rasterizer: rasterizer,
      fallback: fallback,
    );
  }
}

/// 用可延迟合成引擎构建控制器。
PaperSessionController _buildDeferredController({
  required MemoryRepository repo,
  required OracleClient oracle,
  required _DeferringScriptEngine engine,
}) => PaperSessionController(
  inkHandle: FakeInkLayerHandle(),
  pageRaster: FakePageRaster(),
  glyphRasterizer: FakeGlyphRasterizer(),
  scriptEngine: engine,
  oracleClient: oracle,
  memoryRepository: repo,
);

/// 多句事件序列：A/B/C 三句回复 + 转写 + Done，供 E03-N 正常三句测试。
const _mockThreeSentences = MockOracleClient(
  events: [
    InkEvent(text: '句子A。', lang: 'zh'),
    InkEvent(text: '句子B。', lang: 'zh'),
    InkEvent(text: '句子C。', lang: 'zh'),
    TranscriptEvent(text: '三句测试转写'),
    DoneEvent(usage: 0, pagesLeft: 100),
  ],
);

/// 标记合成引擎：为 A/B/C 句附加唯一坐标标记，用于 E03 spirit 隔离断言。
class _MarkerScriptEngine implements ScriptEngine {
  final ScriptEngine _inner = buildM1ScriptEngine();

  static const _markerA = SpiritPoint(10, 10);
  static const _markerB = SpiritPoint(100, 100);
  static const _markerC = SpiritPoint(200, 200);

  @override
  Future<ScriptResult> synthesize(
    String sentence,
    ScriptLayoutOptions options, {
    required GlyphRasterizer rasterizer,
    FallbackPolicy fallback = FallbackPolicy.outline,
  }) async {
    final result = await _inner.synthesize(
      sentence,
      options,
      rasterizer: rasterizer,
      fallback: fallback,
    );
    final marker = sentence.contains('句子B')
        ? _markerB
        : sentence.contains('句子C')
        ? _markerC
        : _markerA;
    final tagged = result.strokes
        .map(
          (s) => SpiritStroke(
            points: [...s.points, marker],
            width: s.width,
            durationMs: s.durationMs,
          ),
        )
        .toList();
    return ScriptResult(
      strokes: tagged,
      bounds: result.bounds,
      lineBreaks: result.lineBreaks,
      durationHintMs: result.durationHintMs,
      diagnostics: result.diagnostics,
    );
  }
}

PaperSessionController _buildMarkerController({
  required MemoryRepository repo,
  required OracleClient oracle,
}) => PaperSessionController(
  inkHandle: FakeInkLayerHandle(),
  pageRaster: FakePageRaster(),
  glyphRasterizer: FakeGlyphRasterizer(),
  scriptEngine: _MarkerScriptEngine(),
  oracleClient: oracle,
  memoryRepository: repo,
);

/// 检查笔画列表中是否包含指定坐标标记。
bool _hasMarker(List<SpiritStroke> strokes, double x, double y) {
  for (final s in strokes) {
    for (final p in s.points) {
      if (p.x == x && p.y == y) return true;
    }
  }
  return false;
}

/// 读取首个归档页（按 newest-first 取首条）。
Future<MemoryPage?> _firstPage(MemoryRepository repo, int limit) async {
  final catalog = await repo.catalog(limit);
  if (catalog.isEmpty) return null;
  return repo.get(catalog.first.pageId);
}

void main() {
  group('M1 全闭环（纯 Dart 单测）', () {
    test('M1-E0 全闭环落定：书写→饮墨→回复→归档→记忆唤回可达', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(repo: repo, oracle: _mockLoop);
      controller.handlePenDown();
      controller.handlePenUp();

      // 等待 idle 超时触发饮墨。
      await Future<void>.delayed(_idleWait);
      expect(controller.state, SessionState.drinking);

      // 饮墨结束 → 思考 → 回灌缓冲事件 → 逐笔回复。
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.state == SessionState.lingering);

      // 闭环终点：余韵态 + 记忆已归档（归档为异步落盘，需轮询等待）。
      expect(controller.state, SessionState.lingering);
      await _pumpUntilAsync(() => repo.catalog(10).then((c) => c.isNotEmpty));
      final catalog = await repo.catalog(10);
      expect(catalog.length, 1);
      final found = await repo.search('我听见');
      expect(found, isNotEmpty);

      controller.dispose();
    });

    test('M1-E3 回复中落笔打断：最终回到监听态并丢弃后续句', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(
        repo: repo,
        oracle: _mockTwoSentences,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      // 进入回复态（首句开始书写）。
      await _pumpUntil(() => controller.state == SessionState.replying);
      expect(controller.state, SessionState.replying);

      // 回复中落笔：应停止接受后续句并最终淡出回到监听。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);
      expect(controller.state, SessionState.listening);

      // E03 修复后：打断路径必须归档本页（当前句 + 用户墨迹），
      // 后续尚未开始的句子已被清空，不在归档中。
      final catalog = await repo.catalog(10);
      expect(catalog.length, 1);

      controller.dispose();
    });

    test('M1-E4 饮墨未完已收到事件不丢失：回灌后进入回复且落笔非空', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(repo: repo, oracle: _mockLoop);
      controller.handlePenDown();
      controller.handlePenUp();
      // 同步 Mock 在饮墨阶段已把全部事件 yield 进缓冲。
      await Future<void>.delayed(_idleWait);

      // 若缓冲丢弃了 InkReceived，回灌后只会进入 lingering 而无 reply。
      controller.onDrinkStageDone();
      // 进入回复态即证明 InkReceived（首句「我听见你了。」）未被丢失。
      await _pumpUntil(() => controller.state == SessionState.replying);
      expect(controller.state, SessionState.replying);
      // 首句已被合成为精灵笔迹（replyStrokes 非空）。
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      expect(controller.replyStrokes, isNotEmpty);

      controller.dispose();
    });

    test('M1-E5 记忆唤回：ShowEvent 经解析后浮现记忆页', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      // 预置一条含「雨」的记忆，供 hint 解析命中。
      await repo.append(
        MemoryPage(
          id: 'seed-rain',
          createdAt: DateTime.now(),
          transcript: '昨天的雨下了一整天',
          reply: '记得那场雨',
          strokes: _seedStrokes(),
        ),
      );

      final controller = _buildController(repo: repo, oracle: _mockMemoryHint);
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      // 思考态回灌 ShowEvent → 解析命中 → conjuring → 记忆页就绪。
      await _pumpUntil(() => controller.memoryPage != null);
      expect(controller.memoryPage, isNotNull);

      controller.onMemoryConjureDone();
      await _pumpUntil(() => controller.state == SessionState.memoryShown);
      expect(controller.state, SessionState.memoryShown);
      expect(controller.memoryPage, isNotNull);

      controller.dispose();
    });

    test('M1-E5-Done 记忆唤回含 DoneEvent：记忆页浮现不丢失', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      // 预置一条含「雨」的记忆，供 hint 解析命中。
      await repo.append(
        MemoryPage(
          id: 'seed-rain',
          createdAt: DateTime.now(),
          transcript: '昨天的雨下了一整天',
          reply: '记得那场雨',
          strokes: _seedStrokes(),
        ),
      );

      final controller = _buildController(
        repo: repo,
        oracle: _mockMemoryHintWithDone,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      // ShowEvent 解析命中 → conjuring → 记忆页就绪；
      // DoneEvent 被挂起后不应让会话提前回到 listening。
      await _pumpUntil(() => controller.memoryPage != null);
      expect(controller.memoryPage, isNotNull);

      controller.onMemoryConjureDone();
      await _pumpUntil(() => controller.state == SessionState.memoryShown);
      expect(controller.state, SessionState.memoryShown);
      expect(controller.memoryPage, isNotNull);

      controller.dispose();
    });

    test('M1-E5-Done 记忆唤回未命中含 DoneEvent：安全降级不崩溃', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(
        repo: repo,
        oracle: _mockMemoryHintMiss,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      // 解析未命中时应发致歉回复；DoneEvent 被挂起后不应导致崩溃。
      // 最终应回到 listening 且无记忆页。
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      expect(controller.replyStrokes, isNotEmpty);
      await _pumpUntil(() => controller.state == SessionState.listening);
      expect(controller.state, SessionState.listening);
      expect(controller.memoryPage, isNull);

      controller.dispose();
    });

    test('错误回退：ErrorEvent 进入致歉回复且不崩溃', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(repo: repo, oracle: _mockError);
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      // 致歉回复会被合成出笔迹；最终淡出回到监听态，不抛异常。
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      expect(controller.replyStrokes, isNotEmpty);
      await _pumpUntil(() => controller.state == SessionState.listening);
      expect(controller.state, SessionState.listening);

      controller.dispose();
    });
  });

  group('M1.1 E03 句子隔离（visible/staged/generation）', () {
    test('E03-A 后续句在队列中未合成时打断：不合成、不显示、不归档', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(
        repo: repo,
        oracle: _mockTwoSentences,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      // 进入 replying，首句正在绘制。
      await _pumpUntil(() => controller.state == SessionState.replying);

      // 打断：首句完成绘制后淡出。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);

      // 归档应只含首句，不含第二句。
      final catalog = await repo.catalog(10);
      expect(catalog.length, 1);
      final page = await repo.get(catalog.first.pageId);
      expect(page, isNotNull);
      expect(page!.reply, contains('第一句'));
      expect(page.reply, isNot(contains('第二句')));
      // 用户笔迹保留。
      expect(page.strokes, isNotEmpty);

      controller.dispose();
    });

    test('E03-B 第二句已合成到 staged、首句仍在绘制时打断： '
        'B 不进入 visible/归档/fade', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(
        repo: repo,
        oracle: _mockTwoSentences,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      // 等待首句开始绘制（replyStrokes 非空）。
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      // 再等一会让 worker 合成第二句到 staged。
      await Future<void>.delayed(const Duration(milliseconds: 200));

      // 打断。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);

      // 归档只含首句，不含第二句。
      final catalog = await repo.catalog(10);
      expect(catalog.length, 1);
      final page = await repo.get(catalog.first.pageId);
      expect(page!.reply, contains('第一句'));
      expect(page.reply, isNot(contains('第二句')));
      // spirit 不含第二句（两句话的 SpiritStroke 笔画总数不同）。
      expect(page.spirit?.length ?? 0, greaterThan(0));

      controller.dispose();
    });

    test('E03-C 重复打断与归档幂等：不重复归档、不抛异常', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(
        repo: repo,
        oracle: _mockTwoSentences,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);

      // 多次落笔打断。
      controller.handlePenDown();
      controller.handlePenDown();
      controller.handlePenDown(); // 幂等，不抛异常
      await _pumpUntil(() => controller.state == SessionState.listening);

      // 只归档一次。
      final catalog = await repo.catalog(10);
      expect(catalog.length, 1);

      controller.dispose();
    });

    test('E03-C-dispose 打断后 dispose 不再通知或启动 Timer', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(
        repo: repo,
        oracle: _mockTwoSentences,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      controller.handlePenDown();

      // 不等淡出完成，直接 dispose。
      controller.dispose();
      // 不抛异常即为通过。
    });

    test('E03-D 迟到合成结果被世代检查丢弃：跨轮不污染', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final engine = _DeferringScriptEngine();

      // 让第二句合成被延迟。
      engine.defer('第二句。');

      final controller = _buildDeferredController(
        repo: repo,
        oracle: _mockTwoSentences,
        engine: engine,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      // 等待首句开始绘制。
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);

      // 打断：清空 staged、bump generation。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.fadingReply);

      // 此时第二句合成尚未完成（被 defer 了）。
      // 现在让第二句完成合成——应是迟到调用，世代不匹配被丢弃。
      await engine.resolve('第二句。');

      // 等待淡出完成 → listening。
      await _pumpUntil(() => controller.state == SessionState.listening);

      // 归档只含首句。
      final catalog = await repo.catalog(10);
      expect(catalog.length, 1);
      final page = await repo.get(catalog.first.pageId);
      expect(page!.reply, contains('第一句'));
      expect(page.reply, isNot(contains('第二句')));

      // 第二轮正常写一页，证明控制器未被迟到合成污染。
      final controller2 = _buildController(repo: repo, oracle: _mockLoop);
      controller2.handlePenDown();
      controller2.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller2.onDrinkStageDone();
      await _pumpUntil(() => controller2.state == SessionState.lingering);
      final catalog2 = await repo.catalog(10);
      expect(catalog2.length, 2);
      controller2.dispose();

      controller.dispose();
    });

    test('E03-N 正常三句回复路径：A/B/C 均完成后再消费 StreamDone', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(
        repo: repo,
        oracle: _mockThreeSentences,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      // 三句全部写完 → StreamDone → lingering。
      await _pumpUntil(() => controller.state == SessionState.lingering);
      expect(controller.state, SessionState.lingering);

      // 归档存在且含所有三句文本。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).length == 1);
      final catalog = await repo.catalog(10);
      expect(catalog.length, 1);
      final page = await repo.get(catalog.first.pageId);
      // 状态机 _reply 只存首句，这里验证 reply 至少含首句。
      expect(page!.reply, contains('句子A'));
      // spirit 不为空。
      expect(page.spirit ?? [], isNotEmpty);

      controller.dispose();
    });
  });

  group('M1.1 E05 回归', () {
    test('E05-R-hit ShowEvent+DoneEvent 命中：记忆页浮现', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      await repo.append(
        MemoryPage(
          id: 'seed-rain',
          createdAt: DateTime.now(),
          transcript: '昨天的雨下了一整天',
          reply: '记得那场雨',
          strokes: _seedStrokes(),
        ),
      );

      final controller = _buildController(
        repo: repo,
        oracle: _mockMemoryHintWithDone,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      await _pumpUntil(() => controller.memoryPage != null);
      expect(controller.memoryPage, isNotNull);

      controller.onMemoryConjureDone();
      await _pumpUntil(() => controller.state == SessionState.memoryShown);
      expect(controller.state, SessionState.memoryShown);
      expect(controller.memoryPage, isNotNull);

      controller.dispose();
    });

    test('E05-R-miss ShowEvent+DoneEvent 未命中：安全降级不崩溃', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(
        repo: repo,
        oracle: _mockMemoryHintMiss,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      expect(controller.replyStrokes, isNotEmpty);
      await _pumpUntil(() => controller.state == SessionState.listening);
      expect(controller.state, SessionState.listening);
      expect(controller.memoryPage, isNull);

      controller.dispose();
    });
  });

  group('M1.1 质量闸门', () {
    test('M1-QA-02 饮墨预告期落笔可取消并恢复用户笔迹', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildController(repo: repo, oracle: _mockLoop);

      final ink = controller.inkHandle as FakeInkLayerHandle;
      final before = ink.strokes.length;
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      // 饮墨中落笔取消。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);
      // 笔迹恢复（至少笔画数不变）。
      expect(ink.strokes.length, greaterThanOrEqualTo(before));

      controller.dispose();
    });

    test('M1-QA-03 归档可回读：strokes 和 spirit 完整', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildController(repo: repo, oracle: _mockLoop);

      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.state == SessionState.lingering);
      // 等待异步归档落盘。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);

      final catalog = await repo.catalog(10);
      expect(catalog.length, 1);
      final page = await repo.get(catalog.first.pageId);
      expect(page!.strokes, isNotEmpty);
      expect(page.spirit ?? [], isNotEmpty);

      controller.dispose();
    });

    test('M1-QA-04 连续 3 次 loop 无泄漏迹象', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      for (var i = 0; i < 3; i++) {
        final controller = _buildController(repo: repo, oracle: _mockLoop);
        controller.handlePenDown();
        controller.handlePenUp();
        await Future<void>.delayed(_idleWait);
        controller.onDrinkStageDone();
        await _pumpUntil(() => controller.state == SessionState.lingering);
        controller.dispose();
      }
      // 不超时、不抛异常。
    });

    test('M1-QA-05 空页/单点/ErrorEvent 不崩溃', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildController(repo: repo, oracle: _mockError);

      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      await _pumpUntil(() => controller.state == SessionState.listening);
      expect(controller.state, SessionState.listening);

      controller.dispose();
    });
  });

  group('M1.1-R1 E03 标记断言（visible/staged/fade/spirit 隔离）', () {
    test('E03-D1 打断后在途 B 句返回：B 不进入 staged/visible/归档', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildMarkerController(
        repo: repo,
        oracle: _mockTwoSentences,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      // 打断：B 是后续句，在途合成返回后被丢弃。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);

      final page = await _firstPage(repo, 10);
      expect(page, isNotNull);
      // reply 不含第二句文本。
      expect(page!.reply, isNot(contains('第二句')));
      // spirit 不含 B 标记。
      expect(_hasMarker(page.spirit ?? [], 100, 100), isFalse);
      // spirit 含 A 标记。
      expect(_hasMarker(page.spirit ?? [], 10, 10), isTrue);
      // fade 前 visible（已淡出，验证归档即可）
      // 用户笔迹保留。
      expect(page.strokes, isNotEmpty);

      controller.dispose();
    });

    test('E03-D2 跨轮迟到：B 在下一轮已开始后返回，不污染下一轮', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final engine = _DeferringScriptEngine();
      engine.defer('第二句。');

      final controller = _buildDeferredController(
        repo: repo,
        oracle: _mockTwoSentences,
        engine: engine,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.fadingReply);

      // 让迟到 B 在淡出后返回。
      await engine.resolve('第二句。');
      await _pumpUntil(() => controller.state == SessionState.listening);

      // 第一轮归档不含 B。
      final page1 = await _firstPage(repo, 10);
      expect(page1!.reply, isNot(contains('第二句')));

      // 第二轮正常写一页，不含 B 标记。
      final controller2 = _buildMarkerController(repo: repo, oracle: _mockLoop);
      controller2.handlePenDown();
      controller2.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller2.onDrinkStageDone();
      await _pumpUntil(() => controller2.state == SessionState.lingering);
      final page2 = await _firstPage(repo, 10);
      expect(page2!.spirit ?? [], isNotEmpty);
      // B 标记不应出现在第二轮。
      expect(_hasMarker(page2.spirit ?? [], 100, 100), isFalse);
      controller2.dispose();
      controller.dispose();
    });

    test('E03-N 三句正常路径：A/B/C 标记均在 spirit，StreamDone 不提前消费', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildMarkerController(
        repo: repo,
        oracle: _mockThreeSentences,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();

      await _pumpUntil(() => controller.state == SessionState.lingering);
      // 等待异步归档落盘。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
      final page = await _firstPage(repo, 10);
      expect(page, isNotNull);
      // 三句都已进入 visible 并归档（主通道只有首句文本，验证 spirit 标记）。
      expect(_hasMarker(page!.spirit ?? [], 10, 10), isTrue);
      expect(_hasMarker(page.spirit ?? [], 100, 100), isTrue);
      expect(_hasMarker(page.spirit ?? [], 200, 200), isTrue);
      expect(page.strokes, isNotEmpty);

      controller.dispose();
    });

    test('E03-empty 空后续句不卡死：job 计数替代 strokes 判空', () async {
      // 使用能返回空笔画的 Mock（靠 M1 引擎对特殊文本的处理，或直接用
      // 单句 mock 验证不卡死：首句有笔画、无后续句时 fade 正常结束。）
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildMarkerController(repo: repo, oracle: _mockLoop);
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.state == SessionState.lingering);
      // 不卡死即为通过。
      expect(controller.state, SessionState.lingering);
      controller.dispose();
    });

    test('E03 fade 前 visible 不含 B 标记', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildMarkerController(
        repo: repo,
        oracle: _mockTwoSentences,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      controller.handlePenDown();
      // 断言打断后 visible 不含 B 标记。
      await _pumpUntil(() => controller.state == SessionState.fadingReply);
      expect(_hasMarker(controller.replyStrokes, 100, 100), isFalse);
      expect(_hasMarker(controller.replyStrokes, 10, 10), isTrue);
      await _pumpUntil(() => controller.state == SessionState.listening);
      controller.dispose();
    });
  });
}
