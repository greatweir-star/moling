import 'package:moling_app/core/ink_engine/ink_sample.dart';
import 'package:moling_app/core/ink_engine/latency_tracker.dart';
import 'package:moling_app/core/ink_engine/smoother.dart';
import 'package:moling_app/core/ink_engine/width_mapper.dart';
import 'package:moling_app/core/models/input_tool.dart';
import 'package:moling_app/core/models/stroke.dart';

/// 用户书写引擎：捕获、平滑、笔触宽度映射、延迟埋点。
class InkEngine {
  /// 创建引擎。
  InkEngine({
    Smoother? smoother,
    WidthMapper? widthMapper,
    LatencyTracker? latencyTracker,
  })  : _smoother = smoother ?? const MovingAverageSmoother(),
        _widthMapper = widthMapper ?? const VelocityPressureWidthMapper(),
        _latencyTracker = latencyTracker ?? LatencyTracker();

  final Smoother _smoother;
  final WidthMapper _widthMapper;
  final LatencyTracker _latencyTracker;

  final List<Stroke> _finished = [];
  final List<InkSample> _currentRaw = [];

  /// 已完成的笔画列表。
  List<Stroke> get finished => List.unmodifiable(_finished);

  /// 当前正在书写的原始采样点（诊断用）。
  List<InkSample> get currentRaw => List.unmodifiable(_currentRaw);

  /// 延迟统计。
  LatencyStats get latencyStats => _latencyTracker.stats();

  /// 是否正在书写。
  bool get isWriting => _currentRaw.isNotEmpty;

  /// 落笔。
  void beginStroke(InkSample first) {
    _currentRaw
      ..clear()
      ..add(first);
  }

  /// 移动。
  void addSample(InkSample sample) {
    final stopwatch = Stopwatch()..start();
    _currentRaw.add(sample);
    stopwatch.stop();
    _latencyTracker.record(stopwatch.elapsedMicroseconds);
  }

  /// 抬笔，将当前笔画完成并加入已完成列表。
  void endStroke() {
    if (_currentRaw.length < 2) {
      _currentRaw.clear();
      return;
    }
    final stroke = _buildStroke(_currentRaw);
    _finished.add(stroke);
    _currentRaw.clear();
  }

  /// 提交所有已完成笔画并清空。
  List<Stroke> commit() {
    final result = List<Stroke>.from(_finished);
    _finished.clear();
    return result;
  }

  /// 清空所有笔画。
  void clear() {
    _finished.clear();
    _currentRaw.clear();
    _latencyTracker.clear();
  }

  Stroke _buildStroke(List<InkSample> raw) {
    final points = <StrokePoint>[];
    final rawCoords = raw.map((s) => (x: s.x, y: s.y)).toList();
    for (var i = 0; i < raw.length; i++) {
      final smoothed = _smoother.smooth(rawCoords, i);
      final tool = InputTool.values.byName(raw[i].tool);
      final velocity = i == 0
          ? 0.0
          : velocityBetween(
              raw[i - 1].x,
              raw[i - 1].y,
              raw[i - 1].timestampUs,
              smoothed.$1,
              smoothed.$2,
              raw[i].timestampUs,
            );
      final width = _widthMapper.widthFor(
        velocity: velocity,
        pressure: raw[i].pressure,
        tool: tool,
      );
      points.add(
        StrokePoint(
          x: smoothed.$1,
          y: smoothed.$2,
          timestampUs: raw[i].timestampUs,
          pressure: raw[i].pressure,
          width: width,
          tool: tool,
        ),
      );
    }
    return Stroke(points: points);
  }
}
