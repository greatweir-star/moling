/// 精灵手写合成引擎。
///
/// 使用抽象接口是为了在 ADR 后支持双通道实现（笔顺数据 + 字体细化），
/// 因此本文件允许单方法抽象接口。
library;

// 单方法抽象接口用于支持双通道实现（笔顺数据 + 字体细化）。
// ignore_for_file: one_member_abstracts

import 'package:moling_app/core/script_engine/script_layout_options.dart';
import 'package:moling_app/core/script_engine/script_result.dart';

export 'package:moling_app/core/script_engine/fallback_diagnostics.dart';
export 'package:moling_app/core/script_engine/hanzi_script_engine.dart';
export 'package:moling_app/core/script_engine/outline_script_engine.dart';
export 'package:moling_app/core/script_engine/script_bounds.dart';
export 'package:moling_app/core/script_engine/script_engine_registry.dart';
export 'package:moling_app/core/script_engine/script_layout.dart';
export 'package:moling_app/core/script_engine/script_layout_options.dart';
export 'package:moling_app/core/script_engine/script_result.dart';
export 'package:moling_app/core/script_engine/thinning.dart';

/// 合成引擎接口。
abstract class ScriptEngine {
  /// 将句子合成为精灵笔迹。
  Future<ScriptResult> synthesize(
    String sentence,
    ScriptLayoutOptions options, {
    required GlyphRasterizer rasterizer,
    FallbackPolicy fallback = FallbackPolicy.outline,
  });
}

/// 占位实现，等 M0 ADR 后接入真实双通道管线。
class StubScriptEngine implements ScriptEngine {
  /// 创建占位引擎。
  const StubScriptEngine();

  @override
  Future<ScriptResult> synthesize(
    String sentence,
    ScriptLayoutOptions options, {
    required GlyphRasterizer rasterizer,
    FallbackPolicy fallback = FallbackPolicy.outline,
  }) async {
    const strokes = <SpiritStroke>[
      SpiritStroke(
        points: [SpiritPoint(0, 0), SpiritPoint(10, 0)],
      ),
    ];
    return const ScriptResult(
      strokes: strokes,
      bounds: ScriptBounds(left: 0, top: 0, right: 10, bottom: 10),
      lineBreaks: [0],
      durationHintMs: 300,
      diagnostics: FallbackDiagnostics(
        totalCharacters: 1,
        hanziDataHits: 1,
        outlineFallbacks: 0,
        missingCharacters: [],
        summary: 'stub: 1/1 hit, 0 fallback',
      ),
    );
  }
}
