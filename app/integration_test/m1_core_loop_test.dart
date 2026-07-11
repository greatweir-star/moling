/// M1-04 集成冒烟测试：应用启动到纸张，并通过 controller 公开 API 跑完一轮。
///
/// 重点验证：(a) 首屏只是纸张（无 AppBar / spinner / 键盘）；
/// (b) 在 tester 环境里用 controller 公开 API 完整跑完一轮
///（书写 → 饮墨 → 流式回复 → 归档），最终进入余韵/监听态且记忆已落盘。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:moling_app/core/models/input_tool.dart';
import 'package:moling_app/core/models/session_state.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/core/page_raster/page_raster.dart';
import 'package:moling_app/core/script_engine/script_engine.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';
import 'package:moling_app/di.dart';
import 'package:moling_app/presentation/ink_layer.dart';
import 'package:moling_app/presentation/paper_screen.dart';
import 'package:moling_app/presentation/session_controller.dart';

/// 等待 idle 超时（状态机常量 2800ms）触发饮墨所需的最小延时。
const _idleWait = Duration(milliseconds: 3100);

/// 内存版 [InkLayerHandle]：持有可预置的笔画，支持快照与恢复。
class FakeInkLayerHandle implements InkLayerHandle {
  /// 创建句柄并预置一笔笔画。
  FakeInkLayerHandle() : _strokes = List<Stroke>.from(_seedStrokes());

  final List<Stroke> _strokes;

  @override
  List<Stroke> get strokes => List<Stroke>.from(_strokes);

  @override
  List<Stroke> snapshot() =>
      _strokes.map((s) => Stroke(points: List<StrokePoint>.from(s.points)))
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

/// 内存版 [GlyphRasterizer]：返回含连续墨迹的二值掩码，配合真实 outline 引擎。
class FakeGlyphRasterizer implements GlyphRasterizer {
  @override
  Future<RasterizedLine> rasterize(
    String glyph, {
    required String fontId,
    required double fontSize,
  }) async {
    final pixels = Uint8List(64);
    for (var x = 0; x < 8; x++) {
      pixels[4 * 8 + x] = 1;
    }
    return RasterizedLine(width: 8, height: 8, pixels: pixels);
  }
}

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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('app boots to paper and runs a loop', (tester) async {
    // (a) 启动到纸张主画布。
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: PaperScreen())),
    );
    // memoryRepo FutureProvider 异步就绪（呼吸动画持续，故用定长 pump
    // 轮询等待 InkLayer 挂载，而非 pumpAndSettle）。
    final bootDeadline = DateTime.now().add(const Duration(seconds: 5));
    while (find.byType(InkLayer).evaluate().isEmpty &&
        DateTime.now().isBefore(bootDeadline)) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(EditableText), findsNothing);
    expect(find.byType(InkLayer), findsWidgets);

    // (b) 通过 controller 公开 API 在 tester 环境跑完一轮（真实 Timer）。
    await tester.runAsync(() async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaperScreen)),
      );
      final scriptEngine = container.read<ScriptEngine>(scriptEngineProvider);

      final dir = await Directory.systemTemp.createTemp('moling-it-');
      final memoryRepo = MemoryRepository(directory: dir);
      await memoryRepo.ensureLoaded();
      addTearDown(() async {
        await memoryRepo.close();
        if (dir.existsSync()) await dir.delete(recursive: true);
      });

      final controller = PaperSessionController(
        inkHandle: FakeInkLayerHandle(),
        pageRaster: FakePageRaster(),
        glyphRasterizer: FakeGlyphRasterizer(),
        scriptEngine: scriptEngine,
        oracleClient: const MockOracleClient(
          events: [
            InkEvent(text: '我听见你了。', lang: 'zh'),
            TranscriptEvent(text: '本页文字暂未接入真实识别'),
            DoneEvent(usage: 0, pagesLeft: 100),
          ],
        ),
        memoryRepository: memoryRepo,
      );

      controller.handlePenDown();
      controller.handlePenUp();
      await Future<void>.delayed(_idleWait);
      expect(controller.state, SessionState.drinking);

      controller.onDrinkStageDone();
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (controller.state != SessionState.lingering &&
          controller.state != SessionState.listening &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(
        controller.state,
        isIn(<SessionState>[SessionState.lingering, SessionState.listening]),
      );

      final catalog = await memoryRepo.catalog(10);
      expect(catalog.length, 1);

      controller.dispose();
    });
  });
}
