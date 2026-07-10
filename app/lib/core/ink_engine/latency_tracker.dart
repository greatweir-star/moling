/// 延迟统计。
class LatencyStats {
  /// 创建统计对象。
  const LatencyStats({
    required this.count,
    required this.p50,
    required this.p95,
  });

  /// 样本数。
  final int count;

  /// P50 延迟（微秒）。
  final int p50;

  /// P95 延迟（微秒）。
  final int p95;

  /// 空统计。
  static const empty = LatencyStats(count: 0, p50: 0, p95: 0);
}

/// 事件处理延迟埋点。
class LatencyTracker {
  final List<int> _samples = [];

  /// 记录一次处理耗时（微秒）。
  void record(int microseconds) {
    _samples.add(microseconds);
    if (_samples.length > 1000) _samples.removeAt(0);
  }

  /// 计算 P50/P95。
  LatencyStats stats() {
    if (_samples.isEmpty) return LatencyStats.empty;
    final sorted = List<int>.from(_samples)..sort();
    final p50 = sorted[(sorted.length * 0.5).floor()];
    final p95 = sorted[(sorted.length * 0.95).floor()];
    return LatencyStats(count: sorted.length, p50: p50, p95: p95);
  }

  /// 清空。
  void clear() => _samples.clear();
}
