import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/ink_engine/ink_engine.dart';
import 'package:moling_app/core/models/input_tool.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/presentation/ink_layer.dart';

void main() {
  group('InkLayer', () {
    testWidgets('空点击（down 后直接 up，无 move）不留下任何笔画', (
      tester,
    ) async {
      final engine = InkEngine();
      await tester.pumpWidget(MaterialApp(home: InkLayer(engine: engine)));
      final gesture = await tester.startGesture(const Offset(50, 50));
      await gesture.up();
      await tester.pump();

      expect(engine.finished, isEmpty);
      final state = tester.state<InkLayerState>(find.byType(InkLayer));
      expect(state.strokes, isEmpty);
    });

    testWidgets('down + 多次 move + up 恰好产生 1 笔 finger 笔画', (
      tester,
    ) async {
      final engine = InkEngine();
      await tester.pumpWidget(MaterialApp(home: InkLayer(engine: engine)));
      final gesture = await tester.startGesture(const Offset(10, 10));
      await gesture.moveTo(const Offset(20, 10));
      await gesture.moveTo(const Offset(30, 12));
      await gesture.moveTo(const Offset(40, 15));
      await gesture.up();
      await tester.pump();

      expect(engine.finished.length, 1);
      final stroke = engine.finished.first;
      expect(stroke.points.first.tool, InputTool.finger);
      // finger 无压力信息，按规则强制为 1.0。
      expect(stroke.points.first.pressure, 1.0);
      final state = tester.state<InkLayerState>(find.byType(InkLayer));
      expect(state.strokes.length, 1);
    });

    testWidgets('注入 stylus 设备时 tool 为 stylus', (tester) async {
      final engine = InkEngine();
      await tester.pumpWidget(MaterialApp(home: InkLayer(engine: engine)));
      final gesture = await tester.startGesture(
        const Offset(10, 10),
        kind: PointerDeviceKind.stylus,
      );
      await gesture.moveTo(const Offset(30, 20));
      await gesture.up();
      await tester.pump();

      expect(engine.finished.length, 1);
      expect(engine.finished.first.points.first.tool, InputTool.stylus);
    });

    testWidgets('snapshot/restore 可恢复被取消的饮墨', (tester) async {
      final engine = InkEngine();
      await tester.pumpWidget(MaterialApp(home: InkLayer(engine: engine)));
      final state = tester.state<InkLayerState>(find.byType(InkLayer));

      Future<void> drawStroke(double x) async {
        final g = await tester.startGesture(Offset(x, 10));
        await g.moveTo(Offset(x + 20, 10));
        await g.moveTo(Offset(x + 40, 12));
        await g.up();
        await tester.pump();
      }

      await drawStroke(10);
      await drawStroke(80);
      expect(state.strokes.length, 2);

      final snap = state.snapshot();
      expect(snap.length, 2);

      await drawStroke(150);
      expect(state.strokes.length, 3);

      state.restore(snap);
      await tester.pump();
      expect(state.strokes.length, 2);
    });

    testWidgets('onStrokeEnded 在一笔完成时回调', (tester) async {
      final engine = InkEngine();
      Stroke? ended;
      await tester.pumpWidget(
        MaterialApp(
          home: InkLayer(
            engine: engine,
            onStrokeEnded: (s) => ended = s,
          ),
        ),
      );
      final g = await tester.startGesture(const Offset(10, 10));
      await g.moveTo(const Offset(30, 10));
      await g.up();
      await tester.pump();

      expect(ended, isNotNull);
      expect(ended, isA<Stroke>());
    });
  });
}
