/// 用户笔迹数据模型（Stroke v1 schema）。
library;

import 'package:moling_app/core/models/input_tool.dart';

/// 用户一笔连续轨迹。
class Stroke {
  /// 创建一笔。
  const Stroke({required this.points});

  /// 从 JSON 反序列化。
  factory Stroke.fromJson(Map<String, dynamic> json) => Stroke(
        points: (json['points'] as List<dynamic>)
            .map((e) => StrokePoint.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  /// 轨迹点序列（已平滑，按时间序）。
  final List<StrokePoint> points;

  /// 序列化到 JSON。
  Map<String, dynamic> toJson() => <String, dynamic>{
        'points': points.map((p) => p.toJson()).toList(),
      };
}

/// 单个轨迹采样点（v1 schema）。
class StrokePoint {
  /// 创建采样点。
  const StrokePoint({
    required this.x,
    required this.y,
    required this.timestampUs,
    required this.pressure,
    required this.width,
    required this.tool,
  });

  /// 从 JSON 反序列化。
  factory StrokePoint.fromJson(Map<String, dynamic> json) => StrokePoint(
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        timestampUs: (json['ts'] as num).toInt(),
        pressure: (json['p'] as num).toDouble(),
        width: (json['w'] as num).toDouble(),
        tool: InputTool.values.byName(json['tool'] as String),
      );

  /// 逻辑坐标 x。
  final double x;

  /// 逻辑坐标 y。
  final double y;

  /// 时间戳（微秒）。
  final int timestampUs;

  /// 触控压力（0.0–1.0）。
  final double pressure;

  /// 计算后的笔触宽度。
  final double width;

  /// 输入工具。
  final InputTool tool;

  /// 序列化到 JSON。
  Map<String, dynamic> toJson() => <String, dynamic>{
        'x': x,
        'y': y,
        'ts': timestampUs,
        'p': pressure,
        'w': width,
        'tool': tool.name,
      };
}
