import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moling_app/core/page_raster/page_raster.dart';
import 'package:moling_app/core/script_engine/script_engine.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/deepseek_oracle_client.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';
import 'package:moling_app/data/oracle_client/scenario_oracle_client.dart';
import 'package:moling_app/presentation/rendering/flutter_glyph_rasterizer.dart';
import 'package:moling_app/presentation/rendering/flutter_page_raster.dart';
import 'package:moling_app/presentation/rendering/m1_script_engine_factory.dart';
import 'package:path_provider/path_provider.dart';

/// 页面栅格化器（基于 Flutter `dart:ui`）。
final pageRasterProvider = Provider<PageRaster>(
  (ref) => const FlutterPageRaster(),
);

/// 字形栅格化器（基于 Flutter `dart:ui` 离屏绘制）。
final glyphRasterizerProvider = Provider<GlyphRasterizer>(
  (ref) => const FlutterGlyphRasterizer(),
);

/// MOLING_SCENARIO 编译参数（默认不启用，走 DeepSeek 或 Scenario 默认）。
///
/// 通过 `--dart-define=MOLING_SCENARIO=<name>` 选择离线场景：
/// - normal（默认降级）：一句基础闭环
/// - interrupt：A/B/C 三句供人工验证 E03 打断
/// - memory：首轮归档 + 后续 ShowEvent + DoneEvent 验证记忆唤回
/// - error：ErrorEvent 验证错误回退
const _scenario = String.fromEnvironment('MOLING_SCENARIO');

/// DEEPSEEK_API_KEY 编译参数（安全注入，不入源码/提交/日志）。
///
/// 通过 `--dart-define=DEEPSEEK_API_KEY=<key>` 配置。
/// 可选配置：
/// - `--dart-define=DEEPSEEK_BASE_URL=<url>`（默认 https://api.deepseek.com）
/// - `--dart-define=DEEPSEEK_MODEL=<model>`（默认 deepseek-chat）
const _deepSeekKey = String.fromEnvironment('DEEPSEEK_API_KEY');

/// Oracle 客户端（按优先级：MOLING_SCENARIO > DeepSeek > Scenario 默认）。
///
/// 优先级：
/// 1. MOLING_SCENARIO 已设置 → [ScenarioOracleClient]（离线测试场景）
/// 2. DEEPSEEK_API_KEY 已设置 → [DeepSeekOracleClient]
/// 3. 否则 → [ScenarioOracleClient]（默认 normal，现有测试不依赖网络）
final oracleClientProvider = Provider<OracleClient>((ref) {
  // 优先级 1：场景模式（离线测试，不受网络影响）
  if (_scenario.isNotEmpty) {
    return ScenarioOracleClient(scenario: _scenario);
  }
  // 优先级 2：DeepSeek 直连模式
  if (_deepSeekKey.isNotEmpty) {
    return DeepSeekOracleClient(
      config: deepSeekConfigFromDefine()!,
    );
  }
  // 优先级 3：场景降级（保持向后兼容，现有测试不依赖网络）
  return ScenarioOracleClient(scenario: 'normal');
});

/// 手写合成引擎（M1：西文 / 中文缺字走 outline 兜底）。
final scriptEngineProvider = Provider<ScriptEngine>(
  (ref) => buildM1ScriptEngine(),
);

/// 本地记忆仓库。
final memoryRepoProvider = FutureProvider<MemoryRepository>(
  (ref) async {
    final dir = await getApplicationDocumentsDirectory();
    final memoryDir = Directory('${dir.path}/moling_memory');
    return MemoryRepository(directory: memoryDir);
  },
);
