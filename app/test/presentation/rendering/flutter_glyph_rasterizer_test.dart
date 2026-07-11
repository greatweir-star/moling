/// [FlutterGlyphRasterizer] 的离屏渲染测试，含 M1 组合合成测试。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/script_engine/script_engine.dart';
import 'package:moling_app/presentation/rendering/flutter_glyph_rasterizer.dart';
import 'package:moling_app/presentation/rendering/m1_script_engine_factory.dart';

void main() {
  setUpAll(TestWidgetsFlutterBinding.ensureInitialized);

  group('FlutterGlyphRasterizer', () {
    const rasterizer = FlutterGlyphRasterizer();

    test('中文「我」返回合法掩码（字体缺失也不崩溃）', () async {
      final line = await rasterizer.rasterize(
        '我',
        fontId: 'LXGW',
        fontSize: 28,
      );
      _expectValidMask(line);
    });

    test('英文「hello」返回合法掩码', () async {
      final line = await rasterizer.rasterize(
        'hello',
        fontId: 'DancingScript',
        fontSize: 28,
      );
      _expectValidMask(line);
    });

    test('数字「123」返回合法掩码', () async {
      final line = await rasterizer.rasterize(
        '123',
        fontId: 'DancingScript',
        fontSize: 28,
      );
      _expectValidMask(line);
    });

    test('标点「。」返回合法掩码', () async {
      final line = await rasterizer.rasterize(
        '。',
        fontId: 'DancingScript',
        fontSize: 28,
      );
      _expectValidMask(line);
    });

    test('M1 组合：合成中文句子，非 stub 路径', () async {
      final engine = buildM1ScriptEngine();
      final result = await engine.synthesize(
        '我听见你了。',
        const ScriptLayoutOptions(
          maxWidth: 300,
          fontSize: 28,
          lineHeight: 40,
        ),
        rasterizer: const FlutterGlyphRasterizer(),
      );
      // 要么产出笔画，要么诊断明确降级；但不得仍是 stub 占位摘要。
      final ok = result.strokes.isNotEmpty ||
          result.degradationLevel != DegradationLevel.normal;
      expect(ok, isTrue);
      expect(result.diagnostics.summary, isNot(startsWith('stub:')));
    });
  });
}

/// 断言掩码维度合法、像素长度匹配（可全 0 表示降级，但不得崩溃）。
void _expectValidMask(RasterizedLine line) {
  expect(line.width, greaterThan(0));
  expect(line.height, greaterThan(0));
  expect(line.pixels.length, line.width * line.height);
}
