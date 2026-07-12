import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moling_app/core/page_raster/page_raster.dart';
import 'package:moling_app/core/script_engine/script_engine.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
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

/// MOLING_SCENARIO 编译参数（默认 normal：一句回复 + 转写 + Done）。
///
/// 通过 `--dart-define=MOLING_SCENARIO=<name>` 选择：
/// - normal（默认）：一句基础闭环
/// - interrupt：A/B/C 三句供人工验证 E03 打断
/// - memory：首轮归档 + 后续 ShowEvent + DoneEvent 验证记忆唤回
/// - error：ErrorEvent 验证错误回退
const _scenario = String.fromEnvironment('MOLING_SCENARIO');

/// Oracle 客户端（P1 用 mock，场景由 MOLING_SCENARIO 编译参数选择）。
///
/// 使用 [ScenarioOracleClient]（有状态，按 commit 次数切换事件）以支持
/// memory 场景的跨轮记忆唤回（首轮归档 → 次轮 ShowEvent + DoneEvent）。
final oracleClientProvider = Provider<OracleClient>(
  (ref) => ScenarioOracleClient(
    scenario: _scenario.isEmpty ? 'normal' : _scenario,
  ),
);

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
