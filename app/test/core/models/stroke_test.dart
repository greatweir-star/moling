import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/models/input_tool.dart';
import 'package:moling_app/core/models/stroke.dart';

void main() {
  group('Stroke v1 schema', () {
    const point = StrokePoint(
      x: 10,
      y: 20,
      timestampUs: 1234567890,
      pressure: 0.8,
      width: 4.5,
      tool: InputTool.stylus,
    );

    test('round trips through JSON', () {
      final json = point.toJson();
      expect(json['x'], 10.0);
      expect(json['y'], 20.0);
      expect(json['ts'], 1234567890);
      expect(json['p'], 0.8);
      expect(json['w'], 4.5);
      expect(json['tool'], 'stylus');

      final restored = StrokePoint.fromJson(json);
      expect(restored.x, 10.0);
      expect(restored.y, 20.0);
      expect(restored.timestampUs, 1234567890);
      expect(restored.pressure, 0.8);
      expect(restored.width, 4.5);
      expect(restored.tool, InputTool.stylus);
    });

    test('Stroke round trips through JSON', () {
      const stroke = Stroke(points: [point]);
      final json = stroke.toJson();
      final restored = Stroke.fromJson(json);
      expect(restored.points.length, 1);
      expect(restored.points.first.tool, InputTool.stylus);
    });
  });
}
