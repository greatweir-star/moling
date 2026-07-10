import 'dart:typed_data';

import 'package:moling_app/core/models/spirit_stroke.dart';
import 'package:moling_app/core/script_engine/fallback_diagnostics.dart';
import 'package:moling_app/core/script_engine/script_bounds.dart';
import 'package:moling_app/core/script_engine/script_engine.dart' show ScriptEngineRegistry;
import 'package:moling_app/core/script_engine/script_engine_registry.dart' show ScriptEngineRegistry;

export 'package:moling_app/core/models/spirit_stroke.dart';
export 'package:moling_app/core/script_engine/fallback_diagnostics.dart';
export 'package:moling_app/core/script_engine/script_bounds.dart';

/// 栅格化后的字形掩码（0/1 像素）。
class RasterizedLine {
  /// 创建栅格化字形。
  const RasterizedLine({
    required this.width,
    required this.height,
    required this.pixels,
  });

  /// 宽度（像素）。
  final int width;

  /// 高度（像素）。
  final int height;

  /// 像素数据，0 透明、1 墨迹。
  final Uint8List pixels;
}

/// 字形栅格化器接口（Flutter 层实现）。
abstract class GlyphRasterizer {
  /// 把 [glyph] 渲染成二值掩码。
  Future<RasterizedLine> rasterize(
    String glyph, {
    required String fontId,
    required double fontSize,
  });
}

/// 缺字 fallback 策略。
enum FallbackPolicy {
  /// 用字体 outline 兜底。
  outline,

  /// 用占位框显示。
  placeholder,

  /// 跳过该字符。
  skip,

  /// 显影降级。
  degraded,
}

/// 单字形渲染结果（引擎内部使用，未平移到全局坐标）。
///
/// [strokes] 处于字形局部坐标系（原点在字形左上角），
/// 由 [ScriptEngineRegistry] 负责平移到排版位置。
class GlyphRender {
  /// 创建单字形渲染结果。
  const GlyphRender({
    required this.strokes,
    required this.inked,
    this.placeholder = false,
  });

  /// 该字形的有序笔迹（局部坐标）。
  final List<SpiritStroke> strokes;

  /// 是否成功产出墨迹（含占位框视为 true；完全缺失为 false）。
  final bool inked;

  /// 是否为缺字占位框（非真实笔迹）。占位框 [inked] 为 true，
  /// 但诊断上仍应记为缺失、不计 outline fallback。
  final bool placeholder;
}

/// 精灵手写合成结果。
class ScriptResult {
  /// 创建结果。
  const ScriptResult({
    required this.strokes,
    required this.bounds,
    required this.lineBreaks,
    required this.durationHintMs,
    required this.diagnostics,
    this.degradationLevel = DegradationLevel.normal,
  });

  /// 笔画序列。
  final List<SpiritStroke> strokes;

  /// 整体边界。
  final ScriptBounds bounds;

  /// 每行第一个 stroke 的索引。
  final List<int> lineBreaks;

  /// 建议动画总时长（毫秒）。
  final int durationHintMs;

  /// 缺字诊断。
  final FallbackDiagnostics diagnostics;

  /// 显影降级等级。
  final DegradationLevel degradationLevel;
}
