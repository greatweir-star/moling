import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/script_engine/hanzi_script_engine.dart';
import 'package:moling_app/core/script_engine/script_layout_options.dart';
import 'package:moling_app/core/script_engine/script_result.dart';

const _options = ScriptLayoutOptions(
  maxWidth: 200,
  fontSize: 64,
  lineHeight: 72,
);

/// 「你」的简化 medians（2 笔，1024 网格坐标）。
const Map<String, List<List<List<double>>>> _data = {
  '你': [
    [
      [300, 800],
      [300, 400],
      [300, 100],
    ],
    [
      [200, 700],
      [400, 700],
      [600, 700],
    ],
  ],
};

void main() {
  group('HanziScriptEngine (medians 解析 + 排序)', () {
    test('从 medians 产出有序、坐标缩放的笔画', () async {
      final engine = HanziScriptEngine(
        source: const MemoryHanziGlyphSource(_data),
      );
      final result = await engine.synthesize(
        '你',
        _options,
        rasterizer: _NullRasterizer(),
      );
      expect(result.strokes, hasLength(2)); // 两笔
      expect(result.diagnostics.hanziDataHits, 1);
      expect(result.diagnostics.missingCharacters, isEmpty);
      // 坐标应按 fontSize/1024 缩放（812~100 → 0.06 量级）。
      final first = result.strokes.first.points.first;
      expect(first.x, closeTo(300 * 64 / 1024, 0.001));
      expect(first.y, closeTo(800 * 64 / 1024, 0.001));
    });

    test('缺失字符返回空渲染并记录缺失', () async {
      final engine = HanziScriptEngine(
        source: const MemoryHanziGlyphSource(_data),
      );
      final render = await engine.renderGlyph('龘', _options);
      expect(render.inked, isFalse);
      expect(render.strokes, isEmpty);
    });

    test('adrP2Closed 标志默认 false（gate 处于关闭态）', () {
      final gated = HanziScriptEngine(
        source: const MemoryHanziGlyphSource(_data),
      );
      expect(gated.adrP2Closed, isFalse);
      final open = HanziScriptEngine(
        source: const MemoryHanziGlyphSource(_data),
        adrP2Closed: true,
      );
      expect(open.adrP2Closed, isTrue);
    });
  });
}

class _NullRasterizer implements GlyphRasterizer {
  @override
  Future<RasterizedLine> rasterize(
    String glyph, {
    required String fontId,
    required double fontSize,
  }) async {
    throw UnimplementedError('Hanzi engine 不应调用栅格化');
  }
}
