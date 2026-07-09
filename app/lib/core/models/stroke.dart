/// 用户笔迹数据模型。
library;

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

  /// 轨迹点序列。
  final List<StrokePoint> points;

  /// 序列化到 JSON。
  Map<String, dynamic> toJson() => <String, dynamic>{
        'points': points.map((p) => p.toJson()).toList(),
      };
}

/// 单个轨迹采样点。
class StrokePoint {
  /// 创建采样点。
  const StrokePoint({
    required this.x,
    required this.y,
    required this.timestampUs,
    required this.width,
  });

  /// 从 JSON 反序列化。
  factory StrokePoint.fromJson(Map<String, dynamic> json) => StrokePoint(
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        timestampUs: (json['t'] as num).toInt(),
        width: (json['w'] as num).toDouble(),
      );

  /// 相对坐标 x。
  final double x;

  /// 相对坐标 y。
  final double y;

  /// 时间戳（微秒）。
  final int timestampUs;

  /// 笔触宽度。
  final double width;

  /// 序列化到 JSON。
  Map<String, dynamic> toJson() => <String, dynamic>{
        'x': x,
        'y': y,
        't': timestampUs,
        'w': width,
      };
}
