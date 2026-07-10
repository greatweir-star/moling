import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/script_engine/script_engine.dart';

class _FakeRasterizer implements GlyphRasterizer {
  @override
  Future<RasterizedLine> rasterize(
    String glyph, {
    required String fontId,
    required double fontSize,
  }) async {
    return RasterizedLine(width: 1, height: 1, pixels: Uint8List(1));
  }
}

void main() {
  group('ScriptEngine contract', () {
    test('StubScriptEngine returns ScriptResult with ScriptBounds', () async {
      const engine = StubScriptEngine();
      const options = ScriptLayoutOptions(
        maxWidth: 100,
        fontSize: 32,
        lineHeight: 40,
      );
      final result = await engine.synthesize(
        'hello',
        options,
        rasterizer: _FakeRasterizer(),
      );
      expect(result.strokes.length, 1);
      expect(result.bounds.width, 10);
      expect(result.diagnostics.totalCharacters, 1);
      expect(result.degradationLevel, DegradationLevel.normal);
    });
  });
}
