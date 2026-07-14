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
  }) : super(repaint: repaint);

  /// 已完成的笔画列表（原地修改，绘制时取最新）。
  final List<Stroke> strokes;

  /// 正在书写的原始采样点（来自引擎的 currentRaw）。
  final List<InkSample> current;

  /// 独立重绘通知。
  final Listenable repaint;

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
    for (final stroke in strokes) {
      final points = stroke.points;
      if (points.isEmpty) {
        continue;
      }
      if (points.length == 1) {
        final p = points.first;
        final dot = Paint()
          ..color = _inkColor
          ..style = PaintingStyle.fill;
        canvas.drawCircle(Offset(p.x, p.y), p.width / 2, dot);
        continue;
      }
      final paint = Paint()
        ..color = _inkColor
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      for (var i = 0; i < points.length - 1; i++) {
        final a = points[i];
        final b = points[i + 1];
        paint.strokeWidth = (a.width + b.width) / 2;
        canvas.drawLine(Offset(a.x, a.y), Offset(b.x, b.y), paint);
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
