/// M1 阶段精灵手写合成引擎的组合工厂（presentation 层）。
///
/// 中文在 ADR P2 关闭前走 outline 兜底（[HanziScriptEngine] 仅作备用，
/// 其 [HanziScriptEngine.adrP2Closed] 同步为 false），不再以
/// [StubScriptEngine] 作为生产路径。
library;

import 'package:moling_app/core/script_engine/script_engine.dart';

/// 构建 M1 阶段的精灵手写合成引擎。
///
/// 返回 [ScriptEngineRegistry]：西文 / 数字 / 标点与中文缺字均走
/// [OutlineScriptEngine]，[HanziScriptEngine] 以空内存数据源作为备用。
ScriptEngine buildM1ScriptEngine() => ScriptEngineRegistry(
      outline: const OutlineScriptEngine(),
      hanzi: HanziScriptEngine(source: const MemoryHanziGlyphSource({})),
    );
