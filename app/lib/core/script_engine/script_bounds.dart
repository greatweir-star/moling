/// 手写回复区域的逻辑边界（core 内使用，避免依赖 dart:ui Rect）。
class ScriptBounds {
  /// 创建边界。
  const ScriptBounds({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  /// 合并多个边界（空边界被忽略）。
  factory ScriptBounds.merge(List<ScriptBounds> bounds) {
    if (bounds.isEmpty) return empty;
    var left = double.infinity;
    var top = double.infinity;
    var right = double.negativeInfinity;
    var bottom = double.negativeInfinity;
    for (final b in bounds) {
      left = left < b.left ? left : b.left;
      top = top < b.top ? top : b.top;
      right = right > b.right ? right : b.right;
      bottom = bottom > b.bottom ? bottom : b.bottom;
    }
    return ScriptBounds(left: left, top: top, right: right, bottom: bottom);
  }

  /// 左边界。
  final double left;

  /// 上边界。
  final double top;

  /// 右边界。
  final double right;

  /// 下边界。
  final double bottom;

  /// 宽度。
  double get width => right - left;

  /// 高度。
  double get height => bottom - top;

  /// 空边界（零尺寸）。
  static const ScriptBounds empty = ScriptBounds(
    left: 0,
    top: 0,
    right: 0,
    bottom: 0,
  );
}
