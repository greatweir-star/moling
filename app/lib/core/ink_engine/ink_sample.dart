/// 原始输入采样点。
class InkSample {
  /// 创建原始采样点。
  const InkSample({
    required this.x,
    required this.y,
    required this.pressure,
    required this.timestampUs,
    required this.tool,
  });

  /// 逻辑坐标 x。
  final double x;

  /// 逻辑坐标 y。
  final double y;

  /// 触控压力（0.0–1.0）。
  final double pressure;

  /// 时间戳（微秒）。
  final int timestampUs;

  /// 输入工具。
  ///
  /// 取值为 `finger`、`stylus`、`eraser`，避免 ink_engine 直接依赖
  /// `models/input_tool` 的 Dart enum（JSON 序列化时更稳定）。
  final String tool;
}
