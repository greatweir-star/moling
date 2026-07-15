/// M1 阶段精灵手写合成引擎的组合工厂（presentation 层）。
///
/// 提供 `hanziSource`（生产环境为内置 3500 字 medians 资产）时启用
/// 中文笔顺主通道（ADR-001 方案 A）：逐笔真实笔顺书写，缺字逐字回退
/// outline。不提供时保持 outline 兜底（测试默认，行为不变）。
library;

import 'package:moling_app/core/script_engine/script_engine.dart';

/// 构建 M1 阶段的精灵手写合成引擎。
///
/// - [hanziSource] 非空 → 中文走 [HanziScriptEngine] 笔顺主通道，
///   缺字由 [ScriptEngineRegistry] 逐字回退 [OutlineScriptEngine]；
/// - [hanziSource] 为空 → 全部走 outline 兜底（与既有测试一致）。
ScriptEngine buildM1ScriptEngine({HanziGlyphSource? hanziSource}) =>
    ScriptEngineRegistry(
      outline: const OutlineScriptEngine(),
      hanzi: HanziScriptEngine(
        source: hanziSource ?? const MemoryHanziGlyphSource({}),
        adrP2Closed: hanziSource != null,
      ),
      adrP2Closed: hanziSource != null,
    );
