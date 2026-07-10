/// 状态机内部使用的逻辑矩形边界（纯 Dart，避免依赖 dart:ui Rect）。
class InkBounds {
  /// 创建边界。
  const InkBounds({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  /// 零边界占位。
  static const zero = InkBounds(left: 0, top: 0, right: 0, bottom: 0);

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
}
