import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:moling_app/core/ink_engine/ink_engine.dart';
import 'package:moling_app/core/ink_engine/ink_sample.dart';
import 'package:moling_app/core/ink_engine/latency_tracker.dart' show LatencyStats;

/// 书写延迟回归闸门（真机 + CI 均可跑）。
///
/// 模拟一段连续书写（~300 笔，笔内采样间隔 ~8ms 模拟 120Hz），
/// 从 [InkEngine.latencyStats] 取 P95。真机上即反映引擎每样本处理的真实开销；
/// CI 作为回归闸门防止 InkEngine 处理逻辑退化。
///
/// 验收硬指标（docs/05 §4）：书写延迟 P95 ≤ 40ms。本回归闸门取更紧的工程预算，
/// 真机数字以 [LatencyStats] 打印值为准，由 开发智能体-05 在安卓机上报（见
/// plans/T1.2-android-retest.md）。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('书写延迟 P95 处于工程预算内', () {
    final engine = InkEngine();
    const strokes = 300;
    const samplesPerStroke = 24;
    var t = 0;
    for (var s = 0; s < strokes; s++) {
      engine.beginStroke(_sample(t));
      for (var i = 0; i < samplesPerStroke; i++) {
        t += 8; // 8ms ≈ 120Hz 触控采样
        engine.addSample(_sample(t));
      }
      engine.endStroke();
    }
    final stats = engine.latencyStats;
    // 打印供真机复盘（CI/设备产物均可查）。
    // ignore: avoid_print
    print('[ink-latency] count=${stats.count} p50=${stats.p50}us '
        'p95=${stats.p95}us');
    expect(stats.count, greaterThan(0));
    // 工程预算：单样本处理 P95 远小于 40ms 红线（为 UI 渲染/合成分发留余量）。
    expect(stats.p95, lessThan(5000));
  });
}

InkSample _sample(int tUs) => InkSample(
      x: (tUs % 200).toDouble(),
      y: (tUs % 150).toDouble(),
      pressure: 0.5,
      timestampUs: tUs,
      tool: 'finger',
    );
