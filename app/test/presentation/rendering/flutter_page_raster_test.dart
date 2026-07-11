/// [FlutterPageRaster] 的离屏渲染测试。
library;

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/core/models/input_tool.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/core/page_raster/page_raster.dart';
import 'package:moling_app/presentation/rendering/flutter_page_raster.dart';

/// 构造一个单点（无墨）笔迹。
Stroke _dot(double x, double y) => Stroke(
      points: [
        StrokePoint(
          x: x,
          y: y,
          timestampUs: 0,
          pressure: 0.5,
          width: 3,
          tool: InputTool.stylus,
        ),
      ],
    );

/// 构造一条含墨笔迹。
Stroke _line(double x1, double y1, double x2, double y2) => Stroke(
      points: [
        StrokePoint(
          x: x1,
          y: y1,
          timestampUs: 0,
          pressure: 0.5,
          width: 4,
          tool: InputTool.stylus,
        ),
        StrokePoint(
          x: x2,
          y: y2,
          timestampUs: 1000,
          pressure: 0.5,
          width: 4,
          tool: InputTool.stylus,
        ),
      ],
    );

void main() {
  setUpAll(TestWidgetsFlutterBinding.ensureInitialized);

  group('FlutterPageRaster', () {
    test('非空页面 → 返回合法 PNG 且像素不全透明', () async {
      final strokes = [
        _line(10, 10, 100, 80),
        _line(20, 60, 120, 20),
        _line(40, 100, 140, 120),
      ];
      final result = await const FlutterPageRaster().rasterize(
        PageRasterRequest(strokes: strokes),
      );

      final bytes = base64Decode(result.pngBase64);
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();

      expect(frame.image.width, result.width);
      expect(frame.image.height, result.height);
      expect(result.width, greaterThan(0));
      expect(result.height, greaterThan(0));

      final data = await frame.image.toByteData();
      final px = data!.buffer.asUint8List();
      var opaque = 0;
      for (var i = 3; i < px.length; i += 4) {
        if (px[i] > 0) opaque++;
      }
      expect(opaque, greaterThan(0));
    });

    test('空 Stroke 列表 → 抛 EmptyPageException', () async {
      const raster = FlutterPageRaster();
      await expectLater(
        raster.rasterize(const PageRasterRequest(strokes: [])),
        throwsA(isA<EmptyPageException>()),
      );
    });

    test('所有 Stroke 均 <2 点 → 抛 EmptyPageException', () async {
      const raster = FlutterPageRaster();
      await expectLater(
        raster.rasterize(PageRasterRequest(strokes: [_dot(10, 10)])),
        throwsA(isA<EmptyPageException>()),
      );
    });

    test('超长边约束：输出长边不超过 maxLongEdge', () async {
      final strokes = [_line(0, 0, 5000, 3000)];
      final result = await const FlutterPageRaster().rasterize(
        PageRasterRequest(strokes: strokes, maxLongEdge: 200),
      );
      final longEdge = result.width > result.height
          ? result.width
          : result.height;
      expect(longEdge, lessThanOrEqualTo(200));
    });
  });
}
