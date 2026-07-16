/// 西文 / 中文缺字兜底通道：字体栅格化 → Zhang-Suen 细化 → 骨架追踪。
///
/// 栅格化由注入的 [GlyphRasterizer] 完成（Flutter 离屏 canvas 实现），
/// 本文件只负责纯 Dart 的细化 + 追踪。单字形调用 `renderGlyph`，
/// 由 [ScriptEngineRegistry] 负责逐字调度与坐标平移。
library;

import 'package:moling_app/core/script_engine/script_engine.dart';

/// 西文 / outline 兜底引擎。
class OutlineScriptEngine implements ScriptEngine {
  /// 创建 outline 引擎。
  const OutlineScriptEngine();

  String _fontFor(String char) {
    // 回应中文字体使用龙藏体（LongCang-Regular.ttf，MoLingXingshu）：
    // 真正的行书连笔，仿古感强于此前的马善政行楷（MoLingCursive 保留备选）。
    // 全角/CJK 标点也走行书（Dancing Script 无 CJK 标点，会把「，」
    // 画成西文撇号——2026-07-16 真机反馈）；西文/数字/西文标点走手写体。
    final st = classify(char);
    if (st == ScriptType.cjk) return 'MoLingXingshu';
    if (st == ScriptType.punctuation && char.runes.first >= 0x3000) {
      return 'MoLingXingshu';
    }
    return 'DancingScript';
  }

  /// 渲染单个字形（缺失时按 [fallback] 决定占位框或跳过）。
  Future<GlyphRender> renderGlyph(
    String char,
    ScriptLayoutOptions options, {
    required GlyphRasterizer rasterizer,
    FallbackPolicy fallback = FallbackPolicy.outline,
  }) async {
    final raster = await rasterizer.rasterize(
      char,
      fontId: _fontFor(char),
      fontSize: options.fontSize,
    );
    thinRasterized(raster);
    final strokes = traceRasterized(
      raster,
      // 与笔顺主通道的细笔锋保持一致观感（真机反馈：过粗显笨拙）。
      strokeWidth: options.fontSize * 0.06,
      durationMs: _strokeDuration(options),
    );
    if (strokes.isNotEmpty) {
      // 平移到字形局部坐标系（原点在字形左上角），交由 Registry 再平移到排版位置。
      return GlyphRender(strokes: _toLocal(strokes), inked: true);
    }
    if (fallback == FallbackPolicy.placeholder) {
      return GlyphRender(
        strokes: [_placeholderBox(options.fontSize)],
        inked: true,
        placeholder: true,
      );
    }
    return const GlyphRender(strokes: [], inked: false);
  }

  @override
  Future<ScriptResult> synthesize(
    String sentence,
    ScriptLayoutOptions options, {
    required GlyphRasterizer rasterizer,
    FallbackPolicy fallback = FallbackPolicy.outline,
  }) async {
    final render = await renderGlyph(
      sentence,
      options,
      rasterizer: rasterizer,
      fallback: fallback,
    );
    final bounds = _boundsOf(render.strokes);
    // 占位框不是真实 outline 命中：诊断上按缺失处理。
    final realInk = render.inked && !render.placeholder;
    final diag = FallbackDiagnostics(
      totalCharacters: render.inked ? 1 : 0,
      hanziDataHits: 0,
      outlineFallbacks: realInk ? 1 : 0,
      missingCharacters: realInk ? const [] : [sentence],
      summary: realInk ? 'outline 1' : 'outline 0 (missing)',
    );
    return ScriptResult(
      strokes: render.strokes,
      bounds: bounds,
      lineBreaks: const [0],
      durationHintMs: _durationHint(render.strokes),
      diagnostics: diag,
      degradationLevel:
          realInk ? DegradationLevel.normal : DegradationLevel.degraded,
    );
  }
}

int _strokeDuration(ScriptLayoutOptions options) {
  // 字形越大，单笔书写越久（启发式）。
  final base = (options.fontSize * 9).round();
  return base.clamp(160, 600);
}

SpiritStroke _placeholderBox(double fontSize) {
  final p = fontSize * 0.6;
  return SpiritStroke(
    points: [
      const SpiritPoint(0, 0),
      SpiritPoint(p, 0),
      SpiritPoint(p, p),
      SpiritPoint(0, p),
    ],
    width: fontSize * 0.06,
    durationMs: 200,
  );
}

/// 把笔画平移到局部坐标系：只减去最小 x（水平推进由排版负责），
/// **保留 y**——掩码的纵向坐标就是字形在字格内的真实位置。
/// 归一化 y 会把低位标点（如「，」）拉到格顶画成撇号、
/// 抹平拉丁字母的基线/降部关系（2026-07-16 真机反馈复盘）。
List<SpiritStroke> _toLocal(List<SpiritStroke> strokes) {
  if (strokes.isEmpty) return strokes;
  var minX = double.infinity;
  for (final s in strokes) {
    for (final p in s.points) {
      if (p.x < minX) minX = p.x;
    }
  }
  return strokes
      .map(
        (s) => SpiritStroke(
          points: s.points.map((p) => SpiritPoint(p.x - minX, p.y)).toList(),
          width: s.width,
          durationMs: s.durationMs,
        ),
      )
      .toList();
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

int _durationHint(List<SpiritStroke> strokes) =>
    strokes.fold(0, (sum, s) => sum + s.durationMs);
