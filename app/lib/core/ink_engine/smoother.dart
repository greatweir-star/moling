// 单方法抽象接口用于支持多种平滑实现（移动平均、一欧元滤波等）。
// ignore_for_file: one_member_abstracts

/// 平滑器接口。
abstract class Smoother {
  /// 根据原始采样点列计算第 [index] 个平滑点。
  /// 调用方保证 [raw] 长度 >= 2。
  (double x, double y) smooth(List<({double x, double y})> raw, int index);
}

/// 3 点移动平均平滑器。
class MovingAverageSmoother implements Smoother {
  /// 创建平滑器。
  const MovingAverageSmoother();

  @override
  (double x, double y) smooth(List<({double x, double y})> raw, int index) {
    if (raw.length == 1 || index == 0 || index == raw.length - 1) {
      return (raw[index].x, raw[index].y);
    }
    final prev = raw[index - 1];
    final cur = raw[index];
    final next = raw[index + 1];
    return (
      (prev.x + cur.x + next.x) / 3,
      (prev.y + cur.y + next.y) / 3,
    );
  }
}
