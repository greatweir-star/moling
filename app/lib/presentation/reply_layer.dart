/// 精灵逐笔回复绘制层。
///
/// 按书写进度沿每个 [SpiritStroke] 的折线部分揭示（而非整段一次性显示），
/// 用 opacity 控制整体淡出。仅本层随进度 / 透明度重绘，不触发整页重建。
library;

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moling_app/core/models/spirit_stroke.dart';
import 'package:moling_app/presentation/moling_theme.dart';

/// 精灵逐笔回复绘制器。
///
/// 灵墨双层绘制：底层为柔光晕（[glowColor] + blur），上层为灵墨本体，
/// 让回应看起来像「另一个存在」写下的发着微光的字；淡出时两层同步隐去。
class ReplyLayer extends CustomPainter {
  /// 创建回复绘制器。
  ReplyLayer({
    required this.strokes,
    required this.progress,
    required this.opacity,
    this.origin = ui.Offset.zero,
    this.inkColor = MoLingTheme.spiritInk,
    this.glowColor = MoLingTheme.spiritGlow,
  }) : super(repaint: Listenable.merge([progress, opacity]));

  /// 已合成的回复笔画（同一列表实例，逐句追加）。
  final List<SpiritStroke> strokes;

  /// 书写进度（0..已写笔画数，含小数）。
  final ValueNotifier<double> progress;

  /// 整体透明度（淡出时下降）。
  final ValueNotifier<double> opacity;

  /// 回复区在页面上的左上原点。
  final ui.Offset origin;

  /// 精灵墨迹颜色。
  final ui.Color inkColor;

  /// 灵墨辉光颜色（底层柔光）。
  final ui.Color glowColor;

  @override
  void paint(ui.Canvas canvas, ui.Size size) {
    if (strokes.isEmpty || opacity.value <= 0) return;
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    // 底层：灵墨辉光——用「更宽笔画 + 低透明度」模拟柔光。
    // 不用 MaskFilter.blur：写笔 Timer 每 16ms 全量重绘，blur shader 在
    // 部分真机 Impeller/Vulkan 驱动上会崩溃（2026-07-16 真机闪退复盘），
    // 且逐帧 blur 代价高。宽描低透明的光环观感接近、零 shader 风险。
    final glow = ui.Paint()
      ..color = glowColor.withValues(alpha: 0.10 * opacity.value)
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round;
    // 上层：灵墨本体。
    final paint = ui.Paint()
      ..color = inkColor.withValues(alpha: opacity.value)
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round;
    final head = progress.value.floor();
    final frac = progress.value - head;
    for (var i = 0; i < strokes.length; i++) {
      if (i > head) break;
      final reveal = i < head ? 1.0 : frac;
      _drawStroke(canvas, glow, strokes[i], reveal, widthScale: 2.4);
      _drawStroke(canvas, paint, strokes[i], reveal);
    }
    canvas.restore();
  }

  void _drawStroke(
    ui.Canvas canvas,
    ui.Paint paint,
    SpiritStroke stroke,
    double reveal, {
    double widthScale = 1,
  }) {
    final pts = stroke.points;
    paint.strokeWidth = stroke.width * widthScale;
    if (pts.length == 1) {
      final p = pts.first;
      canvas.drawCircle(
        ui.Offset(p.x, p.y),
        stroke.width * widthScale / 2,
        paint,
      );
      return;
    }
    var drawn = 0.0;
    final total = _polylineLength(pts);
    final target = total * reveal.clamp(0.0, 1.0);
    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final seg = _segmentLength(a, b);
      if (seg == 0 || drawn + seg <= target) {
        canvas.drawLine(ui.Offset(a.x, a.y), ui.Offset(b.x, b.y), paint);
        drawn += seg;
      } else {
        final r = (target - drawn) / seg;
        final mx = a.x + (b.x - a.x) * r;
        final my = a.y + (b.y - a.y) * r;
        canvas.drawLine(ui.Offset(a.x, a.y), ui.Offset(mx, my), paint);
        break;
      }
    }
  }

  double _polylineLength(List<SpiritPoint> pts) {
    var len = 0.0;
    for (var i = 0; i < pts.length - 1; i++) {
      len += _segmentLength(pts[i], pts[i + 1]);
    }
    return len;
  }

  double _segmentLength(SpiritPoint a, SpiritPoint b) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    return dx * dx + dy * dy;
  }

  @override
  bool shouldRepaint(covariant ReplyLayer old) =>
      strokes != old.strokes ||
      progress != old.progress ||
      opacity != old.opacity ||
      origin != old.origin ||
      inkColor != old.inkColor ||
      glowColor != old.glowColor;
}
