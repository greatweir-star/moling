import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moling_app/core/page_raster/page_raster.dart';
import 'package:moling_app/core/script_engine/script_engine.dart';
import 'package:moling_app/data/memory_repo/memory_repo.dart';
import 'package:moling_app/data/oracle_client/oracle_client.dart';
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
final oracleClientProvider = Provider<OracleClient>(
  (ref) => switch (_scenario) {
    'interrupt' => const MockOracleClient(
      events: [
        InkEvent(text: '句子A。', lang: 'zh'),
        InkEvent(text: '句子B。', lang: 'zh'),
        InkEvent(text: '句子C。', lang: 'zh'),
        TranscriptEvent(text: '多句测试转写'),
        DoneEvent(usage: 0, pagesLeft: 100),
      ],
    ),
    'memory' => const MockOracleClient(
      events: [
        InkEvent(text: '昨天的雨下了一整天', lang: 'zh'),
        TranscriptEvent(text: '昨天的雨下了一整天'),
        DoneEvent(usage: 0, pagesLeft: 100),
      ],
    ),
    'error' => const MockOracleClient(
      events: [
        ErrorEvent(code: '500', reason: '服务暂不可用'),
      ],
    ),
    _ => const MockOracleClient(
      events: [
        InkEvent(text: '我听见你了。', lang: 'zh'),
        TranscriptEvent(text: '本页文字暂未接入真实识别'),
        DoneEvent(usage: 0, pagesLeft: 100),
      ],
    ),
  },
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
