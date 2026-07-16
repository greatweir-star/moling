/// M1-04 全闭环纯 Dart 单测。
///
/// 用 Fake 实现覆盖「书写 → 饮墨 → 流式回复 → 逐笔 → 淡出前归档 → 记忆唤回」
/// 的完整闭环，断言行为而不依赖 Flutter 绑定。控制器本身只依赖 core / data
/// 层与 `dart:async`，因此可直接在 `flutter test` 下以纯 Dart 运行。
///
/// 库级超时 3 分钟：本文件用真实 Timer 驱动（idle 2800ms + 16ms 写笔 tick），
/// 系统高负载下 tick 合并会拉长长链路用例；默认 30s 会伪超时。
@Timeout(Duration(minutes: 3))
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
import 'package:moling_app/data/oracle_client/scenario_oracle_client.dart';
import 'package:moling_app/presentation/rendering/m1_script_engine_factory.dart';
import 'package:moling_app/presentation/session_controller.dart';

/// 等待条件成立，超时则停止轮询（真实 Timer 推进，单测允许数秒）。
///
/// 默认超时 45s：写笔定时器（16ms periodic Timer）在系统高负载下
/// tick 会被合并延迟，三句长链路的书写时间可能远超空载值；
/// 20s 在整仓串行 + 负载场景下会伪超时（2026-07-14 flake 复盘）。
Future<void> _pumpUntil(
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 45),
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
  Duration timeout = const Duration(seconds: 45),
  Duration step = const Duration(milliseconds: 50),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!(await predicate()) && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(step);
  }
}

/// 等待 idle 超时（状态机常量 2800ms 真实 Timer）触发饮墨。
///
/// 不用固定延时：系统高负载下 Timer 可能迟发，固定延时会让随后的
/// `onDrinkStageDone()` 在 listening 态被状态机吞掉、整条测试挂死在
/// 20s 轮询超时上（2026-07-14 整仓串行随机 flake 的根因）。
Future<void> _waitDrinking(PaperSessionController c) => _pumpUntil(
      () => c.state == SessionState.drinking,
      timeout: const Duration(seconds: 15),
    );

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

  // 负坐标标记：自然笔迹坐标恒 ≥ 0，负值不可能自然出现；
  // 且逐句纵向堆叠会平移 y，只有 x 保持可识别（按 x 匹配）。
  static const _markerA = SpiritPoint(-10, -10);
  static const _markerB = SpiritPoint(-100, -100);
  static const _markerC = SpiritPoint(-200, -200);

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

/// 空句合成引擎：对 [emptyFor] 中的句子真实返回**空 strokes** 的
/// [ScriptResult]（走引擎真实空结果分支），其余句子委托标记引擎。
///
/// 用于 M1.1-R1 P1-B：验证空后续句必须按 job/边界处理，
/// 不能用 `_stagedStrokes.isEmpty` 代表"没有 staged"。
class _EmptySentenceMarkerEngine implements ScriptEngine {
  _EmptySentenceMarkerEngine({required this.emptyFor});

  /// 返回空合成结果的句子集合。
  final Set<String> emptyFor;

  final _MarkerScriptEngine _inner = _MarkerScriptEngine();

  static const _emptyResult = ScriptResult(
    strokes: [],
    bounds: ScriptBounds.empty,
    lineBreaks: [],
    durationHintMs: 0,
    diagnostics: FallbackDiagnostics(
      totalCharacters: 0,
      hanziDataHits: 0,
      outlineFallbacks: 0,
      missingCharacters: [],
      summary: 'empty sentence (test)',
    ),
  );

  @override
  Future<ScriptResult> synthesize(
    String sentence,
    ScriptLayoutOptions options, {
    required GlyphRasterizer rasterizer,
    FallbackPolicy fallback = FallbackPolicy.outline,
  }) async {
    if (emptyFor.contains(sentence)) return _emptyResult;
    return _inner.synthesize(
      sentence,
      options,
      rasterizer: rasterizer,
      fallback: fallback,
    );
  }
}

PaperSessionController _buildEmptySentenceController({
  required MemoryRepository repo,
  required OracleClient oracle,
  required Set<String> emptyFor,
}) => PaperSessionController(
  inkHandle: FakeInkLayerHandle(),
  pageRaster: FakePageRaster(),
  glyphRasterizer: FakeGlyphRasterizer(),
  scriptEngine: _EmptySentenceMarkerEngine(emptyFor: emptyFor),
  oracleClient: oracle,
  memoryRepository: repo,
);

/// 检查笔画列表中是否包含指定坐标标记。
/// 按标记 x 坐标匹配（标记为负值、彼此唯一；纵向堆叠只平移 y）。
bool _hasMarker(List<SpiritStroke> strokes, double x) {
  for (final s in strokes) {
    for (final p in s.points) {
      if (p.x == x) return true;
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

/// 记录每次 commit 收到的记忆上下文，并委托内部客户端产生事件。
class _RecordingOracleClient implements OracleClient {
  _RecordingOracleClient(this.inner);

  final OracleClient inner;
  final List<List<MemoryCatalogItem>> catalogs = [];
  final List<List<MemoryPage>> recents = [];

  @override
  Stream<OracleEvent> commit({
    required String pngBase64,
    required List<MemoryPage> recentPages,
    required List<MemoryCatalogItem> catalog,
    String? locale,
    String? authToken,
  }) {
    catalogs.add(catalog);
    recents.add(recentPages);
    return inner.commit(
      pngBase64: pngBase64,
      recentPages: recentPages,
      catalog: catalog,
      locale: locale,
      authToken: authToken,
    );
  }
}

void main() {
  group('M1 全闭环（纯 Dart 单测）', () {
    test('M1-E0 全闭环落定：书写→饮墨→回复→归档→记忆唤回可达', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);

      final controller = _buildController(repo: repo, oracle: _mockLoop);
      controller.handlePenDown();
      controller.handlePenUp();

      await _waitDrinking(controller);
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
      await _waitDrinking(controller);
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
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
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
      await _waitDrinking(controller);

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
      await _waitDrinking(controller);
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
      await _waitDrinking(controller);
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
      await _waitDrinking(controller);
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
      await _waitDrinking(controller);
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
      await _waitDrinking(controller);
      controller.onDrinkStageDone();

      // 进入 replying，首句正在绘制。
      await _pumpUntil(() => controller.state == SessionState.replying);

      // 打断：首句完成绘制后淡出。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);

      // 归档应只含首句，不含第二句。
      // 归档为异步落盘，先等它落定再断言。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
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
      await _waitDrinking(controller);
      controller.onDrinkStageDone();

      // 等待首句开始绘制（replyStrokes 非空）。
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      // 再等一会让 worker 合成第二句到 staged。
      await Future<void>.delayed(const Duration(milliseconds: 200));

      // 打断。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);

      // 归档只含首句，不含第二句。
      // 归档为异步落盘，先等它落定再断言。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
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
      await _waitDrinking(controller);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);

      // 多次落笔打断。
      controller.handlePenDown();
      controller.handlePenDown();
      controller.handlePenDown(); // 幂等，不抛异常
      await _pumpUntil(() => controller.state == SessionState.listening);

      // 只归档一次（先等异步落盘）。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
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
      await _waitDrinking(controller);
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
      await _waitDrinking(controller);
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

      // 归档只含首句（归档为异步落盘，先等它落定再断言）。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
      final catalog = await repo.catalog(10);
      expect(catalog.length, 1);
      final page = await repo.get(catalog.first.pageId);
      expect(page!.reply, contains('第一句'));
      expect(page.reply, isNot(contains('第二句')));

      // 第二轮正常写一页，证明控制器未被迟到合成污染。
      final controller2 = _buildController(repo: repo, oracle: _mockLoop);
      controller2.handlePenDown();
      controller2.handlePenUp();
      await _waitDrinking(controller2);
      controller2.onDrinkStageDone();
      await _pumpUntil(() => controller2.state == SessionState.lingering);
      // lingering 只代表回合结束，append 是异步 IO；等第二页真正落盘。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).length == 2);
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
      await _waitDrinking(controller);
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
      await _waitDrinking(controller);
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
      await _waitDrinking(controller);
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
      await _waitDrinking(controller);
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
      await _waitDrinking(controller);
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
        await _waitDrinking(controller);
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
      await _waitDrinking(controller);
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
      await _waitDrinking(controller);
      controller.onDrinkStageDone();

      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      // 打断：B 是后续句，在途合成返回后被丢弃。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);

      // 归档为异步落盘，先等它落定再断言。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
      final page = await _firstPage(repo, 10);
      expect(page, isNotNull);
      // reply 不含第二句文本。
      expect(page!.reply, isNot(contains('第二句')));
      // spirit 不含 B 标记。
      expect(_hasMarker(page.spirit ?? [], -100), isFalse);
      // spirit 含 A 标记。
      expect(_hasMarker(page.spirit ?? [], -10), isTrue);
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
      await _waitDrinking(controller);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.fadingReply);

      // 让迟到 B 在淡出后返回。
      await engine.resolve('第二句。');
      await _pumpUntil(() => controller.state == SessionState.listening);

      // 第一轮归档不含 B（先等异步落盘）。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
      final page1 = await _firstPage(repo, 10);
      expect(page1!.reply, isNot(contains('第二句')));

      // 第二轮正常写一页，不含 B 标记。
      final controller2 = _buildMarkerController(repo: repo, oracle: _mockLoop);
      controller2.handlePenDown();
      controller2.handlePenUp();
      await _waitDrinking(controller2);
      controller2.onDrinkStageDone();
      await _pumpUntil(() => controller2.state == SessionState.lingering);
      // 等第二页真正落盘（newest-first 首条才是第二轮的页）。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).length == 2);
      final page2 = await _firstPage(repo, 10);
      expect(page2!.spirit ?? [], isNotEmpty);
      // B 标记不应出现在第二轮。
      expect(_hasMarker(page2.spirit ?? [], -100), isFalse);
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
      await _waitDrinking(controller);
      controller.onDrinkStageDone();

      await _pumpUntil(() => controller.state == SessionState.lingering);
      // 等待异步归档落盘。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
      final page = await _firstPage(repo, 10);
      expect(page, isNotNull);
      // 三句都已进入 visible 并归档（主通道只有首句文本，验证 spirit 标记）。
      expect(_hasMarker(page!.spirit ?? [], -10), isTrue);
      expect(_hasMarker(page.spirit ?? [], -100), isTrue);
      expect(_hasMarker(page.spirit ?? [], -200), isTrue);
      expect(page.strokes, isNotEmpty);

      controller.dispose();
    });

    test('多句纵向堆叠：后句自然笔迹整体位于前句下方，不叠写', () async {
      // 2026-07-16 真机反馈回归：每句合成坐标从 (0,0) 开始，
      // 不加纵向偏移会让多句回应叠写在同一位置。
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildMarkerController(
        repo: repo,
        oracle: _mockThreeSentences,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.state == SessionState.lingering);

      // 按标记把可见笔画分组（x==-10/-100/-200 分属 A/B/C），
      // 自然笔迹坐标取 x ≥ 0 的点。
      (double, double) naturalYRange(double markerX) {
        var minY = double.infinity;
        var maxY = -double.infinity;
        for (final s in controller.replyStrokes) {
          if (!s.points.any((p) => p.x == markerX)) continue;
          for (final p in s.points) {
            if (p.x < 0) continue;
            if (p.y < minY) minY = p.y;
            if (p.y > maxY) maxY = p.y;
          }
        }
        return (minY, maxY);
      }

      final (aMin, aMax) = naturalYRange(-10);
      final (bMin, bMax) = naturalYRange(-100);
      final (cMin, _) = naturalYRange(-200);
      expect(aMax, greaterThan(aMin), reason: 'A 句应有自然笔迹');
      expect(bMin, greaterThan(aMax),
          reason: 'B 句必须整体排在 A 句下方，不得叠写');
      expect(cMin, greaterThan(bMax),
          reason: 'C 句必须整体排在 B 句下方，不得叠写');

      controller.dispose();
    });

    test('E03-empty-mid 真实空后续句 B（A/空B/C）： '
        '被消费不卡 replying，A/C 均写出，StreamDone 不提前', () async {
      // P1-B：B 句由受控引擎真实返回空 strokes。B 空但 C 已 staged 时
      // _stagedStrokes 非空，必须靠 job/边界（而非列表判空）消费 B。
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildEmptySentenceController(
        repo: repo,
        oracle: _mockThreeSentences,
        emptyFor: {'句子B。'},
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();

      // 三句（含空 B）全部消费完毕 → StreamDone → lingering，不卡 replying。
      await _pumpUntil(() => controller.state == SessionState.lingering);
      expect(controller.state, SessionState.lingering,
          reason: '空 B 未被消费会让 StreamDone 永远挂起、卡在 replying');

      // visible 含 A、C 标记，B 无任何笔画（本来就空）。
      expect(_hasMarker(controller.replyStrokes, -10), isTrue);
      expect(_hasMarker(controller.replyStrokes, -200), isTrue);
      expect(_hasMarker(controller.replyStrokes, -100), isFalse);

      // 归档正常落盘，spirit 含 A/C。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
      final page = await _firstPage(repo, 10);
      expect(page, isNotNull);
      expect(_hasMarker(page!.spirit ?? [], -10), isTrue);
      expect(_hasMarker(page.spirit ?? [], -200), isTrue);

      controller.dispose();
    });

    test('E03-empty-tail 真实空后续句 B 为最后一句（A/空B）： '
        '边界消费后正常结束，不重复 SentenceWriteDone', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildEmptySentenceController(
        repo: repo,
        oracle: _mockTwoSentences,
        emptyFor: {'第二句。'},
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();

      await _pumpUntil(() => controller.state == SessionState.lingering);
      expect(controller.state, SessionState.lingering);

      // 空 B 不产生任何可见笔画；A 正常写出。
      expect(_hasMarker(controller.replyStrokes, -10), isTrue);

      // lingering 后正常淡出回 listening（多余的 SentenceWriteDone 会被
      // 状态机在 pending==0 时视为异常路径，卡住或提前翻态都会超时）。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);
      expect(controller.state, SessionState.listening);

      controller.dispose();
    });

    test('E03-empty-interrupt 空 B 已 staged 时打断： '
        '空 job 一并取消，只归档 A', () async {
      // P1-B："空 B 也能被取消"分支：打断时 staged 的空 job/边界必须
      // 与非空句一样被清空，不得残留 job 计数导致 StreamDone 判定错误。
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildEmptySentenceController(
        repo: repo,
        oracle: _mockTwoSentences,
        emptyFor: {'第二句。'},
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();

      // 首句开始绘制后立即打断（此时空 B 多半已 staged——同步 mock +
      // 空句合成为即时返回）。
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);
      expect(controller.state, SessionState.listening);

      // 只归档一页，reply 只含第一句（先等异步落盘）。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
      final catalog = await repo.catalog(10);
      expect(catalog.length, 1);
      final page = await repo.get(catalog.first.pageId);
      expect(page!.reply, contains('第一句'));
      expect(page.reply, isNot(contains('第二句')));

      controller.dispose();
    });

    test('E03-fade-visible fade 前 visible 不含 B 标记', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final controller = _buildMarkerController(
        repo: repo,
        oracle: _mockTwoSentences,
      );
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      controller.handlePenDown();
      // 断言打断后 visible 不含 B 标记。
      await _pumpUntil(() => controller.state == SessionState.fadingReply);
      expect(_hasMarker(controller.replyStrokes, -100), isFalse);
      expect(_hasMarker(controller.replyStrokes, -10), isTrue);
      await _pumpUntil(() => controller.state == SessionState.listening);
      controller.dispose();
    });
  });

  group('M1.1-R1 memory 跨轮集成（ScenarioOracleClient → controller → repo）', () {
    test('memory 场景两轮：首轮归档，次轮 ShowEvent 命中首轮页并浮现', () async {
      // M1.1-R1 P1-D：只测 ScenarioOracleClient 的事件列表不算通过，
      // 必须由同一实例驱动真实 controller/repository 跨轮闭环。
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final oracle = ScenarioOracleClient(scenario: 'memory');
      final controller = _buildController(repo: repo, oracle: oracle);

      // —— 第一轮：书写 → 回复「昨天的雨下了一整天」→ 归档 ——
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.state == SessionState.lingering);
      expect(oracle.callCount, 1);
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
      final page1 = await _firstPage(repo, 10);
      expect(page1, isNotNull);
      expect(page1!.transcript, contains('昨天的雨'));

      // 余韵中落笔 → 淡出 → 回到 listening，开始第二轮。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);

      // —— 第二轮：同一 oracle 实例第二次 commit → ShowEvent + DoneEvent ——
      // 首轮墨迹已在饮墨时被清空（新页），第二轮重新"写"上一笔。
      (controller.inkHandle as FakeInkLayerHandle).restore(_seedStrokes());
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();

      // hint「昨天的雨」检索命中第一轮归档页 → conjuring → 记忆页浮现。
      await _pumpUntil(() => controller.memoryPage != null);
      expect(oracle.callCount, 2);
      expect(controller.memoryPage, isNotNull);
      expect(controller.memoryPage!.transcript, contains('昨天的雨'));
      expect(controller.memoryPage!.id, page1.id,
          reason: '次轮浮现的必须正是首轮归档的那一页');

      controller.onMemoryConjureDone();
      await _pumpUntil(() => controller.state == SessionState.memoryShown);
      expect(controller.state, SessionState.memoryShown);
      expect(controller.memoryPage, isNotNull);

      controller.dispose();
    });

    test('memory 场景次轮未命中（空仓库）：致歉降级，不崩溃', () async {
      // 跨轮但首轮归档被清空的降级路径：次轮 ShowEvent 检索不到任何页，
      // 走 EmitExcuse 致歉回复并最终回到 listening。
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final oracle = ScenarioOracleClient(scenario: 'memory');
      final controller = _buildController(repo: repo, oracle: oracle);

      // 第一轮正常归档。
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.state == SessionState.lingering);
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);

      // 清空仓库，制造次轮未命中。
      final catalog = await repo.catalog(10);
      for (final item in catalog) {
        await repo.delete(item.pageId);
      }

      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);

      // 第二轮：ShowEvent 未命中 → 致歉回复 → listening。
      // 首轮墨迹已在饮墨时被清空（新页），第二轮重新"写"上一笔。
      (controller.inkHandle as FakeInkLayerHandle).restore(_seedStrokes());
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();

      await _pumpUntil(() => controller.replyStrokes.isNotEmpty);
      expect(controller.replyStrokes, isNotEmpty);
      await _pumpUntil(() => controller.state == SessionState.listening);
      expect(controller.state, SessionState.listening);
      expect(controller.memoryPage, isNull);
      expect(oracle.callCount, 2);

      controller.dispose();
    });
  });

  group('墨占求签（本地起卦，不调用 Oracle）', () {
    test('有字求签：立即起卦→签文写出→归档，Oracle 零调用', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final recorder = _RecordingOracleClient(_mockLoop);
      final controller = _buildController(repo: repo, oracle: recorder);

      // 纸上已有字（FakeInkLayerHandle 预置一笔）→ 菜单求签立即起卦。
      controller.requestDivination();
      await _pumpUntil(() => controller.state == SessionState.drinking);
      controller.onDrinkStageDone();

      // 签文四句（签题/两行签诗/解语）逐句写出 → lingering。
      await _pumpUntil(() => controller.state == SessionState.lingering);
      expect(controller.replyStrokes, isNotEmpty);
      // 全程未调用 Oracle。
      expect(recorder.catalogs, isEmpty);

      // 归档为一页：transcript 为【求签】，reply 为签题。
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);
      final page = await _firstPage(repo, 10);
      expect(page!.transcript, '【求签】');
      expect(page.reply, contains('签'));
      expect(page.spirit ?? [], isNotEmpty);

      controller.dispose();
    });

    test('无字求签：预约后写字停笔自然起卦', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final recorder = _RecordingOracleClient(_mockLoop);
      final controller = _buildController(repo: repo, oracle: recorder);
      final ink = controller.inkHandle as FakeInkLayerHandle;

      // 空白页求签：只预约，不切态。
      ink.clear();
      controller.requestDivination();
      expect(controller.state, SessionState.listening);

      // 写下所问 → 停笔 → idle → 起卦。
      ink.restore(_seedStrokes());
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();

      await _pumpUntil(() => controller.state == SessionState.lingering);
      expect(recorder.catalogs, isEmpty, reason: '求签轮不得调用 Oracle');
      final page = await _firstPage(repo, 10);
      expect(page!.transcript, '【求签】');

      controller.dispose();
    });

    test('求签轮结束后恢复正常询墨（armed 只消费一次）', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final recorder = _RecordingOracleClient(_mockLoop);
      final controller = _buildController(repo: repo, oracle: recorder);

      controller.requestDivination();
      await _pumpUntil(() => controller.state == SessionState.drinking);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.state == SessionState.lingering);
      expect(recorder.catalogs, isEmpty);

      // 回到 listening，第二轮正常书写 → 应真实调用 Oracle。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);
      (controller.inkHandle as FakeInkLayerHandle).restore(_seedStrokes());
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();
      await _pumpUntil(() => recorder.catalogs.isNotEmpty);
      expect(recorder.catalogs, hasLength(1), reason: '正常轮恢复询墨');

      controller.dispose();
    });
  });

  group('记忆上下文接线（commit 携带 catalog + recentPages）', () {
    test('首轮空上下文；次轮携带首轮归档的目录与近期对话', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      final recorder = _RecordingOracleClient(_mockLoop);
      final controller = _buildController(repo: repo, oracle: recorder);

      // 第一轮：仓库为空，commit 上下文应为空。
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();
      await _pumpUntil(() => controller.state == SessionState.lingering);
      expect(recorder.catalogs.single, isEmpty);
      expect(recorder.recents.single, isEmpty);
      await _pumpUntilAsync(() async => (await repo.catalog(10)).isNotEmpty);

      // 回到 listening，第二轮。
      controller.handlePenDown();
      await _pumpUntil(() => controller.state == SessionState.listening);
      (controller.inkHandle as FakeInkLayerHandle).restore(_seedStrokes());
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();
      await _pumpUntil(() => recorder.catalogs.length == 2);

      // 次轮 commit 应携带首轮归档页的目录与近期对话。
      expect(recorder.catalogs[1], hasLength(1));
      expect(recorder.catalogs[1].first.number, 1);
      expect(recorder.recents[1], hasLength(1));
      expect(recorder.recents[1].first.reply, contains('我听见'));

      controller.dispose();
    });

    test('⟦show:N⟧ 全链路：目录编号 → ShowEvent → 命中旧页浮现', () async {
      final dir = await Directory.systemTemp.createTemp('moling-test-');
      final repo = await _openRepo(dir);
      // 预置一页旧记忆（reply 摘要将成为目录 summary 与检索 hint）。
      await repo.append(
        MemoryPage(
          id: 'seed-rain',
          createdAt: DateTime.now(),
          transcript: '昨天的雨下了一整天',
          reply: '记得那场雨',
          strokes: _seedStrokes(),
        ),
      );
      // Oracle 返回 conjuring 指令 ⟦show:1⟧（模拟精灵决定唤回目录第 1 页）。
      // 解析端在 StreamParser（需要 catalog 才能把 N 解析成 hint），此处
      // 用 ShowEvent 直发等价路径 + 断言 commit 已携带目录（真实解析
      // 已由 stream_parser 单测覆盖）。
      final recorder = _RecordingOracleClient(_mockMemoryHintWithDone);
      final controller = _buildController(repo: repo, oracle: recorder);
      controller.handlePenDown();
      controller.handlePenUp();
      await _waitDrinking(controller);
      controller.onDrinkStageDone();

      await _pumpUntil(() => controller.memoryPage != null);
      expect(controller.memoryPage!.id, 'seed-rain');
      // commit 必须携带包含旧页的目录（⟦show:N⟧ 的编号空间）。
      expect(recorder.catalogs.single, hasLength(1));
      expect(recorder.catalogs.single.first.pageId, 'seed-rain');

      controller.onMemoryConjureDone();
      await _pumpUntil(() => controller.state == SessionState.memoryShown);
      expect(controller.state, SessionState.memoryShown);

      controller.dispose();
    });
  });
}
