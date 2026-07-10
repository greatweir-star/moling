// 单方法抽象接口用于支持多种宽度映射策略（速度/压力等）。
// ignore_for_file: one_member_abstracts

import 'dart:math' as math;

import 'package:moling_app/core/models/input_tool.dart';

/// 笔触宽度映射器。
abstract class WidthMapper {
  /// 根据当前点与上一点的速度、压力、工具计算笔触宽度。
  double widthFor({
    required double velocity,
    required double pressure,
    required InputTool tool,
  });
}

/// 速度与压力共同决定宽度的默认实现。
class VelocityPressureWidthMapper implements WidthMapper {
  /// 创建宽度映射器。
  const VelocityPressureWidthMapper();

  @override
  double widthFor({
    required double velocity,
    required double pressure,
    required InputTool tool,
  }) {
    final base = switch (tool) {
      InputTool.finger => 4.0,
      InputTool.stylus => 1.5 + pressure * 4.0,
      InputTool.eraser => 12.0,
    };
    return (base - velocity * 0.15).clamp(1.5, 12.0);
  }
}

/// 计算两点之间速度（像素/毫秒）。
double velocityBetween(
  double x1,
  double y1,
  int t1Us,
  double x2,
  double y2,
  int t2Us,
) {
  final distance = math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1));
  final dtMs = (t2Us - t1Us) / 1000;
  if (dtMs <= 0) return 0;
  return distance / dtMs;
}
