import 'package:flutter/widgets.dart';
import 'package:moling_app/core/ink_engine/ink_sample.dart';
import 'package:moling_app/core/models/stroke.dart';
import 'package:moling_app/presentation/moling_theme.dart';

/// 书写墨迹绘制器。
///
/// 只负责把已完成笔画与正在书写的实时采样点绘制到画布上，
/// 不持有任何输入或引擎逻辑。宽度取自 [StrokePoint.width]；
/// 实时笔迹在落笔完成前尚无算好的宽度，使用固定宽度近似绘制。
class InkPainter extends CustomPainter {
  /// 创建绘制器。
  ///
  /// [strokes] 为已完成的笔画（原地复用同一列表，绘制时读取最新内容）；
  /// [current] 为引擎中正在书写的原始采样点；
  /// [repaint] 为独立重绘通知，避免每次移动重建整页。
  InkPainter({
    required this.strokes,
    required this.current,
    required this.repaint,
    this.drinkProgress,
  }) : super(repaint: repaint);

  /// 已完成的笔画列表（原地修改，绘制时取最新）。
  final List<Stroke> strokes;

  /// 正在书写的原始采样点（来自引擎的 currentRaw）。
  final List<InkSample> current;

  /// 独立重绘通知。
  final Listenable repaint;

  /// 饮墨进度（0 未饮 → 1 饮尽）。
  ///
  /// 非零时纸面开始"喝墨"：笔迹按书写顺序**倒放回吸**——最后写的
  /// 一笔最先被吸走，每一笔从笔尾向笔头退去，像墨迹被纸吸回。
  /// （此前仅整体淡出，真机反馈"看不到饮墨动画"。）
  final ValueNotifier<double>? drinkProgress;

  /// 实时笔迹的近似宽度（落笔完成前尚无算好的宽度）。
  static const double _liveWidth = 4;

  /// 墨迹颜色：松烟墨（近黑带暖褐，见 [MoLingTheme.userInk]）。
  static const Color _inkColor = MoLingTheme.userInk;

  @override
  void paint(Canvas canvas, Size size) {
    _drawStrokes(canvas, strokes);
    _drawLive(canvas, current);
  }

  void _drawStrokes(Canvas canvas, List<Stroke> strokes) {
    // 饮墨回吸：progress ∈ (0,1] 时按书写顺序倒放。
    // 可见"笔数"= (1-p)*n：最后写的笔先被吸走；边界那一笔按长度
    // 比例从笔尾向笔头退去。
    final p = (drinkProgress?.value ?? 0).clamp(0.0, 1.0);
    final visibleUnits =
        p <= 0 ? strokes.length.toDouble() : (1 - p) * strokes.length;
    final fullCount = visibleUnits.floor();
    final partialFrac = visibleUnits - fullCount;

    for (var idx = 0; idx < strokes.length; idx++) {
      if (p > 0 && idx > fullCount) break;
      final reveal = (p > 0 && idx == fullCount) ? partialFrac : 1.0;
      if (reveal <= 0) continue;
      final stroke = strokes[idx];
      final points = stroke.points;
      if (points.isEmpty) {
        continue;
      }
      if (points.length == 1) {
        final pt = points.first;
        final dot = Paint()
          ..color = _inkColor
          ..style = PaintingStyle.fill;
        canvas.drawCircle(Offset(pt.x, pt.y), pt.width / 2, dot);
        continue;
      }
      final paint = Paint()
        ..color = _inkColor
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      if (reveal >= 1) {
        for (var i = 0; i < points.length - 1; i++) {
          final a = points[i];
          final b = points[i + 1];
          paint.strokeWidth = (a.width + b.width) / 2;
          canvas.drawLine(Offset(a.x, a.y), Offset(b.x, b.y), paint);
        }
      } else {
        _drawPartial(canvas, paint, points, reveal);
      }
    }
  }

  /// 按折线长度比例绘制前 [reveal] 段（从笔头保留、笔尾退去）。
  void _drawPartial(
    Canvas canvas,
    Paint paint,
    List<StrokePoint> points,
    double reveal,
  ) {
    var total = 0.0;
    for (var i = 0; i < points.length - 1; i++) {
      total += (points[i + 1].x - points[i].x).abs() +
          (points[i + 1].y - points[i].y).abs();
    }
    if (total <= 0) return;
    final target = total * reveal;
    var drawn = 0.0;
    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];
      paint.strokeWidth = (a.width + b.width) / 2;
      final seg = (b.x - a.x).abs() + (b.y - a.y).abs();
      if (seg <= 0 || drawn + seg <= target) {
        canvas.drawLine(Offset(a.x, a.y), Offset(b.x, b.y), paint);
        drawn += seg;
      } else {
        final r = (target - drawn) / seg;
        canvas.drawLine(
          Offset(a.x, a.y),
          Offset(a.x + (b.x - a.x) * r, a.y + (b.y - a.y) * r),
          paint,
        );
        break;
      }
    }
  }

  void _drawLive(Canvas canvas, List<InkSample> samples) {
    if (samples.isEmpty) {
      return;
    }
    final paint = Paint()
      ..color = _inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = _liveWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (samples.length == 1) {
      canvas.drawCircle(
        Offset(samples.first.x, samples.first.y),
        _liveWidth / 2,
        Paint()..color = _inkColor,
      );
      return;
    }
    for (var i = 0; i < samples.length - 1; i++) {
      final a = samples[i];
      final b = samples[i + 1];
      canvas.drawLine(Offset(a.x, a.y), Offset(b.x, b.y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant InkPainter old) =>
      strokes != old.strokes ||
      current != old.current ||
      repaint != old.repaint;
}
