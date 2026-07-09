/// 用户书写引擎：捕获、平滑、渲染。
library;

import 'package:moling_app/core/models/stroke.dart';

/// 用户书写引擎。
class InkEngine {
  final List<Stroke> _strokes = [];

  /// 已完成的笔画列表。
  List<Stroke> get strokes => List.unmodifiable(_strokes);

  /// 落笔。
  void beginStroke(StrokePoint first) {
    _strokes.add(Stroke(points: [first]));
  }

  /// 移动。
  void addPoint(StrokePoint point) {
    if (_strokes.isEmpty) return;
    _strokes.last.points.add(point);
  }

  /// 抬笔。
  void endStroke() {}

  /// 清空。
  void clear() => _strokes.clear();
}
