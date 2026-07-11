/// 基于 Flutter `dart:ui` 的页面栅格化实现（presentation 层）。
///
/// 把纯 Dart 的 [Stroke] 列表绘制成 PNG base64，长边约束约 1400px，
/// 单页目标体积 ≤300KB（超限按比例缩小后重编码）。
library;

import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/core/page_raster/page_raster.dart';

/// 空页面异常：无任何可绘制笔画时抛出，避免生成「假成功」的 PNG。
class EmptyPageException implements Exception {
  /// 创建异常。
  const EmptyPageException([this.message = 'empty page: no drawable stroke']);

  /// 异常信息。
  final String message;

  @override
  String toString() => 'EmptyPageException: $message';
}

/// 基于 Flutter `dart:ui` 的 [PageRaster] 实现。
class FlutterPageRaster implements PageRaster {
  /// 创建页面栅格器。
  const FlutterPageRaster();

  @override
  Future<PageRasterResult> rasterize(PageRasterRequest request) async {
    _requireDrawable(request.strokes);

    final drawable = request.strokes.where(_hasInk);
    final box = _contentBounds(drawable);
    final maxW = _maxStrokeWidth(drawable);
    final pad = maxW / 2 + 2;
    final contentW = (box.maxX - box.minX) + 2 * pad;
    final contentH = (box.maxY - box.minY) + 2 * pad;

    var scale = _fitScale(contentW, contentH, request.maxLongEdge.toDouble());
    var w = _dim(contentW * scale);
    var h = _dim(contentH * scale);

    var png = await _encode(
      drawable: drawable,
      box: box,
      pad: pad,
      scale: scale,
      width: w,
      height: h,
      grayscale: request.grayscale,
    );

    const maxBytes = 300 * 1024;
    var guard = 0;
    while (png.length > maxBytes && guard < 8 && w > 2 && h > 2) {
      scale *= 0.85;
      w = _dim(contentW * scale);
      h = _dim(contentH * scale);
      png = await _encode(
        drawable: drawable,
        box: box,
        pad: pad,
        scale: scale,
        width: w,
        height: h,
        grayscale: request.grayscale,
      );
      guard++;
    }

    return PageRasterResult(
      pngBase64: base64Encode(png),
      width: w,
      height: h,
    );
  }

  /// 校验是否存在可绘制（≥2 点）的笔画，否则抛 [EmptyPageException]。
  void _requireDrawable(List<Stroke> strokes) {
    if (strokes.isEmpty) {
      throw const EmptyPageException('no strokes provided');
    }
    if (!strokes.any(_hasInk)) {
      throw const EmptyPageException('all strokes have fewer than 2 points');
    }
  }

  /// 把可绘制笔画绘制为 PNG 字节。
  Future<Uint8List> _encode({
    required Iterable<Stroke> drawable,
    required _Box box,
    required double pad,
    required double scale,
    required int width,
    required int height,
    required bool grayscale,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);

    if (grayscale) {
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..color = const ui.Color(0xFFFAF8F3),
      );
    }

    for (final stroke in drawable) {
      final path = ui.Path();
      final first = stroke.points.first;
      path.moveTo(
        (first.x - box.minX + pad) * scale,
        (first.y - box.minY + pad) * scale,
      );
      for (var i = 1; i < stroke.points.length; i++) {
        final p = stroke.points[i];
        path.lineTo(
          (p.x - box.minX + pad) * scale,
          (p.y - box.minY + pad) * scale,
        );
      }
      final paint = ui.Paint()
        ..color = const ui.Color(0xFF2A2A2A)
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = (_avgWidth(stroke) * scale).clamp(0.5, 80)
        ..strokeCap = ui.StrokeCap.round
        ..strokeJoin = ui.StrokeJoin.round;
      canvas.drawPath(path, paint);
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }
}

/// 内容包围盒（逻辑坐标）。
class _Box {
  _Box(this.minX, this.minY, this.maxX, this.maxY);
  final double minX;
  final double minY;
  final double maxX;
  final double maxY;
}

/// 笔画是否含墨（≥2 点才能连成路径）。
bool _hasInk(Stroke s) => s.points.length >= 2;

/// 计算可绘制笔画的内容包围盒。
_Box _contentBounds(Iterable<Stroke> strokes) {
  var minX = double.infinity;
  var minY = double.infinity;
  var maxX = double.negativeInfinity;
  var maxY = double.negativeInfinity;
  for (final s in strokes) {
    for (final p in s.points) {
      if (p.x < minX) minX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.x > maxX) maxX = p.x;
      if (p.y > maxY) maxY = p.y;
    }
  }
  return _Box(minX, minY, maxX, maxY);
}

/// 全部点中的最大笔触宽度（用于留边，避免圆头被裁切）。
double _maxStrokeWidth(Iterable<Stroke> strokes) {
  var maxW = 0.0;
  for (final s in strokes) {
    for (final p in s.points) {
      if (p.width > maxW) maxW = p.width;
    }
  }
  return maxW;
}

/// 单笔平均笔触宽度。
double _avgWidth(Stroke s) {
  if (s.points.isEmpty) return 1;
  var sum = 0.0;
  for (final p in s.points) {
    sum += p.width;
  }
  return sum / s.points.length;
}

/// 长边约束下的缩放系数（保持纵横比）。
double _fitScale(double w, double h, double maxLong) {
  if (w <= 0 || h <= 0) return 1;
  if (w >= h) return w > maxLong ? maxLong / w : 1;
  return h > maxLong ? maxLong / h : 1;
}

/// 把浮点尺寸收敛为合法像素尺寸（至少为 1）。
int _dim(double v) => v.round().clamp(1, 100000);
