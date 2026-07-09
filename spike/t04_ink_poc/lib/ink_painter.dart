import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'stroke.dart';

class InkPainter extends CustomPainter {
  final List<Stroke> finished;
  final Stroke? current;
  final bool dissolve;
  final double fade;

  InkPainter({
    required this.finished,
    this.current,
    required this.dissolve,
    required this.fade,
  }) : super(repaint: null);

  double _widthFor(StrokePoint p, StrokePoint? prev, PointerDeviceKind kind) {
    // 基础宽度：手指默认 4.0，触控笔随压力。
    final base = kind == PointerDeviceKind.stylus ? 1.5 + p.pressure * 4 : 4.0;
    if (prev == null) return base;
    final velocity = (p.position - prev.position).distance;
    return (base - velocity * 0.15).clamp(1.5, 8.0);
  }

  List<Offset> _smooth(List<StrokePoint> points) {
    // 简单移动平均平滑。
    if (points.length < 3) return points.map((p) => p.position).toList();
    final out = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final start = math.max(0, i - 1);
      final end = math.min(points.length, i + 2);
      var sx = 0.0;
      var sy = 0.0;
      for (var j = start; j < end; j++) {
        sx += points[j].position.dx;
        sy += points[j].position.dy;
      }
      out.add(Offset(sx / (end - start), sy / (end - start)));
    }
    return out;
  }

  void _paintStroke(Canvas canvas, Stroke stroke, double opacity) {
    final points = _smooth(stroke.points);
    if (points.length < 2) return;

    final paint = Paint()
      ..color = Color.fromRGBO(42, 37, 32, opacity)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (var i = 1; i < points.length; i++) {
      final w = _widthFor(stroke.points[i], stroke.points[i - 1], stroke.kind);
      paint.strokeWidth = w;
      canvas.drawLine(points[i - 1], points[i], paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    // 绘制已完成的笔画。
    for (final stroke in finished) {
      double opacity = 1.0;
      if (dissolve) {
        // 饮墨：per-stroke alpha 渐变（M0 先用简单版，后续可接入 per-pixel noise）。
        opacity = (1.0 - fade * 1.2).clamp(0.0, 1.0);
      }
      _paintStroke(canvas, stroke, opacity);
    }
    // 当前笔画不衰减。
    if (current != null && current!.points.length > 1) {
      _paintStroke(canvas, current!, 1.0);
    }
  }

  @override
  bool shouldRepaint(covariant InkPainter old) => true;
}
