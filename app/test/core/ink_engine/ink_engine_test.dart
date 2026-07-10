import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/ink_engine/ink_engine.dart';
import 'package:moling_app/core/ink_engine/ink_sample.dart';
import 'package:moling_app/core/ink_engine/latency_tracker.dart';
import 'package:moling_app/core/ink_engine/smoother.dart';
import 'package:moling_app/core/ink_engine/width_mapper.dart';
import 'package:moling_app/core/models/input_tool.dart';

InkSample _sample({
  required double x,
  required double y,
  double pressure = 1,
  int timestampUs = 0,
  String tool = 'finger',
}) =>
    InkSample(
      x: x,
      y: y,
      pressure: pressure,
      timestampUs: timestampUs,
      tool: tool,
    );

void _drawShortStroke(InkEngine engine) {
  engine
    ..beginStroke(_sample(x: 0, y: 0))
    ..addSample(_sample(x: 10, y: 0, timestampUs: 1000))
    ..endStroke();
}

void main() {
  group('InkEngine', () {
    test('begin/end stroke produces a smoothed Stroke with width and tool', () {
      final engine = InkEngine();
      engine
        ..beginStroke(_sample(x: 0, y: 0, pressure: 0, tool: 'stylus'))
        ..addSample(_sample(x: 10, y: 0, pressure: 0, timestampUs: 1000))
        ..addSample(_sample(x: 20, y: 0, pressure: 0, timestampUs: 2000))
        ..addSample(_sample(x: 30, y: 0, pressure: 0, timestampUs: 3000))
        ..endStroke();

      expect(engine.finished.length, 1);
      final stroke = engine.finished.first;
      expect(stroke.points.length, 4);
      expect(stroke.points.first.tool, InputTool.stylus);
      expect(stroke.points.first.width, greaterThan(0));
      expect(stroke.points.first.width, lessThanOrEqualTo(12));
    });

    test('velocity increases reduce width', () {
      final engine = InkEngine();
      engine
        ..beginStroke(_sample(x: 0, y: 0))
        ..addSample(_sample(x: 10, y: 0, timestampUs: 100000))
        ..endStroke();
      final slowWidth = engine.finished.first.points.last.width;
      engine.clear();

      engine
        ..beginStroke(_sample(x: 0, y: 0))
        ..addSample(_sample(x: 100, y: 0, timestampUs: 100000))
        ..endStroke();
      final fastWidth = engine.finished.first.points.last.width;

      expect(fastWidth, lessThan(slowWidth));
    });

    test('commit returns strokes and clears finished list', () {
      final engine = InkEngine();
      _drawShortStroke(engine);

      final committed = engine.commit();
      expect(committed.length, 1);
      expect(engine.finished.isEmpty, isTrue);
    });

    test('latency tracker records samples', () {
      final engine = InkEngine();
      engine.beginStroke(_sample(x: 0, y: 0));
      for (var i = 0; i < 20; i++) {
        engine.addSample(_sample(x: i * 1, y: 0, timestampUs: i * 1000));
      }
      engine.endStroke();

      final stats = engine.latencyStats;
      expect(stats.count, 20);
      expect(stats.p50, greaterThanOrEqualTo(0));
      expect(stats.p95, greaterThanOrEqualTo(stats.p50));
    });
  });

  group('MovingAverageSmoother', () {
    test('preserves endpoints', () {
      const smoother = MovingAverageSmoother();
      final raw = [
        (x: 0.0, y: 0.0),
        (x: 10.0, y: 0.0),
        (x: 20.0, y: 0.0),
      ];
      expect(smoother.smooth(raw, 0), (0.0, 0.0));
      expect(smoother.smooth(raw, 2), (20.0, 0.0));
    });

    test('averages interior points', () {
      const smoother = MovingAverageSmoother();
      final raw = [
        (x: 0.0, y: 0.0),
        (x: 10.0, y: 10.0),
        (x: 20.0, y: 0.0),
      ];
      expect(smoother.smooth(raw, 1), (10.0, 10 / 3));
    });
  });

  group('VelocityPressureWidthMapper', () {
    const mapper = VelocityPressureWidthMapper();

    test('stylus width depends on pressure', () {
      final low = mapper.widthFor(
        velocity: 0,
        pressure: 0,
        tool: InputTool.stylus,
      );
      final high = mapper.widthFor(
        velocity: 0,
        pressure: 1,
        tool: InputTool.stylus,
      );
      expect(high, greaterThan(low));
    });

    test('finger ignores pressure', () {
      final a = mapper.widthFor(
        velocity: 0,
        pressure: 0,
        tool: InputTool.finger,
      );
      final b = mapper.widthFor(
        velocity: 0,
        pressure: 1,
        tool: InputTool.finger,
      );
      expect(a, b);
    });

    test('velocity reduces width', () {
      final slow = mapper.widthFor(
        velocity: 0,
        pressure: 0,
        tool: InputTool.finger,
      );
      final fast = mapper.widthFor(
        velocity: 100,
        pressure: 0,
        tool: InputTool.finger,
      );
      expect(fast, lessThan(slow));
    });
  });

  group('LatencyTracker', () {
    test('computes p50 and p95', () {
      final tracker = LatencyTracker();
      for (var i = 1; i <= 100; i++) {
        tracker.record(i);
      }
      final stats = tracker.stats();
      expect(stats.count, 100);
      expect(stats.p50, 51);
      expect(stats.p95, 96);
    });
  });
}
