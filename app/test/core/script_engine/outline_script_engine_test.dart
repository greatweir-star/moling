import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/script_engine/outline_script_engine.dart';
import 'package:moling_app/core/script_engine/script_layout_options.dart';
import 'package:moling_app/core/script_engine/script_result.dart';

/// 假栅格器：对任何非缺失字符返回一条竖线掩码（可被细化+追踪）。
class _FakeRasterizer implements GlyphRasterizer {
  _FakeRasterizer([this.missing = const {}]);
  final Set<String> missing;

  @override
  Future<RasterizedLine> rasterize(
    String glyph, {
    required String fontId,
    required double fontSize,
  }) async {
    if (missing.contains(glyph)) {
      return RasterizedLine(width: 1, height: 1, pixels: Uint8List(1));
    }
    const w = 7;
    const h = 11;
    final px = Uint8List(w * h);
    for (var y = 2; y <= 8; y++) {
      px[y * w + 3] = 1;
    }
    return RasterizedLine(width: w, height: h, pixels: px);
  }
}

const _options = ScriptLayoutOptions(
  maxWidth: 200,
  fontSize: 32,
  lineHeight: 40,
);

void main() {
  group('OutlineScriptEngine', () {
    test('栅格化→细化→追踪产出有序笔画', () async {
      const engine = OutlineScriptEngine();
      final result = await engine.synthesize(
        'H',
        _options,
        rasterizer: _FakeRasterizer(),
      );
      expect(result.strokes.isNotEmpty, isTrue);
      expect(result.diagnostics.outlineFallbacks, 1);
      expect(result.diagnostics.totalCharacters, 1);
    });

    test('栅格化无墨时按策略记录缺失/占位框', () async {
      const engine = OutlineScriptEngine();
      final missing = await engine.synthesize(
        'X',
        _options,
        rasterizer: _FakeRasterizer({'X'}),
      );
      expect(missing.strokes, isEmpty);
      expect(missing.diagnostics.missingCharacters, contains('X'));

      final placeholder = await engine.synthesize(
        'X',
        _options,
        rasterizer: _FakeRasterizer({'X'}),
        fallback: FallbackPolicy.placeholder,
      );
      expect(placeholder.strokes, isNotEmpty);
      expect(placeholder.diagnostics.outlineFallbacks, 0);
    });

    test('renderGlyph 返回局部坐标笔画', () async {
      const engine = OutlineScriptEngine();
      final render = await engine.renderGlyph(
        'e',
        _options,
        rasterizer: _FakeRasterizer(),
      );
      expect(render.inked, isTrue);
      expect(render.strokes.first.points.first.x, 0);
    });
  });
}
