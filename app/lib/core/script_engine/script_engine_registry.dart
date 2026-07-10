/// 通道注册表：按脚本类型选择引擎、合并结果，并施加 ADR P2 gate。
///
/// 默认路由：
/// - 西文 / 数字 / 标点 → [OutlineScriptEngine]（字体细化通道）
/// - 中文（CJK） → `adrP2Closed` ? [HanziScriptEngine]（笔顺主通道）
///                       : [OutlineScriptEngine]（outline 兜底）
/// - emoji / 空格 → 跳过（或按策略占位框），不崩溃。
library;

import 'package:moling_app/core/script_engine/script_engine.dart';

/// 手写合成通道注册表。
class ScriptEngineRegistry implements ScriptEngine {
  /// 创建注册表。
  ///
  /// [adrP2Closed] 默认 false：**未关闭前中文走 outline 兜底**，
  /// [HanziScriptEngine] 仅作备用（其 [HanziScriptEngine.adrP2Closed] 也应同步）。
  ScriptEngineRegistry({
    required this.outline,
    required this.hanzi,
    this.adrP2Closed = false,
    this.layoutEngine = const ScriptLayoutEngine(),
  });

  /// 西文 / 中文缺字兜底通道。
  final OutlineScriptEngine outline;

  /// 中文笔顺主通道（受 gate 约束）。
  final HanziScriptEngine hanzi;

  /// ADR P2 关闭标志。true 时中文选用笔顺主通道。
  final bool adrP2Closed;

  /// 排版引擎。
  final ScriptLayoutEngine layoutEngine;

  @override
  Future<ScriptResult> synthesize(
    String sentence,
    ScriptLayoutOptions options, {
    required GlyphRasterizer rasterizer,
    FallbackPolicy fallback = FallbackPolicy.outline,
  }) async {
    final layout = layoutEngine.layout(sentence, options);
    if (layout.glyphs.isEmpty) {
      return const ScriptResult(
        strokes: [],
        bounds: ScriptBounds.empty,
        lineBreaks: [],
        durationHintMs: 0,
        diagnostics: FallbackDiagnostics(
          totalCharacters: 0,
          hanziDataHits: 0,
          outlineFallbacks: 0,
          missingCharacters: [],
          summary: 'empty input',
        ),
      );
    }

    final allStrokes = <SpiritStroke>[];
    final builder = FallbackDiagnosticsBuilder();
    final speedMul = _speedMultiplier(options.speedProfile);
    final useHanzi = adrP2Closed && hanzi.adrP2Closed;
    // 连续缺字降级阈值按「缺失次数」计（含重复字符），而非去重后的集合大小。
    var missingCount = 0;

    for (final g in layout.glyphs) {
      // 空格与 emoji 不产字形（见方案测试矩阵「emoji/空格跳过」）。
      if (g.script == ScriptType.space || g.script == ScriptType.emoji) {
        continue;
      }

      builder.totalCharacters++;
      final isCjk = g.script == ScriptType.cjk;

      var fromHanzi = false;
      GlyphRender render;
      if (isCjk && useHanzi) {
        render = await hanzi.renderGlyph(g.char, options, fallback: fallback);
        if (render.inked && !render.placeholder) {
          fromHanzi = true;
        } else {
          // 笔顺数据缺失时，回退到 outline（ADR-001：缺字先尝试方案 B）。
          render = await outline.renderGlyph(
            g.char,
            options,
            rasterizer: rasterizer,
            fallback: fallback,
          );
        }
      } else {
        render = await outline.renderGlyph(
          g.char,
          options,
          rasterizer: rasterizer,
          fallback: fallback,
        );
      }

      if (!render.inked) {
        builder.miss(g.char);
        missingCount++;
        continue;
      }
      if (render.placeholder) {
        // 占位框：仍是缺字，只画框，不计 outline fallback / hanzi 命中。
        builder.miss(g.char);
        missingCount++;
      } else if (fromHanzi) {
        builder.hanziDataHits++;
      } else {
        builder.outlineFallbacks++;
      }

      final dy = g.topY + (isCjk ? 0.0 : options.fontSize * 0.08);
      for (final s in render.strokes) {
        allStrokes.add(_translate(s, g.x, dy, speedMul));
      }
    }

    final bounds = _boundsOf(allStrokes);
    final diag = builder.build();
    final degraded =
        diag.totalCharacters > 0 && missingCount > diag.totalCharacters / 2;
    return ScriptResult(
      strokes: allStrokes,
      bounds: bounds,
      lineBreaks: layout.lineBreaks,
      durationHintMs: _durationHint(allStrokes, speedMul),
      diagnostics: diag,
      degradationLevel:
          degraded ? DegradationLevel.degraded : DegradationLevel.normal,
    );
  }
}

double _speedMultiplier(SpeedProfile profile) {
  switch (profile) {
    case SpeedProfile.slow:
      return 1.4;
    case SpeedProfile.normal:
      return 1;
    case SpeedProfile.fast:
      return 0.7;
  }
}

SpiritStroke _translate(
  SpiritStroke s,
  double dx,
  double dy,
  double speedMul,
) {
  return SpiritStroke(
    points: s.points.map((p) => SpiritPoint(p.x + dx, p.y + dy)).toList(),
    width: s.width,
    durationMs: (s.durationMs * speedMul).round(),
  );
}

ScriptBounds _boundsOf(List<SpiritStroke> strokes) {
  if (strokes.isEmpty) return ScriptBounds.empty;
  var left = double.infinity;
  var top = double.infinity;
  var right = double.negativeInfinity;
  var bottom = double.negativeInfinity;
  for (final s in strokes) {
    for (final pt in s.points) {
      left = left < pt.x ? left : pt.x;
      top = top < pt.y ? top : pt.y;
      right = right > pt.x ? right : pt.x;
      bottom = bottom > pt.y ? bottom : pt.y;
    }
  }
  return ScriptBounds(left: left, top: top, right: right, bottom: bottom);
}

int _durationHint(List<SpiritStroke> strokes, double speedMul) =>
    (strokes.fold(0, (sum, s) => sum + s.durationMs) * speedMul).round();
