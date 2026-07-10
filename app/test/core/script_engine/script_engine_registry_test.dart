import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/script_engine/hanzi_script_engine.dart';
import 'package:moling_app/core/script_engine/outline_script_engine.dart';
import 'package:moling_app/core/script_engine/script_engine_registry.dart';
import 'package:moling_app/core/script_engine/script_layout_options.dart';
import 'package:moling_app/core/script_engine/script_result.dart';

/// 假栅格器：对非缺失字符返回一条可被细化/追踪的竖线掩码。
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

ScriptEngineRegistry _registry({bool adrP2Closed = false}) =>
    ScriptEngineRegistry(
      outline: const OutlineScriptEngine(),
      hanzi: HanziScriptEngine(
        source: const MemoryHanziGlyphSource({}),
        adrP2Closed: adrP2Closed,
      ),
      adrP2Closed: adrP2Closed,
    );

void main() {
  group('ScriptEngineRegistry 测试矩阵（9 场景）', () {
    test('1. 纯中文：adrP2Closed=false 时 CJK 走 outline 兜底', () async {
      final reg = _registry();
      final r = await reg.synthesize(
        '你好，世界。',
        _options,
        rasterizer: _FakeRasterizer(),
      );
      // 关键 gate 断言：未关闭 P2 时中文不计笔顺命中。
      expect(r.diagnostics.hanziDataHits, 0);
      expect(r.diagnostics.outlineFallbacks, 6); // 你 好 ， 世 界 。
      expect(r.diagnostics.missingCharacters, isEmpty);
      expect(r.strokes.isNotEmpty, isTrue);
    });

    test('2. 中英混排：英文与中文均走 outline，基线分开', () async {
      final reg = _registry();
      final r = await reg.synthesize(
        'Hello 世界',
        _options,
        rasterizer: _FakeRasterizer(),
      );
      expect(r.diagnostics.hanziDataHits, 0);
      // H e l l o 世 界 = 7 个有效字符。
      expect(r.diagnostics.outlineFallbacks, 7);
      expect(r.diagnostics.totalCharacters, 7);
    });

    test('3. 纯英文：Dancing Script outline', () async {
      final reg = _registry();
      final r = await reg.synthesize(
        'Hello world.',
        _options,
        rasterizer: _FakeRasterizer(),
      );
      expect(r.diagnostics.outlineFallbacks, 11);
      expect(r.strokes.isNotEmpty, isTrue);
    });

    test('4. 纯标点：不崩溃，走 outline', () async {
      final reg = _registry();
      final r = await reg.synthesize(
        '。，！？',
        _options,
        rasterizer: _FakeRasterizer(),
      );
      expect(r.diagnostics.outlineFallbacks, 4);
      expect(r.strokes.isNotEmpty, isTrue);
    });

    test('5. 数字：走 outline', () async {
      final reg = _registry();
      final r = await reg.synthesize(
        '123 456',
        _options,
        rasterizer: _FakeRasterizer(),
      );
      expect(r.diagnostics.outlineFallbacks, 6);
    });

    test('6. emoji：跳过，不崩溃', () async {
      // 方案测试矩阵：emoji 不产字形（M0 跳过；占位框为后续能力）。
      final reg = _registry();
      final r = await reg.synthesize(
        '😊',
        _options,
        rasterizer: _FakeRasterizer(),
      );
      expect(r.strokes, isEmpty);
      expect(r.diagnostics.totalCharacters, 0);
      // 占位框策略下 emoji 仍跳过、不产字形、不崩溃。
      final ph = await reg.synthesize(
        '😊',
        _options,
        rasterizer: _FakeRasterizer(),
        fallback: FallbackPolicy.placeholder,
      );
      expect(ph.strokes, isEmpty);
      expect(ph.diagnostics.totalCharacters, 0);
    });

    test('7. 超长句：自动换行，durationHint 合理', () async {
      final reg = _registry();
      final r = await reg.synthesize(
        '一' * 200,
        _options,
        rasterizer: _FakeRasterizer(),
      );
      expect(r.lineBreaks.length, greaterThanOrEqualTo(2));
      expect(r.lineBreaks.first, 0);
      expect(r.durationHintMs, greaterThan(0));
      // 200 字中文全走 outline 兜底，无缺失。
      expect(r.diagnostics.outlineFallbacks, 200);
      expect(r.diagnostics.missingCharacters, isEmpty);
    });

    test('8. 连续缺字：走 outline fallback 且记录 missing', () async {
      final reg = _registry();
      final r = await reg.synthesize(
        '龘龘龘',
        _options,
        rasterizer: _FakeRasterizer({'龘'}), // 栅格化无墨
      );
      expect(r.diagnostics.outlineFallbacks, 0);
      expect(r.diagnostics.missingCharacters, contains('龘'));
      expect(r.strokes, isEmpty);
      expect(r.degradationLevel.name, 'degraded');
    });

    test('9. 空串：返回空结果，diagnostics 0/0', () async {
      final reg = _registry();
      final r = await reg.synthesize(
        '',
        _options,
        rasterizer: _FakeRasterizer(),
      );
      expect(r.strokes, isEmpty);
      expect(r.lineBreaks, isEmpty);
      expect(r.diagnostics.totalCharacters, 0);
      expect(r.diagnostics.hanziDataHits, 0);
      expect(r.diagnostics.outlineFallbacks, 0);
      expect(r.durationHintMs, 0);
    });
  });

  group('ADR P2 gate 行为', () {
    test('adrP2Closed=true 时中文走笔顺主通道', () async {
      const source = MemoryHanziGlyphSource({
        '你': [
          [
            [300, 800],
            [300, 100],
          ],
        ],
        '好': [
          [
            [200, 700],
            [600, 700],
          ],
        ],
      });
      final reg = ScriptEngineRegistry(
        outline: const OutlineScriptEngine(),
        hanzi: HanziScriptEngine(source: source, adrP2Closed: true),
        adrP2Closed: true,
      );
      final r = await reg.synthesize(
        '你好',
        _options,
        rasterizer: _FakeRasterizer(),
      );
      expect(r.diagnostics.hanziDataHits, 2);
      expect(r.diagnostics.outlineFallbacks, 0);
    });

    test('adrP2Closed=true 但缺字时回退 outline', () async {
      // 数据源不含「龘」，关闭 P2 仍应回退到 outline 兜底。
      final reg = ScriptEngineRegistry(
        outline: const OutlineScriptEngine(),
        hanzi: HanziScriptEngine(
          source: const MemoryHanziGlyphSource({}),
          adrP2Closed: true,
        ),
        adrP2Closed: true,
      );
      final r = await reg.synthesize(
        '龘',
        _options,
        rasterizer: _FakeRasterizer(), // 非空：outline 有墨
      );
      expect(r.diagnostics.hanziDataHits, 0);
      expect(r.diagnostics.outlineFallbacks, 1);
    });
  });
}
