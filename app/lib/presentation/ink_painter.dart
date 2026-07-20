import 'dart:math' as math;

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

  /// 饮墨进度（0 未饮 → 1 饮尽），线性时间；分幕映射在本绘制器内完成。
  ///
  /// 「饮墨」三幕仪式（2026-07-20 视觉重设计：凸显神秘感与动态层次，
  /// 全程无 blur shader——真机崩溃红线；辉光一律用多层同心色块模拟）：
  ///
  /// 1. **唤醒**（0–14%）：灵息乍现——吸点（墨迹重心）爆发一圈明亮冲击波，
  ///    一枚旋转的破环法阵符文渐次浮现；墨迹被灵息触碰，开始轻轻起伏，
  ///    像睡着的东西被唤醒。
  /// 2. **吸饮**（14%–88%）：按书写顺序倒放回吸；退吸前沿是一粒温热的
  ///    流光核心，偶有金色灵火闪烁；笔尾溅出灵墨珠，沿螺旋弧线盘旋
  ///    飞向吸点，尾迹如尘；吸点的聚光宝石随吸饮量渐次转亮，法阵持续
  ///    缓慢转动；未轮到的墨仍在呼吸。
  /// 3. **归寂**（88%–100%）：聚光宝石爆发最亮的一瞬，随即随一圈更盛的
  ///    释放涟漪一同收束熄灭；法阵合拢消散，与沉思态的呼吸光点无缝
  ///    衔接。
  final ValueNotifier<double>? drinkProgress;

  /// 实时笔迹的近似宽度（落笔完成前尚无算好的宽度）。
  static const double _liveWidth = 4;

  /// 墨迹颜色：松烟墨（近黑带暖褐，见 [MoLingTheme.userInk]）。
  static const Color _inkColor = MoLingTheme.userInk;

  /// 灵墨色（被吸走的墨渐染此色，与回应灵墨同源）。
  static const Color _spiritColor = MoLingTheme.spiritInk;

  /// 灵光辉光色（比 [_spiritColor] 更亮，专用于粒子/法阵/涟漪）。
  static const Color _glowColor = MoLingTheme.spiritGlow;

  /// 烛金——灵火闪烁与部分墨珠的暖色点缀。
  static const Color _goldColor = MoLingTheme.candleGold;

  // —— 三幕时间轴（drinkProgress 线性域） ——
  static const double _wakeEnd = 0.14;
  static const double _sipEnd = 0.88;

  @override
  void paint(Canvas canvas, Size size) {
    final t = (drinkProgress?.value ?? 0).clamp(0.0, 1.0);
    if (t <= 0) {
      _drawStrokes(canvas, strokes);
      _drawLive(canvas, current);
      return;
    }
    _drawDrinking(canvas, t);
  }

  // ————————————————————— 常规书写绘制 —————————————————————

  void _drawStrokes(Canvas canvas, List<Stroke> strokes) {
    for (final stroke in strokes) {
      final points = stroke.points;
      if (points.isEmpty) continue;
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
    if (samples.isEmpty) return;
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

  // ————————————————————— 饮墨三幕 —————————————————————

  void _drawDrinking(Canvas canvas, double t) {
    if (strokes.isEmpty) return;
    final sink = _sinkPoint();
    final n = strokes.length;

    final wake = (t / _wakeEnd).clamp(0.0, 1.0);
    final sipT = ((t - _wakeEnd) / (_sipEnd - _wakeEnd)).clamp(0.0, 1.0);
    final retract = Curves.easeIn.transform(sipT);
    final dissolveT = ((t - _sipEnd) / (1 - _sipEnd)).clamp(0.0, 1.0);

    final visibleUnits = (1 - retract) * n;
    final fullCount = visibleUnits.floor();
    final partialFrac = visibleUnits - fullCount;

    // 法阵在墨迹之下（先画），像是从纸背透出的符文。
    _drawMysticSeal(canvas, sink, t, wake, retract, dissolveT);

    // 1) 尚存的墨：完整笔画带"呼吸波动"，正在被吸的笔画退吸 + 灵化。
    for (var idx = 0; idx < n; idx++) {
      if (idx > fullCount) break;
      final points = strokes[idx].points;
      if (points.isEmpty) continue;
      if (idx < fullCount) {
        _drawWaving(canvas, points, idx, t, wake * (1 - 0.5 * sipT));
      } else if (partialFrac > 0) {
        _drawRetracting(canvas, points, partialFrac, t, idx);
      }
    }

    // 2) 墨珠：每笔被吸尽时从笔尾溅出，沿螺旋弧线飞向吸点。
    for (var idx = n - 1; idx >= 0; idx--) {
      final launchAt = (n - idx - 1) / n;
      final flight = 2.5 / n;
      final pp = ((retract - launchAt) / flight).clamp(0.0, 1.0);
      if (pp <= 0 || pp >= 1) continue;
      final points = strokes[idx].points;
      if (points.isEmpty) continue;
      final tail = points.last;
      _drawDroplets(canvas, Offset(tail.x, tail.y), sink, idx, pp);
    }

    // 3) 吸点：随吸饮量渐亮的聚光宝石，归寂时爆发一瞬后熄灭。
    _drawSinkCore(canvas, sink, retract, dissolveT);

    // 4) 涟漪：唤醒冲击波 + 吸饮期环形微光 + 归寂释放涟漪。
    _drawRipples(canvas, sink, t, wake, sipT, dissolveT);
  }

  /// 墨迹重心 = 吸点（灵息所在）。
  Offset _sinkPoint() {
    var sx = 0.0;
    var sy = 0.0;
    var count = 0;
    for (final s in strokes) {
      for (final p in s.points) {
        sx += p.x;
        sy += p.y;
        count++;
      }
    }
    if (count == 0) return Offset.zero;
    return Offset(sx / count, sy / count);
  }

  /// 完整笔画 + 行波起伏（墨被灵息唤醒，双频叠加更显灵动）。
  void _drawWaving(
    Canvas canvas,
    List<StrokePoint> points,
    int idx,
    double t,
    double amp,
  ) {
    final paint = Paint()
      ..color = _inkColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (points.length == 1) {
      final p = points.first;
      canvas.drawCircle(
        Offset(p.x, p.y),
        p.width / 2,
        Paint()..color = _inkColor,
      );
      return;
    }
    final a = 2.2 * amp;
    Offset wavePoint(StrokePoint p, int i) {
      final phase = t * 22 + idx * 1.7 + i * 0.55;
      final ripple = a * math.sin(phase) + a * 0.35 * math.sin(phase * 2.3);
      return Offset(p.x, p.y + ripple);
    }

    for (var i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      paint.strokeWidth = (p0.width + p1.width) / 2;
      canvas.drawLine(wavePoint(p0, i), wavePoint(p1, i + 1), paint);
    }
  }

  /// 正在被吸的笔画：按长度保留前 [reveal] 段（笔尾向笔头退去），
  /// 墨色渐染灵墨靛紫，退吸前沿点一粒流光核心，偶有金色灵火闪烁。
  void _drawRetracting(
    Canvas canvas,
    List<StrokePoint> points,
    double reveal,
    double t,
    int idx,
  ) {
    final tint = Color.lerp(_inkColor, _spiritColor, 0.45)!;
    final paint = Paint()
      ..color = tint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (points.length == 1) {
      final p = points.first;
      canvas.drawCircle(
        Offset(p.x, p.y),
        p.width / 2 * reveal,
        Paint()..color = tint,
      );
      return;
    }
    var total = 0.0;
    for (var i = 0; i < points.length - 1; i++) {
      total +=
          (points[i + 1].x - points[i].x).abs() +
          (points[i + 1].y - points[i].y).abs();
    }
    if (total <= 0) return;
    final target = total * reveal;
    var drawn = 0.0;
    var frontier = Offset(points.first.x, points.first.y);
    var frontierWidth = points.first.width;
    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];
      paint.strokeWidth = (a.width + b.width) / 2;
      final seg = (b.x - a.x).abs() + (b.y - a.y).abs();
      if (seg <= 0 || drawn + seg <= target) {
        canvas.drawLine(Offset(a.x, a.y), Offset(b.x, b.y), paint);
        drawn += seg;
        frontier = Offset(b.x, b.y);
        frontierWidth = b.width;
      } else {
        final r = (target - drawn) / seg;
        frontier = Offset(a.x + (b.x - a.x) * r, a.y + (b.y - a.y) * r);
        frontierWidth = a.width + (b.width - a.width) * r;
        canvas.drawLine(Offset(a.x, a.y), frontier, paint);
        break;
      }
    }
    // 退吸前沿的流光核心：亮核 + 两层宽晕（无 blur 的辉光手法）。
    final coreR = math.max(frontierWidth * 1.0, 2.6);
    canvas.drawCircle(
      frontier,
      coreR * 3.0,
      Paint()..color = _glowColor.withValues(alpha: 0.12),
    );
    canvas.drawCircle(
      frontier,
      coreR * 1.8,
      Paint()..color = _glowColor.withValues(alpha: 0.26),
    );
    canvas.drawCircle(
      frontier,
      coreR,
      Paint()..color = _glowColor.withValues(alpha: 0.9),
    );
    // 偶发金色灵火闪烁：确定性"随机"，避免每帧重算噪声。
    final flicker = math.sin(t * 40 + idx * 2.3);
    if (flicker > 0.55) {
      final sparkAngle = t * 17 + idx;
      final spark =
          frontier +
          Offset(math.cos(sparkAngle), math.sin(sparkAngle)) * coreR * 2.2;
      canvas.drawCircle(
        spark,
        1.6,
        Paint()..color = _goldColor.withValues(alpha: (flicker - 0.55) * 1.6),
      );
    }
  }

  /// 墨珠：从笔尾沿螺旋弧线飞向吸点，渐小渐隐，色泽在灵光紫与烛金间
  /// 浮动，留一缕尘迹。
  void _drawDroplets(
    Canvas canvas,
    Offset from,
    Offset sink,
    int idx,
    double pp,
  ) {
    for (var j = 0; j < 3; j++) {
      final seed = (idx * 7 + j * 13) % 11;
      final stagger = j * 0.16;
      final q = ((pp - stagger) / (1 - stagger)).clamp(0.0, 1.0);
      if (q <= 0 || q >= 1) continue;
      final mid = Offset((from.dx + sink.dx) / 2, (from.dy + sink.dy) / 2);
      final dir = sink - from;
      final len = dir.distance;
      if (len <= 0) continue;
      final normal = Offset(-dir.dy / len, dir.dx / len);
      final bend = (seed - 5) * 13.0; // 更明显的弧线弯曲，似灵旋
      final ctrl = mid + normal * bend;
      Offset bezier(double u) {
        final v = 1 - u;
        return from * (v * v) + ctrl * (2 * v * u) + sink * (u * u);
      }

      final eased = Curves.easeIn.transform(q);
      final pos = bezier(eased);
      final r = 3.4 - 2.2 * q;
      final alpha = 0.85 * (1 - 0.4 * q);
      final dropColor = Color.lerp(_glowColor, _goldColor, seed / 11)!;
      final trail = bezier((eased - 0.08).clamp(0.0, 1.0));
      canvas.drawCircle(
        trail,
        r * 0.55,
        Paint()..color = dropColor.withValues(alpha: alpha * 0.4),
      );
      canvas.drawCircle(
        pos,
        r,
        Paint()..color = dropColor.withValues(alpha: alpha),
      );
    }
  }

  /// 吸点聚光宝石：随吸饮量（[retract]）渐次转亮的核心，
  /// 归寂时（[dissolveT]）爆发最亮一瞬后收束熄灭。
  void _drawSinkCore(
    Canvas canvas,
    Offset sink,
    double retract,
    double dissolveT,
  ) {
    if (retract <= 0 && dissolveT <= 0) return;
    double coreR;
    double alpha;
    if (dissolveT > 0) {
      // 归寂：sin 包络先扬后抑——先一瞬更亮，再彻底熄灭。
      final bump = math.sin(math.pi * dissolveT);
      coreR = 9 + 10 * bump;
      alpha = 0.9 * (1 - dissolveT) + 0.5 * bump;
    } else {
      coreR = 3 + 7 * retract;
      alpha = 0.30 + 0.55 * retract;
    }
    final core = Color.lerp(_glowColor, _goldColor, retract * 0.5)!;
    canvas.drawCircle(
      sink,
      coreR * 2.6,
      Paint()..color = core.withValues(alpha: alpha * 0.16),
    );
    canvas.drawCircle(
      sink,
      coreR * 1.6,
      Paint()..color = core.withValues(alpha: alpha * 0.36),
    );
    canvas.drawCircle(
      sink,
      coreR * 0.7,
      Paint()..color = core.withValues(alpha: alpha.clamp(0.0, 1.0)),
    );
  }

  /// 旋转破环法阵：8 段弧线围绕吸点缓缓转动，唤醒渐显、归寂消散，
  /// 是整场仪式"神秘感"的主视觉锚点。
  void _drawMysticSeal(
    Canvas canvas,
    Offset sink,
    double t,
    double wake,
    double retract,
    double dissolveT,
  ) {
    final envelope = dissolveT > 0
        ? (1 - dissolveT)
        : wake < 1
        ? wake
        : 1.0;
    if (envelope <= 0) return;
    // 法阵是整场仪式"神秘感"的主视觉锚点，必须一眼可辨——不是隐约暗示。
    final alpha = (0.34 + 0.22 * retract) * envelope;
    final radius = 50 + 5 * math.sin(t * 2 * math.pi * 1.3);
    final rotation = t * 2 * math.pi * 0.9;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..color = _glowColor.withValues(alpha: alpha);
    const segments = 8;
    const sweep = (2 * math.pi / segments) * 0.55;
    final rect = Rect.fromCircle(center: sink, radius: radius);
    for (var i = 0; i < segments; i++) {
      final start = rotation + i * (2 * math.pi / segments);
      canvas.drawArc(rect, start, sweep, false, paint);
    }
    // 内环反向缓转，叠出双环法阵的层次感。
    final innerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..color = _glowColor.withValues(alpha: alpha * 0.75);
    final innerRect = Rect.fromCircle(center: sink, radius: radius * 0.62);
    const innerSegments = 6;
    const innerSweep = (2 * math.pi / innerSegments) * 0.45;
    for (var i = 0; i < innerSegments; i++) {
      final start = -rotation * 1.3 + i * (2 * math.pi / innerSegments);
      canvas.drawArc(innerRect, start, innerSweep, false, innerPaint);
    }
    // 四枚外部星芒标记法阵的"刻度"，随法阵旋转，呼应引导页的灵光符号。
    final markPaint = Paint()..color = _glowColor.withValues(alpha: alpha);
    for (var i = 0; i < 4; i++) {
      final angle = rotation * 0.6 + i * (math.pi / 2);
      final markCenter =
          sink + Offset(math.cos(angle), math.sin(angle)) * (radius + 10);
      canvas.drawCircle(markCenter, 2.2, markPaint);
    }
  }

  /// 涟漪：唤醒冲击波（一次性爆发）+ 吸饮期环形微光（周期扩散）+
  /// 归寂释放涟漪（收束前最盛的一圈）。
  void _drawRipples(
    Canvas canvas,
    Offset sink,
    double t,
    double wake,
    double sipT,
    double dissolveT,
  ) {
    // 唤醒冲击波：双重亮环从吸点炸开，标记"灵息乍现"的瞬间——
    // 这是仪式的开场白，必须一下抓住注意力。
    if (wake < 1) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2 - 1.4 * wake
        ..color = _glowColor.withValues(alpha: 0.75 * (1 - wake));
      canvas.drawCircle(sink, 6 + wake * 110, paint);
      final wake2 = ((wake - 0.25) / 0.75).clamp(0.0, 1.0);
      if (wake2 > 0 && wake2 < 1) {
        paint.strokeWidth = 2.2;
        paint.color = _glowColor.withValues(alpha: 0.5 * (1 - wake2));
        canvas.drawCircle(sink, 6 + wake2 * 80, paint);
      }
      canvas.drawCircle(
        sink,
        20 * (1 - wake) + 6,
        Paint()..color = _glowColor.withValues(alpha: 0.30 * (1 - wake)),
      );
    }

    // 吸饮期：两组周期性扩散的环形微光，暗示纸下有灵在啜饮。
    if (wake >= 1 && dissolveT <= 0) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2;
      for (var k = 0; k < 2; k++) {
        final rt = (sipT - k * 0.5) % 1.0;
        paint.color = _glowColor.withValues(alpha: 0.32 * (1 - rt));
        canvas.drawCircle(sink, 10 + rt * 64, paint);
      }
    }

    // 归寂释放涟漪：与 sink core 的最亮一瞬同步，是全场最盛的一圈——
    // 谢幕的那一下必须够亮，才压得住前面的铺垫。
    if (dissolveT > 0) {
      final bump = math.sin(math.pi * dissolveT);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4
        ..color = _glowColor.withValues(alpha: 0.7 * bump);
      canvas.drawCircle(sink, 8 + dissolveT * 78, paint);
    }
  }

  @override
  bool shouldRepaint(covariant InkPainter old) =>
      strokes != old.strokes ||
      current != old.current ||
      repaint != old.repaint;
}
