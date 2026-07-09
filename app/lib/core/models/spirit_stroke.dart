/// 精灵手写笔迹模型。
library;

/// 精灵手写笔迹中的一笔。
class SpiritStroke {
  /// 创建一笔精灵笔迹。
  const SpiritStroke({
    required this.points,
    this.width = 3,
    this.durationMs = 300,
  });

  /// 按顺序排列的骨架点（逻辑坐标）。
  final List<SpiritPoint> points;

  /// 建议笔触宽度。
  final double width;

  /// 建议书写时长（毫秒）。
  final int durationMs;
}

/// 精灵笔迹骨架点。
class SpiritPoint {
  /// 创建骨架点。
  const SpiritPoint(this.x, this.y);

  /// 逻辑 x 坐标。
  final double x;

  /// 逻辑 y 坐标。
  final double y;
}
